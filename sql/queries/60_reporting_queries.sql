-- =====================================================================
-- Transactra Phase 1 Query Catalog: Reporting, Audit, Recon, History
-- Queries: Q-R01 to Q-R17
-- Every block is self-contained: select a single block and press F5.
-- Reconciliation checks Q-R11..Q-R13 return 0 rows on clean seed data.
-- All write examples wrap changes in BEGIN TRANSACTION ... ROLLBACK.
-- =====================================================================
USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET NOCOUNT ON;
GO

-- =====================================================================
-- Q-R01  Audit search by actor, action, entity, date range       (FR-26)
-- Used by : Audit History screen (/Audit)
-- Params  : @ActorUserId, @ByUserId, @EntityType, @ActionType, @Outcome, @From, @To
-- Returns : occurredAt, actorName, actionType, entityType, entityId, outcome, details
-- Note    : Administrator sees all events; ComplianceAnalyst sees Case only.
-- =====================================================================
DECLARE @ActorUserId INT = 1,
        @ByUserId INT = NULL,
        @EntityType VARCHAR(30) = NULL,
        @ActionType VARCHAR(40) = NULL,
        @Outcome VARCHAR(7) = NULL,
        @From DATE = DATEADD(day, -30, CONVERT(date, SYSUTCDATETIME())),
        @To DATE = CONVERT(date, SYSUTCDATETIME());

SELECT l.occurredAt,
       COALESCE(u.displayName, N'System') AS actor,
       l.actionType,
       l.entityType,
       l.entityId,
       l.outcome,
       l.details
FROM dbo.audit_logs l
LEFT JOIN dbo.users u ON u.userId = l.performedBy
WHERE l.occurredAt >= @From
  AND l.occurredAt < DATEADD(day, 1, @To)
  AND EXISTS (
      SELECT 1 FROM dbo.users caller
      JOIN dbo.user_roles r ON r.userId = caller.userId
      WHERE caller.userId = @ActorUserId
        AND caller.status = 'Active'
        AND (r.roleId = 4 OR (r.roleId = 3 AND l.entityType = 'Case'))
  )
  AND (@ByUserId IS NULL OR l.performedBy = @ByUserId)
  AND (@EntityType IS NULL OR l.entityType = @EntityType)
  AND (@ActionType IS NULL OR l.actionType = @ActionType)
  AND (@Outcome IS NULL OR l.outcome = @Outcome)
ORDER BY l.occurredAt DESC, l.auditId DESC;
GO

