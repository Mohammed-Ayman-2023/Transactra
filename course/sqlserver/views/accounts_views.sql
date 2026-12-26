USE Transactra;
GO
CREATE OR ALTER VIEW dbo.vw_CustomerSearch
AS
SELECT c.customerId,c.userId,c.fullName,u.email,c.phone,c.city,c.status,c.riskLevel,c.tierId
FROM dbo.customers c JOIN dbo.users u ON u.userId=c.userId;
GO
CREATE OR ALTER VIEW dbo.vw_MyAccounts
AS
SELECT a.accountId,a.customerId,c.userId,a.accountNumber,a.accountType,a.status,a.balance,
    ISNULL(k.overdraftLimit,0) AS overdraftLimit,s.interestRateLabel,w.maxBalance,
    CASE WHEN a.status='Active' THEN a.balance+ISNULL(k.overdraftLimit,0) ELSE 0 END AS available,
    t.maxSingleTransfer,t.dailyTransferLimit,
    CASE WHEN t.dailyTransferLimit>ISNULL(outgoing.usedToday,0) THEN t.dailyTransferLimit-ISNULL(outgoing.usedToday,0) ELSE 0 END AS remainingDaily,
    CASE WHEN s.monthlyWithdrawalLimit>outgoing.withdrawals THEN s.monthlyWithdrawalLimit-outgoing.withdrawals ELSE 0 END AS remainingWithdrawals
FROM dbo.accounts a JOIN dbo.customers c ON c.customerId=a.customerId
LEFT JOIN dbo.kyc_tiers t ON t.tierId=c.tierId
LEFT JOIN dbo.checking_accounts k ON k.accountId=a.accountId
LEFT JOIN dbo.savings_accounts s ON s.accountId=a.accountId
LEFT JOIN dbo.wallet_accounts w ON w.accountId=a.accountId
OUTER APPLY (
    SELECT SUM(CASE WHEN completedAt>=CONVERT(date,SYSUTCDATETIME()) THEN amount ELSE 0 END) AS usedToday,
           COUNT(*) AS withdrawals
    FROM dbo.transfers WHERE sourceAccountId=a.accountId AND transferType='Internal' AND status='Completed'
    AND completedAt>=DATEFROMPARTS(YEAR(SYSUTCDATETIME()),MONTH(SYSUTCDATETIME()),1)
    AND completedAt<DATEADD(day,1,CONVERT(date,SYSUTCDATETIME()))
) outgoing;
GO
GRANT SELECT ON dbo.vw_MyAccounts TO app_web;
GRANT SELECT ON dbo.vw_CustomerSearch TO app_web;
GO
