-- =====================================================================
-- Transactra (MySQL) seed: 8 compliance cases, 30 demo alerts matched to the planted transfers,
-- alert evidence links, case notes, 3 reconciliation runs and audit history.
-- Port of sql/seed/04_compliance_audit.sql. Run after 03_transfers.sql. Re-runnable.
-- =====================================================================
USE Transactra;
SET NAMES utf8mb4;
DELIMITER //
DROP PROCEDURE IF EXISTS seed_compliance_audit//
CREATE PROCEDURE seed_compliance_audit()
BEGIN
    DECLARE vAnchor DATETIME;
    DECLARE vFirstAccount INT;
    DECLARE vDetails VARCHAR(60) DEFAULT '{"source":"P1 compliance seed","fictional":true}';
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        DROP TEMPORARY TABLE IF EXISTS seed_cases, seed_candidates, seed_slots, seed_fallback, seed_runs, seed_events;
        RESIGNAL;
    END;

    IF (SELECT COUNT(*) FROM fraud_rules WHERE ruleId BETWEEN 1 AND 5) <> 5
       OR NOT EXISTS (SELECT 1 FROM accounts WHERE NOT isInternal)
       OR NOT EXISTS (SELECT 1 FROM users WHERE userId = 5) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Run the reference, access and onboarding seeds first.';
    END IF;

    START TRANSACTION;
    SET vAnchor = COALESCE((SELECT openedAt FROM compliance_cases WHERE caseNumber = 'CASE-2026-0001'),
                           CAST(CURDATE() AS DATETIME) - INTERVAL 12 DAY);

    DROP TEMPORARY TABLE IF EXISTS seed_cases, seed_candidates, seed_slots, seed_fallback, seed_runs, seed_events;
    CREATE TEMPORARY TABLE seed_cases (slot INT PRIMARY KEY, caseNumber VARCHAR(15), title VARCHAR(100), status VARCHAR(10),
                                       priority VARCHAR(6), assignedTo INT);
    INSERT INTO seed_cases VALUES
        (1, 'CASE-2026-0001', 'Incoming transfers from several customers', 'Open', 'High', 5),
        (2, 'CASE-2026-0002', 'High value transfer review', 'Open', 'Medium', 6),
        (3, 'CASE-2026-0003', 'Outgoing transfer bursts', 'InReview', 'Medium', 5),
        (4, 'CASE-2026-0004', 'Recently opened account activity', 'InReview', 'High', 6),
        (5, 'CASE-2026-0005', 'Repeated round amounts', 'InReview', 'Low', 5),
        (6, 'CASE-2026-0006', 'Escalated burst of incoming transfers', 'Escalated', 'High', 7),
        (7, 'CASE-2026-0007', 'Verified shared household payments', 'Cleared', 'Medium', 6),
        (8, 'CASE-2026-0008', 'Confirmed synthetic pattern', 'Closed', 'High', 5);
    INSERT INTO compliance_cases(caseNumber, title, status, priority, assignedTo, openedBy, openedAt, closedAt, resolution)
    SELECT s.caseNumber, s.title, s.status, s.priority, s.assignedTo, 5, vAnchor + INTERVAL ((s.slot - 1) * 8) HOUR,
           IF(s.slot >= 7, vAnchor + INTERVAL 4 DAY, NULL),
           CASE s.slot WHEN 7 THEN 'The transfer evidence showed routine fictional household payments.'
                       WHEN 8 THEN 'The linked fictional transfers supported the escalated pattern.' END
    FROM seed_cases s WHERE NOT EXISTS (SELECT 1 FROM compliance_cases c WHERE c.caseNumber = s.caseNumber);

    -- Match the planted transfer patterns by exact referenceNo prefixes (never by assumed transferId).
    -- Additional matched posted transfers fill up to 30 alert slots.
    CREATE TEMPORARY TABLE seed_candidates (slot INT PRIMARY KEY, ruleId TINYINT UNSIGNED, accountId INT, transferId BIGINT,
                                            ended DATETIME, started DATETIME, isPlanted BOOLEAN);
    INSERT INTO seed_candidates(slot, ruleId, accountId, transferId, ended, started, isPlanted)
    WITH planted AS (
        SELECT 3 AS ruleId, t.destinationAccountId AS accountId, t.transferId, t.completedAt AS ended,
               t.completedAt - INTERVAL r.windowMinutes MINUTE AS started, TRUE AS isPlanted, 1 AS ord
        FROM transfers t JOIN fraud_rules r ON r.code = 'FAN_IN'
        WHERE t.referenceNo = 'TRX-SEED-FANIN-5' AND t.status IN ('Completed', 'Reversed')
        UNION ALL
        SELECT 2, t.sourceAccountId, t.transferId, t.completedAt, t.completedAt - INTERVAL r.windowMinutes MINUTE, TRUE, 2
        FROM transfers t JOIN fraud_rules r ON r.code = 'VELOCITY'
        WHERE t.referenceNo = 'TRX-SEED-VEL-5' AND t.status IN ('Completed', 'Reversed')
        UNION ALL
        SELECT 5, t.sourceAccountId, t.transferId, t.completedAt, t.completedAt - INTERVAL r.windowMinutes MINUTE, TRUE, 3
        FROM transfers t JOIN fraud_rules r ON r.code = 'ROUND_AMOUNTS'
        WHERE t.referenceNo = 'TRX-SEED-ROUND-3' AND t.status IN ('Completed', 'Reversed')
        UNION ALL
        SELECT 1, t.sourceAccountId, t.transferId, t.completedAt, t.completedAt - INTERVAL r.windowMinutes MINUTE, TRUE, 4
        FROM transfers t JOIN fraud_rules r ON r.code = 'LARGE_TRANSFER'
        WHERE t.referenceNo LIKE 'TRX-SEED-LARGE-%' AND t.status IN ('Completed', 'Reversed')
        UNION ALL
        SELECT 3, t.destinationAccountId, t.transferId, t.completedAt, t.completedAt - INTERVAL r.windowMinutes MINUTE, TRUE, 5
        FROM transfers t JOIN fraud_rules r ON r.code = 'FAN_IN'
        WHERE t.referenceNo LIKE 'TRX-SEED-FANIN-%' AND t.referenceNo <> 'TRX-SEED-FANIN-5' AND t.status IN ('Completed', 'Reversed')
        UNION ALL
        SELECT 2, t.sourceAccountId, t.transferId, t.completedAt, t.completedAt - INTERVAL r.windowMinutes MINUTE, TRUE, 6
        FROM transfers t JOIN fraud_rules r ON r.code = 'VELOCITY'
        WHERE t.referenceNo LIKE 'TRX-SEED-VEL-%' AND t.referenceNo <> 'TRX-SEED-VEL-5' AND t.status IN ('Completed', 'Reversed')
        UNION ALL
        SELECT 5, t.sourceAccountId, t.transferId, t.completedAt, t.completedAt - INTERVAL r.windowMinutes MINUTE, TRUE, 7
        FROM transfers t JOIN fraud_rules r ON r.code = 'ROUND_AMOUNTS'
        WHERE t.referenceNo LIKE 'TRX-SEED-ROUND-%' AND t.referenceNo <> 'TRX-SEED-ROUND-3' AND t.status IN ('Completed', 'Reversed')
    ), posted AS (
        SELECT * FROM transfers WHERE transferType = 'Internal' AND status IN ('Completed', 'Reversed')
    ), extra_matches AS (
        SELECT r.ruleId, IF(r.code = 'FAN_IN', t.destinationAccountId, t.sourceAccountId) AS accountId, t.transferId,
               t.completedAt AS ended, t.completedAt - INTERVAL r.windowMinutes MINUTE AS started, FALSE AS isPlanted, 10 AS ord
        FROM posted t
        CROSS JOIN fraud_rules r
        JOIN accounts source ON source.accountId = t.sourceAccountId
        JOIN LATERAL (
            SELECT COUNT(*) AS activity, COUNT(DISTINCT x.sourceAccountId) AS senders,
                   COUNT(CASE WHEN MOD(x.amount, 1000) = 0 THEN 1 END) AS roundAmounts
            FROM posted x
            WHERE x.completedAt BETWEEN t.completedAt - INTERVAL r.windowMinutes MINUTE AND t.completedAt
              AND ((r.code = 'FAN_IN' AND x.destinationAccountId = t.destinationAccountId)
                   OR (r.code <> 'FAN_IN' AND x.sourceAccountId = t.sourceAccountId))
        ) activity ON TRUE
        WHERE r.isActive AND t.referenceNo NOT LIKE 'TRX-SEED-%' AND (
            (r.code = 'LARGE_TRANSFER' AND t.amount >= r.thresholdAmount)
            OR (r.code = 'VELOCITY' AND activity.activity >= r.thresholdCount)
            OR (r.code = 'FAN_IN' AND activity.senders >= r.thresholdCount)
            OR (r.code = 'NEW_ACCOUNT_LARGE' AND t.amount >= r.thresholdAmount
                AND t.completedAt BETWEEN source.openedAt AND source.openedAt + INTERVAL r.windowMinutes MINUTE)
            OR (r.code = 'ROUND_AMOUNTS' AND MOD(t.amount, 1000) = 0 AND activity.roundAmounts >= r.thresholdCount))
    ), combined AS (
        SELECT * FROM planted
        UNION ALL
        SELECT * FROM extra_matches
    )
    SELECT ROW_NUMBER() OVER (ORDER BY ord, ruleId, ended, transferId), ruleId, accountId, transferId, ended, started, isPlanted
    FROM combined ORDER BY ord, ruleId, ended, transferId LIMIT 30;

    CREATE TEMPORARY TABLE seed_slots (slot INT PRIMARY KEY, marker VARCHAR(40), caseId INT NULL);
    INSERT INTO seed_slots(slot, marker, caseId)
    WITH RECURSIVE n(slot) AS (SELECT 1 UNION ALL SELECT slot + 1 FROM n WHERE slot < 30)
    SELECT n.slot, CONCAT('P1 demo alert ', LPAD(n.slot, 2, '0'), ' | '), c.caseId
    FROM n
    LEFT JOIN seed_cases sc ON sc.slot = CASE WHEN n.slot BETWEEN 16 AND 21 THEN n.slot - 15
                                              WHEN n.slot BETWEEN 22 AND 27 THEN 7 WHEN n.slot >= 28 THEN 8 END
    LEFT JOIN compliance_cases c ON c.caseNumber = sc.caseNumber;

    CREATE TEMPORARY TABLE seed_fallback (slot INT PRIMARY KEY, accountId INT);
    INSERT INTO seed_fallback(slot, accountId)
    SELECT ROW_NUMBER() OVER (ORDER BY accountId), accountId FROM accounts WHERE NOT isInternal ORDER BY accountId LIMIT 30;
    SET vFirstAccount = (SELECT MIN(accountId) FROM seed_fallback);

    INSERT INTO alerts(ruleId, accountId, caseId, severity, status, disposition, summary, windowStart, windowEnd, createdAt, closedAt, closedBy)
    SELECT r.ruleId, COALESCE(m.accountId, f.accountId, vFirstAccount), s.caseId, r.severity,
           CASE WHEN s.slot <= 15 THEN 'New' WHEN s.slot <= 21 THEN 'UnderReview' ELSE 'Closed' END,
           CASE WHEN s.slot BETWEEN 22 AND 27 THEN 'FalsePositive' WHEN s.slot >= 28 THEN 'Suspicious' END,
           CONCAT(s.marker, CASE WHEN m.transferId IS NULL THEN CONCAT('Sample ', r.name, '; awaiting transfer fixture.')
                                 ELSE CONCAT(r.name, ' met the configured threshold in the transfer seed.') END),
           COALESCE(m.started, ts.stamp - INTERVAL r.windowMinutes MINUTE),
           COALESCE(m.ended, ts.stamp), ts.stamp, IF(s.slot > 21, ts.stamp + INTERVAL 6 HOUR, NULL), IF(s.slot > 21, 5, NULL)
    FROM seed_slots s
    LEFT JOIN seed_candidates m ON m.slot = s.slot
    LEFT JOIN seed_fallback f ON f.slot = s.slot
    JOIN fraud_rules r ON r.ruleId = COALESCE(m.ruleId, 1 + (s.slot - 1) % 5)
    JOIN LATERAL (SELECT CASE WHEN s.slot BETWEEN 16 AND 21 THEN vAnchor + INTERVAL ((s.slot - 16) * 8 - 1) HOUR
                              WHEN s.slot BETWEEN 22 AND 27 THEN vAnchor + INTERVAL 46 HOUR
                              WHEN s.slot >= 28 THEN vAnchor + INTERVAL 54 HOUR
                              ELSE COALESCE(m.ended, vAnchor + INTERVAL s.slot HOUR) END AS stamp) ts ON TRUE
    WHERE NOT EXISTS (SELECT 1 FROM alerts a WHERE a.summary LIKE CONCAT(s.marker, '%'));

    -- Enrich placeholders if transfers became available on a later run
    UPDATE alerts a
    JOIN seed_slots s ON a.summary LIKE CONCAT(s.marker, '%')
    JOIN seed_candidates m ON m.slot = s.slot
    JOIN fraud_rules r ON r.ruleId = m.ruleId
    SET a.ruleId = m.ruleId, a.accountId = m.accountId, a.severity = r.severity, a.windowStart = m.started,
        a.windowEnd = m.ended, a.summary = CONCAT(s.marker, r.name, ' met the configured threshold in the transfer seed.')
    WHERE a.summary LIKE '%awaiting transfer fixture.'
      AND NOT EXISTS (SELECT 1 FROM alert_transfers x WHERE x.alertId = a.alertId);

    -- Evidence: the triggering transfer, plus supporting transfers for aggregate rules
    INSERT INTO alert_transfers(alertId, transferId)
    SELECT DISTINCT a.alertId, t.transferId
    FROM seed_slots s
    JOIN seed_candidates m ON m.slot = s.slot
    JOIN alerts a ON a.summary LIKE CONCAT(s.marker, '%')
    JOIN fraud_rules r ON r.ruleId = a.ruleId
    JOIN transfers t ON t.transferId = m.transferId OR (
            t.transferType = 'Internal' AND t.status IN ('Completed', 'Reversed') AND t.completedAt BETWEEN a.windowStart AND a.windowEnd
            AND ((r.code = 'FAN_IN' AND t.destinationAccountId = a.accountId)
                 OR (r.code = 'VELOCITY' AND t.sourceAccountId = a.accountId)
                 OR (r.code = 'ROUND_AMOUNTS' AND t.sourceAccountId = a.accountId AND MOD(t.amount, 1000) = 0)))
    WHERE a.ruleId = m.ruleId AND a.windowEnd = m.ended AND a.accountId = m.accountId
      AND NOT EXISTS (SELECT 1 FROM alert_transfers x WHERE x.alertId = a.alertId AND x.transferId = t.transferId);

    INSERT INTO case_notes(caseId, writtenBy, actionType, noteText, createdAt)
    SELECT c.caseId, s.assignedTo, n.kind, n.note, c.openedAt + INTERVAL n.hours HOUR
    FROM seed_cases s
    JOIN compliance_cases c ON c.caseNumber = s.caseNumber
    JOIN LATERAL (
        SELECT 'AlertLinked' AS kind, 'Linked the original fictional activity alert.' AS note, 1 AS hours
        UNION ALL SELECT 'Note', 'Reviewed account history and transfer evidence.', 2
        UNION ALL SELECT 'Reassigned', 'Assigned the case to the analyst on duty.', 3
        UNION ALL SELECT CASE s.slot WHEN 4 THEN 'AccountFrozen' WHEN 6 THEN 'Escalation' ELSE 'StatusChange' END,
                         CASE s.slot WHEN 4 THEN 'Recorded a historical freeze during the review.'
                                     WHEN 6 THEN 'Escalated after examining the related transfers.'
                                     ELSE 'Recorded the current review status.' END, 4
    ) n ON TRUE
    WHERE NOT EXISTS (SELECT 1 FROM case_notes existing
                      WHERE existing.caseId = c.caseId AND existing.actionType = n.kind AND existing.noteText = n.note);

    CREATE TEMPORARY TABLE seed_runs (slot INT PRIMARY KEY, started DATETIME, status VARCHAR(10), actor INT);
    INSERT INTO seed_runs VALUES (1, vAnchor + INTERVAL 3 DAY, 'Pass', 1), (2, vAnchor + INTERVAL 5 DAY, 'Exceptions', 7),
                                 (3, vAnchor + INTERVAL 8 DAY, 'Pass', 1);
    INSERT INTO reconciliation_runs(runBy, startedAt, finishedAt, status, accountsChecked, transfersChecked, exceptionsFound)
    SELECT p.actor, p.started, p.started + INTERVAL 12 SECOND, p.status,
           (SELECT COUNT(*) FROM accounts), (SELECT COUNT(*) FROM transfers), IF(p.slot = 2, 1, 0)
    FROM seed_runs p WHERE NOT EXISTS (SELECT 1 FROM reconciliation_runs r WHERE r.startedAt = p.started AND r.runBy = p.actor);
    INSERT INTO reconciliation_exceptions(runId, exceptionType, accountId, expectedValue, actualValue)
    SELECT r.runId, 'BalanceMismatch', vFirstAccount, 4500, 4490
    FROM seed_runs p JOIN reconciliation_runs r ON r.startedAt = p.started AND r.runBy = p.actor
    WHERE p.slot = 2
      AND NOT EXISTS (SELECT 1 FROM reconciliation_exceptions e WHERE e.runId = r.runId AND e.exceptionType = 'BalanceMismatch');

    CREATE TEMPORARY TABLE seed_events (actor INT NULL, action VARCHAR(40), entity VARCHAR(30), ref VARCHAR(30), whenAt DATETIME);
    INSERT INTO seed_events SELECT 1, 'UserCreated', 'User', CAST(userId AS CHAR), vAnchor FROM users WHERE userId BETWEEN 2 AND 8;
    INSERT INTO seed_events SELECT decidedBy, 'ApplicationDecided', 'Application', CAST(applicationId AS CHAR), decidedAt
        FROM kyc_applications WHERE decidedBy IS NOT NULL ORDER BY applicationId LIMIT 12;
    INSERT INTO seed_events SELECT 2, 'AccountOpened', 'Account', accountNumber, openedAt
        FROM accounts WHERE NOT isInternal ORDER BY accountId LIMIT 10;
    INSERT INTO seed_events SELECT initiatedBy, IF(status = 'Rejected', 'TransferRejected', 'TransferCompleted'), 'Transfer',
        referenceNo, requestedAt FROM transfers ORDER BY transferId LIMIT 10;
    INSERT INTO seed_events SELECT NULL, 'AlertCreated', 'Alert', CAST(a.alertId AS CHAR), a.createdAt
        FROM alerts a JOIN seed_slots s ON a.summary LIKE CONCAT(s.marker, '%');
    INSERT INTO seed_events SELECT a.closedBy, 'AlertClosed', 'Alert', CAST(a.alertId AS CHAR), a.closedAt
        FROM alerts a JOIN seed_slots s ON a.summary LIKE CONCAT(s.marker, '%') WHERE a.status = 'Closed';
    INSERT INTO seed_events SELECT c.openedBy, 'CaseOpened', 'Case', c.caseNumber, c.openedAt
        FROM compliance_cases c JOIN seed_cases s ON s.caseNumber = c.caseNumber;
    INSERT INTO seed_events SELECT c.assignedTo, 'CaseClosed', 'Case', c.caseNumber, c.closedAt
        FROM compliance_cases c JOIN seed_cases s ON s.caseNumber = c.caseNumber WHERE s.slot >= 7;
    INSERT INTO seed_events SELECT r.runBy, 'ReconciliationRun', 'Reconciliation', CAST(r.runId AS CHAR), r.finishedAt
        FROM reconciliation_runs r JOIN seed_runs p ON p.started = r.startedAt AND p.actor = r.runBy;

    INSERT INTO audit_logs(performedBy, actionType, entityType, entityId, outcome, details, occurredAt)
    SELECT e.actor, e.action, e.entity, e.ref, IF(e.action = 'TransferRejected', 'Failed', 'Success'), vDetails, e.whenAt
    FROM seed_events e
    WHERE NOT EXISTS (SELECT 1 FROM audit_logs l WHERE l.actionType = e.action AND l.entityType = e.entity
                                                  AND l.entityId = e.ref AND l.details = vDetails);
    COMMIT;
    DROP TEMPORARY TABLE IF EXISTS seed_cases, seed_candidates, seed_slots, seed_fallback, seed_runs, seed_events;
END//
DELIMITER ;
CALL seed_compliance_audit();
DROP PROCEDURE IF EXISTS seed_compliance_audit;