-- =====================================================================
-- Q-R02  Write an audit row via usp_WriteAudit                   (FR-26)
-- Used by : All mutating stored procedures
-- Params  : @ActorUserId, @ActionType, @EntityType, @EntityId, @Outcome, @Details
-- Returns : inserted audit event (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 1;

BEGIN TRANSACTION;
EXEC dbo.usp_WriteAudit @ActorUserId, 'AuditQueryExample', 'Reconciliation', NULL, 'Success',
     N'{"source":"Q-R02"}';
SELECT TOP(1) occurredAt, actionType, entityType, outcome, details
FROM dbo.audit_logs ORDER BY auditId DESC;
ROLLBACK;
GO

-- =====================================================================
-- Q-R03  (a) Transfers per day: count and value                  (FR-27)
-- Used by : Reports -> Daily Transfer Volume (/Reports?report=a)
-- Params  : @From (inclusive), @To (inclusive)
-- Returns : day, transferCount, valueEGP (includes zero-volume dates)
-- =====================================================================
DECLARE @From DATE = DATEADD(day, -29, CONVERT(date, SYSUTCDATETIME())),
        @To DATE = CONVERT(date, SYSUTCDATETIME());

;WITH days AS (
    SELECT @From AS day
    UNION ALL
    SELECT DATEADD(day, 1, day) FROM days WHERE day < @To
)
SELECT d.day,
       COUNT(t.transferId) AS transfers,
       COALESCE(SUM(t.amount), CAST(0 AS DECIMAL(18,2))) AS valueEGP
FROM days d
LEFT JOIN dbo.transfers t
    ON t.completedAt >= d.day
   AND t.completedAt < DATEADD(day, 1, d.day)
   AND t.status IN ('Completed', 'Reversed')
GROUP BY d.day
ORDER BY d.day
OPTION (MAXRECURSION 366);
GO

-- =====================================================================
-- Q-R04  (b) Transfers by type & status + top 5 rejection codes  (FR-27)
-- Used by : Reports -> Transfer Status Summary (/Reports?report=b)
-- Params  : @From (inclusive), @To (inclusive)
-- Returns : RS1 = type/status totals; RS2 = top 5 rejection codes
-- =====================================================================
DECLARE @From DATE = DATEADD(day, -29, CONVERT(date, SYSUTCDATETIME())),
        @To DATE = CONVERT(date, SYSUTCDATETIME());

SELECT transferType, status, COUNT(*) AS transfers, SUM(amount) AS valueEGP
FROM dbo.transfers
WHERE requestedAt >= @From AND requestedAt < DATEADD(day, 1, @To)
GROUP BY transferType, status
ORDER BY transferType, status;

SELECT TOP(5) rejectionCode, COUNT(*) AS rejections
FROM dbo.transfers
WHERE status = 'Rejected'
  AND requestedAt >= @From AND requestedAt < DATEADD(day, 1, @To)
GROUP BY rejectionCode
ORDER BY rejections DESC, rejectionCode;
GO

-- =====================================================================
-- Q-R05  (c) Alerts by rule/status + alerts per 100 transfers    (FR-27)
-- Used by : Reports -> Alerts by Rule (/Reports?report=c)
-- Params  : @From (inclusive), @To (inclusive)
-- Returns : RS1 = rule/status counts; RS2 = alertsPer100Transfers
-- =====================================================================
DECLARE @From DATE = DATEADD(day, -29, CONVERT(date, SYSUTCDATETIME())),
        @To DATE = CONVERT(date, SYSUTCDATETIME());

SELECT r.name AS ruleName, a.status, COUNT(*) AS alerts
FROM dbo.alerts a
JOIN dbo.fraud_rules r ON r.ruleId = a.ruleId
WHERE a.createdAt >= @From AND a.createdAt < DATEADD(day, 1, @To)
GROUP BY r.name, a.status
ORDER BY r.name, a.status;

SELECT CAST(
           CAST(COUNT(*) AS DECIMAL(18,2)) * 100.0 /
           NULLIF((
               SELECT COUNT(*) FROM dbo.transfers
               WHERE transferType = 'Internal' AND status = 'Completed'
                 AND completedAt >= @From AND completedAt < DATEADD(day, 1, @To)
           ), 0)
       AS DECIMAL(9,2)) AS alertsPer100Transfers
FROM dbo.alerts
WHERE createdAt >= @From AND createdAt < DATEADD(day, 1, @To);
GO

-- =====================================================================
-- Q-R06  (d) Cases by status/analyst + avg days to resolve       (FR-27)
-- Used by : Reports -> Case Summary (/Reports?report=d)
-- Params  : @From (inclusive), @To (inclusive)
-- Returns : status, analyst, caseCount, avgDaysToResolve
-- =====================================================================
DECLARE @From DATE = DATEADD(day, -29, CONVERT(date, SYSUTCDATETIME())),
        @To DATE = CONVERT(date, SYSUTCDATETIME());

SELECT c.status,
       COALESCE(u.displayName, N'Unassigned') AS analyst,
       COUNT(*) AS cases,
       AVG(CASE WHEN c.closedAt IS NOT NULL
                THEN DATEDIFF(hour, c.openedAt, c.closedAt) / 24.0 END) AS avgDaysToResolve
FROM dbo.compliance_cases c
LEFT JOIN dbo.users u ON u.userId = c.assignedTo
WHERE c.openedAt >= @From AND c.openedAt < DATEADD(day, 1, @To)
GROUP BY c.status, u.displayName
ORDER BY c.status, analyst;
GO

-- =====================================================================
-- Q-R07  (e) Balances by account type (Customers vs Bank Funding)(FR-27)
-- Used by : Reports -> Balance Summary (/Reports?report=e)
-- Params  : none (point-in-time snapshot of live accounts)
-- Returns : accountType, ownerGroup, accountCount, balanceEGP
-- =====================================================================
SELECT accountType,
       IIF(isInternal = 1, N'Bank Funding', N'Customers') AS ownerGroup,
       COUNT(*) AS accounts,
       SUM(balance) AS balanceEGP
FROM dbo.accounts
GROUP BY accountType, isInternal
ORDER BY accountType, ownerGroup;
GO

-- =====================================================================
-- Q-R08  (f) Applications by status + avg hours to decision      (FR-27)
-- Used by : Reports -> Application Summary (/Reports?report=f)
-- Params  : @From (inclusive), @To (inclusive)
-- Returns : status, applicationCount, avgDecisionHours
-- =====================================================================
DECLARE @From DATE = DATEADD(day, -45, CONVERT(date, SYSUTCDATETIME())),
        @To DATE = CONVERT(date, SYSUTCDATETIME());

SELECT status,
       COUNT(*) AS applications,
       AVG(CASE WHEN decidedAt IS NOT NULL
                THEN DATEDIFF(minute, submittedAt, decidedAt) / 60.0 END) AS avgDecisionHours
FROM dbo.kyc_applications
WHERE submittedAt >= @From AND submittedAt < DATEADD(day, 1, @To)
GROUP BY status
ORDER BY status;
GO

-- =====================================================================
-- Q-R09  (g) Latest reconciliation run and its exception count     (FR-27)
-- Used by : Reports -> Latest Reconciliation (/Reports?report=g)
-- Params  : none
-- Returns : latest run summary with runBy displayName
-- =====================================================================
SELECT TOP(1)
       r.runId, r.startedAt, r.finishedAt, r.status,
       u.displayName AS runBy,
       r.accountsChecked, r.transfersChecked, r.exceptionsFound
FROM dbo.reconciliation_runs r
JOIN dbo.users u ON u.userId = r.runBy
ORDER BY r.startedAt DESC, r.runId DESC;
GO

-- =====================================================================
-- Q-R10  Dashboard tiles (single row of scalar subqueries)       (FR-27)
-- Used by : Reports Dashboard (/Reports/Dashboard)
-- Params  : @Today (UTC calendar date)
-- Returns : 6 KPI tiles in one row
-- =====================================================================
DECLARE @Today DATE = CONVERT(date, SYSUTCDATETIME());

SELECT (SELECT COUNT(*) FROM dbo.transfers
        WHERE completedAt >= @Today AND completedAt < DATEADD(day, 1, @Today)
          AND status IN ('Completed', 'Reversed')) AS transfersToday,
       (SELECT COALESCE(SUM(amount), CAST(0 AS DECIMAL(18,2))) FROM dbo.transfers
        WHERE completedAt >= @Today AND completedAt < DATEADD(day, 1, @Today)
          AND status IN ('Completed', 'Reversed')) AS valueToday,
       (SELECT COUNT(*) FROM dbo.kyc_applications
        WHERE status IN ('Submitted', 'UnderReview')) AS applicationsWaiting,
       (SELECT COUNT(*) FROM dbo.alerts WHERE status = 'New') AS newAlerts,
       (SELECT COUNT(*) FROM dbo.compliance_cases
        WHERE status NOT IN ('Cleared', 'Closed')) AS openCases,
       (SELECT TOP(1) status FROM dbo.reconciliation_runs
        ORDER BY startedAt DESC, runId DESC) AS lastReconciliation;
GO

-- =====================================================================
-- Q-R11  Recon: stored balance vs ledger net per account         (FR-28)
-- Used by : usp_RunReconciliation
-- Params  : none
-- Returns : mismatches only (0 rows expected on clean seed data!)
-- =====================================================================
SELECT a.accountNumber,
       COALESCE(l.ledgerBalance, CAST(0 AS DECIMAL(18,2))) AS ledgerBalance,
       a.balance AS storedBalance,
       a.balance - COALESCE(l.ledgerBalance, CAST(0 AS DECIMAL(18,2))) AS difference
FROM dbo.accounts a
OUTER APPLY (
    SELECT SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END) AS ledgerBalance
    FROM dbo.ledger_entries
    WHERE accountId = a.accountId
) l
WHERE a.balance <> COALESCE(l.ledgerBalance, CAST(0 AS DECIMAL(18,2)));
GO

