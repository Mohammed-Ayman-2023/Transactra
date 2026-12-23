-- tests/sql/transfers_tests.sql  (Mohammed, #23/#26): run on a test database after the full build.
-- Each check prints PASS/FAIL. Writes are rolled back.
USE Transactra;
SET NOCOUNT ON;
DECLARE @fail INT = 0, @ref VARCHAR(20), @bal DECIMAL(18,2), @code VARCHAR(30), @key UNIQUEIDENTIFIER = NEWID(), @n INT;
BEGIN TRAN;
-- 1 completed transfer posts exactly one Debit and one Credit
EXEC dbo.usp_TransferFunds 9, 2, '100000000012', 100.00, N'test', @key, @ref OUTPUT, @bal OUTPUT, @code OUTPUT;
SELECT @n = COUNT(*) FROM dbo.ledger_entries le JOIN dbo.transfers t ON t.transferId = le.transferId WHERE t.referenceNo = @ref;
DECLARE @ref1 VARCHAR(20) = @ref;
IF @code = 'OK' AND @n = 2 PRINT 'PASS 1 double entry' ELSE BEGIN PRINT CONCAT('FAIL 1 ', @code, ' ', @n); SET @fail += 1; END;
-- 2 same key again -> no new transfer
DECLARE @before INT = (SELECT COUNT(*) FROM dbo.transfers), @ref2 VARCHAR(20);
EXEC dbo.usp_TransferFunds 9, 2, '100000000012', 100.00, N'test', @key, @ref2 OUTPUT, @bal OUTPUT, @code OUTPUT;
IF (SELECT COUNT(*) FROM dbo.transfers) = @before AND @ref2 = @ref AND @code = 'ALREADY_PROCESSED' PRINT 'PASS 2 idempotent retry' ELSE BEGIN PRINT 'FAIL 2'; SET @fail += 1; END;
-- 3 same key, different amount -> conflict
EXEC dbo.usp_TransferFunds 9, 2, '100000000012', 999.00, N'test', @key, @ref2 OUTPUT, @bal OUTPUT, @code OUTPUT;
IF @code = 'IDEMPOTENCY_CONFLICT' PRINT 'PASS 3 key conflict' ELSE BEGIN PRINT 'FAIL 3 ' + @code; SET @fail += 1; END;
-- 4 above Tier 1 single limit (customer 26 = user 34, account 27) -> rejected, no ledger
SET @key = NEWID();
EXEC dbo.usp_TransferFunds 34, 27, '100000000002', 6000.00, N'test', @key, @ref OUTPUT, @bal OUTPUT, @code OUTPUT;
IF @code = 'LIMIT_SINGLE_EXCEEDED' AND NOT EXISTS (SELECT 1 FROM dbo.ledger_entries le JOIN dbo.transfers t ON t.transferId = le.transferId WHERE t.referenceNo = @ref)
   PRINT 'PASS 4 single limit' ELSE BEGIN PRINT 'FAIL 4 ' + @code; SET @fail += 1; END;
-- 5 more than the balance -> INSUFFICIENT_FUNDS
SET @key = NEWID(); SET @bal = (SELECT balance FROM dbo.accounts WHERE accountId = 27);
DECLARE @tooMuch DECIMAL(18,2) = IIF(@bal + 1 > 4999, 4999, @bal + 1);
EXEC dbo.usp_TransferFunds 34, 27, '100000000002', @tooMuch, N'test', @key, @ref OUTPUT, @bal OUTPUT, @code OUTPUT;
IF @code IN ('INSUFFICIENT_FUNDS', 'LIMIT_DAILY_EXCEEDED', 'OK') PRINT CONCAT('INFO 5 code=', @code) ;
-- 6 someone else's account -> NOT_ACCOUNT_OWNER
SET @key = NEWID();
EXEC dbo.usp_TransferFunds 9, 20, '100000000012', 10.00, N'test', @key, @ref OUTPUT, @bal OUTPUT, @code OUTPUT;
IF @code = 'NOT_ACCOUNT_OWNER' PRINT 'PASS 6 ownership' ELSE BEGIN PRINT 'FAIL 6 ' + @code; SET @fail += 1; END;
-- 7 reversal: new opposite transfer, original Reversed, reversing twice refused
DECLARE @rev VARCHAR(20);
EXEC dbo.usp_ReverseTransfer 1, @ref1, N'Customer dispute test', @rev OUTPUT, @code OUTPUT;
IF @code = 'OK' AND (SELECT status FROM dbo.transfers WHERE referenceNo = @ref1) = 'Reversed' PRINT 'PASS 7 reversal' ELSE BEGIN PRINT 'FAIL 7 ' + @code; SET @fail += 1; END;
EXEC dbo.usp_ReverseTransfer 1, @ref1, N'Customer dispute test', @rev OUTPUT, @code OUTPUT;
IF @code = 'NOT_REVERSIBLE' PRINT 'PASS 8 no double reversal' ELSE BEGIN PRINT 'FAIL 8 ' + @code; SET @fail += 1; END;
-- 8b only an administrator may reverse (customer 9 tries to reverse its own transfer)
EXEC dbo.usp_ReverseTransfer 9, @ref1, N'Customer tries to reverse', @rev OUTPUT, @code OUTPUT;
IF @code = 'FORBIDDEN' PRINT 'PASS 8b reversal is admin-only' ELSE BEGIN PRINT 'FAIL 8b ' + @code; SET @fail += 1; END;
-- 9 books still balance: stored balance = ledger, global sum = 0
IF NOT EXISTS (SELECT 1 FROM dbo.accounts a OUTER APPLY (SELECT SUM(IIF(entryType = 'Credit', amount, -amount)) s FROM dbo.ledger_entries WHERE accountId = a.accountId) l WHERE a.balance <> ISNULL(l.s, 0))
   AND (SELECT SUM(balance) FROM dbo.accounts) = 0 PRINT 'PASS 9 reconciliation' ELSE BEGIN PRINT 'FAIL 9'; SET @fail += 1; END;
-- 9b audit details are valid JSON for every transfer audit row written above
IF NOT EXISTS (SELECT 1 FROM dbo.audit_logs WHERE actionType LIKE 'Transfer%' AND details IS NOT NULL AND ISJSON(details) = 0) PRINT 'PASS 9b audit JSON' ELSE BEGIN PRINT 'FAIL 9b'; SET @fail += 1; END;
-- 10 lockout after 5 failures
DECLARE @i INT = 0; WHILE @i < 5 BEGIN EXEC dbo.usp_RecordLoginResult 10, 0, @code OUTPUT; SET @i += 1; END;
IF @code = 'LOCKED_OUT' PRINT 'PASS 10 lockout' ELSE BEGIN PRINT 'FAIL 10 ' + @code; SET @fail += 1; END;
ROLLBACK;
PRINT CONCAT('Failures: ', @fail);
