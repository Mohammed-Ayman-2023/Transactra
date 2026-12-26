USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO

-- Q-C01 Accounts belonging to the signed-in customer and current allowances.
-- Used by: My accounts
-- Params: Actor and reporting date
-- Returns: Account numbers, balances, allowances and recent transfers
DECLARE @ActorUserId INT=9,@today DATE=CONVERT(date,SYSUTCDATETIME());
SELECT a.accountNumber,a.accountType,a.status,a.balance,k.overdraftLimit,s.interestRateLabel,w.maxBalance,
    CASE WHEN a.status='Active' THEN a.balance+ISNULL(k.overdraftLimit,0) ELSE 0 END AS available,
    t.maxSingleTransfer,t.dailyTransferLimit,t.dailyTransferLimit-ISNULL(activity.usedToday,0) AS remainingToday,
    s.monthlyWithdrawalLimit-activity.withdrawals AS remainingWithdrawals
FROM dbo.customers c JOIN dbo.accounts a ON a.customerId=c.customerId JOIN dbo.kyc_tiers t ON t.tierId=c.tierId
LEFT JOIN dbo.checking_accounts k ON k.accountId=a.accountId LEFT JOIN dbo.savings_accounts s ON s.accountId=a.accountId
LEFT JOIN dbo.wallet_accounts w ON w.accountId=a.accountId OUTER APPLY (
    SELECT SUM(CASE WHEN completedAt>=@today THEN amount ELSE 0 END) AS usedToday, COUNT(*) AS withdrawals
    FROM dbo.transfers WHERE transferType='Internal' AND status='Completed' AND sourceAccountId=a.accountId
      AND completedAt>=DATEFROMPARTS(YEAR(@today),MONTH(@today),1) AND completedAt<DATEADD(day,1,@today)
) activity WHERE c.userId=@ActorUserId;
SELECT a.accountNumber,recent.* FROM dbo.customers c JOIN dbo.accounts a ON a.customerId=c.customerId
OUTER APPLY (SELECT TOP (5) referenceNo,transferType,status,amount,requestedAt FROM dbo.transfers
    WHERE sourceAccountId=a.accountId OR destinationAccountId=a.accountId ORDER BY requestedAt DESC,transferId DESC) recent
WHERE c.userId=@ActorUserId ORDER BY a.accountNumber,recent.requestedAt DESC;
GO

-- Q-C02 Customer search by partial name, email, phone or account number.
-- Used by: Customer search
-- Params: Search term
-- Returns: Names and contact details
DECLARE @query NVARCHAR(100)=N'Mona';
SELECT c.fullName,u.email,c.phone,c.status FROM dbo.customers c JOIN dbo.users u ON c.userId=u.userId
WHERE c.fullName LIKE '%'+@query+'%' OR u.email LIKE '%'+@query+'%' OR c.phone LIKE '%'+@query+'%'
OR EXISTS(SELECT 1 FROM dbo.accounts WHERE customerId=c.customerId AND accountNumber LIKE '%'+@query+'%');
GO

-- Q-C03 Customer profile and accounts.
-- Used by: Customer profile
-- Params: Customer
-- Returns: Name, risk, tier and accounts
DECLARE @customer INT=1;
SELECT c.fullName,c.riskLevel,t.name,a.accountNumber,a.accountType,a.balance,a.status FROM dbo.customers c
LEFT JOIN dbo.kyc_tiers t ON t.tierId=c.tierId LEFT JOIN dbo.accounts a ON a.customerId=c.customerId WHERE c.customerId=@customer;
GO

-- Q-C04 Existing non-closed accounts by type.
-- Used by: Open account
-- Params: Customer
-- Returns: Existing account counts by type
DECLARE @customer INT=1;
SELECT accountType,COUNT(*) AS held FROM dbo.accounts WHERE customerId=@customer AND status<>'Closed' GROUP BY accountType;
GO