-- =====================================================================
-- Q-R12  Recon: posted transfers without exact 1 Debit + 1 Credit(FR-28)
-- Used by : usp_RunReconciliation
-- Params  : none
-- Returns : unbalanced transfers only (0 rows expected on clean data!)
-- =====================================================================
SELECT t.referenceNo,
       t.status,
       t.amount,
       COUNT(CASE WHEN e.entryType = 'Debit' AND e.accountId = t.sourceAccountId AND e.amount = t.amount THEN 1 END) AS debitLegs,
       COUNT(CASE WHEN e.entryType = 'Credit' AND e.accountId = t.destinationAccountId AND e.amount = t.amount THEN 1 END) AS creditLegs
FROM dbo.transfers t
LEFT JOIN dbo.ledger_entries e ON e.transferId = t.transferId
WHERE t.status IN ('Completed', 'Reversed')
GROUP BY t.transferId, t.referenceNo, t.status, t.amount
HAVING COUNT(CASE WHEN e.entryType = 'Debit' AND e.accountId = t.sourceAccountId AND e.amount = t.amount THEN 1 END) <> 1
    OR COUNT(CASE WHEN e.entryType = 'Credit' AND e.accountId = t.destinationAccountId AND e.amount = t.amount THEN 1 END) <> 1;
