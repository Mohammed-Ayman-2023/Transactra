-- =====================================================================
-- sql/queries/40_transfers_queries.sql   (Mohammed, issue #38)
-- Q-T01..Q-T12: send money, validation, idempotency, locking, double entry,
-- history, receipt, reversal, demo data counts (FR-15..FR-21, FR-30)
-- Sample values follow the seed contract (#1): customer k = user k+8, checking account k+1.
-- Every write is wrapped in BEGIN TRAN ... ROLLBACK.
-- =====================================================================
USE Transactra;
GO
-- Q-T01  My active accounts with available balance ("From" list)     (FR-15)
DECLARE @UserId INT = 9;
SELECT a.accountId, a.accountNumber, a.accountType, a.balance,
       a.balance + ISNULL(ch.overdraftLimit, 0) AS available, c.fullName
FROM dbo.accounts a JOIN dbo.customers c ON c.customerId = a.customerId
LEFT JOIN dbo.checking_accounts ch ON ch.accountId = a.accountId
WHERE c.userId = @UserId AND a.status = 'Active'
ORDER BY a.accountType, a.accountNumber;
GO
-- Q-T02  Look up the recipient by account number, masked name         (FR-15, NFR-07)
DECLARE @Number CHAR(12) = '100000000012';
SELECT a.accountNumber, a.accountType, a.status, dbo.fn_MaskName(c.fullName) AS recipient
FROM dbo.accounts a JOIN dbo.customers c ON c.customerId = a.customerId
WHERE a.accountNumber = @Number;
GO
-- Q-T03  Validation data in one row                                   (FR-16)
DECLARE @From INT = 2, @To INT = 20;
SELECT fa.status AS fromStatus, fa.balance, ISNULL(ch.overdraftLimit, 0) AS overdraft, ta.status AS toStatus,
       t.name AS tier, t.maxSingleTransfer, t.dailyTransferLimit,
       (SELECT ISNULL(SUM(amount), 0) FROM dbo.transfers WHERE sourceAccountId = @From AND status = 'Completed'
          AND requestedAt >= CAST(SYSDATETIME() AS DATE)) AS sentToday,
       (SELECT COUNT(*) FROM dbo.transfers WHERE sourceAccountId = @From AND status = 'Completed'
          AND requestedAt >= DATEFROMPARTS(YEAR(SYSDATETIME()), MONTH(SYSDATETIME()), 1)) AS withdrawalsThisMonth,
       w.maxBalance AS recipientWalletMax
FROM dbo.accounts fa JOIN dbo.customers c ON c.customerId = fa.customerId JOIN dbo.kyc_tiers t ON t.tierId = c.tierId
LEFT JOIN dbo.checking_accounts ch ON ch.accountId = fa.accountId
JOIN dbo.accounts ta ON ta.accountId = @To LEFT JOIN dbo.wallet_accounts w ON w.accountId = ta.accountId
WHERE fa.accountId = @From;
GO
-- Q-T04  Idempotency check: has this user already used this key?     (FR-19)
DECLARE @UserId INT = 10;
DECLARE @Key UNIQUEIDENTIFIER = (SELECT TOP 1 idempotencyKey FROM dbo.idempotency_records WHERE userId = @UserId ORDER BY createdAt);
SELECT i.resultStatus, i.resultCode, t.referenceNo, i.createdAt, i.expiresAt
FROM dbo.idempotency_records i LEFT JOIN dbo.transfers t ON t.transferId = i.transferId
WHERE i.userId = @UserId AND i.idempotencyKey = @Key;
GO
-- Q-T05  Lock both accounts in accountId order                        (FR-17, NFR-03)
DECLARE @A INT = 20, @B INT = 2;
BEGIN TRAN;
    SELECT accountId, accountNumber, balance FROM dbo.accounts WITH (UPDLOCK, ROWLOCK)
    WHERE accountId IN (@A, @B) ORDER BY accountId;
ROLLBACK;
GO
-- Q-T06  Completed transfer: transfer + 2 balances + Debit/Credit + idempotency   (FR-17, FR-18, FR-19)
DECLARE @UserId INT = 9, @From INT = 2, @To INT = 20, @Amount DECIMAL(18,2) = 250.00;
BEGIN TRAN;
    INSERT dbo.transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description, status, initiatedBy, completedAt)
    VALUES ('TRX-QUERY-DEMO-01', 'Internal', @From, @To, @Amount, N'Query file demo', 'Completed', @UserId, SYSDATETIME());
    DECLARE @Id BIGINT = SCOPE_IDENTITY();
    UPDATE dbo.accounts SET balance = balance - @Amount WHERE accountId = @From;
    UPDATE dbo.accounts SET balance = balance + @Amount WHERE accountId = @To;
    INSERT dbo.ledger_entries(transferId, accountId, entryType, amount, balanceAfter)
    SELECT @Id, @From, 'Debit', @Amount, balance FROM dbo.accounts WHERE accountId = @From
    UNION ALL SELECT @Id, @To, 'Credit', @Amount, balance FROM dbo.accounts WHERE accountId = @To;
    INSERT dbo.idempotency_records(userId, idempotencyKey, operationType, requestHash, resultStatus, resultCode, transferId)
    VALUES (@UserId, NEWID(), 'Internal', HASHBYTES('SHA2_256', N'demo'), 'Completed', 'OK', @Id);
    -- debit = credit for this transfer
    SELECT t.referenceNo, SUM(IIF(le.entryType = 'Debit', le.amount, 0)) AS debit, SUM(IIF(le.entryType = 'Credit', le.amount, 0)) AS credit
    FROM dbo.transfers t JOIN dbo.ledger_entries le ON le.transferId = t.transferId WHERE t.transferId = @Id GROUP BY t.referenceNo;
ROLLBACK;
GO
-- Q-T07  Rejected transfer: stored with a code, no ledger rows       (FR-16)
DECLARE @UserId INT = 34, @From INT = 27, @To INT = 2;     -- customer 26 is Tier 1 (5,000 single limit)
BEGIN TRAN;
    INSERT dbo.transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description, status, rejectionCode, initiatedBy)
    VALUES ('TRX-QUERY-DEMO-02', 'Internal', @From, @To, 7000.00, N'Above Tier 1 single limit', 'Rejected', 'LIMIT_SINGLE_EXCEEDED', @UserId);
    SELECT t.referenceNo, t.status, t.rejectionCode, t.completedAt,
           (SELECT COUNT(*) FROM dbo.ledger_entries le WHERE le.transferId = t.transferId) AS ledgerRows
    FROM dbo.transfers t WHERE t.referenceNo = 'TRX-QUERY-DEMO-02';
