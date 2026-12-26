-- =====================================================================
-- Transactra Phase 2: Reconciliation, History & Audit (#35)
-- Requirements: FR-26, FR-28, FR-29
-- Objects:
--   * dbo.vw_AuditSearch
--   * dbo.usp_RunReconciliation
--   * dbo.usp_GetBalanceAsOf
--   * dbo.usp_GetStatement
-- =====================================================================
USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

-- =====================================================================
-- 1. Audit Search View (private projection for usp_SearchAudit)
-- =====================================================================
CREATE OR ALTER VIEW dbo.vw_AuditSearch
AS
SELECT l.auditId,
       l.occurredAt,
       l.performedBy,
       COALESCE(u.displayName, N'System') AS actorName,
       l.actionType,
       l.entityType,
       l.entityId,
       l.outcome,
       l.details
FROM dbo.audit_logs l
LEFT JOIN dbo.users u ON u.userId = l.performedBy;
GO

REVOKE SELECT ON dbo.vw_AuditSearch FROM app_web;
GO

-- =====================================================================
-- 2. Run Reconciliation on a single consistent SNAPSHOT
-- =====================================================================
CREATE OR ALTER PROCEDURE dbo.usp_RunReconciliation
    @ActorUserId INT,
    @RunId       INT = NULL OUTPUT,
    @ResultCode  VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @RunId = NULL;
    SET @ResultCode = 'UNEXPECTED_ERROR';

    IF NOT EXISTS (
        SELECT 1 FROM dbo.users u
        JOIN dbo.user_roles ur ON ur.userId = u.userId
        JOIN dbo.roles r ON r.roleId = ur.roleId
        WHERE u.userId = @ActorUserId AND u.status = 'Active' AND r.name = 'Administrator'
    )
    BEGIN
        SET @ResultCode = 'FORBIDDEN';
        RETURN;
    END;

    DECLARE @prevIso INT = (SELECT transaction_isolation_level FROM sys.dm_exec_sessions WHERE session_id = @@SPID);
    DECLARE @ownTran BIT = IIF(@@TRANCOUNT = 0, 1, 0);

    BEGIN TRY
        IF @ownTran = 1
        BEGIN
            SET TRANSACTION ISOLATION LEVEL SNAPSHOT;
            BEGIN TRANSACTION;
        END;

        -- Only one active reconciliation run at a time
        DECLARE @lock INT;
        EXEC @lock = sys.sp_getapplock @Resource = 'Transactra.Reconciliation.Run',
                                       @LockMode = 'Exclusive',
                                       @LockOwner = 'Transaction',
                                       @LockTimeout = 0;
        IF @lock < 0
        BEGIN
            IF @ownTran = 1
            BEGIN
                ROLLBACK TRANSACTION;
                SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
            END;
            SET @ResultCode = 'ALREADY_RUNNING';
            RETURN;
        END;

        DECLARE @StartedAt DATETIME2(0) = SYSUTCDATETIME();
        DECLARE @Diff TABLE (
            exceptionType VARCHAR(20) NOT NULL,
            accountId     INT NULL,
            transferId    BIGINT NULL,
            expectedValue DECIMAL(18,2) NULL,
            actualValue   DECIMAL(18,2) NULL
        );

        -- Q-R11: Stored balance vs ledger net per account
        INSERT @Diff(exceptionType, accountId, transferId, expectedValue, actualValue)
        SELECT 'BalanceMismatch', a.accountId, NULL, COALESCE(l.netBalance, 0), a.balance
        FROM dbo.accounts a
        OUTER APPLY (
            SELECT SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END) AS netBalance
            FROM dbo.ledger_entries
            WHERE accountId = a.accountId
        ) l
        WHERE a.balance <> COALESCE(l.netBalance, 0);

        -- Q-R12: Completed/Reversed transfers without exact 1 Debit + 1 Credit
        INSERT @Diff(exceptionType, accountId, transferId, expectedValue, actualValue)
        SELECT 'UnbalancedTransfer', NULL, t.transferId, 2,
               COUNT(CASE WHEN (e.entryType = 'Debit' AND e.accountId = t.sourceAccountId AND e.amount = t.amount)
                            OR (e.entryType = 'Credit' AND e.accountId = t.destinationAccountId AND e.amount = t.amount)
                          THEN 1 END)
        FROM dbo.transfers t
        LEFT JOIN dbo.ledger_entries e ON e.transferId = t.transferId
        WHERE t.status IN ('Completed', 'Reversed')
        GROUP BY t.transferId
        HAVING COUNT(CASE WHEN e.entryType = 'Debit' AND e.accountId = t.sourceAccountId AND e.amount = t.amount THEN 1 END) <> 1
            OR COUNT(CASE WHEN e.entryType = 'Credit' AND e.accountId = t.destinationAccountId AND e.amount = t.amount THEN 1 END) <> 1;

        -- Q-R13a: Ledger rows on Rejected transfers
        INSERT @Diff(exceptionType, accountId, transferId, expectedValue, actualValue)
        SELECT 'EntriesOnRejected', NULL, t.transferId, 0, COUNT(*)
        FROM dbo.transfers t
        JOIN dbo.ledger_entries e ON e.transferId = t.transferId
        WHERE t.status = 'Rejected'
        GROUP BY t.transferId;

        -- Q-R13b: Global debit - credit imbalance
        DECLARE @GlobalNet DECIMAL(18,2) = (
            SELECT COALESCE(SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END), 0)
            FROM dbo.ledger_entries
        );
        IF @GlobalNet <> 0
            INSERT @Diff(exceptionType, accountId, transferId, expectedValue, actualValue)
            VALUES ('GlobalImbalance', NULL, NULL, 0, @GlobalNet);

        DECLARE @AccountsChecked INT = (SELECT COUNT(*) FROM dbo.accounts);
        DECLARE @TransfersChecked INT = (SELECT COUNT(*) FROM dbo.transfers);
        DECLARE @ExceptionsFound INT = (SELECT COUNT(*) FROM @Diff);
        DECLARE @RunStatus VARCHAR(10) = IIF(@ExceptionsFound = 0, 'Pass', 'Exceptions');

        INSERT dbo.reconciliation_runs(runBy, startedAt, finishedAt, status, accountsChecked, transfersChecked, exceptionsFound)
        VALUES (@ActorUserId, @StartedAt, SYSUTCDATETIME(), @RunStatus, @AccountsChecked, @TransfersChecked, @ExceptionsFound);
        SET @RunId = SCOPE_IDENTITY();

        IF @ExceptionsFound > 0
            INSERT dbo.reconciliation_exceptions(runId, exceptionType, accountId, transferId, expectedValue, actualValue)
            SELECT @RunId, exceptionType, accountId, transferId, expectedValue, actualValue
            FROM @Diff;

        DECLARE @AuditJson NVARCHAR(MAX) = (
            SELECT @RunId AS runId, @RunStatus AS status, @AccountsChecked AS accountsChecked,
                   @TransfersChecked AS transfersChecked, @ExceptionsFound AS exceptionsFound
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        );
        EXEC dbo.usp_WriteAudit @ActorUserId, 'ReconciliationRun', 'Reconciliation', @RunId, 'Success', @AuditJson;

        IF @ownTran = 1
        BEGIN
            COMMIT TRANSACTION;
            SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
        END;
        SET @ResultCode = 'OK';
    END TRY
    BEGIN CATCH
        IF @ownTran = 1
        BEGIN
            IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
            SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
        END;
        SET @RunId = NULL;
        SET @ResultCode = 'UNEXPECTED_ERROR';
        THROW;
    END CATCH;
