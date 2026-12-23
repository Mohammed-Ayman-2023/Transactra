USE Transactra_Bench;
GO
SET QUOTED_IDENTIFIER ON;
SET NOCOUNT, XACT_ABORT ON;
IF DB_NAME()<>'Transactra_Bench' THROW 50420,'Benchmark requires Transactra_Bench.',1;
IF EXISTS(SELECT 1 FROM dbo.transfers WHERE referenceNo LIKE 'BENCH-%') RETURN;
IF (SELECT COUNT(*) FROM dbo.accounts WHERE accountId IN (1,2,3) AND status='Active')<>3
    THROW 50421,'Seed active accounts 1, 2 and 3 first.',1;

BEGIN TRANSACTION;
DECLARE @now DATETIME2(3)=SYSUTCDATETIME();
DECLARE @start DATETIME2(3)=DATEADD(day,-28,@now);
DECLARE @baseline TABLE(accountId INT PRIMARY KEY,balance DECIMAL(18,2));
INSERT @baseline SELECT accountId,balance FROM dbo.accounts WITH(UPDLOCK,HOLDLOCK) WHERE accountId IN (1,2,3);

DECLARE @entries TABLE(transferId BIGINT PRIMARY KEY,sourceAccountId INT,destinationAccountId INT,
                       amount DECIMAL(18,2),completedAt DATETIME2(3));
INSERT dbo.transfers(referenceNo,transferType,sourceAccountId,destinationAccountId,amount,status,initiatedBy,requestedAt,completedAt)
OUTPUT inserted.transferId,inserted.sourceAccountId,inserted.destinationAccountId,inserted.amount,inserted.completedAt INTO @entries
VALUES ('BENCH-FUND-2','Deposit',1,2,1000,'Completed',2,@start,@start),
       ('BENCH-FUND-3','Deposit',1,3,1000,'Completed',2,@start,@start);
;WITH numbers AS (
    SELECT TOP(100000) ROW_NUMBER() OVER(ORDER BY a.object_id,b.object_id) AS n
    FROM sys.all_objects a CROSS JOIN sys.all_objects b ORDER BY a.object_id,b.object_id
)
INSERT dbo.transfers(referenceNo,transferType,sourceAccountId,destinationAccountId,amount,status,initiatedBy,requestedAt,completedAt)
OUTPUT inserted.transferId,inserted.sourceAccountId,inserted.destinationAccountId,inserted.amount,inserted.completedAt INTO @entries
SELECT CONCAT('BENCH-',RIGHT(CONCAT('000000',n),6)),'Internal',IIF(n%2=1,2,3),IIF(n%2=1,3,2),1,
    'Completed',2,DATEADD(second,CONVERT(INT,n*24),@start),DATEADD(second,CONVERT(INT,n*24),@start)
FROM numbers;

;WITH movements AS (
    SELECT e.transferId,e.completedAt,e.amount,v.accountId,v.kind,v.signed
    FROM @entries e CROSS APPLY(VALUES (e.sourceAccountId,'Debit',-e.amount),(e.destinationAccountId,'Credit',e.amount)) v(accountId,kind,signed)
)
INSERT dbo.ledger_entries(transferId,accountId,entryType,amount,balanceAfter,postedAt)
SELECT m.transferId,m.accountId,m.kind,m.amount,b.balance+
    SUM(m.signed) OVER(PARTITION BY m.accountId ORDER BY m.completedAt,m.transferId ROWS UNBOUNDED PRECEDING),m.completedAt
FROM movements m JOIN @baseline b ON b.accountId=m.accountId;

UPDATE a SET balance=a.balance+CASE a.accountId WHEN 1 THEN -2000 ELSE 1000 END
FROM dbo.accounts a WHERE a.accountId IN (1,2,3);
COMMIT;
GO