ROLLBACK;
GO
-- Q-T08  History of one account (masked counterparty, signed amount, balance after)   (FR-21)
DECLARE @AccountId INT = 12, @FromDate DATE = '2026-11-01', @ToDate DATE = '2026-12-31';
SELECT le.postedAt, t.referenceNo, ISNULL(t.description, t.transferType) AS description,
       ISNULL(dbo.fn_MaskName(oc.fullName), N'Transactra Bank') AS counterparty,
       IIF(le.entryType = 'Debit', -le.amount, le.amount) AS signedAmount, le.balanceAfter, t.status
FROM dbo.ledger_entries le
JOIN dbo.transfers t ON t.transferId = le.transferId
JOIN dbo.accounts oa ON oa.accountId = IIF(le.entryType = 'Debit', t.destinationAccountId, t.sourceAccountId)
LEFT JOIN dbo.customers oc ON oc.customerId = oa.customerId
WHERE le.accountId = @AccountId AND le.postedAt >= @FromDate AND le.postedAt < DATEADD(DAY, 1, @ToDate)
ORDER BY le.postedAt DESC;
GO
-- Q-T09  Receipt by reference, only if the user owns one of the two accounts   (FR-21, NFR-06)
DECLARE @UserId INT = 11, @Ref VARCHAR(20) = 'TRX-SEED-FANIN-1';
SELECT t.referenceNo, t.transferType, t.status, t.amount, t.requestedAt, t.completedAt,
       ISNULL(sc.fullName, N'Transactra Bank') AS fromName, sa.accountNumber AS fromAccount,
       ISNULL(dbo.fn_MaskName(dc.fullName), N'Transactra Bank') AS toName, da.accountNumber AS toAccount
FROM dbo.transfers t
JOIN dbo.accounts sa ON sa.accountId = t.sourceAccountId LEFT JOIN dbo.customers sc ON sc.customerId = sa.customerId
JOIN dbo.accounts da ON da.accountId = t.destinationAccountId LEFT JOIN dbo.customers dc ON dc.customerId = da.customerId
WHERE t.referenceNo = @Ref AND (sc.userId = @UserId OR dc.userId = @UserId);
GO
-- Q-T10  Reversible transfers (Completed, not reversed yet)          (FR-20)
SELECT TOP 20 t.referenceNo, t.completedAt, sc.fullName AS sender, dc.fullName AS recipient, t.amount
FROM dbo.transfers t
JOIN dbo.accounts sa ON sa.accountId = t.sourceAccountId JOIN dbo.customers sc ON sc.customerId = sa.customerId
JOIN dbo.accounts da ON da.accountId = t.destinationAccountId JOIN dbo.customers dc ON dc.customerId = da.customerId
WHERE t.status = 'Completed' AND t.transferType = 'Internal'
  AND NOT EXISTS (SELECT 1 FROM dbo.transfers r WHERE r.reversalOfId = t.transferId)
ORDER BY t.completedAt DESC;
GO
-- Q-T11  Reverse: new opposite Reversal transfer + original set to Reversed   (FR-20)
DECLARE @Ref VARCHAR(20) = 'TRX-SEED-ROUND-1';
BEGIN TRAN;
    DECLARE @Id BIGINT, @Src INT, @Dst INT, @Amt DECIMAL(18,2);
    SELECT @Id = transferId, @Src = sourceAccountId, @Dst = destinationAccountId, @Amt = amount FROM dbo.transfers WHERE referenceNo = @Ref;
    INSERT dbo.transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description, status, initiatedBy, reversalOfId, completedAt)
    VALUES ('REV-QUERY-DEMO-01', 'Reversal', @Dst, @Src, @Amt, N'Reversal demo in query file', 'Completed', 1, @Id, SYSDATETIME());
    DECLARE @NewId BIGINT = SCOPE_IDENTITY();
    UPDATE dbo.transfers SET status = 'Reversed' WHERE transferId = @Id;
    UPDATE dbo.accounts SET balance = balance - @Amt WHERE accountId = @Dst;
    UPDATE dbo.accounts SET balance = balance + @Amt WHERE accountId = @Src;
    INSERT dbo.ledger_entries(transferId, accountId, entryType, amount, balanceAfter)
    SELECT @NewId, @Dst, 'Debit', @Amt, balance FROM dbo.accounts WHERE accountId = @Dst
    UNION ALL SELECT @NewId, @Src, 'Credit', @Amt, balance FROM dbo.accounts WHERE accountId = @Src;
    SELECT referenceNo, transferType, status, amount, reversalOfId FROM dbo.transfers WHERE transferId IN (@Id, @NewId);
ROLLBACK;
GO
-- Q-T12  Row count of every table (demo data screen)                 (FR-30)
SELECT t.name AS tableName, SUM(p.rows) AS rowsCount
FROM sys.tables t JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
GROUP BY t.name ORDER BY t.name;
GO
