USE Transactra;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
-- Use [from, end) for calendar dates. Change the range below to examine a different period.
DECLARE @today DATE=CONVERT(date,SYSDATETIME()), @from DATE=DATEADD(day,-29,CONVERT(date,SYSDATETIME())),
        @end DATE=DATEADD(day,1,CONVERT(date,SYSDATETIME()));

-- Q-R03 (a) Daily posted transfer count and value, including zero-volume dates.
;WITH days AS (
    SELECT @from AS day UNION ALL SELECT DATEADD(day,1,day) FROM days WHERE DATEADD(day,1,day)<@end
)
SELECT d.day,COUNT(t.transferId) AS transfers,COALESCE(SUM(t.amount),0) AS valueEGP
FROM days d LEFT JOIN dbo.transfers t ON t.completedAt>=d.day AND t.completedAt<DATEADD(day,1,d.day)
AND t.status IN('Completed','Reversed') GROUP BY d.day ORDER BY d.day OPTION(MAXRECURSION 366);

-- Q-R04 (b) Transfer outcomes and leading rejection codes.
SELECT transferType,status,COUNT(*) AS transfers,SUM(amount) AS valueEGP FROM dbo.transfers
WHERE requestedAt>=@from AND requestedAt<@end GROUP BY transferType,status ORDER BY transferType,status;
SELECT TOP(10) rejectionCode,COUNT(*) AS rejections FROM dbo.transfers
WHERE status='Rejected' AND requestedAt>=@from AND requestedAt<@end
GROUP BY rejectionCode ORDER BY rejections DESC,rejectionCode;

-- Q-R05 (c) Alert volume by rule and status, and total alerts per completed internal transfer.
SELECT r.name,a.status,COUNT(*) AS alerts FROM dbo.alerts a JOIN dbo.fraud_rules r ON r.ruleId=a.ruleId
WHERE a.createdAt>=@from AND a.createdAt<@end GROUP BY r.name,a.status ORDER BY r.name,a.status;
SELECT CONVERT(decimal(18,4),COUNT(*)) / NULLIF((
    SELECT COUNT(*) FROM dbo.transfers WHERE transferType='Internal' AND status='Completed'
    AND completedAt>=@from AND completedAt<@end),0) AS alertRate
FROM dbo.alerts WHERE createdAt>=@from AND createdAt<@end;

-- Q-R06 (d) Cases by status and analyst, with average time to resolution.
SELECT c.status,COALESCE(u.displayName,'Unassigned') AS analyst,COUNT(*) AS cases,
       AVG(CONVERT(decimal(18,4),DATEDIFF(minute,c.openedAt,c.closedAt))/1440) AS avgDaysToResolve
FROM dbo.compliance_cases c LEFT JOIN dbo.users u ON u.userId=c.assignedTo
WHERE c.openedAt>=@from AND c.openedAt<@end GROUP BY c.status,u.displayName ORDER BY c.status,analyst;

-- Q-R07 (e) Current balance snapshots for customer and Bank Funding accounts.
SELECT accountType,IIF(isInternal=1,'Bank Funding','Customers') AS owner,COUNT(*) AS accounts,
       SUM(balance) AS balanceEGP FROM dbo.accounts GROUP BY accountType,isInternal ORDER BY accountType,owner;

-- Q-R08 (f) Applications by workflow state with average decision hours.
SELECT status,COUNT(*) AS applications,AVG(CONVERT(decimal(18,4),DATEDIFF(minute,submittedAt,decidedAt))/60) AS avgDecisionHours
FROM dbo.kyc_applications WHERE submittedAt>=@from AND submittedAt<@end GROUP BY status ORDER BY status;

-- Q-R09 (g) Latest reconciliation and its analyst-visible exception totals.
SELECT TOP(1) r.runId,r.startedAt,r.finishedAt,r.status,u.displayName AS runBy,r.accountsChecked,r.transfersChecked,r.exceptionsFound
FROM dbo.reconciliation_runs r JOIN dbo.users u ON u.userId=r.runBy ORDER BY r.startedAt DESC,r.runId DESC;

-- Q-R10 Dashboard tiles. The default Q-R03 range also supplies the 30-day chart.
SELECT (SELECT COUNT(*) FROM dbo.transfers WHERE completedAt>=@today AND completedAt<@end AND status IN('Completed','Reversed')) AS transfersToday,
       (SELECT COALESCE(SUM(amount),0) FROM dbo.transfers WHERE completedAt>=@today AND completedAt<@end AND status IN('Completed','Reversed')) AS valueToday,
       (SELECT COUNT(*) FROM dbo.kyc_applications WHERE status IN('Submitted','UnderReview')) AS applicationsWaiting,
       (SELECT COUNT(*) FROM dbo.alerts WHERE status='New') AS newAlerts,
       (SELECT COUNT(*) FROM dbo.compliance_cases WHERE status NOT IN('Closed','Cleared')) AS openCases,
       (SELECT TOP(1) status FROM dbo.reconciliation_runs ORDER BY startedAt DESC,runId DESC) AS lastReconciliation;
GO