GO

-- =====================================================================
-- Q-R13  Recon: ledger rows on Rejected & global debit-credit=0  (FR-28)
-- Used by : usp_RunReconciliation
-- Params  : none
-- Returns : violations only (0 rows expected on clean seed data!)
-- =====================================================================
SELECT 'EntriesOnRejected' AS exceptionType,
       t.referenceNo,
       COUNT(*) AS ledgerRowCount,
       CAST(NULL AS DECIMAL(18,2)) AS globalNet
FROM dbo.transfers t
JOIN dbo.ledger_entries e ON e.transferId = t.transferId
WHERE t.status = 'Rejected'
GROUP BY t.referenceNo
UNION ALL
SELECT 'GlobalImbalance',
       NULL,
       0,
       COALESCE(SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END), 0)
FROM dbo.ledger_entries
HAVING COALESCE(SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END), 0) <> 0;
GO

-- =====================================================================
-- Q-R14  Store a reconciliation run + its exceptions atomically  (FR-28)
-- Used by : usp_RunReconciliation
-- Params  : @ActorUserId
-- Returns : stored run summary (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 1;

SET TRANSACTION ISOLATION LEVEL SNAPSHOT;
BEGIN TRANSACTION;
DECLARE @Diff TABLE (
    kind VARCHAR(20), accountId INT NULL, transferId BIGINT NULL,
    expected DECIMAL(18,2) NULL, actual DECIMAL(18,2) NULL
);

INSERT @Diff
SELECT 'BalanceMismatch', a.accountId, NULL, COALESCE(l.total, 0), a.balance
FROM dbo.accounts a
OUTER APPLY (SELECT SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END) AS total
             FROM dbo.ledger_entries WHERE accountId = a.accountId) l
WHERE a.balance <> COALESCE(l.total, 0);

INSERT @Diff
SELECT 'UnbalancedTransfer', NULL, t.transferId, 2, COUNT(e.entryType)
FROM dbo.transfers t
LEFT JOIN dbo.ledger_entries e ON e.transferId = t.transferId AND e.amount = t.amount
    AND ((e.entryType = 'Debit' AND e.accountId = t.sourceAccountId)
      OR (e.entryType = 'Credit' AND e.accountId = t.destinationAccountId))
WHERE t.status IN ('Completed', 'Reversed')
GROUP BY t.transferId HAVING COUNT(e.entryType) <> 2;

INSERT @Diff
SELECT 'EntriesOnRejected', NULL, t.transferId, 0, COUNT(*)
FROM dbo.transfers t JOIN dbo.ledger_entries e ON e.transferId = t.transferId
WHERE t.status = 'Rejected' GROUP BY t.transferId;

DECLARE @GlobalNet DECIMAL(18,2) = (
    SELECT COALESCE(SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END), 0)
    FROM dbo.ledger_entries
);
IF @GlobalNet <> 0 INSERT @Diff VALUES ('GlobalImbalance', NULL, NULL, 0, @GlobalNet);

DECLARE @RunId INT, @Issues INT = (SELECT COUNT(*) FROM @Diff);
INSERT dbo.reconciliation_runs(runBy, startedAt, finishedAt, status, accountsChecked, transfersChecked, exceptionsFound)
VALUES (@ActorUserId, SYSUTCDATETIME(), SYSUTCDATETIME(), IIF(@Issues = 0, 'Pass', 'Exceptions'),
        (SELECT COUNT(*) FROM dbo.accounts), (SELECT COUNT(*) FROM dbo.transfers), @Issues);
SET @RunId = SCOPE_IDENTITY();

INSERT dbo.reconciliation_exceptions(runId, exceptionType, accountId, transferId, expectedValue, actualValue)
SELECT @RunId, kind, accountId, transferId, expected, actual FROM @Diff;