-- Q-C05 Open an eligible savings account and subtype atomically.
-- Used by: Open account
-- Params: Customer and savings options
-- Returns: Name and new account number
DECLARE @customer INT=1;
BEGIN TRANSACTION;
IF EXISTS(SELECT 1 FROM dbo.customers WITH (UPDLOCK,HOLDLOCK) WHERE customerId=@customer AND status='Active')
AND (SELECT COUNT(*) FROM dbo.accounts WITH (UPDLOCK,HOLDLOCK) WHERE customerId=@customer AND accountType='Savings' AND status<>'Closed')<2
BEGIN
    DECLARE @next BIGINT=(SELECT ISNULL(MAX(CONVERT(BIGINT,RIGHT(accountNumber,10))),0)+1 FROM dbo.accounts WITH(UPDLOCK,HOLDLOCK));
    DECLARE @number CHAR(12)=CONCAT('20',RIGHT('0000000000'+CONVERT(VARCHAR(10),@next),10));
    INSERT dbo.accounts(accountNumber,customerId,accountType) VALUES(@number,@customer,'Savings');
    DECLARE @account INT=SCOPE_IDENTITY();
    INSERT dbo.savings_accounts(accountId,interestRateLabel) VALUES(@account,N'Synthetic 3%');
    EXEC dbo.usp_WriteAudit 2,'AccountOpened','Account',@account;
    SELECT c.fullName,a.accountNumber,a.accountType,a.status FROM dbo.accounts a JOIN dbo.customers c ON c.customerId=a.customerId WHERE a.accountId=@account;
END;
ROLLBACK;
GO

-- Q-C06 Change status. Both write examples roll back so the query file can be replayed.
-- Used by: Change status
-- Params: Account, status and reason
-- Returns: Number and resulting account status
DECLARE @account INT=2,@status VARCHAR(6)='Frozen',@reason NVARCHAR(500)=N'Fictional servicing request.';
BEGIN TRANSACTION;
UPDATE a SET status=@status,closedAt=IIF(@status='Closed',SYSUTCDATETIME(),NULL)
FROM dbo.accounts a WHERE accountId=@account AND isInternal=0 AND LEN(TRIM(@reason)) BETWEEN 10 AND 500
AND ((status='Active' AND @status='Frozen') OR (status='Frozen' AND @status='Active') OR
    (status IN('Active','Frozen') AND @status='Closed' AND balance=0 AND NOT EXISTS
        (SELECT 1 FROM dbo.alerts al LEFT JOIN dbo.compliance_cases cc ON cc.caseId=al.caseId
         WHERE al.accountId=@account AND (al.status<>'Closed' OR cc.status NOT IN('Cleared','Closed')))));
IF @@ROWCOUNT=1
BEGIN
    DECLARE @details NVARCHAR(MAX)=(SELECT @status AS status,@reason AS reason FOR JSON PATH,WITHOUT_ARRAY_WRAPPER);
    EXEC dbo.usp_WriteAudit 2,'AccountStatusChanged','Account',@account,'Success',@details;
END;
SELECT accountNumber,status FROM dbo.accounts WHERE accountId=@account;
ROLLBACK;
GO

-- Q-C07 Transfer limits and customer counts.
-- Used by: Tier configuration
-- Params: None
-- Returns: Limits and customer counts by tier
SELECT t.tierId,t.name,t.maxSingleTransfer,t.dailyTransferLimit,COUNT(c.customerId) AS customers
FROM dbo.kyc_tiers t LEFT JOIN dbo.customers c ON c.tierId=t.tierId GROUP BY t.tierId,t.name,t.maxSingleTransfer,t.dailyTransferLimit;
GO

-- Q-C08 Update limits while keeping tiers ordered.
-- Used by: Tier configuration
-- Params: Tier and limits
-- Returns: Updated limits
DECLARE @tier TINYINT=2,@single DECIMAL(18,2)=22000,@daily DECIMAL(18,2)=55000;
BEGIN TRANSACTION;
UPDATE t SET maxSingleTransfer=@single,dailyTransferLimit=@daily FROM dbo.kyc_tiers t
WHERE tierId=@tier AND @single>0 AND @daily BETWEEN @single AND 1000000 AND NOT EXISTS
(SELECT 1 FROM dbo.kyc_tiers other WITH(UPDLOCK,HOLDLOCK) WHERE
 (other.tierId<@tier AND (other.maxSingleTransfer>@single OR other.dailyTransferLimit>@daily)) OR
 (other.tierId>@tier AND (other.maxSingleTransfer<@single OR other.dailyTransferLimit<@daily)));
IF @@ROWCOUNT=1 EXEC dbo.usp_WriteAudit 1,'TierLimitsChanged','Tier',@tier;
SELECT name,maxSingleTransfer,dailyTransferLimit FROM dbo.kyc_tiers WHERE tierId=@tier;
ROLLBACK;
GO