END;
GO

-- =====================================================================
-- 3. Point-in-time Balance As Of Date
-- =====================================================================
CREATE OR ALTER PROCEDURE dbo.usp_GetBalanceAsOf
    @ActorUserId INT,
    @AccountId   INT,
    @AsOf        DATE,
    @Balance     DECIMAL(18,2) = NULL OUTPUT,
    @ResultCode  VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @Balance = NULL;
    SET @ResultCode = 'UNEXPECTED_ERROR';

    -- Authorized for Administrator, OperationsOfficer, ComplianceAnalyst
    IF NOT EXISTS (
        SELECT 1 FROM dbo.users u
        JOIN dbo.user_roles ur ON ur.userId = u.userId
        JOIN dbo.roles r ON r.roleId = ur.roleId
        WHERE u.userId = @ActorUserId AND u.status = 'Active'
          AND r.name IN ('Administrator', 'OperationsOfficer', 'ComplianceAnalyst')
    )
    BEGIN
        SET @ResultCode = 'FORBIDDEN';
        RETURN;
    END;

    IF NOT EXISTS (SELECT 1 FROM dbo.accounts WHERE accountId = @AccountId)
    BEGIN
        SET @ResultCode = 'NOT_FOUND';
        RETURN;
    END;

    DECLARE @EndExclusive DATETIME2(3) = DATEADD(day, 1, CAST(@AsOf AS DATETIME2(3)));

    SELECT @Balance = COALESCE((
        SELECT TOP(1) l.balanceAfter
        FROM dbo.ledger_entries l
        WHERE l.accountId = @AccountId
          AND l.postedAt < @EndExclusive
        ORDER BY l.postedAt DESC, l.entryId DESC
    ), CAST(0 AS DECIMAL(18,2)));

    SET @ResultCode = 'OK';
