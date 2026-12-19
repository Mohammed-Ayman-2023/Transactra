-- =====================================================================
-- Transactra Phase 1 Query Catalog: Fraud & Compliance (Q-F01 to Q-F15)
-- Every block is self-contained: select a single block and press F5.
-- All write examples wrap changes in BEGIN TRANSACTION ... ROLLBACK.
-- =====================================================================
USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET NOCOUNT ON;
GO

-- =====================================================================
-- Q-F01  Rules with number of alerts each                        (FR-22)
-- Used by : Fraud Rules screen (/FraudRules)
-- Params  : none
-- Returns : rule metadata and total alert count per rule
-- =====================================================================
SELECT r.ruleId,
       r.code,
       r.name,
       r.description,
       r.severity,
       r.windowMinutes,
       r.thresholdCount,
       r.thresholdAmount,
       r.isActive,
       COUNT(a.alertId) AS totalAlerts
FROM dbo.fraud_rules r
LEFT JOIN dbo.alerts a ON a.ruleId = r.ruleId
GROUP BY r.ruleId, r.code, r.name, r.description, r.severity,
         r.windowMinutes, r.thresholdCount, r.thresholdAmount, r.isActive
ORDER BY r.ruleId;
GO

-- =====================================================================
-- Q-F02  Edit a rule's threshold / window / active flag          (FR-22)
-- Used by : Fraud Rules screen (/FraudRules)
-- Params  : @ActorUserId, @RuleId, @Amount, @WindowMinutes, @Severity, @IsActive
-- Returns : updated rule row (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 1,
        @RuleId TINYINT = 1,
        @Amount DECIMAL(18,2) = 5500.00,
        @WindowMinutes INT = 60,
        @Severity VARCHAR(6) = 'Medium',
        @IsActive BIT = 1;

BEGIN TRANSACTION;
UPDATE dbo.fraud_rules
SET thresholdAmount = @Amount,
    windowMinutes = @WindowMinutes,
    severity = @Severity,
    isActive = @IsActive
WHERE ruleId = @RuleId;

IF @@ROWCOUNT = 1
BEGIN
    DECLARE @Settings NVARCHAR(MAX) = (
        SELECT @Amount AS thresholdAmount, @WindowMinutes AS windowMinutes,
               @Severity AS severity, @IsActive AS isActive
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );
    EXEC dbo.usp_WriteAudit @ActorUserId, 'FraudRuleChanged', 'FraudRule', @RuleId, 'Success', @Settings;
END;

SELECT code, name, severity, thresholdAmount, thresholdCount, windowMinutes, isActive
FROM dbo.fraud_rules WHERE ruleId = @RuleId;
ROLLBACK;
GO

-- =====================================================================
-- Q-F03  LARGE_TRANSFER check for one transfer                   (FR-23)
-- Used by : usp_EvaluateFraudRules
-- Params  : @TransferId
-- Returns : matching transfer details if amount >= active rule threshold
-- =====================================================================
DECLARE @TransferId BIGINT = (
    SELECT TOP(1) transferId FROM dbo.transfers
    WHERE referenceNo LIKE 'TRX-SEED-LARGE-%' ORDER BY transferId
);

SELECT t.referenceNo,
       src.accountNumber AS sourceAccount,
       dst.accountNumber AS destinationAccount,
       t.amount,
       r.thresholdAmount,
       t.completedAt,
       CASE WHEN t.amount >= r.thresholdAmount THEN 1 ELSE 0 END AS triggered
FROM dbo.transfers t
JOIN dbo.accounts src ON src.accountId = t.sourceAccountId
JOIN dbo.accounts dst ON dst.accountId = t.destinationAccountId
CROSS JOIN dbo.fraud_rules r
WHERE t.transferId = @TransferId
  AND r.code = 'LARGE_TRANSFER'
  AND r.isActive = 1
  AND t.transferType = 'Internal'
  AND t.status IN ('Completed', 'Reversed')
  AND t.amount >= r.thresholdAmount;
GO

-- =====================================================================
-- Q-F04  FAN_IN check: distinct senders to one account in window (FR-23)
-- Used by : usp_EvaluateFraudRules
-- Params  : @TransferId
-- Returns : recipient account, sender count, and threshold if triggered
-- =====================================================================
DECLARE @TransferId BIGINT = (
    SELECT TOP(1) transferId FROM dbo.transfers
    WHERE referenceNo = 'TRX-SEED-FANIN-5' ORDER BY transferId
);

SELECT t.referenceNo,
       dst.accountNumber AS destinationAccount,
       t.completedAt AS windowEnd,
       DATEADD(minute, -r.windowMinutes, t.completedAt) AS windowStart,
       activity.distinctSenders,
       r.thresholdCount
FROM dbo.transfers t
JOIN dbo.accounts dst ON dst.accountId = t.destinationAccountId
CROSS JOIN dbo.fraud_rules r
CROSS APPLY (
    SELECT COUNT(DISTINCT x.sourceAccountId) AS distinctSenders
    FROM dbo.transfers x
    WHERE x.destinationAccountId = t.destinationAccountId
      AND x.transferType = 'Internal'
      AND x.status IN ('Completed', 'Reversed')
      AND x.requestedAt >= DATEADD(minute, -r.windowMinutes, t.requestedAt)
      AND x.requestedAt <= t.requestedAt
) activity
WHERE t.transferId = @TransferId
  AND r.code = 'FAN_IN'
  AND r.isActive = 1
  AND t.transferType = 'Internal'
  AND t.status IN ('Completed', 'Reversed')
  AND activity.distinctSenders >= r.thresholdCount;
GO

-- =====================================================================
-- Q-F05  VELOCITY check: outgoing transfers in window            (FR-23)
-- Used by : usp_EvaluateFraudRules
-- Params  : @TransferId
-- Returns : source account, outgoing count, and threshold if triggered
-- =====================================================================
DECLARE @TransferId BIGINT = (
    SELECT TOP(1) transferId FROM dbo.transfers
    WHERE referenceNo = 'TRX-SEED-VEL-5' ORDER BY transferId
);

SELECT t.referenceNo,
       src.accountNumber AS sourceAccount,
       t.completedAt AS windowEnd,
       DATEADD(minute, -r.windowMinutes, t.completedAt) AS windowStart,
       activity.outgoingCount,
       r.thresholdCount
FROM dbo.transfers t
JOIN dbo.accounts src ON src.accountId = t.sourceAccountId
CROSS JOIN dbo.fraud_rules r
CROSS APPLY (
    SELECT COUNT(*) AS outgoingCount
    FROM dbo.transfers x
    WHERE x.sourceAccountId = t.sourceAccountId
      AND x.transferType = 'Internal'
      AND x.status IN ('Completed', 'Reversed')
      AND x.requestedAt >= DATEADD(minute, -r.windowMinutes, t.requestedAt)
      AND x.requestedAt <= t.requestedAt
) activity
WHERE t.transferId = @TransferId
  AND r.code = 'VELOCITY'
  AND r.isActive = 1
  AND t.transferType = 'Internal'
  AND t.status IN ('Completed', 'Reversed')
  AND activity.outgoingCount >= r.thresholdCount;
GO

-- =====================================================================
-- Q-F06  Insert alert + alert_transfers, suppressing open dupes  (FR-23)
-- Used by : usp_EvaluateFraudRules
-- Params  : @TransferId
-- Returns : created alert and linked transfer reference (rolled back)
-- =====================================================================
DECLARE @TransferId BIGINT = (
    SELECT TOP(1) transferId FROM dbo.transfers
    WHERE referenceNo = 'TRX-SEED-LARGE-6' ORDER BY transferId
);

BEGIN TRANSACTION;
DECLARE @AccountId INT, @When DATETIME2(0), @RuleId TINYINT, @Severity VARCHAR(6),
        @WindowMinutes INT, @WindowStart DATETIME2(0), @InsertedAlertId INT;

SELECT @AccountId = t.sourceAccountId,
       @When = CAST(t.requestedAt AS DATETIME2(0)),
       @RuleId = r.ruleId,
       @Severity = r.severity,
       @WindowMinutes = r.windowMinutes,
       @WindowStart = DATEADD(minute, -r.windowMinutes, CAST(t.requestedAt AS DATETIME2(0)))
FROM dbo.transfers t
CROSS JOIN dbo.fraud_rules r
WHERE t.transferId = @TransferId
  AND r.code = 'LARGE_TRANSFER'
  AND r.isActive = 1
  AND t.transferType = 'Internal'
  AND t.status = 'Completed'
  AND t.amount >= r.thresholdAmount;

IF @RuleId IS NOT NULL
   AND NOT EXISTS (
       SELECT 1 FROM dbo.alerts a WITH (UPDLOCK, HOLDLOCK)
       WHERE a.ruleId = @RuleId
         AND a.accountId = @AccountId
         AND a.status IN ('New', 'UnderReview')
         AND a.windowEnd >= @WindowStart
         AND a.windowStart <= @When
   )
BEGIN
    INSERT dbo.alerts(ruleId, accountId, severity, status, summary, windowStart, windowEnd)
    VALUES (@RuleId, @AccountId, @Severity, 'New',
            N'Query example: outgoing transfer meets LARGE_TRANSFER threshold.',
            @WindowStart, @When);
    SET @InsertedAlertId = SCOPE_IDENTITY();
    INSERT dbo.alert_transfers(alertId, transferId) VALUES (@InsertedAlertId, @TransferId);
    EXEC dbo.usp_WriteAudit NULL, 'AlertCreated', 'Alert', @InsertedAlertId, 'Success',
         N'{"source":"Q-F06"}';
END;

SELECT COALESCE(r.name, N'Suppressed duplicate') AS result,
       ac.accountNumber,
       t.referenceNo,
       a.status
FROM (SELECT 1 AS dummy) d
LEFT JOIN dbo.alerts a ON a.alertId = @InsertedAlertId
LEFT JOIN dbo.fraud_rules r ON r.ruleId = a.ruleId
LEFT JOIN dbo.accounts ac ON ac.accountId = a.accountId
LEFT JOIN dbo.transfers t ON t.transferId = @TransferId;
ROLLBACK;
GO

-- =====================================================================
-- Q-F07  Alert queue (New / UnderReview), newest & severe first  (FR-24)
-- Used by : Alert Queue screen (/Alerts)
-- Params  : @Severity, @RuleId, @Status
-- Returns : alertId, severity, ruleName, maskedCustomer, accountNumber, status
-- =====================================================================
DECLARE @Severity VARCHAR(6) = NULL,
        @RuleId TINYINT = NULL,
        @Status VARCHAR(11) = NULL;

SELECT a.alertId,
       a.severity,
       r.name AS ruleName,
       a.summary,
       ac.accountNumber,
       dbo.fn_MaskName(c.fullName) AS maskedCustomer,
       a.createdAt,
       a.status,
       cc.caseNumber
FROM dbo.alerts a
JOIN dbo.fraud_rules r ON r.ruleId = a.ruleId
JOIN dbo.accounts ac ON ac.accountId = a.accountId
LEFT JOIN dbo.customers c ON c.customerId = ac.customerId
LEFT JOIN dbo.compliance_cases cc ON cc.caseId = a.caseId
WHERE (@Severity IS NULL OR a.severity = @Severity)
  AND (@RuleId IS NULL OR a.ruleId = @RuleId)
  AND ((@Status IS NULL AND a.status IN ('New', 'UnderReview')) OR a.status = @Status)
ORDER BY a.createdAt DESC,
         CASE a.severity WHEN 'High' THEN 1 WHEN 'Medium' THEN 2 ELSE 3 END,
         a.alertId DESC;
GO

-- =====================================================================
-- Q-F08  One alert with its linked transfers                     (FR-24)
-- Used by : Alert Detail screen (/Alerts/Details)
-- Params  : @AlertId
-- Returns : result set 1 = alert header; result set 2 = linked transfers
-- =====================================================================
DECLARE @AlertId INT = (
    SELECT TOP(1) a.alertId
    FROM dbo.alerts a
    JOIN dbo.alert_transfers x ON x.alertId = a.alertId
    ORDER BY a.alertId
);

SELECT a.alertId, r.name AS ruleName, r.description, a.severity, a.status,
       a.summary, ac.accountNumber, dbo.fn_MaskName(c.fullName) AS maskedCustomer,
       a.windowStart, a.windowEnd, a.createdAt, cc.caseNumber
FROM dbo.alerts a
JOIN dbo.fraud_rules r ON r.ruleId = a.ruleId
JOIN dbo.accounts ac ON ac.accountId = a.accountId
LEFT JOIN dbo.customers c ON c.customerId = ac.customerId
LEFT JOIN dbo.compliance_cases cc ON cc.caseId = a.caseId
WHERE a.alertId = @AlertId;

SELECT t.referenceNo, t.completedAt,
       src.accountNumber AS sourceAccount,
       dst.accountNumber AS destinationAccount,
       t.amount, t.status
FROM dbo.alert_transfers x
JOIN dbo.transfers t ON t.transferId = x.transferId
JOIN dbo.accounts src ON src.accountId = t.sourceAccountId
JOIN dbo.accounts dst ON dst.accountId = t.destinationAccountId
WHERE x.alertId = @AlertId
ORDER BY t.completedAt, t.transferId;
GO

-- =====================================================================
-- Q-F09  Close an alert (FalsePositive / Suspicious) with reason (FR-24)
-- Used by : usp_DismissAlert
-- Params  : @ActorUserId, @AlertId, @Disposition, @Reason
-- Returns : updated alert status and disposition (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 5,
        @AlertId INT = (SELECT MIN(alertId) FROM dbo.alerts WHERE status <> 'Closed'),
        @Disposition VARCHAR(13) = 'FalsePositive',
        @Reason NVARCHAR(500) = N'Fictional activity reviewed and explained.';

BEGIN TRANSACTION;
UPDATE dbo.alerts
SET status = 'Closed',
    disposition = @Disposition,
    closedBy = @ActorUserId,
    closedAt = SYSUTCDATETIME()
WHERE alertId = @AlertId
  AND status <> 'Closed'
  AND @Disposition IN ('FalsePositive', 'Suspicious')
  AND LEN(TRIM(@Reason)) BETWEEN 10 AND 500;

IF @@ROWCOUNT = 1
BEGIN
    DECLARE @Details NVARCHAR(MAX) = (
        SELECT @Disposition AS disposition, @Reason AS reason
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );
    EXEC dbo.usp_WriteAudit @ActorUserId, 'AlertClosed', 'Alert', @AlertId, 'Success', @Details;
END;

SELECT a.alertId, r.name AS ruleName, a.status, a.disposition, u.displayName AS closedBy, a.closedAt
FROM dbo.alerts a
JOIN dbo.fraud_rules r ON r.ruleId = a.ruleId
LEFT JOIN dbo.users u ON u.userId = a.closedBy
WHERE a.alertId = @AlertId;
ROLLBACK;
GO

-- =====================================================================
-- Q-F10  Case list with analyst name and days open               (FR-25)
-- Used by : Cases List screen (/Cases)
-- Params  : none
-- Returns : caseNumber, title, status, priority, analyst, alerts, daysOpen
-- =====================================================================
SELECT c.caseNumber,
       c.title,
       c.status,
       c.priority,
       COALESCE(u.displayName, N'Unassigned') AS analyst,
       COUNT(a.alertId) AS linkedAlerts,
       DATEDIFF(day, c.openedAt, COALESCE(c.closedAt, SYSUTCDATETIME())) AS daysOpen
FROM dbo.compliance_cases c
LEFT JOIN dbo.users u ON u.userId = c.assignedTo
LEFT JOIN dbo.alerts a ON a.caseId = c.caseId
GROUP BY c.caseNumber, c.title, c.status, c.priority, u.displayName, c.openedAt, c.closedAt
ORDER BY CASE WHEN c.status IN ('Cleared', 'Closed') THEN 1 ELSE 0 END,
         c.openedAt DESC,
         c.caseNumber;
GO

-- =====================================================================
-- Q-F11  Open a case from an alert and link them atomically      (FR-25)
-- Used by : usp_CreateCase
-- Params  : @ActorUserId, @AlertId, @CaseNumber
-- Returns : created case number and linked alert status (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 5,
        @AlertId INT = (SELECT TOP(1) alertId FROM dbo.alerts WHERE caseId IS NULL AND status = 'New' ORDER BY alertId),
        @CaseNumber VARCHAR(15) = 'CASE-2099-9999';

BEGIN TRANSACTION;
IF @AlertId IS NOT NULL
BEGIN
    INSERT dbo.compliance_cases(caseNumber, title, status, priority, assignedTo, openedBy)
    SELECT @CaseNumber, N'Review fictional flagged transfers', 'Open', severity, @ActorUserId, @ActorUserId
    FROM dbo.alerts WHERE alertId = @AlertId;

    DECLARE @NewCaseId INT = SCOPE_IDENTITY();
    UPDATE dbo.alerts SET caseId = @NewCaseId, status = 'UnderReview' WHERE alertId = @AlertId;
    INSERT dbo.case_notes(caseId, writtenBy, actionType, noteText)
    VALUES (@NewCaseId, @ActorUserId, 'AlertLinked', N'Linked the originating alert.');
    DECLARE @CaseJson NVARCHAR(MAX) = CONCAT(N'{"alertId":', @AlertId, N'}');
    EXEC dbo.usp_WriteAudit @ActorUserId, 'CaseOpened', 'Case', @CaseNumber, 'Success', @CaseJson;

    SELECT c.caseNumber, c.status, c.priority, u.displayName AS analyst, a.status AS alertStatus
    FROM dbo.compliance_cases c
    JOIN dbo.users u ON u.userId = c.assignedTo
    JOIN dbo.alerts a ON a.caseId = c.caseId
    WHERE c.caseId = @NewCaseId;
END;
ROLLBACK;
GO

-- =====================================================================
-- Q-F12  Case header + notes + linked alerts                     (FR-25)
-- Used by : Case Detail screen (/Cases/Details)
-- Params  : @CaseId
-- Returns : 3 result sets (header, append-only notes, linked alerts)
-- =====================================================================
DECLARE @CaseId INT = (SELECT MIN(caseId) FROM dbo.compliance_cases);

SELECT c.caseNumber, c.title, c.status, c.priority,
       COALESCE(u.displayName, N'Unassigned') AS analyst,
       opener.displayName AS openedBy, c.openedAt, c.closedAt, c.resolution
FROM dbo.compliance_cases c
LEFT JOIN dbo.users u ON u.userId = c.assignedTo
JOIN dbo.users opener ON opener.userId = c.openedBy
WHERE c.caseId = @CaseId;

SELECT n.actionType, n.noteText, n.createdAt, COALESCE(u.displayName, N'System') AS writtenBy
FROM dbo.case_notes n
LEFT JOIN dbo.users u ON u.userId = n.writtenBy
WHERE n.caseId = @CaseId
ORDER BY n.createdAt, n.noteId;

SELECT a.alertId, r.name AS ruleName, a.status, a.severity, a.summary,
       ac.accountNumber, ac.status AS accountStatus
FROM dbo.alerts a
JOIN dbo.fraud_rules r ON r.ruleId = a.ruleId
JOIN dbo.accounts ac ON ac.accountId = a.accountId
WHERE a.caseId = @CaseId;
GO

-- =====================================================================
-- Q-F13  Add an append-only case note                            (FR-25)
-- Used by : usp_AddCaseNote
-- Params  : @ActorUserId, @CaseId, @NoteText
-- Returns : inserted note row (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 5,
        @CaseId INT = (SELECT MIN(caseId) FROM dbo.compliance_cases),
        @NoteText NVARCHAR(1000) = N'Reviewed the fictional transaction evidence.';

BEGIN TRANSACTION;
INSERT dbo.case_notes(caseId, writtenBy, actionType, noteText)
VALUES (@CaseId, @ActorUserId, 'Note', @NoteText);

DECLARE @NoteId INT = SCOPE_IDENTITY();
EXEC dbo.usp_WriteAudit @ActorUserId, 'CaseNoteAdded', 'Case', @CaseId, 'Success', NULL;

SELECT c.caseNumber, n.actionType, n.noteText, u.displayName AS writtenBy, n.createdAt
FROM dbo.case_notes n
JOIN dbo.compliance_cases c ON c.caseId = n.caseId
LEFT JOIN dbo.users u ON u.userId = n.writtenBy
WHERE n.noteId = @NoteId;
ROLLBACK;
GO

-- =====================================================================
-- Q-F14  Close a case with resolution and close linked alerts    (FR-25)
-- Used by : usp_UpdateCase
-- Params  : @ActorUserId, @CaseId, @Resolution
-- Returns : closed case and linked alert statuses (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 5,
        @CaseId INT = (SELECT MIN(caseId) FROM dbo.compliance_cases WHERE status NOT IN ('Cleared', 'Closed')),
        @Resolution NVARCHAR(1000) = N'Fictional transfer patterns were confirmed and evidence was reviewed.';

BEGIN TRANSACTION;
UPDATE dbo.compliance_cases
SET status = 'Closed',
    closedAt = SYSUTCDATETIME(),
    resolution = @Resolution
WHERE caseId = @CaseId
  AND status NOT IN ('Cleared', 'Closed')
  AND LEN(TRIM(@Resolution)) >= 20;

IF @@ROWCOUNT = 1
BEGIN
    UPDATE dbo.alerts
    SET status = 'Closed', disposition = 'Suspicious',
        closedAt = SYSUTCDATETIME(), closedBy = @ActorUserId
    WHERE caseId = @CaseId AND status <> 'Closed';

    INSERT dbo.case_notes(caseId, writtenBy, actionType, noteText)
    VALUES (@CaseId, @ActorUserId, 'StatusChange', @Resolution);

    EXEC dbo.usp_WriteAudit @ActorUserId, 'CaseClosed', 'Case', @CaseId, 'Success', NULL;
END;

SELECT c.caseNumber, c.status AS caseStatus, a.alertId, a.status AS alertStatus, a.disposition
FROM dbo.compliance_cases c
LEFT JOIN dbo.alerts a ON a.caseId = c.caseId
WHERE c.caseId = @CaseId;
ROLLBACK;
GO

-- =====================================================================
-- Q-F15  Freeze linked account + append AccountFrozen note       (FR-25, FR-11)
-- Used by : usp_FreezeCaseAccount
-- Params  : @ActorUserId, @CaseId, @AccountId
-- Returns : frozen account number, status, and timeline note (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 5,
        @CaseId INT,
        @AccountId INT,
        @AccountNumber CHAR(12);

BEGIN TRANSACTION;
SELECT TOP(1) @CaseId = c.caseId, @AccountId = ac.accountId, @AccountNumber = ac.accountNumber
FROM dbo.compliance_cases c WITH (UPDLOCK, HOLDLOCK)
JOIN dbo.alerts a ON a.caseId = c.caseId
JOIN dbo.accounts ac WITH (UPDLOCK, HOLDLOCK) ON ac.accountId = a.accountId
WHERE c.assignedTo = @ActorUserId
  AND c.status NOT IN ('Cleared', 'Closed')
  AND ac.status = 'Active'
  AND ac.isInternal = 0
ORDER BY c.caseId, a.alertId;

UPDATE dbo.accounts SET status = 'Frozen'
WHERE accountId = @AccountId AND status = 'Active' AND isInternal = 0;

IF @@ROWCOUNT = 1
BEGIN
    INSERT dbo.case_notes(caseId, writtenBy, actionType, noteText)
    VALUES (@CaseId, @ActorUserId, 'AccountFrozen',
            CONCAT(N'Froze account ', @AccountNumber, N' pending review of fictional activity.'));
    DECLARE @FreezeJson NVARCHAR(MAX) = CONCAT(N'{"accountNumber":"', @AccountNumber, N'"}');
    EXEC dbo.usp_WriteAudit @ActorUserId, 'AccountFrozen', 'Case', @CaseId, 'Success', @FreezeJson;
END;

SELECT c.caseNumber, ac.accountNumber, ac.status AS accountStatus, n.actionType, n.noteText
FROM dbo.compliance_cases c
JOIN dbo.accounts ac ON ac.accountId = @AccountId
JOIN dbo.case_notes n ON n.caseId = c.caseId AND n.actionType = 'AccountFrozen'
WHERE c.caseId = @CaseId;
ROLLBACK;
GO
