USE Transactra_Bench;
GO
SET NOCOUNT ON;
SET STATISTICS IO, TIME ON;
GO
-- Q-R03 Daily transfer volume inside a seven-day report window.
DECLARE @from DATE=DATEADD(day,-6,CONVERT(date,SYSUTCDATETIME())),@end DATE=DATEADD(day,1,CONVERT(date,SYSUTCDATETIME()));
;WITH days AS (
    SELECT @from reportDate UNION ALL SELECT DATEADD(day,1,reportDate) FROM days WHERE DATEADD(day,1,reportDate)<@end
)
SELECT d.reportDate,COUNT(t.transferId) AS transfers,COALESCE(SUM(t.amount),0) AS valueEGP
FROM days d LEFT JOIN dbo.transfers t ON t.completedAt>=d.reportDate AND t.completedAt<DATEADD(day,1,d.reportDate)
AND t.status IN ('Completed','Reversed') GROUP BY d.reportDate ORDER BY d.reportDate;
GO
-- Q-R05 Current alert breakdown for a seven-day period.
DECLARE @from DATE=DATEADD(day,-6,CONVERT(date,SYSUTCDATETIME())),@end DATE=DATEADD(day,1,CONVERT(date,SYSUTCDATETIME()));
SELECT r.name,a.status,COUNT(*) AS alerts FROM dbo.alerts a JOIN dbo.fraud_rules r ON r.ruleId=a.ruleId
WHERE a.createdAt>=@from AND a.createdAt<@end GROUP BY r.name,a.status ORDER BY r.name,a.status;
GO
-- Q-R17 Account statement for the last complete day.
DECLARE @day DATE=DATEADD(day,-1,CONVERT(date,SYSUTCDATETIME())),@number CHAR(12)='100000000002';
SELECT e.postedAt,t.referenceNo,e.entryType,e.amount,e.balanceAfter
FROM dbo.ledger_entries e JOIN dbo.accounts a ON a.accountId=e.accountId JOIN dbo.transfers t ON t.transferId=e.transferId
WHERE a.accountNumber=@number AND e.postedAt>=@day AND e.postedAt<DATEADD(day,1,@day)
ORDER BY e.postedAt,e.entryId;
GO
SET STATISTICS IO, TIME OFF;
GO