EXEC dbo.usp_WriteAudit @ActorUserId, 'ReconciliationRun', 'Reconciliation', @RunId, 'Success', NULL;

SELECT r.runId, r.status, r.accountsChecked, r.transfersChecked, r.exceptionsFound, u.displayName AS runBy
FROM dbo.reconciliation_runs r JOIN dbo.users u ON u.userId = r.runBy WHERE r.runId = @RunId;
ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
GO

-- =====================================================================
-- Q-R15  Exceptions of one reconciliation run                    (FR-28)
-- Used by : Reconciliation Detail screen (/Reconciliation/Details)
-- Params  : @RunId
-- Returns : exceptionType, accountNumber, referenceNo, expected, actual
-- =====================================================================
DECLARE @RunId INT = (SELECT MAX(runId) FROM dbo.reconciliation_runs WHERE status = 'Exceptions');

SELECT e.exceptionType,
       a.accountNumber,
       t.referenceNo,
       e.expectedValue,
       e.actualValue
FROM dbo.reconciliation_exceptions e
LEFT JOIN dbo.accounts a ON a.accountId = e.accountId
LEFT JOIN dbo.transfers t ON t.transferId = e.transferId
WHERE e.runId = @RunId
ORDER BY e.exceptionId;
GO

-- =====================================================================
-- Q-R16  Balance of an account as of a date                      (FR-29)
-- Used by : Account History screen (/AccountHistory)
-- Params  : @AccountNumber, @AsOf
-- Returns : accountNumber, asOfDate, balanceAsOf
-- =====================================================================
DECLARE @AccountNumber CHAR(12) = '100000000002',
        @AsOf DATE = CONVERT(date, SYSUTCDATETIME());

SELECT a.accountNumber,
       @AsOf AS asOfDate,
       COALESCE(lastEntry.balanceAfter, CAST(0 AS DECIMAL(18,2))) AS balanceAsOf
FROM dbo.accounts a
OUTER APPLY (
    SELECT TOP(1) l.balanceAfter
    FROM dbo.ledger_entries l
    WHERE l.accountId = a.accountId
      AND l.postedAt < DATEADD(day, 1, @AsOf)
    ORDER BY l.postedAt DESC, l.entryId DESC
) lastEntry
WHERE a.accountNumber = @AccountNumber;
GO

-- =====================================================================
-- Q-R17  Statement of an account (opening, entries, closing)     (FR-29)
-- Used by : Account History / Statement (/AccountHistory)
-- Params  : @AccountNumber, @From, @To
-- Returns : RS1 = opening/closing summary; RS2 = entries in posting order
-- =====================================================================
DECLARE @AccountNumber CHAR(12) = '100000000002',
        @From DATE = DATEADD(day, -30, CONVERT(date, SYSUTCDATETIME())),
        @To DATE = CONVERT(date, SYSUTCDATETIME());

SELECT a.accountNumber,
       @From AS fromDate,
       @To AS toDate,
       COALESCE(op.balanceAfter, CAST(0 AS DECIMAL(18,2))) AS openingBalance,
       COALESCE(cl.balanceAfter, CAST(0 AS DECIMAL(18,2))) AS closingBalance
FROM dbo.accounts a
OUTER APPLY (
    SELECT TOP(1) l.balanceAfter
    FROM dbo.ledger_entries l
    WHERE l.accountId = a.accountId AND l.postedAt < @From
    ORDER BY l.postedAt DESC, l.entryId DESC
) op
OUTER APPLY (
    SELECT TOP(1) l.balanceAfter
    FROM dbo.ledger_entries l
    WHERE l.accountId = a.accountId AND l.postedAt < DATEADD(day, 1, @To)
    ORDER BY l.postedAt DESC, l.entryId DESC
) cl
WHERE a.accountNumber = @AccountNumber;

SELECT e.postedAt,
       t.referenceNo,
       t.description,
       e.entryType,
       CASE e.entryType WHEN 'Credit' THEN e.amount ELSE -e.amount END AS signedAmount,
       e.balanceAfter
FROM dbo.ledger_entries e
JOIN dbo.accounts a ON a.accountId = e.accountId
JOIN dbo.transfers t ON t.transferId = e.transferId
WHERE a.accountNumber = @AccountNumber
  AND e.postedAt >= @From
  AND e.postedAt < DATEADD(day, 1, @To)
ORDER BY e.postedAt, e.entryId;
GO