END;
GO

-- =====================================================================
-- 4. Account Statement (RS1: opening/closing, RS2: entries)
-- =====================================================================
CREATE OR ALTER PROCEDURE dbo.usp_GetStatement
    @ActorUserId INT,
    @AccountId   INT,
    @From        DATE,
    @To          DATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (
        SELECT 1 FROM dbo.users u
        JOIN dbo.user_roles ur ON ur.userId = u.userId
        JOIN dbo.roles r ON r.roleId = ur.roleId
        WHERE u.userId = @ActorUserId AND u.status = 'Active'
          AND r.name IN ('Administrator', 'OperationsOfficer', 'ComplianceAnalyst')
    )
        THROW 51400, 'Forbidden.', 1;

    DECLARE @FromStart DATETIME2(3) = CAST(@From AS DATETIME2(3));
    DECLARE @ToEndExclusive DATETIME2(3) = DATEADD(day, 1, CAST(@To AS DATETIME2(3)));

    SELECT a.accountNumber,
           a.accountType,
           @From AS fromDate,
           @To AS toDate,
           COALESCE(op.balanceAfter, CAST(0 AS DECIMAL(18,2))) AS openingBalance,
           COALESCE(cl.balanceAfter, CAST(0 AS DECIMAL(18,2))) AS closingBalance
    FROM dbo.accounts a
    OUTER APPLY (
        SELECT TOP(1) l.balanceAfter
        FROM dbo.ledger_entries l
        WHERE l.accountId = a.accountId AND l.postedAt < @FromStart
        ORDER BY l.postedAt DESC, l.entryId DESC
    ) op
    OUTER APPLY (
        SELECT TOP(1) l.balanceAfter
        FROM dbo.ledger_entries l
        WHERE l.accountId = a.accountId AND l.postedAt < @ToEndExclusive
        ORDER BY l.postedAt DESC, l.entryId DESC
    ) cl
    WHERE a.accountId = @AccountId;

    SELECT e.postedAt,
           t.referenceNo,
           COALESCE(t.description, N'') AS description,
           e.entryType,
           CASE e.entryType WHEN 'Credit' THEN e.amount ELSE -e.amount END AS signedAmount,
           e.balanceAfter
    FROM dbo.ledger_entries e
    JOIN dbo.transfers t ON t.transferId = e.transferId
    WHERE e.accountId = @AccountId
      AND e.postedAt >= @FromStart
      AND e.postedAt < @ToEndExclusive
    ORDER BY e.postedAt, e.entryId;
END;
GO

-- Read queries used by the MVC repository under app_web.
CREATE OR ALTER PROCEDURE dbo.usp_GetDashboardTotals
    @Today DATE