-- Q-C09 Change an active customer's tier with a recorded reason.
-- Used by: Change customer tier
-- Params: Customer, tier and reason
-- Returns: Customer and updated tier
DECLARE @customer INT=1,@tier TINYINT=3,@reason NVARCHAR(500)=N'Fictional annual customer review.';
BEGIN TRANSACTION;
UPDATE dbo.customers SET tierId=@tier WHERE customerId=@customer AND status='Active'
AND (riskLevel<>'High' OR @tier=1) AND LEN(TRIM(@reason)) BETWEEN 10 AND 500;
IF @@ROWCOUNT=1
BEGIN
    DECLARE @details NVARCHAR(MAX)=(SELECT @reason AS reason,@tier AS tier FOR JSON PATH,WITHOUT_ARRAY_WRAPPER);
    EXEC dbo.usp_WriteAudit 1,'CustomerTierChanged','Customer',@customer,'Success',@details;
END;
SELECT c.fullName,t.name AS tier FROM dbo.customers c JOIN dbo.kyc_tiers t ON t.tierId=c.tierId WHERE c.customerId=@customer;
ROLLBACK;
GO

-- Q-C10 Synthetic funding example. Roll back the transfer, balance snapshots, ledger and request record together.
-- Used by: Record deposit
-- Params: Operator, funding account, destination, amount and description
-- Returns: Deposit reference
DECLARE @actor INT=2,@dest INT=2,@source INT=1,@amount DECIMAL(18,2)=250,@description NVARCHAR(140)=N'Salary (synthetic)',
    @key UNIQUEIDENTIFIER=NEWID(),@now DATETIME2(3)=SYSUTCDATETIME(),@transfer BIGINT,@reference VARCHAR(20);
DECLARE @hash BINARY(32)=HASHBYTES('SHA2_256',CONCAT('Deposit|',@dest,'|',@amount,'|',@description));
BEGIN TRANSACTION;
IF EXISTS(SELECT 1 FROM dbo.idempotency_records WITH(UPDLOCK,HOLDLOCK) WHERE userId=@actor AND idempotencyKey=@key)
BEGIN
    IF NOT EXISTS(SELECT 1 FROM dbo.idempotency_records WHERE userId=@actor AND idempotencyKey=@key AND requestHash=@hash)
        THROW 51200,'Request key already used for a different deposit.',1;
    SELECT t.referenceNo FROM dbo.idempotency_records r JOIN dbo.transfers t ON r.transferId=t.transferId
    WHERE r.userId=@actor AND r.idempotencyKey=@key;
END
ELSE
BEGIN
    IF NOT EXISTS(SELECT 1 FROM dbo.accounts WITH(UPDLOCK,HOLDLOCK) WHERE accountId=@source AND isInternal=1)
        THROW 51201,'Missing funding account.',1;
    IF NOT EXISTS(SELECT 1 FROM dbo.accounts a WITH(UPDLOCK,HOLDLOCK) LEFT JOIN dbo.wallet_accounts w ON w.accountId=a.accountId
        WHERE a.accountId=@dest AND a.isInternal=0 AND a.status='Active' AND (w.maxBalance IS NULL OR a.balance+@amount<=w.maxBalance))
        THROW 51202,'Destination cannot receive this deposit.',1;
    DECLARE @sequence INT=(SELECT ISNULL(MAX(TRY_CONVERT(INT,RIGHT(referenceNo,6))),0)+1 FROM dbo.transfers WITH(UPDLOCK,HOLDLOCK)
        WHERE referenceNo LIKE CONCAT('TRX-',CONVERT(CHAR(8),@now,112),'-%'));
    SET @reference=CONCAT('TRX-',CONVERT(CHAR(8),@now,112),'-',RIGHT('000000'+CONVERT(VARCHAR(10),@sequence),6));
    INSERT dbo.transfers(referenceNo,transferType,sourceAccountId,destinationAccountId,amount,description,status,initiatedBy,completedAt)
    VALUES(@reference,'Deposit',@source,@dest,@amount,@description,'Completed',@actor,@now);
    SET @transfer=SCOPE_IDENTITY();
    UPDATE dbo.accounts SET balance=balance+IIF(accountId=@source,-@amount,@amount) WHERE accountId IN(@source,@dest);
    INSERT dbo.ledger_entries(transferId,accountId,entryType,amount,balanceAfter)
    SELECT @transfer,accountId,IIF(accountId=@source,'Debit','Credit'),@amount,balance FROM dbo.accounts WHERE accountId IN(@source,@dest);
    INSERT dbo.idempotency_records(userId,idempotencyKey,operationType,requestHash,resultStatus,resultCode,transferId,createdAt)
    VALUES(@actor,@key,'Deposit',@hash,'Completed','OK',@transfer,@now);
    EXEC dbo.usp_WriteAudit @actor,'DepositRecorded','Transfer',@transfer;
    SELECT @reference AS depositReference;
END;
ROLLBACK;
GO
