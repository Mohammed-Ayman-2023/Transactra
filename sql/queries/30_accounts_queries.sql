USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
-- Q-C01 Accounts belonging to the signed-in customer and current allowances.
DECLARE @ActorUserId INT=9,@today DATE=CONVERT(date,SYSDATETIME());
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
CROSS APPLY (SELECT TOP (5) referenceNo,transferType,status,amount,requestedAt FROM dbo.transfers
    WHERE sourceAccountId=a.accountId OR destinationAccountId=a.accountId ORDER BY requestedAt DESC,transferId DESC) recent
WHERE c.userId=@ActorUserId ORDER BY a.accountNumber,recent.requestedAt DESC;
GO
-- Q-C02 Customer search by partial name, email, phone or account number.
DECLARE @query NVARCHAR(100)=N'Mona';
SELECT c.customerId,c.fullName,u.email,c.phone,c.status FROM dbo.customers c JOIN dbo.users u ON c.userId=u.userId
WHERE c.fullName LIKE '%'+@query+'%' OR u.email LIKE '%'+@query+'%' OR c.phone LIKE '%'+@query+'%'
OR EXISTS(SELECT 1 FROM dbo.accounts WHERE customerId=c.customerId AND accountNumber LIKE '%'+@query+'%');
GO
-- Q-C03 Customer profile and accounts.
DECLARE @customer INT=1;
SELECT c.fullName,c.riskLevel,t.name,a.accountNumber,a.accountType,a.balance,a.status FROM dbo.customers c
LEFT JOIN dbo.kyc_tiers t ON t.tierId=c.tierId LEFT JOIN dbo.accounts a ON a.customerId=c.customerId WHERE c.customerId=@customer;
-- Q-C04 Existing non-closed accounts by type.
SELECT accountType,COUNT(*) AS held FROM dbo.accounts WHERE customerId=@customer AND status<>'Closed' GROUP BY accountType;
-- Q-C05 Open an eligible savings account and subtype atomically.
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
END;
ROLLBACK;
GO
-- Q-C06 Change status. Both write examples roll back so the query file can be replayed.
DECLARE @account INT=2,@status VARCHAR(6)='Frozen',@reason NVARCHAR(500)=N'Fictional servicing request.';
BEGIN TRANSACTION;
UPDATE a SET status=@status,closedAt=IIF(@status='Closed',SYSDATETIME(),NULL)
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
ROLLBACK;
GO