AS
BEGIN
    SET NOCOUNT ON;

    SELECT (SELECT COUNT(*) FROM dbo.transfers
            WHERE completedAt >= @Today AND completedAt < DATEADD(day, 1, @Today)
              AND status IN ('Completed', 'Reversed')) AS transfersToday,
           (SELECT COALESCE(SUM(amount), CAST(0 AS DECIMAL(18,2))) FROM dbo.transfers
            WHERE completedAt >= @Today AND completedAt < DATEADD(day, 1, @Today)
              AND status IN ('Completed', 'Reversed')) AS valueToday,
           (SELECT COUNT(*) FROM dbo.kyc_applications
            WHERE status IN ('Submitted', 'UnderReview')) AS waiting,
           (SELECT COUNT(*) FROM dbo.alerts WHERE status = 'New') AS newAlerts,
           (SELECT COUNT(*) FROM dbo.compliance_cases
            WHERE status NOT IN ('Cleared', 'Closed')) AS openCases,
           (SELECT TOP(1) status FROM dbo.vw_LatestReconciliation) AS lastRecon;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_CountCompletedInternalTransfers
    @From DATE,
    @To DATE
AS
BEGIN
    SET NOCOUNT ON;

    SELECT COUNT(*) FROM dbo.transfers
    WHERE transferType = 'Internal' AND status = 'Completed'
      AND completedAt >= @From AND completedAt < DATEADD(day, 1, @To);
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ListReconciliationRuns
AS
BEGIN
    SET NOCOUNT ON;

    SELECT r.runId, r.startedAt, u.displayName, r.status, r.accountsChecked, r.transfersChecked, r.exceptionsFound
    FROM dbo.reconciliation_runs r
    JOIN dbo.users u ON u.userId = r.runBy
    ORDER BY r.startedAt DESC, r.runId DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_GetReconciliationRun
    @RunId INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT r.runId, r.startedAt, u.displayName, r.status, r.accountsChecked, r.transfersChecked, r.exceptionsFound
    FROM dbo.reconciliation_runs r
    JOIN dbo.users u ON u.userId = r.runBy
    WHERE r.runId = @RunId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ListReconciliationExceptions
    @RunId INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT e.exceptionType, a.accountNumber, t.referenceNo, e.expectedValue, e.actualValue
    FROM dbo.reconciliation_exceptions e
    LEFT JOIN dbo.accounts a ON a.accountId = e.accountId
    LEFT JOIN dbo.transfers t ON t.transferId = e.transferId
    WHERE e.runId = @RunId
    ORDER BY e.exceptionId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ListOversightAccounts
AS
BEGIN
    SET NOCOUNT ON;

    SELECT accountNumber FROM dbo.accounts ORDER BY accountId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_FindOversightAccount
    @Number CHAR(12)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT accountId FROM dbo.accounts WHERE accountNumber = @Number;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_SearchAudit
    @ActorUserId INT,
    @From DATE,
    @To DATE,
    @Actor NVARCHAR(100),
    @Entity VARCHAR(30),
    @Action VARCHAR(40),
    @Outcome VARCHAR(7)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT occurredAt, actorName, actionType, entityType, COALESCE(entityId, ''), outcome, COALESCE(details, '')
    FROM dbo.vw_AuditSearch audit
    WHERE EXISTS (
        SELECT 1 FROM dbo.users u
        JOIN dbo.user_roles ur ON ur.userId = u.userId
        JOIN dbo.roles r ON r.roleId = ur.roleId
        WHERE u.userId = @ActorUserId AND u.status = 'Active'
          AND (r.name = 'Administrator' OR (r.name = 'ComplianceAnalyst' AND audit.entityType = 'Case'))
    )
      AND (@From IS NULL OR occurredAt >= @From)
      AND (@To IS NULL OR occurredAt < DATEADD(day, 1, @To))
      AND (@Actor IS NULL OR actorName = @Actor)
      AND (@Entity IS NULL OR entityType = @Entity)
      AND (@Action IS NULL OR actionType = @Action)
      AND (@Outcome IS NULL OR outcome = @Outcome)
    ORDER BY occurredAt DESC, auditId DESC;
END;
GO
