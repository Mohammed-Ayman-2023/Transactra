-- =====================================================================
-- TEST-ONLY SCRATCH FIXTURE: Planted transfers for compliance testing
-- =====================================================================
-- NOT part of the default seed run order (00 -> 02 -> 03 -> 04).
-- Use ONLY on a dedicated test database when #9 (03_transfers.sql) is
-- unavailable. Never run both 03_transfers.sql and this script on the
-- same database.
--
-- Contains:
--   * Funding deposits from Bank Funding (accountId = 1) so customer
--     accounts stay >= 0.00 EGP.
--   * All 19 official planted transfers from issue #1 (exact referenceNo,
--     accounts, UTC times, and amounts).
--   * 20 ordinary Internal transfers + 3 Rejected transfers (for Q-R04).
--   * 1 separate eligible NEW_ACCOUNT_LARGE fixture (TRX-SCRATCH-NEWACCT-1)
--     for rule testing (#32).
--   * Exactly 2 ledger_entries (Debit/Credit) per posted transfer, with
--     deterministic running balanceAfter and matching accounts.balance.
-- =====================================================================
USE Transactra;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;

BEGIN TRANSACTION;

DECLARE @lock INT;
EXEC @lock = sys.sp_getapplock @Resource = 'Transactra.Test.ScratchPlantedTransfers',
                               @LockMode = 'Exclusive', @LockOwner = 'Transaction';
IF @lock < 0 THROW 51390, 'Unable to lock scratch planted transfers fixture.', 1;

IF NOT EXISTS (SELECT 1 FROM dbo.accounts WHERE accountId = 1 AND isInternal = 1)
   OR (SELECT COUNT(*) FROM dbo.accounts WHERE accountId BETWEEN 2 AND 25 AND isInternal = 0) < 24
    THROW 51391, 'Run schema, 00_reference.sql, and 02_onboarding_accounts.sql first.', 1;

-- Guard against double-running or mixing with another transfer seed containing these references.
IF EXISTS (SELECT 1 FROM dbo.transfers WHERE referenceNo LIKE 'TRX-SEED-%' OR referenceNo LIKE 'TRX-SCRATCH-%')
BEGIN
    ROLLBACK;
    PRINT 'Scratch planted transfers already present; skipping.';
    RETURN;
END;

DECLARE @newAcctOpened DATETIME2(3) = (SELECT CAST(openedAt AS DATETIME2(3)) FROM dbo.accounts WHERE accountId = 11);
DECLARE @newAcctTxTime DATETIME2(3) = DATEADD(hour, 2, @newAcctOpened);
-- Ensure NEW_ACCOUNT_LARGE time is <= current UTC to avoid future dates if needed.
IF @newAcctTxTime > SYSUTCDATETIME() SET @newAcctTxTime = @newAcctOpened;

DECLARE @batch TABLE (
    seq INT IDENTITY(1,1) PRIMARY KEY,
    referenceNo VARCHAR(20) NOT NULL,
    transferType VARCHAR(8) NOT NULL,
    srcId INT NOT NULL,
    dstId INT NOT NULL,
    amount DECIMAL(18,2) NOT NULL,
    description NVARCHAR(140) NULL,
    status VARCHAR(9) NOT NULL,
    rejectionCode VARCHAR(30) NULL,
    initiatedBy INT NOT NULL,
    txTime DATETIME2(3) NOT NULL
);

-- 1. Funding deposits from Bank Funding (accountId = 1) so every sender has ample balance.
INSERT @batch(referenceNo, transferType, srcId, dstId, amount, description, status, rejectionCode, initiatedBy, txTime) VALUES
('TRX-SCRATCH-DEP-02', 'Deposit', 1,  2, 30000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:00:00'),
('TRX-SCRATCH-DEP-03', 'Deposit', 1,  3, 30000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:01:00'),
('TRX-SCRATCH-DEP-04', 'Deposit', 1,  4, 30000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:02:00'),
('TRX-SCRATCH-DEP-05', 'Deposit', 1,  5, 30000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:03:00'),
('TRX-SCRATCH-DEP-06', 'Deposit', 1,  6, 30000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:04:00'),
('TRX-SCRATCH-DEP-07', 'Deposit', 1,  7, 30000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:05:00'),
('TRX-SCRATCH-DEP-08', 'Deposit', 1,  8, 15000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:06:00'),
('TRX-SCRATCH-DEP-09', 'Deposit', 1,  9, 25000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:07:00'),
('TRX-SCRATCH-DEP-10', 'Deposit', 1, 10, 15000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:08:00'),
('TRX-SCRATCH-DEP-11', 'Deposit', 1, 11, 25000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:09:00'),
('TRX-SCRATCH-DEP-12', 'Deposit', 1, 12, 10000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:10:00'),
('TRX-SCRATCH-DEP-13', 'Deposit', 1, 13, 15000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:11:00'),
('TRX-SCRATCH-DEP-14', 'Deposit', 1, 14, 15000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:12:00'),
('TRX-SCRATCH-DEP-15', 'Deposit', 1, 15, 10000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:13:00'),
('TRX-SCRATCH-DEP-16', 'Deposit', 1, 16, 10000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:14:00'),
('TRX-SCRATCH-DEP-17', 'Deposit', 1, 17, 10000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:15:00'),
('TRX-SCRATCH-DEP-18', 'Deposit', 1, 18, 10000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:16:00'),
('TRX-SCRATCH-DEP-19', 'Deposit', 1, 19, 10000.00, N'Scratch funding deposit', 'Completed', NULL, 2, '2026-12-01 08:17:00');

-- 2. Official 19 planted transfers from issue #1 (exact references, accounts, UTC times, amounts).
-- FAN_IN: 5 senders -> account 12 within 1 hour
INSERT @batch(referenceNo, transferType, srcId, dstId, amount, description, status, rejectionCode, initiatedBy, txTime) VALUES
('TRX-SEED-FANIN-1', 'Internal',  3, 12, 1500.00, N'Planted FAN_IN 1', 'Completed', NULL, 10, '2026-12-05 21:00:00'),
('TRX-SEED-FANIN-2', 'Internal',  4, 12, 1500.00, N'Planted FAN_IN 2', 'Completed', NULL, 11, '2026-12-05 21:08:00'),
('TRX-SEED-FANIN-3', 'Internal',  5, 12, 1500.00, N'Planted FAN_IN 3', 'Completed', NULL, 12, '2026-12-05 21:16:00'),
('TRX-SEED-FANIN-4', 'Internal',  6, 12, 1500.00, N'Planted FAN_IN 4', 'Completed', NULL, 13, '2026-12-05 21:24:00'),
('TRX-SEED-FANIN-5', 'Internal',  7, 12, 1500.00, N'Planted FAN_IN 5', 'Completed', NULL, 14, '2026-12-05 21:32:00');

-- VELOCITY: 5 outgoing from account 14 within 30 min
INSERT @batch(referenceNo, transferType, srcId, dstId, amount, description, status, rejectionCode, initiatedBy, txTime) VALUES
('TRX-SEED-VEL-1', 'Internal', 14, 15, 600.00, N'Planted VELOCITY 1', 'Completed', NULL, 21, '2026-12-08 10:00:00'),
('TRX-SEED-VEL-2', 'Internal', 14, 16, 600.00, N'Planted VELOCITY 2', 'Completed', NULL, 21, '2026-12-08 10:05:00'),
('TRX-SEED-VEL-3', 'Internal', 14, 17, 600.00, N'Planted VELOCITY 3', 'Completed', NULL, 21, '2026-12-08 10:10:00'),
('TRX-SEED-VEL-4', 'Internal', 14, 18, 600.00, N'Planted VELOCITY 4', 'Completed', NULL, 21, '2026-12-08 10:15:00'),
('TRX-SEED-VEL-5', 'Internal', 14, 19, 600.00, N'Planted VELOCITY 5', 'Completed', NULL, 21, '2026-12-08 10:20:00');

-- LARGE_TRANSFER: 6 transfers >= 5,000 EGP
INSERT @batch(referenceNo, transferType, srcId, dstId, amount, description, status, rejectionCode, initiatedBy, txTime) VALUES
('TRX-SEED-LARGE-1', 'Internal', 2, 20, 5500.00, N'Planted LARGE 1', 'Completed', NULL,  9, '2026-12-10 12:00:00'),
('TRX-SEED-LARGE-2', 'Internal', 3, 21, 6000.00, N'Planted LARGE 2', 'Completed', NULL, 10, '2026-12-10 13:00:00'),
('TRX-SEED-LARGE-3', 'Internal', 4, 22, 7250.00, N'Planted LARGE 3', 'Completed', NULL, 11, '2026-12-10 14:00:00'),
('TRX-SEED-LARGE-4', 'Internal', 5, 23, 8000.00, N'Planted LARGE 4', 'Completed', NULL, 12, '2026-12-10 15:00:00'),
('TRX-SEED-LARGE-5', 'Internal', 6, 24, 9000.00, N'Planted LARGE 5', 'Completed', NULL, 13, '2026-12-10 16:00:00'),
('TRX-SEED-LARGE-6', 'Internal', 7, 25, 9500.00, N'Planted LARGE 6', 'Completed', NULL, 14, '2026-12-10 17:00:00');

-- ROUND_AMOUNTS: 3 round-thousand transfers from account 9 -> 10 in 24h
INSERT @batch(referenceNo, transferType, srcId, dstId, amount, description, status, rejectionCode, initiatedBy, txTime) VALUES
('TRX-SEED-ROUND-1', 'Internal', 9, 10, 1000.00, N'Planted ROUND 1', 'Completed', NULL, 16, '2026-12-12 09:00:00'),
('TRX-SEED-ROUND-2', 'Internal', 9, 10, 2000.00, N'Planted ROUND 2', 'Completed', NULL, 16, '2026-12-12 15:00:00'),
('TRX-SEED-ROUND-3', 'Internal', 9, 10, 3000.00, N'Planted ROUND 3', 'Completed', NULL, 16, '2026-12-12 20:00:00');

-- 3. 20 ordinary Internal transfers (non-triggering routine activity)
INSERT @batch(referenceNo, transferType, srcId, dstId, amount, description, status, rejectionCode, initiatedBy, txTime) VALUES
('TRX-SCRATCH-ORD-01', 'Internal',  2,  3, 350.00, N'Routine payment 01', 'Completed', NULL,  9, '2026-12-02 09:15:00'),
('TRX-SCRATCH-ORD-02', 'Internal',  3,  4, 420.50, N'Routine payment 02', 'Completed', NULL, 10, '2026-12-02 14:30:00'),
('TRX-SCRATCH-ORD-03', 'Internal',  4,  5, 215.00, N'Routine payment 03', 'Completed', NULL, 11, '2026-12-03 10:00:00'),
('TRX-SCRATCH-ORD-04', 'Internal',  5,  6, 510.25, N'Routine payment 04', 'Completed', NULL, 12, '2026-12-03 16:20:00'),
('TRX-SCRATCH-ORD-05', 'Internal',  6,  7, 175.00, N'Routine payment 05', 'Completed', NULL, 13, '2026-12-04 11:10:00'),
('TRX-SCRATCH-ORD-06', 'Internal',  7,  8, 280.00, N'Routine payment 06', 'Completed', NULL, 14, '2026-12-04 15:45:00'),
('TRX-SCRATCH-ORD-07', 'Internal',  8,  9, 390.75, N'Routine payment 07', 'Completed', NULL, 15, '2026-12-06 09:05:00'),
('TRX-SCRATCH-ORD-08', 'Internal', 10, 11, 445.00, N'Routine payment 08', 'Completed', NULL, 17, '2026-12-06 13:40:00'),
('TRX-SCRATCH-ORD-09', 'Internal', 11, 13, 310.00, N'Routine payment 09', 'Completed', NULL, 18, '2026-12-07 10:25:00'),
('TRX-SCRATCH-ORD-10', 'Internal', 12, 13, 275.50, N'Routine payment 10', 'Completed', NULL, 19, '2026-12-07 17:10:00'),
('TRX-SCRATCH-ORD-11', 'Internal', 13, 15, 495.00, N'Routine payment 11', 'Completed', NULL, 20, '2026-12-09 08:30:00'),
('TRX-SCRATCH-ORD-12', 'Internal', 15, 16, 180.00, N'Routine payment 12', 'Completed', NULL, 22, '2026-12-09 12:15:00'),
('TRX-SCRATCH-ORD-13', 'Internal', 16, 17, 230.00, N'Routine payment 13', 'Completed', NULL, 23, '2026-12-11 09:50:00'),
('TRX-SCRATCH-ORD-14', 'Internal', 17, 18, 325.00, N'Routine payment 14', 'Completed', NULL, 24, '2026-12-11 14:05:00'),
('TRX-SCRATCH-ORD-15', 'Internal', 18, 19, 410.00, N'Routine payment 15', 'Completed', NULL, 25, '2026-12-13 10:35:00'),
('TRX-SCRATCH-ORD-16', 'Internal', 19,  2, 260.00, N'Routine payment 16', 'Completed', NULL, 26, '2026-12-13 16:00:00'),
('TRX-SCRATCH-ORD-17', 'Internal',  2,  8, 155.00, N'Routine payment 17', 'Completed', NULL,  9, '2026-12-14 09:20:00'),
('TRX-SCRATCH-ORD-18', 'Internal',  3,  9, 295.00, N'Routine payment 18', 'Completed', NULL, 10, '2026-12-14 15:10:00'),
('TRX-SCRATCH-ORD-19', 'Internal',  4, 10, 340.00, N'Routine payment 19', 'Completed', NULL, 11, '2026-12-15 11:45:00'),
('TRX-SCRATCH-ORD-20', 'Internal',  5, 11, 205.00, N'Routine payment 20', 'Completed', NULL, 12, '2026-12-15 17:30:00');

-- 4. Rejected transfers (no ledger entries) so Q-R04 top rejection codes returns rows
INSERT @batch(referenceNo, transferType, srcId, dstId, amount, description, status, rejectionCode, initiatedBy, txTime) VALUES
('TRX-SCRATCH-REJ-01', 'Internal', 12, 13, 50000.00, N'Rejected insufficient funds', 'Rejected', 'INSUFFICIENT_FUNDS',    19, '2026-12-11 11:00:00'),
('TRX-SCRATCH-REJ-02', 'Internal', 12, 14, 40000.00, N'Rejected insufficient funds', 'Rejected', 'INSUFFICIENT_FUNDS',    19, '2026-12-12 11:30:00'),
('TRX-SCRATCH-REJ-03', 'Internal', 15, 16, 25000.00, N'Rejected single limit',       'Rejected', 'SINGLE_LIMIT_EXCEEDED', 22, '2026-12-13 12:00:00');

-- 5. Separate eligible NEW_ACCOUNT_LARGE fixture for #32 rule testing
-- Account 11 is Tier 2 (maxSingleTransfer = 20,000), opened at @newAcctOpened.
INSERT @batch(referenceNo, transferType, srcId, dstId, amount, description, status, rejectionCode, initiatedBy, txTime) VALUES
('TRX-SCRATCH-NEW-1', 'Internal', 11, 20, 8500.00, N'Scratch NEW_ACCOUNT_LARGE fixture', 'Completed', NULL, 18, @newAcctTxTime);

-- Insert transfers in chronological order
INSERT dbo.transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, currency,
                     description, status, rejectionCode, initiatedBy, requestedAt, completedAt)
SELECT referenceNo, transferType, srcId, dstId, amount, 'EGP',
       description, status, rejectionCode, initiatedBy, txTime,
       IIF(status = 'Rejected', NULL, txTime)
FROM @batch
ORDER BY txTime, seq;

-- Build exact double-entry ledger postings with running balanceAfter per account
;WITH ordered_tx AS (
    SELECT t.transferId, t.sourceAccountId, t.destinationAccountId, t.amount, t.completedAt
    FROM dbo.transfers t
    JOIN @batch b ON b.referenceNo = t.referenceNo
    WHERE t.status = 'Completed'
), legs AS (
    SELECT transferId, sourceAccountId AS accountId, 'Debit' AS entryType, amount, -amount AS delta, completedAt AS postedAt
    FROM ordered_tx
    UNION ALL
    SELECT transferId, destinationAccountId AS accountId, 'Credit' AS entryType, amount, amount AS delta, completedAt AS postedAt
    FROM ordered_tx
), with_running AS (
    SELECT transferId, accountId, entryType, amount, postedAt,
           SUM(delta) OVER (PARTITION BY accountId ORDER BY postedAt, transferId, entryType
                            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS balanceAfter
    FROM legs
)
INSERT dbo.ledger_entries(transferId, accountId, entryType, amount, balanceAfter, postedAt)
SELECT transferId, accountId, entryType, amount, balanceAfter, postedAt
FROM with_running
ORDER BY postedAt, transferId, entryType;

-- Synchronize accounts.balance to exact net ledger sum
UPDATE a
SET balance = COALESCE(l.netBalance, 0)
FROM dbo.accounts a
OUTER APPLY (
    SELECT SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END) AS netBalance
    FROM dbo.ledger_entries le
    WHERE le.accountId = a.accountId
) l;

COMMIT;

PRINT 'Scratch planted transfers loaded successfully.';
GO
