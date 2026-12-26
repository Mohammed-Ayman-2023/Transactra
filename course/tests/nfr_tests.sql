-- =====================================================================
-- tests/sql/nfr_tests.sql   (Mohammed, issue #41)
-- SQL evidence for NFR-01, NFR-02, NFR-04, NFR-05, NFR-06, NFR-07, NFR-08.
-- Run as db_owner on a database built with build_database.sql.
-- Every change is rolled back or removed; the database is left unchanged.
-- Each line prints PASS or FAIL; the last line prints the failure count.
-- =====================================================================
USE Transactra;
GO
SET NOCOUNT ON;
IF OBJECT_ID('tempdb..#r') IS NOT NULL DROP TABLE #r;
CREATE TABLE #r (id INT IDENTITY PRIMARY KEY, nfr VARCHAR(8), test NVARCHAR(150), passed BIT, detail NVARCHAR(300));
GO
-- ---------------------------------------------------------------------
-- NFR-04 Reliability and idempotency (stress version of #23)
-- ---------------------------------------------------------------------
SET XACT_ABORT ON;
-- Results are staged in a table variable: unlike #r, it keeps its rows when the test transaction is rolled back.
DECLARE @res TABLE (nfr VARCHAR(8), test NVARCHAR(150), passed BIT, detail NVARCHAR(300));
BEGIN TRAN;
DECLARE @key UNIQUEIDENTIFIER = NEWID(), @ref VARCHAR(20), @bal DECIMAL(18,2), @code VARCHAR(30), @i INT = 0,
        @t0 INT = (SELECT COUNT(*) FROM dbo.transfers), @l0 INT = (SELECT COUNT(*) FROM dbo.ledger_entries);
WHILE @i < 100
BEGIN
    EXEC dbo.usp_TransferFunds 9, 2, '100000000012', 75.00, N'NFR-04 replay', @key, @ref OUTPUT, @bal OUTPUT, @code OUTPUT;
    SET @i += 1;
END;
INSERT @res SELECT 'NFR-04', N'100 calls with one key -> exactly 1 transfer and 2 ledger rows',
    IIF((SELECT COUNT(*) FROM dbo.transfers) - @t0 = 1 AND (SELECT COUNT(*) FROM dbo.ledger_entries) - @l0 = 2, 1, 0),
    CONCAT(N'new transfers=', (SELECT COUNT(*) FROM dbo.transfers) - @t0, N', new ledger rows=', (SELECT COUNT(*) FROM dbo.ledger_entries) - @l0, N', last code=', @code);
DECLARE @balBefore DECIMAL(18,2) = (SELECT balance FROM dbo.accounts WHERE accountId = 2);
EXEC dbo.usp_TransferFunds 9, 2, '100000000012', 999.00, N'NFR-04 replay', @key, @ref OUTPUT, @bal OUTPUT, @code OUTPUT;
INSERT @res SELECT 'NFR-04', N'Same key, different amount -> IDEMPOTENCY_CONFLICT and nothing changes',
    IIF(@code = 'IDEMPOTENCY_CONFLICT' AND (SELECT balance FROM dbo.accounts WHERE accountId = 2) = @balBefore
        AND (SELECT COUNT(*) FROM dbo.transfers) - @t0 = 1, 1, 0), CONCAT(N'code=', @code);
ROLLBACK;
INSERT #r(nfr, test, passed, detail) SELECT nfr, test, passed, detail FROM @res;
GO
-- ---------------------------------------------------------------------
-- NFR-01 Transactional integrity, NFR-02 ledger consistency (invariants)
-- ---------------------------------------------------------------------
INSERT #r SELECT 'NFR-01', N'Every completed/reversed transfer has exactly one Debit and one Credit of its amount',
    IIF(NOT EXISTS (SELECT 1 FROM dbo.transfers t
        WHERE t.status <> 'Rejected' AND (
              (SELECT COUNT(*) FROM dbo.ledger_entries l WHERE l.transferId = t.transferId AND l.entryType = 'Debit'  AND l.amount = t.amount) <> 1
           OR (SELECT COUNT(*) FROM dbo.ledger_entries l WHERE l.transferId = t.transferId AND l.entryType = 'Credit' AND l.amount = t.amount) <> 1)), 1, 0), N'';
INSERT #r SELECT 'NFR-01', N'No rejected transfer has ledger rows',
    IIF(NOT EXISTS (SELECT 1 FROM dbo.transfers t JOIN dbo.ledger_entries l ON l.transferId = t.transferId WHERE t.status = 'Rejected'), 1, 0), N'';
INSERT #r SELECT 'NFR-01', N'Fault injection: an error inside a transfer transaction leaves no partial rows',
    0, N'filled below';
GO
-- fault injection: force a failure after usp_TransferFunds has written, inside one outer transaction
DECLARE @t0 INT = (SELECT COUNT(*) FROM dbo.transfers), @b0 DECIMAL(18,2) = (SELECT balance FROM dbo.accounts WHERE accountId = 2);
BEGIN TRY
    SET XACT_ABORT ON;
    BEGIN TRAN;
    DECLARE @key UNIQUEIDENTIFIER = NEWID(), @ref VARCHAR(20), @bal DECIMAL(18,2), @code VARCHAR(30);
    EXEC dbo.usp_TransferFunds 9, 2, '100000000012', 50.00, N'NFR-01 fault', @key, @ref OUTPUT, @bal OUTPUT, @code OUTPUT;
    THROW 52000, 'Injected failure after posting', 1;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;
END CATCH;
UPDATE #r SET passed = IIF((SELECT COUNT(*) FROM dbo.transfers) = @t0 AND (SELECT balance FROM dbo.accounts WHERE accountId = 2) = @b0, 1, 0),
              detail = N'transfer count and balance unchanged after the injected error'
 WHERE test LIKE N'Fault injection%';
GO
INSERT #r SELECT 'NFR-02', N'Stored balance = sum of ledger for every account',
    IIF(NOT EXISTS (SELECT 1 FROM dbo.accounts a
        OUTER APPLY (SELECT SUM(IIF(entryType = 'Credit', amount, -amount)) s FROM dbo.ledger_entries WHERE accountId = a.accountId) l
        WHERE a.balance <> ISNULL(l.s, 0)), 1, 0), N'';
INSERT #r SELECT 'NFR-02', N'All balances sum to zero (closed system)', IIF((SELECT SUM(balance) FROM dbo.accounts) = 0, 1, 0),
    CONCAT(N'sum=', (SELECT SUM(balance) FROM dbo.accounts));
INSERT #r SELECT 'NFR-02', N'Latest balanceAfter of every account equals its stored balance',
    IIF(NOT EXISTS (SELECT 1 FROM dbo.accounts a CROSS APPLY (SELECT TOP 1 balanceAfter FROM dbo.ledger_entries
        WHERE accountId = a.accountId ORDER BY postedAt DESC, entryId DESC) l WHERE l.balanceAfter <> a.balance), 1, 0), N'';
GO
-- ---------------------------------------------------------------------
-- NFR-05 Security
-- ---------------------------------------------------------------------
INSERT #r SELECT 'NFR-05', N'No plain passwords: every passwordHash is an ASP.NET Identity v3 hash',
    IIF(NOT EXISTS (SELECT 1 FROM dbo.users WHERE passwordHash NOT LIKE 'AQAAAA%' OR LEN(passwordHash) < 60), 1, 0),
    CONCAT(N'non-hash rows=', (SELECT COUNT(*) FROM dbo.users WHERE passwordHash NOT LIKE 'AQAAAA%' OR LEN(passwordHash) < 60));
GO
-- least-privilege web role (app_web): direct writes to protected tables are denied (error 229)
IF DATABASE_PRINCIPAL_ID('nfr_probe') IS NOT NULL DROP USER nfr_probe;
CREATE USER nfr_probe WITHOUT LOGIN;
ALTER ROLE app_web ADD MEMBER nfr_probe;
GO
SET XACT_ABORT OFF;
DECLARE @denied INT = 0, @tried INT = 0;
EXECUTE AS USER = 'nfr_probe';
BEGIN TRY SET @tried += 1; INSERT dbo.transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, status, rejectionCode, initiatedBy) VALUES ('NFR-PROBE', 'Internal', 2, 3, 1, 'Rejected', 'X', 9); END TRY BEGIN CATCH IF ERROR_NUMBER() = 229 SET @denied += 1; END CATCH;
BEGIN TRY SET @tried += 1; UPDATE dbo.transfers SET description = description WHERE 1 = 0; END TRY BEGIN CATCH IF ERROR_NUMBER() = 229 SET @denied += 1; END CATCH;
BEGIN TRY SET @tried += 1; DELETE dbo.transfers WHERE 1 = 0; END TRY BEGIN CATCH IF ERROR_NUMBER() = 229 SET @denied += 1; END CATCH;
BEGIN TRY SET @tried += 1; INSERT dbo.ledger_entries(transferId, accountId, entryType, amount, balanceAfter) VALUES (1, 2, 'Debit', 1, 0); END TRY BEGIN CATCH IF ERROR_NUMBER() = 229 SET @denied += 1; END CATCH;
BEGIN TRY SET @tried += 1; UPDATE dbo.ledger_entries SET amount = amount WHERE 1 = 0; END TRY BEGIN CATCH IF ERROR_NUMBER() = 229 SET @denied += 1; END CATCH;
BEGIN TRY SET @tried += 1; DELETE dbo.ledger_entries WHERE 1 = 0; END TRY BEGIN CATCH IF ERROR_NUMBER() = 229 SET @denied += 1; END CATCH;
BEGIN TRY SET @tried += 1; INSERT dbo.audit_logs(actionType, entityType, outcome) VALUES ('Probe', 'Probe', 'Success'); END TRY BEGIN CATCH IF ERROR_NUMBER() = 229 SET @denied += 1; END CATCH;
BEGIN TRY SET @tried += 1; UPDATE dbo.audit_logs SET details = details WHERE 1 = 0; END TRY BEGIN CATCH IF ERROR_NUMBER() = 229 SET @denied += 1; END CATCH;
BEGIN TRY SET @tried += 1; DELETE dbo.audit_logs WHERE 1 = 0; END TRY BEGIN CATCH IF ERROR_NUMBER() = 229 SET @denied += 1; END CATCH;
BEGIN TRY SET @tried += 1; UPDATE dbo.accounts SET balance = balance + 1000000 WHERE 1 = 0; END TRY BEGIN CATCH IF ERROR_NUMBER() = 229 SET @denied += 1; END CATCH;
REVERT;
INSERT #r SELECT 'NFR-05', N'app_web cannot INSERT/UPDATE/DELETE transfers, ledger_entries, audit_logs, accounts',
    IIF(@denied = @tried, 1, 0), CONCAT(@denied, N' of ', @tried, N' direct writes denied (error 229)');
GO
DROP USER nfr_probe;
GO
-- ---------------------------------------------------------------------
-- NFR-06 Authorization: a procedure called with the wrong actor is denied and the denial is audited
-- ---------------------------------------------------------------------
SET XACT_ABORT ON;
DECLARE @res TABLE (nfr VARCHAR(8), test NVARCHAR(150), passed BIT, detail NVARCHAR(300));
BEGIN TRAN;
DECLARE @key UNIQUEIDENTIFIER = NEWID(), @ref VARCHAR(20), @bal DECIMAL(18,2), @code VARCHAR(30),
        @a0 BIGINT = (SELECT ISNULL(MAX(auditId), 0) FROM dbo.audit_logs), @t0 INT = (SELECT COUNT(*) FROM dbo.transfers);
EXEC dbo.usp_TransferFunds 10, 2, '100000000012', 10.00, N'NFR-06 wrong actor', @key, @ref OUTPUT, @bal OUTPUT, @code OUTPUT;   -- account 2 belongs to user 9
INSERT @res SELECT 'NFR-06', N'Wrong @ActorUserId on usp_TransferFunds -> NOT_ACCOUNT_OWNER, no transfer, balance not revealed',
    IIF(@code = 'NOT_ACCOUNT_OWNER' AND (SELECT COUNT(*) FROM dbo.transfers) = @t0 AND @bal IS NULL, 1, 0), CONCAT(N'code=', @code);
INSERT @res SELECT 'NFR-06', N'The denial is audited (outcome Denied, actor 10)',
    IIF(EXISTS (SELECT 1 FROM dbo.audit_logs WHERE auditId > @a0 AND performedBy = 10 AND outcome = 'Denied' AND actionType = 'TransferRejected'), 1, 0), N'';
ROLLBACK;
INSERT #r(nfr, test, passed, detail) SELECT nfr, test, passed, detail FROM @res;
GO
-- ---------------------------------------------------------------------
-- NFR-07 Privacy
-- ---------------------------------------------------------------------
INSERT #r SELECT 'NFR-07', N'No varbinary/image columns (no uploaded files stored)',
    IIF(NOT EXISTS (SELECT 1 FROM INFORMATION_SCHEMA.COLUMNS WHERE DATA_TYPE IN ('varbinary', 'image')), 1, 0), N'';
INSERT #r SELECT 'NFR-07', N'Counterparty names are masked by dbo.fn_MaskName',
    IIF(dbo.fn_MaskName(N'Omar Khaled Fathy') <> N'Omar Khaled Fathy', 1, 0), CONCAT(N'Omar Khaled Fathy -> ', dbo.fn_MaskName(N'Omar Khaled Fathy'));
INSERT #r SELECT 'NFR-07', N'All emails are synthetic (@transactra.local or @example.*)',
    IIF(NOT EXISTS (SELECT 1 FROM dbo.users WHERE email NOT LIKE '%@transactra.local' AND email NOT LIKE '%@example.%'), 1, 0),
    CONCAT(N'other domains=', (SELECT COUNT(*) FROM dbo.users WHERE email NOT LIKE '%@transactra.local' AND email NOT LIKE '%@example.%'));
GO
-- ---------------------------------------------------------------------
-- NFR-08 Auditability
-- ---------------------------------------------------------------------
SET XACT_ABORT ON;
DECLARE @res TABLE (nfr VARCHAR(8), test NVARCHAR(150), passed BIT, detail NVARCHAR(300));
BEGIN TRAN;
DECLARE @key UNIQUEIDENTIFIER = NEWID(), @ref VARCHAR(20), @bal DECIMAL(18,2), @code VARCHAR(30), @rev VARCHAR(20);
EXEC dbo.usp_TransferFunds 9, 2, '100000000012', 20.00, N'NFR-08 audit', @key, @ref OUTPUT, @bal OUTPUT, @code OUTPUT;
INSERT @res SELECT 'NFR-08', N'A completed transfer writes exactly one complete audit row',
    IIF((SELECT COUNT(*) FROM dbo.audit_logs WHERE entityId = @ref AND actionType = 'TransferCompleted'
         AND performedBy = 9 AND outcome = 'Success' AND occurredAt IS NOT NULL) = 1, 1, 0), CONCAT(N'ref=', @ref);
EXEC dbo.usp_ReverseTransfer 1, @ref, N'NFR-08 reversal evidence', @rev OUTPUT, @code OUTPUT;
INSERT @res SELECT 'NFR-08', N'A reversal writes exactly one audit row with JSON details',
    IIF((SELECT COUNT(*) FROM dbo.audit_logs WHERE entityId = @ref AND actionType = 'TransferReversed' AND ISJSON(details) = 1) = 1, 1, 0), CONCAT(N'code=', @code);
IF @@TRANCOUNT > 0 ROLLBACK;
INSERT #r(nfr, test, passed, detail) SELECT nfr, test, passed, detail FROM @res;
GO
SET XACT_ABORT OFF;
DECLARE @u INT = 0, @d INT = 0, @lu INT = 0;
BEGIN TRY UPDATE dbo.audit_logs SET details = details WHERE auditId = (SELECT MIN(auditId) FROM dbo.audit_logs); END TRY BEGIN CATCH IF ERROR_NUMBER() = 51000 SET @u = 1; END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;
BEGIN TRY DELETE dbo.audit_logs WHERE auditId = (SELECT MIN(auditId) FROM dbo.audit_logs); END TRY BEGIN CATCH IF ERROR_NUMBER() = 51000 SET @d = 1; END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;
BEGIN TRY UPDATE dbo.ledger_entries SET amount = amount WHERE entryId = (SELECT MIN(entryId) FROM dbo.ledger_entries); END TRY BEGIN CATCH IF ERROR_NUMBER() = 51000 SET @lu = 1; END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;
INSERT #r SELECT 'NFR-08', N'UPDATE and DELETE on audit_logs fail even as db_owner (trigger)', IIF(@u = 1 AND @d = 1, 1, 0), N'';
INSERT #r SELECT 'NFR-08', N'UPDATE on ledger_entries fails even as db_owner (trigger)', IIF(@lu = 1, 1, 0), N'';
GO
-- ---------------------------------------------------------------------
SELECT id, nfr, IIF(passed = 1, 'PASS', 'FAIL') AS result, test, detail FROM #r ORDER BY id;
DECLARE @f INT = (SELECT COUNT(*) FROM #r WHERE passed = 0), @n INT = (SELECT COUNT(*) FROM #r);
PRINT CONCAT('NFR SQL tests: ', @n - @f, ' passed, ', @f, ' failed');
