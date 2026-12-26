-- Applied to every organization database by the migration runner (src/Transactra.Web/Platform/Migrator.cs)
-- and by build_database_mysql.sql for the single-database build. No USE statement: runs in the current database.
-- =====================================================================
-- Transactra (MySQL): fraud engine, alerts, cases, reconciliation, statements, audit search.
-- Port of sql/procedures/50_compliance.sql and 60_reporting.sql. Same conventions as 04_procedures.sql.
-- =====================================================================
DELIMITER //

-- ---------------------------------------------------------------------
-- 1. Fraud rules engine (FR-22). Called by usp_TransferFunds inside its transaction.
--    A failure here rolls back only the alert work (savepoint) and never blocks the transfer.
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS usp_EvaluateFraudRules//
CREATE PROCEDURE usp_EvaluateFraudRules(IN pTransferId BIGINT, OUT pAlertsCreated INT, OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vSrc INT;
    DECLARE vDst INT;
    DECLARE vAmount DECIMAL(18,2);
    DECLARE vType VARCHAR(8);
    DECLARE vStatus VARCHAR(9);
    DECLARE vRequestedAt DATETIME(3);
    DECLARE vSrcOpenedAt DATETIME;
    DECLARE vWindowEnd DATETIME;
    DECLARE vWindowStart DATETIME;
    DECLARE vWindowStart3 DATETIME(3);
    DECLARE vRuleId INT DEFAULT 0;
    DECLARE vCode VARCHAR(20);
    DECLARE vSeverity VARCHAR(6);
    DECLARE vThresholdCount INT;
    DECLARE vThresholdAmount DECIMAL(18,2);
    DECLARE vWindowMinutes INT;
    DECLARE vTarget INT;
    DECLARE vTriggered BOOLEAN;
    DECLARE vSummary VARCHAR(300);
    DECLARE vCount INT;
    DECLARE vExisting INT;
    DECLARE vNewAlert INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK TO SAVEPOINT sp_eval_fraud;
        SET pAlertsCreated = 0;
        SET pResultCode = 'UNEXPECTED_ERROR';
    END;

    SAVEPOINT sp_eval_fraud;
    SET pAlertsCreated = 0;
    SET pResultCode = 'OK';

    SELECT t.sourceAccountId, t.destinationAccountId, t.amount, t.transferType, t.status, t.requestedAt, a.openedAt
      INTO vSrc, vDst, vAmount, vType, vStatus, vRequestedAt, vSrcOpenedAt
    FROM transfers t JOIN accounts a ON a.accountId = t.sourceAccountId
    WHERE t.transferId = pTransferId;
    IF vSrc IS NULL THEN
        SET pResultCode = 'NOT_FOUND';
        LEAVE proc;
    END IF;
    -- Only evaluate posted internal transfers
    IF vType <> 'Internal' OR vStatus NOT IN ('Completed', 'Reversed') THEN
        LEAVE proc;
    END IF;

    SET vWindowEnd = CAST(vRequestedAt AS DATETIME);
    rules: LOOP
        SET vRuleId = (SELECT MIN(ruleId) FROM fraud_rules WHERE isActive AND ruleId > vRuleId);
        IF vRuleId IS NULL THEN LEAVE rules; END IF;
        SELECT code, severity, thresholdCount, thresholdAmount, windowMinutes
          INTO vCode, vSeverity, vThresholdCount, vThresholdAmount, vWindowMinutes
        FROM fraud_rules WHERE ruleId = vRuleId;

        SET vTarget = IF(vCode = 'FAN_IN', vDst, vSrc);
        SET vWindowStart = vWindowEnd - INTERVAL vWindowMinutes MINUTE;
        SET vWindowStart3 = vRequestedAt - INTERVAL vWindowMinutes MINUTE;
        SET vTriggered = FALSE;
        SET vSummary = NULL;

        IF vCode = 'LARGE_TRANSFER' THEN
            IF vThresholdAmount IS NOT NULL AND vAmount >= vThresholdAmount THEN
                SET vTriggered = TRUE;
                SET vSummary = CONCAT('Large transfer of ', FORMAT(vAmount, 2), ' EGP met threshold >= ',
                                      FORMAT(vThresholdAmount, 2), ' EGP.');
            END IF;
        ELSEIF vCode = 'VELOCITY' THEN
            SET vCount = (SELECT COUNT(*) FROM transfers x
                          WHERE x.sourceAccountId = vSrc AND x.transferType = 'Internal'
                            AND x.status IN ('Completed', 'Reversed')
                            AND x.requestedAt >= vWindowStart3 AND x.requestedAt <= vRequestedAt);
            IF vThresholdCount IS NOT NULL AND vCount >= vThresholdCount THEN
                SET vTriggered = TRUE;
                SET vSummary = CONCAT(vCount, ' outgoing transfers within ', vWindowMinutes,
                                      ' minutes (threshold >= ', vThresholdCount, ').');
            END IF;
        ELSEIF vCode = 'FAN_IN' THEN
            SET vCount = (SELECT COUNT(DISTINCT x.sourceAccountId) FROM transfers x
                          WHERE x.destinationAccountId = vDst AND x.transferType = 'Internal'
                            AND x.status IN ('Completed', 'Reversed')
                            AND x.requestedAt >= vWindowStart3 AND x.requestedAt <= vRequestedAt);
            IF vThresholdCount IS NOT NULL AND vCount >= vThresholdCount THEN
                SET vTriggered = TRUE;
                SET vSummary = CONCAT(vCount, ' distinct senders to account within ', vWindowMinutes,
                                      ' minutes (threshold >= ', vThresholdCount, ').');
            END IF;
        ELSEIF vCode = 'NEW_ACCOUNT_LARGE' THEN
            IF vThresholdAmount IS NOT NULL AND vAmount >= vThresholdAmount
               AND vRequestedAt >= vSrcOpenedAt AND vRequestedAt <= vSrcOpenedAt + INTERVAL vWindowMinutes MINUTE THEN
                SET vTriggered = TRUE;
                SET vSummary = CONCAT('New account sent ', FORMAT(vAmount, 2), ' EGP within ', vWindowMinutes,
                                      ' minutes of opening.');
            END IF;
        ELSEIF vCode = 'ROUND_AMOUNTS' THEN
            IF MOD(vAmount, 1000) = 0 AND vThresholdCount IS NOT NULL THEN
                SET vCount = (SELECT COUNT(*) FROM transfers x
                              WHERE x.sourceAccountId = vSrc AND x.transferType = 'Internal'
                                AND x.status IN ('Completed', 'Reversed') AND MOD(x.amount, 1000) = 0
                                AND x.requestedAt >= vWindowStart3 AND x.requestedAt <= vRequestedAt);
                IF vCount >= vThresholdCount THEN
                    SET vTriggered = TRUE;
                    SET vSummary = CONCAT(vCount, ' round-thousand outgoing transfers within ', vWindowMinutes,
                                          ' minutes (threshold >= ', vThresholdCount, ').');
                END IF;
            END IF;
        END IF;

        IF vTriggered THEN
            -- Suppress a duplicate open alert for the same rule + account inside an overlapping window
            SELECT COUNT(*) INTO vExisting FROM alerts
            WHERE ruleId = vRuleId AND accountId = vTarget AND status IN ('New', 'UnderReview')
              AND windowEnd >= vWindowStart AND windowStart <= vWindowEnd
            FOR UPDATE;
            IF vExisting = 0 THEN
                INSERT INTO alerts(ruleId, accountId, severity, status, summary, windowStart, windowEnd, createdAt)
                VALUES (vRuleId, vTarget, vSeverity, 'New', vSummary, vWindowStart, vWindowEnd, NOW());
                SET vNewAlert = LAST_INSERT_ID();
                -- Link the triggering transfer and the supporting window transfers
                INSERT INTO alert_transfers(alertId, transferId)
                SELECT DISTINCT vNewAlert, t.transferId FROM transfers t
                WHERE t.transferId = pTransferId
                   OR (t.transferType = 'Internal' AND t.status IN ('Completed', 'Reversed')
                       AND t.requestedAt >= vWindowStart3 AND t.requestedAt <= vRequestedAt
                       AND ((vCode = 'FAN_IN' AND t.destinationAccountId = vDst)
                            OR (vCode = 'VELOCITY' AND t.sourceAccountId = vSrc)
                            OR (vCode = 'ROUND_AMOUNTS' AND t.sourceAccountId = vSrc AND MOD(t.amount, 1000) = 0)));
                CALL usp_WriteAudit(NULL, 'AlertCreated', 'Alert', vNewAlert, 'Success',
                    JSON_OBJECT('ruleCode', vCode, 'transferId', pTransferId, 'accountId', vTarget, 'severity', vSeverity));
                SET pAlertsCreated = pAlertsCreated + 1;
            END IF;
        END IF;
    END LOOP rules;
END//

-- ---------------------------------------------------------------------
-- 2. Update fraud rule (Administrator only)
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS usp_UpdateFraudRule//
CREATE PROCEDURE usp_UpdateFraudRule(IN pActorUserId INT, IN pRuleId TINYINT UNSIGNED, IN pSeverity VARCHAR(6),
    IN pWindowMinutes INT, IN pThresholdCount INT, IN pThresholdAmount DECIMAL(18,2), IN pIsActive BOOLEAN,
    OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vBefore JSON;
    DECLARE vAfter JSON;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; SET pResultCode = 'UNEXPECTED_ERROR'; RESIGNAL; END;
    SET pResultCode = 'UNEXPECTED_ERROR';
    IF NOT fn_HasActiveRole(pActorUserId, 'Administrator') THEN
        SET pResultCode = 'FORBIDDEN'; LEAVE proc;
    END IF;
    IF pSeverity IS NULL OR pSeverity NOT IN ('Low', 'Medium', 'High')
       OR pWindowMinutes IS NULL OR pWindowMinutes NOT BETWEEN 1 AND 10080
       OR (pThresholdCount IS NOT NULL AND pThresholdCount NOT BETWEEN 1 AND 100)
       OR (pThresholdAmount IS NOT NULL AND (pThresholdAmount < 1 OR pThresholdAmount > 1000000)) THEN
        SET pResultCode = 'INVALID_INPUT'; LEAVE proc;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM fraud_rules WHERE ruleId = pRuleId) THEN
        SET pResultCode = 'NOT_FOUND'; LEAVE proc;
    END IF;

    START TRANSACTION;
    SELECT JSON_OBJECT('code', code, 'severity', severity, 'windowMinutes', windowMinutes, 'thresholdCount', thresholdCount,
                       'thresholdAmount', thresholdAmount, 'isActive', IF(isActive, CAST('true' AS JSON), CAST('false' AS JSON)))
      INTO vBefore FROM fraud_rules WHERE ruleId = pRuleId FOR UPDATE;
    UPDATE fraud_rules SET severity = pSeverity, windowMinutes = pWindowMinutes, thresholdCount = pThresholdCount,
           thresholdAmount = pThresholdAmount, isActive = COALESCE(pIsActive, FALSE)
     WHERE ruleId = pRuleId;
    SELECT JSON_OBJECT('code', code, 'severity', severity, 'windowMinutes', windowMinutes, 'thresholdCount', thresholdCount,
                       'thresholdAmount', thresholdAmount, 'isActive', IF(isActive, CAST('true' AS JSON), CAST('false' AS JSON)))
      INTO vAfter FROM fraud_rules WHERE ruleId = pRuleId;
    CALL usp_WriteAudit(pActorUserId, 'FraudRuleChanged', 'FraudRule', pRuleId, 'Success',
                        JSON_OBJECT('before', vBefore, 'after', vAfter));
    COMMIT;
    SET pResultCode = 'OK';
END//

-- ---------------------------------------------------------------------
-- 3. Dismiss / close alert
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS usp_DismissAlert//
CREATE PROCEDURE usp_DismissAlert(IN pActorUserId INT, IN pAlertId INT, IN pDisposition VARCHAR(13),
    IN pReason VARCHAR(500), OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vStatus VARCHAR(11);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; SET pResultCode = 'UNEXPECTED_ERROR'; RESIGNAL; END;
    SET pResultCode = 'UNEXPECTED_ERROR';
    IF NOT (fn_HasActiveRole(pActorUserId, 'ComplianceAnalyst') OR fn_HasActiveRole(pActorUserId, 'Administrator')) THEN
        SET pResultCode = 'FORBIDDEN'; LEAVE proc;
    END IF;
    SET pDisposition = COALESCE(pDisposition, 'FalsePositive');
    SET pReason = TRIM(pReason);
    IF pDisposition NOT IN ('FalsePositive', 'Suspicious') OR COALESCE(CHAR_LENGTH(pReason), 0) < 10 THEN
        SET pResultCode = 'INVALID_INPUT'; LEAVE proc;
    END IF;

    START TRANSACTION;
    SELECT status INTO vStatus FROM alerts WHERE alertId = pAlertId FOR UPDATE;
    IF vStatus IS NULL THEN
        ROLLBACK; SET pResultCode = 'NOT_FOUND'; LEAVE proc;
    END IF;
    IF vStatus = 'Closed' THEN
        ROLLBACK; SET pResultCode = 'ALREADY_CLOSED'; LEAVE proc;
    END IF;
    UPDATE alerts SET status = 'Closed', disposition = pDisposition, closedBy = pActorUserId, closedAt = NOW()
     WHERE alertId = pAlertId;
    CALL usp_WriteAudit(pActorUserId, 'AlertClosed', 'Alert', pAlertId, 'Success',
                        JSON_OBJECT('disposition', pDisposition, 'reason', pReason));
    COMMIT;
    SET pResultCode = 'OK';
END//

-- ---------------------------------------------------------------------
-- 4. Create compliance case from one or more alerts (case number CASE-YYYY-nnnn)
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS usp_CreateCase//
CREATE PROCEDURE usp_CreateCase(IN pActorUserId INT, IN pTitle VARCHAR(100), IN pPriority VARCHAR(6),
    IN pAlertIdsCsv VARCHAR(200), OUT pCaseId INT, OUT pCaseNumber VARCHAR(15), OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vRequested INT DEFAULT 0;
    DECLARE vEligible INT DEFAULT 0;
    DECLARE vPrefix VARCHAR(10);
    DECLARE vNextSeq INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        DROP TEMPORARY TABLE IF EXISTS tmp_case_alerts;
        SET pCaseId = NULL; SET pCaseNumber = NULL; SET pResultCode = 'UNEXPECTED_ERROR';
        RESIGNAL;
    END;
    SET pCaseId = NULL;
    SET pCaseNumber = NULL;
    SET pResultCode = 'UNEXPECTED_ERROR';
    IF NOT (fn_HasActiveRole(pActorUserId, 'ComplianceAnalyst') OR fn_HasActiveRole(pActorUserId, 'Administrator')) THEN
        SET pResultCode = 'FORBIDDEN'; LEAVE proc;
    END IF;
    SET pTitle = TRIM(pTitle);
    IF COALESCE(CHAR_LENGTH(pTitle), 0) < 5 OR COALESCE(pPriority, '') NOT IN ('Low', 'Medium', 'High')
       OR NULLIF(TRIM(pAlertIdsCsv), '') IS NULL THEN
        SET pResultCode = 'INVALID_INPUT'; LEAVE proc;
    END IF;

    DROP TEMPORARY TABLE IF EXISTS tmp_case_alerts;
    CREATE TEMPORARY TABLE tmp_case_alerts (alertId INT PRIMARY KEY);
    INSERT IGNORE INTO tmp_case_alerts(alertId)
    SELECT DISTINCT CAST(TRIM(s.v) AS UNSIGNED)
    FROM JSON_TABLE(fn_CsvToJson(pAlertIdsCsv), '$[*]' COLUMNS (v VARCHAR(20) PATH '$')) s
    WHERE TRIM(s.v) REGEXP '^[0-9]{1,9}$';
    SET vRequested = (SELECT COUNT(*) FROM tmp_case_alerts);
    IF vRequested = 0 THEN
        DROP TEMPORARY TABLE IF EXISTS tmp_case_alerts;
        SET pResultCode = 'INVALID_INPUT'; LEAVE proc;
    END IF;

    START TRANSACTION;
    -- Every requested alert must be open and not yet linked
    SELECT COUNT(*) INTO vEligible FROM tmp_case_alerts i JOIN alerts a ON a.alertId = i.alertId
    WHERE a.status = 'New' AND a.caseId IS NULL
    FOR UPDATE OF a;
    IF vEligible <> vRequested THEN
        ROLLBACK;
        DROP TEMPORARY TABLE IF EXISTS tmp_case_alerts;
        SET pResultCode = 'ALERT_UNAVAILABLE'; LEAVE proc;
    END IF;

    -- Locking read on the year's numbering range (sp_getapplock 'Transactra.Cases.Number')
    SET vPrefix = CONCAT('CASE-', YEAR(NOW()), '-');
    SELECT COALESCE(MAX(CAST(RIGHT(caseNumber, 4) AS UNSIGNED)), 0) + 1 INTO vNextSeq
    FROM compliance_cases WHERE caseNumber LIKE CONCAT(vPrefix, '%') FOR UPDATE;
    SET pCaseNumber = CONCAT(vPrefix, LPAD(vNextSeq, 4, '0'));

    INSERT INTO compliance_cases(caseNumber, title, status, priority, assignedTo, openedBy, openedAt)
    VALUES (pCaseNumber, pTitle, 'Open', pPriority, pActorUserId, pActorUserId, NOW());
    SET pCaseId = LAST_INSERT_ID();
    UPDATE alerts a JOIN tmp_case_alerts i ON i.alertId = a.alertId SET a.caseId = pCaseId, a.status = 'UnderReview';
    INSERT INTO case_notes(caseId, writtenBy, actionType, noteText, createdAt)
    VALUES (pCaseId, pActorUserId, 'AlertLinked', CONCAT('Opened case and linked ', vEligible, ' alert(s).'), NOW());
    CALL usp_WriteAudit(pActorUserId, 'CaseOpened', 'Case', pCaseNumber, 'Success',
                        JSON_OBJECT('caseNumber', pCaseNumber, 'alertIds', pAlertIdsCsv, 'priority', pPriority));
    COMMIT;
    DROP TEMPORARY TABLE IF EXISTS tmp_case_alerts;
    SET pResultCode = 'OK';
END//

-- ---------------------------------------------------------------------
-- 5. Update compliance case: 'Status' | 'Reassign' | 'Close'
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS usp_UpdateCase//
CREATE PROCEDURE usp_UpdateCase(IN pActorUserId INT, IN pCaseId INT, IN pAction VARCHAR(15), IN pNewStatus VARCHAR(10),
    IN pAssignedTo INT, IN pResolution VARCHAR(1000), OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vCaseNumber VARCHAR(15);
    DECLARE vCurrentStatus VARCHAR(10);
    DECLARE vNewAnalystName VARCHAR(100);
    DECLARE vDisposition VARCHAR(13);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; SET pResultCode = 'UNEXPECTED_ERROR'; RESIGNAL; END;
    SET pResultCode = 'UNEXPECTED_ERROR';
    IF NOT (fn_HasActiveRole(pActorUserId, 'Administrator') OR fn_HasActiveRole(pActorUserId, 'ComplianceAnalyst')) THEN
        SET pResultCode = 'FORBIDDEN'; LEAVE proc;
    END IF;

    START TRANSACTION;
    SELECT caseNumber, status INTO vCaseNumber, vCurrentStatus FROM compliance_cases WHERE caseId = pCaseId FOR UPDATE;
    IF vCaseNumber IS NULL THEN
        ROLLBACK; SET pResultCode = 'NOT_FOUND'; LEAVE proc;
    END IF;
    IF vCurrentStatus IN ('Cleared', 'Closed') THEN
        ROLLBACK; SET pResultCode = 'CASE_CLOSED'; LEAVE proc;
    END IF;

    IF pAction = 'Reassign' THEN
        IF pAssignedTo IS NOT NULL AND NOT (fn_HasActiveRole(pAssignedTo, 'ComplianceAnalyst')
                                            OR fn_HasActiveRole(pAssignedTo, 'Administrator')) THEN
            ROLLBACK; SET pResultCode = 'INVALID_ASSIGNEE'; LEAVE proc;
        END IF;
        UPDATE compliance_cases SET assignedTo = pAssignedTo WHERE caseId = pCaseId;
        SET vNewAnalystName = COALESCE((SELECT displayName FROM users WHERE userId = pAssignedTo), 'Unassigned');
        INSERT INTO case_notes(caseId, writtenBy, actionType, noteText, createdAt)
        VALUES (pCaseId, pActorUserId, 'Reassigned', CONCAT('Case assigned to ', vNewAnalystName, '.'), NOW());
        CALL usp_WriteAudit(pActorUserId, 'CaseReassigned', 'Case', vCaseNumber, 'Success',
                            JSON_OBJECT('assignedTo', vNewAnalystName));
    ELSEIF pAction = 'Status' THEN
        -- Allowed: Open->InReview/Escalated, InReview->Escalated/Open, Escalated->InReview
        IF pNewStatus IS NULL OR pNewStatus NOT IN ('Open', 'InReview', 'Escalated')
           OR (vCurrentStatus = 'Open' AND pNewStatus NOT IN ('InReview', 'Escalated'))
           OR (vCurrentStatus = 'InReview' AND pNewStatus NOT IN ('Escalated', 'Open'))
           OR (vCurrentStatus = 'Escalated' AND pNewStatus NOT IN ('InReview')) THEN
            ROLLBACK; SET pResultCode = 'INVALID_TRANSITION'; LEAVE proc;
        END IF;
        UPDATE compliance_cases SET status = pNewStatus WHERE caseId = pCaseId;
        INSERT INTO case_notes(caseId, writtenBy, actionType, noteText, createdAt)
        VALUES (pCaseId, pActorUserId, IF(pNewStatus = 'Escalated', 'Escalation', 'StatusChange'),
                CONCAT('Status changed from ', vCurrentStatus, ' to ', pNewStatus, '.'), NOW());
        CALL usp_WriteAudit(pActorUserId, 'CaseStatusChanged', 'Case', vCaseNumber, 'Success',
                            JSON_OBJECT('from', vCurrentStatus, 'to', pNewStatus));
    ELSEIF pAction = 'Close' THEN
        SET pResolution = TRIM(pResolution);
        IF pNewStatus IS NULL OR pNewStatus NOT IN ('Cleared', 'Closed') OR COALESCE(CHAR_LENGTH(pResolution), 0) < 20 THEN
            ROLLBACK; SET pResultCode = 'INVALID_INPUT'; LEAVE proc;
        END IF;
        UPDATE compliance_cases SET status = pNewStatus, closedAt = NOW(), resolution = pResolution WHERE caseId = pCaseId;
        SET vDisposition = IF(pNewStatus = 'Cleared', 'FalsePositive', 'Suspicious');
        UPDATE alerts SET status = 'Closed', disposition = vDisposition, closedAt = NOW(), closedBy = pActorUserId
         WHERE caseId = pCaseId AND status <> 'Closed';
        INSERT INTO case_notes(caseId, writtenBy, actionType, noteText, createdAt)
        VALUES (pCaseId, pActorUserId, 'StatusChange', CONCAT('Case ', pNewStatus, ': ', pResolution), NOW());
        CALL usp_WriteAudit(pActorUserId, 'CaseClosed', 'Case', vCaseNumber, 'Success',
                            JSON_OBJECT('status', pNewStatus, 'alertDisposition', vDisposition, 'resolution', pResolution));
    ELSE
        ROLLBACK; SET pResultCode = 'INVALID_ACTION'; LEAVE proc;
    END IF;
    COMMIT;
    SET pResultCode = 'OK';
END//

-- ---------------------------------------------------------------------
-- 6. Append-only case note
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS usp_AddCaseNote//
CREATE PROCEDURE usp_AddCaseNote(IN pActorUserId INT, IN pCaseId INT, IN pActionType VARCHAR(14),
    IN pNoteText VARCHAR(1000), OUT pNoteId INT, OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vCaseNumber VARCHAR(15);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK; SET pNoteId = NULL; SET pResultCode = 'UNEXPECTED_ERROR'; RESIGNAL;
    END;
    SET pNoteId = NULL;
    SET pResultCode = 'UNEXPECTED_ERROR';
    IF NOT (fn_HasActiveRole(pActorUserId, 'ComplianceAnalyst') OR fn_HasActiveRole(pActorUserId, 'Administrator')) THEN
        SET pResultCode = 'FORBIDDEN'; LEAVE proc;
    END IF;
    SET pActionType = COALESCE(pActionType, 'Note');
    SET pNoteText = TRIM(pNoteText);
    IF COALESCE(CHAR_LENGTH(pNoteText), 0) < 3
       OR pActionType NOT IN ('Note', 'StatusChange', 'AlertLinked', 'Reassigned', 'AccountFrozen', 'Escalation') THEN
        SET pResultCode = 'INVALID_INPUT'; LEAVE proc;
    END IF;
    SET vCaseNumber = (SELECT caseNumber FROM compliance_cases WHERE caseId = pCaseId);
    IF vCaseNumber IS NULL THEN
        SET pResultCode = 'NOT_FOUND'; LEAVE proc;
    END IF;

    START TRANSACTION;
    INSERT INTO case_notes(caseId, writtenBy, actionType, noteText, createdAt)
    VALUES (pCaseId, pActorUserId, pActionType, pNoteText, NOW());
    SET pNoteId = LAST_INSERT_ID();
    CALL usp_WriteAudit(pActorUserId, 'CaseNoteAdded', 'Case', vCaseNumber, 'Success',
                        JSON_OBJECT('noteId', pNoteId, 'actionType', pActionType));
    COMMIT;
    SET pResultCode = 'OK';
END//

-- ---------------------------------------------------------------------
-- 7. Freeze an eligible account linked to the case
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS usp_FreezeCaseAccount//
CREATE PROCEDURE usp_FreezeCaseAccount(IN pActorUserId INT, IN pCaseId INT, IN pAccountId INT, IN pReason VARCHAR(500),
    OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vCaseNumber VARCHAR(15);
    DECLARE vCaseStatus VARCHAR(10);
    DECLARE vAssignedTo INT;
    DECLARE vAccountNumber CHAR(12);
    DECLARE vAccountStatus VARCHAR(6);
    DECLARE vIsInternal BOOLEAN;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; SET pResultCode = 'UNEXPECTED_ERROR'; RESIGNAL; END;
    SET pResultCode = 'UNEXPECTED_ERROR';
    IF NOT (fn_HasActiveRole(pActorUserId, 'ComplianceAnalyst') OR fn_HasActiveRole(pActorUserId, 'Administrator')) THEN
        SET pResultCode = 'FORBIDDEN'; LEAVE proc;
    END IF;
    SET pReason = TRIM(pReason);
    IF COALESCE(CHAR_LENGTH(pReason), 0) < 10 THEN
        SET pResultCode = 'INVALID_INPUT'; LEAVE proc;
    END IF;

    START TRANSACTION;
    SELECT caseNumber, status, assignedTo INTO vCaseNumber, vCaseStatus, vAssignedTo
    FROM compliance_cases WHERE caseId = pCaseId FOR UPDATE;
    IF vCaseNumber IS NULL THEN
        ROLLBACK; SET pResultCode = 'NOT_FOUND'; LEAVE proc;
    END IF;
    IF vAssignedTo IS NULL OR vAssignedTo <> pActorUserId THEN
        ROLLBACK; SET pResultCode = 'FORBIDDEN'; LEAVE proc;
    END IF;
    IF vCaseStatus IN ('Cleared', 'Closed') THEN
        ROLLBACK; SET pResultCode = 'CASE_CLOSED'; LEAVE proc;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM alerts a WHERE a.caseId = pCaseId AND a.accountId = pAccountId) THEN
        ROLLBACK; SET pResultCode = 'ACCOUNT_NOT_LINKED'; LEAVE proc;
    END IF;
    SELECT accountNumber, status, isInternal INTO vAccountNumber, vAccountStatus, vIsInternal
    FROM accounts WHERE accountId = pAccountId FOR UPDATE;
    IF vAccountNumber IS NULL OR vIsInternal OR vAccountStatus <> 'Active' THEN
        ROLLBACK; SET pResultCode = 'ACCOUNT_NOT_ACTIVE'; LEAVE proc;
    END IF;
    UPDATE accounts SET status = 'Frozen' WHERE accountId = pAccountId;
    INSERT INTO case_notes(caseId, writtenBy, actionType, noteText, createdAt)
    VALUES (pCaseId, pActorUserId, 'AccountFrozen', CONCAT('Froze account ', vAccountNumber, ': ', pReason), NOW());
    CALL usp_WriteAudit(pActorUserId, 'AccountFrozen', 'Case', vCaseNumber, 'Success',
                        JSON_OBJECT('accountNumber', vAccountNumber, 'reason', pReason));
    COMMIT;
    SET pResultCode = 'OK';
END//

-- ---------------------------------------------------------------------
-- Compliance reads used by the website
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS usp_ListFraudRules//
CREATE PROCEDURE usp_ListFraudRules()
BEGIN
    SELECT ruleId, code, name, description, severity, windowMinutes, thresholdCount, thresholdAmount, isActive
    FROM fraud_rules ORDER BY ruleId;
END//

DROP PROCEDURE IF EXISTS usp_CountRecentAlertsByRule//
CREATE PROCEDURE usp_CountRecentAlertsByRule()
BEGIN
    SELECT ruleId, COUNT(*) AS cnt FROM alerts WHERE createdAt >= NOW() - INTERVAL 30 DAY GROUP BY ruleId;
END//

DROP PROCEDURE IF EXISTS usp_ListComplianceAlerts//
CREATE PROCEDURE usp_ListComplianceAlerts(IN pSeverity VARCHAR(6), IN pRuleId TINYINT UNSIGNED, IN pStatus VARCHAR(11))
BEGIN
    SELECT a.alertId, a.ruleId, a.severity, a.status, a.summary,
           ac.accountNumber, COALESCE(fn_MaskName(c.fullName), 'Internal') AS customerName,
           a.createdAt, a.caseId, a.disposition
    FROM alerts a
    JOIN accounts ac ON ac.accountId = a.accountId
    LEFT JOIN customers c ON c.customerId = ac.customerId
    WHERE (pSeverity IS NULL OR a.severity = pSeverity)
      AND (pRuleId IS NULL OR a.ruleId = pRuleId)
      AND ((pStatus IS NULL AND a.status <> 'Closed') OR pStatus = 'All' OR a.status = pStatus)
    ORDER BY CASE a.severity WHEN 'High' THEN 1 WHEN 'Medium' THEN 2 ELSE 3 END, a.createdAt DESC, a.alertId DESC;
END//

DROP PROCEDURE IF EXISTS usp_GetComplianceAlert//
CREATE PROCEDURE usp_GetComplianceAlert(IN pAlertId INT)
BEGIN
    SELECT a.alertId, a.ruleId, a.severity, a.status, a.summary,
           ac.accountNumber, COALESCE(fn_MaskName(c.fullName), 'Internal') AS customerName,
           a.createdAt, a.caseId, a.disposition, cc.caseNumber,
           r.code, r.name, r.description, r.severity, r.windowMinutes, r.thresholdCount, r.thresholdAmount, r.isActive
    FROM alerts a
    JOIN fraud_rules r ON r.ruleId = a.ruleId
    JOIN accounts ac ON ac.accountId = a.accountId
    LEFT JOIN customers c ON c.customerId = ac.customerId
    LEFT JOIN compliance_cases cc ON cc.caseId = a.caseId
    WHERE a.alertId = pAlertId;
END//

DROP PROCEDURE IF EXISTS usp_ListAlertTransfers//
CREATE PROCEDURE usp_ListAlertTransfers(IN pAlertId INT)
BEGIN
    SELECT t.referenceNo, COALESCE(t.completedAt, t.requestedAt), src.accountNumber, dst.accountNumber, t.amount
    FROM alert_transfers x
    JOIN transfers t ON t.transferId = x.transferId
    JOIN accounts src ON src.accountId = t.sourceAccountId
    JOIN accounts dst ON dst.accountId = t.destinationAccountId
    WHERE x.alertId = pAlertId
    ORDER BY t.requestedAt, t.transferId;
END//

DROP PROCEDURE IF EXISTS usp_ListCaseAnalysts//
CREATE PROCEDURE usp_ListCaseAnalysts()
BEGIN
    SELECT DISTINCT u.userId, u.displayName
    FROM users u JOIN user_roles ur ON ur.userId = u.userId JOIN roles r ON r.roleId = ur.roleId
    WHERE u.status = 'Active' AND r.name IN ('ComplianceAnalyst', 'Administrator')
    ORDER BY u.displayName;
END//

DROP PROCEDURE IF EXISTS usp_ListComplianceCases//
CREATE PROCEDURE usp_ListComplianceCases()
BEGIN
    SELECT c.caseId, c.caseNumber, c.title, c.status, c.priority, COALESCE(c.assignedTo, 0),
           c.openedAt, c.resolution, COUNT(a.alertId) AS alertCount
    FROM compliance_cases c LEFT JOIN alerts a ON a.caseId = c.caseId
    GROUP BY c.caseId, c.caseNumber, c.title, c.status, c.priority, c.assignedTo, c.openedAt, c.resolution
    ORDER BY CASE WHEN c.status IN ('Cleared', 'Closed') THEN 1 ELSE 0 END, c.openedAt DESC, c.caseId DESC;
END//

DROP PROCEDURE IF EXISTS usp_GetComplianceCase//
CREATE PROCEDURE usp_GetComplianceCase(IN pCaseId INT)
BEGIN
    SELECT caseId, caseNumber, title, status, priority, COALESCE(assignedTo, 0), openedAt, resolution
    FROM compliance_cases WHERE caseId = pCaseId;
END//

DROP PROCEDURE IF EXISTS usp_ListCaseNotes//
CREATE PROCEDURE usp_ListCaseNotes(IN pCaseId INT)
BEGIN
    SELECT n.createdAt, COALESCE(u.displayName, 'System'), n.actionType, n.noteText
    FROM case_notes n LEFT JOIN users u ON u.userId = n.writtenBy
    WHERE n.caseId = pCaseId
    ORDER BY n.createdAt, n.noteId;
END//

DROP PROCEDURE IF EXISTS usp_ListCaseAlerts//
CREATE PROCEDURE usp_ListCaseAlerts(IN pCaseId INT)
BEGIN
    SELECT a.alertId, a.ruleId, a.severity, a.status, a.summary,
           ac.accountNumber, COALESCE(fn_MaskName(c.fullName), 'Internal'),
           a.createdAt, a.caseId, a.disposition, ac.status AS accountStatus
    FROM alerts a
    JOIN accounts ac ON ac.accountId = a.accountId
    LEFT JOIN customers c ON c.customerId = ac.customerId
    WHERE a.caseId = pCaseId
    ORDER BY a.alertId;
END//

-- ---------------------------------------------------------------------
-- Reconciliation (FR-26): one consistent snapshot, one run at a time
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS usp_RunReconciliation//
CREATE PROCEDURE usp_RunReconciliation(IN pActorUserId INT, OUT pRunId INT, OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vStartedAt DATETIME;
    DECLARE vGlobalNet DECIMAL(18,2);
    DECLARE vAccountsChecked INT;
    DECLARE vTransfersChecked INT;
    DECLARE vExceptionsFound INT;
    DECLARE vRunStatus VARCHAR(10);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        DO RELEASE_LOCK(CONCAT(DATABASE(), '.Reconciliation.Run'));
        DROP TEMPORARY TABLE IF EXISTS tmp_recon_diff;
        SET pRunId = NULL; SET pResultCode = 'UNEXPECTED_ERROR';
        RESIGNAL;
    END;
    SET pRunId = NULL;
    SET pResultCode = 'UNEXPECTED_ERROR';
    IF NOT fn_HasActiveRole(pActorUserId, 'Administrator') THEN
        SET pResultCode = 'FORBIDDEN'; LEAVE proc;
    END IF;
    -- Only one reconciliation run at a time (sp_getapplock ... @LockTimeout = 0)
    IF COALESCE(GET_LOCK(CONCAT(DATABASE(), '.Reconciliation.Run'), 0), 0) = 0 THEN
        SET pResultCode = 'ALREADY_RUNNING'; LEAVE proc;
    END IF;

    DROP TEMPORARY TABLE IF EXISTS tmp_recon_diff;
    CREATE TEMPORARY TABLE tmp_recon_diff (
        exceptionType VARCHAR(20) NOT NULL, accountId INT NULL, transferId BIGINT NULL,
        expectedValue DECIMAL(18,2) NULL, actualValue DECIMAL(18,2) NULL);

    SET vStartedAt = NOW();
    -- REPEATABLE READ snapshot: every check below reads the same committed state (SNAPSHOT isolation)
    START TRANSACTION WITH CONSISTENT SNAPSHOT;

    -- Q-R11: stored balance vs ledger net per account
    INSERT INTO tmp_recon_diff(exceptionType, accountId, transferId, expectedValue, actualValue)
    SELECT 'BalanceMismatch', a.accountId, NULL, COALESCE(l.netBalance, 0), a.balance
    FROM accounts a
    LEFT JOIN (SELECT accountId, SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END) AS netBalance
               FROM ledger_entries GROUP BY accountId) l ON l.accountId = a.accountId
    WHERE a.balance <> COALESCE(l.netBalance, 0);

    -- Q-R12: completed/reversed transfers without exactly one matching Debit + one matching Credit
    INSERT INTO tmp_recon_diff(exceptionType, accountId, transferId, expectedValue, actualValue)
    SELECT 'UnbalancedTransfer', NULL, t.transferId, 2,
           COUNT(CASE WHEN (e.entryType = 'Debit' AND e.accountId = t.sourceAccountId AND e.amount = t.amount)
                        OR (e.entryType = 'Credit' AND e.accountId = t.destinationAccountId AND e.amount = t.amount)
                      THEN 1 END)
    FROM transfers t LEFT JOIN ledger_entries e ON e.transferId = t.transferId
    WHERE t.status IN ('Completed', 'Reversed')
    GROUP BY t.transferId
    HAVING COUNT(CASE WHEN e.entryType = 'Debit' AND e.accountId = t.sourceAccountId AND e.amount = t.amount THEN 1 END) <> 1
        OR COUNT(CASE WHEN e.entryType = 'Credit' AND e.accountId = t.destinationAccountId AND e.amount = t.amount THEN 1 END) <> 1;

    -- Q-R13a: ledger rows on rejected transfers
    INSERT INTO tmp_recon_diff(exceptionType, accountId, transferId, expectedValue, actualValue)
    SELECT 'EntriesOnRejected', NULL, t.transferId, 0, COUNT(*)
    FROM transfers t JOIN ledger_entries e ON e.transferId = t.transferId
    WHERE t.status = 'Rejected'
    GROUP BY t.transferId;

    -- Q-R13b: global debit - credit imbalance
    SET vGlobalNet = (SELECT COALESCE(SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END), 0) FROM ledger_entries);
    IF vGlobalNet <> 0 THEN
        INSERT INTO tmp_recon_diff(exceptionType, accountId, transferId, expectedValue, actualValue)
        VALUES ('GlobalImbalance', NULL, NULL, 0, vGlobalNet);
    END IF;

    SET vAccountsChecked = (SELECT COUNT(*) FROM accounts);
    SET vTransfersChecked = (SELECT COUNT(*) FROM transfers);
    SET vExceptionsFound = (SELECT COUNT(*) FROM tmp_recon_diff);
    SET vRunStatus = IF(vExceptionsFound = 0, 'Pass', 'Exceptions');

    INSERT INTO reconciliation_runs(runBy, startedAt, finishedAt, status, accountsChecked, transfersChecked, exceptionsFound)
    VALUES (pActorUserId, vStartedAt, NOW(), vRunStatus, vAccountsChecked, vTransfersChecked, vExceptionsFound);
    SET pRunId = LAST_INSERT_ID();
    INSERT INTO reconciliation_exceptions(runId, exceptionType, accountId, transferId, expectedValue, actualValue)
    SELECT pRunId, exceptionType, accountId, transferId, expectedValue, actualValue FROM tmp_recon_diff;
    CALL usp_WriteAudit(pActorUserId, 'ReconciliationRun', 'Reconciliation', pRunId, 'Success',
        JSON_OBJECT('runId', pRunId, 'status', vRunStatus, 'accountsChecked', vAccountsChecked,
                    'transfersChecked', vTransfersChecked, 'exceptionsFound', vExceptionsFound));
    COMMIT;
    DO RELEASE_LOCK(CONCAT(DATABASE(), '.Reconciliation.Run'));
    DROP TEMPORARY TABLE IF EXISTS tmp_recon_diff;
    SET pResultCode = 'OK';
END//

-- Point-in-time balance at the end of a day (FR-28)
DROP PROCEDURE IF EXISTS usp_GetBalanceAsOf//
CREATE PROCEDURE usp_GetBalanceAsOf(IN pActorUserId INT, IN pAccountId INT, IN pAsOf DATE, OUT pBalance DECIMAL(18,2),
    OUT pResultCode VARCHAR(30))
proc: BEGIN
    SET pBalance = NULL;
    SET pResultCode = 'UNEXPECTED_ERROR';
    IF NOT (fn_HasActiveRole(pActorUserId, 'Administrator') OR fn_HasActiveRole(pActorUserId, 'OperationsOfficer')
            OR fn_HasActiveRole(pActorUserId, 'ComplianceAnalyst')) THEN
        SET pResultCode = 'FORBIDDEN'; LEAVE proc;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM accounts WHERE accountId = pAccountId) THEN
        SET pResultCode = 'NOT_FOUND'; LEAVE proc;
    END IF;
    SET pBalance = COALESCE((SELECT l.balanceAfter FROM ledger_entries l
                             WHERE l.accountId = pAccountId AND l.postedAt < CAST(pAsOf AS DATETIME) + INTERVAL 1 DAY
                             ORDER BY l.postedAt DESC, l.entryId DESC LIMIT 1), 0);
    SET pResultCode = 'OK';
END//

-- Account statement: result set 1 = opening/closing, result set 2 = entries
DROP PROCEDURE IF EXISTS usp_GetStatement//
CREATE PROCEDURE usp_GetStatement(IN pActorUserId INT, IN pAccountId INT, IN pFrom DATE, IN pTo DATE)
BEGIN
    DECLARE vFromStart DATETIME(3) DEFAULT CAST(pFrom AS DATETIME(3));
    DECLARE vToEndExclusive DATETIME(3) DEFAULT CAST(pTo AS DATETIME(3)) + INTERVAL 1 DAY;
    IF NOT (fn_HasActiveRole(pActorUserId, 'Administrator') OR fn_HasActiveRole(pActorUserId, 'OperationsOfficer')
            OR fn_HasActiveRole(pActorUserId, 'ComplianceAnalyst')) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Forbidden.';
    END IF;
    SELECT a.accountNumber, a.accountType, pFrom AS fromDate, pTo AS toDate,
           COALESCE((SELECT l.balanceAfter FROM ledger_entries l WHERE l.accountId = a.accountId AND l.postedAt < vFromStart
                     ORDER BY l.postedAt DESC, l.entryId DESC LIMIT 1), 0) AS openingBalance,
           COALESCE((SELECT l.balanceAfter FROM ledger_entries l WHERE l.accountId = a.accountId AND l.postedAt < vToEndExclusive
                     ORDER BY l.postedAt DESC, l.entryId DESC LIMIT 1), 0) AS closingBalance
    FROM accounts a WHERE a.accountId = pAccountId;

    SELECT e.postedAt, t.referenceNo, COALESCE(t.description, '') AS description, e.entryType,
           CASE e.entryType WHEN 'Credit' THEN e.amount ELSE -e.amount END AS signedAmount, e.balanceAfter
    FROM ledger_entries e JOIN transfers t ON t.transferId = e.transferId
    WHERE e.accountId = pAccountId AND e.postedAt >= vFromStart AND e.postedAt < vToEndExclusive
    ORDER BY e.postedAt, e.entryId;
END//

-- ---------------------------------------------------------------------
-- Reporting reads used by the website
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS usp_GetDashboardTotals//
CREATE PROCEDURE usp_GetDashboardTotals(IN pToday DATE)
BEGIN
    SELECT (SELECT COUNT(*) FROM transfers WHERE completedAt >= pToday AND completedAt < pToday + INTERVAL 1 DAY
              AND status IN ('Completed', 'Reversed')) AS transfersToday,
           (SELECT COALESCE(SUM(amount), 0) FROM transfers WHERE completedAt >= pToday AND completedAt < pToday + INTERVAL 1 DAY
              AND status IN ('Completed', 'Reversed')) AS valueToday,
           (SELECT COUNT(*) FROM kyc_applications WHERE status IN ('Submitted', 'UnderReview')) AS waiting,
           (SELECT COUNT(*) FROM alerts WHERE status = 'New') AS newAlerts,
           (SELECT COUNT(*) FROM compliance_cases WHERE status NOT IN ('Cleared', 'Closed')) AS openCases,
           (SELECT status FROM vw_LatestReconciliation LIMIT 1) AS lastRecon;
END//

DROP PROCEDURE IF EXISTS usp_CountCompletedInternalTransfers//
CREATE PROCEDURE usp_CountCompletedInternalTransfers(IN pFrom DATE, IN pTo DATE)
BEGIN
    SELECT COUNT(*) FROM transfers
    WHERE transferType = 'Internal' AND status = 'Completed'
      AND completedAt >= pFrom AND completedAt < pTo + INTERVAL 1 DAY;
END//

DROP PROCEDURE IF EXISTS usp_ListReconciliationRuns//
CREATE PROCEDURE usp_ListReconciliationRuns()
BEGIN
    SELECT r.runId, r.startedAt, u.displayName, r.status, r.accountsChecked, r.transfersChecked, r.exceptionsFound
    FROM reconciliation_runs r JOIN users u ON u.userId = r.runBy
    ORDER BY r.startedAt DESC, r.runId DESC;
END//

DROP PROCEDURE IF EXISTS usp_GetReconciliationRun//
CREATE PROCEDURE usp_GetReconciliationRun(IN pRunId INT)
BEGIN
    SELECT r.runId, r.startedAt, u.displayName, r.status, r.accountsChecked, r.transfersChecked, r.exceptionsFound
    FROM reconciliation_runs r JOIN users u ON u.userId = r.runBy
    WHERE r.runId = pRunId;
END//

DROP PROCEDURE IF EXISTS usp_ListReconciliationExceptions//
CREATE PROCEDURE usp_ListReconciliationExceptions(IN pRunId INT)
BEGIN
    SELECT e.exceptionType, a.accountNumber, t.referenceNo, e.expectedValue, e.actualValue
    FROM reconciliation_exceptions e
    LEFT JOIN accounts a ON a.accountId = e.accountId
    LEFT JOIN transfers t ON t.transferId = e.transferId
    WHERE e.runId = pRunId
    ORDER BY e.exceptionId;
END//

DROP PROCEDURE IF EXISTS usp_ListOversightAccounts//
CREATE PROCEDURE usp_ListOversightAccounts()
BEGIN
    SELECT accountNumber FROM accounts ORDER BY accountId;
END//

DROP PROCEDURE IF EXISTS usp_FindOversightAccount//
CREATE PROCEDURE usp_FindOversightAccount(IN pNumber CHAR(12))
BEGIN
    SELECT accountId FROM accounts WHERE accountNumber = pNumber;
END//

DROP PROCEDURE IF EXISTS usp_SearchAudit//
CREATE PROCEDURE usp_SearchAudit(IN pActorUserId INT, IN pFrom DATE, IN pTo DATE, IN pActor VARCHAR(100),
    IN pEntity VARCHAR(30), IN pAction VARCHAR(40), IN pOutcome VARCHAR(7))
BEGIN
    -- Administrators see everything; compliance analysts see case history only
    DECLARE vAdmin BOOLEAN DEFAULT fn_HasActiveRole(pActorUserId, 'Administrator');
    DECLARE vAnalyst BOOLEAN DEFAULT fn_HasActiveRole(pActorUserId, 'ComplianceAnalyst');
    SELECT occurredAt, actorName, actionType, entityType, COALESCE(entityId, ''), outcome, COALESCE(details, '')
    FROM vw_AuditSearch audit
    WHERE (vAdmin OR (vAnalyst AND audit.entityType = 'Case'))
      AND (pFrom IS NULL OR occurredAt >= pFrom)
      AND (pTo IS NULL OR occurredAt < pTo + INTERVAL 1 DAY)
      AND (pActor IS NULL OR actorName = pActor)
      AND (pEntity IS NULL OR entityType = pEntity)
      AND (pAction IS NULL OR actionType = pAction)
      AND (pOutcome IS NULL OR outcome = pOutcome)
    ORDER BY occurredAt DESC, auditId DESC;
END//

DELIMITER ;
