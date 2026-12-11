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

-- Q-R01 Search audit history. Compliance sees only case events.
DECLARE @actor INT=5,@by INT=NULL,@entity VARCHAR(30)=NULL,@action VARCHAR(40)=NULL,@outcome VARCHAR(7)=NULL,
        @from DATE=DATEADD(day,-30,CONVERT(date,SYSDATETIME())),@end DATE=DATEADD(day,1,CONVERT(date,SYSDATETIME()));
SELECT l.occurredAt,COALESCE(u.displayName,N'System') AS actor,l.actionType,l.entityType,l.entityId,l.outcome,l.details
FROM dbo.audit_logs l LEFT JOIN dbo.users u ON u.userId=l.performedBy
WHERE l.occurredAt>=@from AND l.occurredAt<@end
AND EXISTS(SELECT 1 FROM dbo.users caller JOIN dbo.user_roles r ON r.userId=caller.userId
    WHERE caller.userId=@actor AND caller.status='Active' AND (r.roleId=4 OR (r.roleId=3 AND l.entityType='Case')))
AND (@by IS NULL OR l.performedBy=@by) AND (@entity IS NULL OR l.entityType=@entity)
AND (@action IS NULL OR l.actionType=@action) AND (@outcome IS NULL OR l.outcome=@outcome)
ORDER BY l.occurredAt DESC,l.auditId DESC;
-- Q-R02 Write a fictional event through the foundation routine (rolled back).
BEGIN TRANSACTION;
EXEC dbo.usp_WriteAudit 1,'AuditQueryExample','Reconciliation',NULL,'Success',N'{"source":"Phase 1 query"}';
ROLLBACK;
GO
-- Q-R11 Compare snapshot balances with net ledger changes.
SET TRANSACTION ISOLATION LEVEL SNAPSHOT;
BEGIN TRANSACTION;
DECLARE @diff TABLE(kind VARCHAR(20),accountId INT NULL,transferId BIGINT NULL,expected DECIMAL(18,2),actual DECIMAL(18,2));
INSERT @diff
SELECT 'BalanceMismatch',a.accountId,NULL,COALESCE(l.total,0),a.balance
FROM dbo.accounts a OUTER APPLY (SELECT SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END) total
    FROM dbo.ledger_entries WHERE accountId=a.accountId) l WHERE a.balance<>COALESCE(l.total,0);
SELECT * FROM @diff WHERE kind='BalanceMismatch';

-- Q-R12 A posted transfer requires one matching debit and credit on its two accounts.
INSERT @diff
SELECT 'UnbalancedTransfer',NULL,t.transferId,2,COUNT(e.entryType)
FROM dbo.transfers t LEFT JOIN dbo.ledger_entries e ON e.transferId=t.transferId AND e.amount=t.amount
AND ((e.entryType='Debit' AND e.accountId=t.sourceAccountId) OR (e.entryType='Credit' AND e.accountId=t.destinationAccountId))
WHERE t.status IN('Completed','Reversed') GROUP BY t.transferId HAVING COUNT(e.entryType)<>2;
SELECT * FROM @diff WHERE kind='UnbalancedTransfer';

-- Q-R13 Rejected transfers must have zero entries and the global ledger must sum to zero.
INSERT @diff
SELECT 'EntriesOnRejected',NULL,t.transferId,0,COUNT(*) FROM dbo.transfers t
JOIN dbo.ledger_entries e ON e.transferId=t.transferId WHERE t.status='Rejected' GROUP BY t.transferId;
DECLARE @global DECIMAL(18,2)=(SELECT COALESCE(SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END),0) FROM dbo.ledger_entries);
IF @global<>0 INSERT @diff VALUES('GlobalImbalance',NULL,NULL,0,@global);
SELECT * FROM @diff WHERE kind IN('EntriesOnRejected','GlobalImbalance');

-- Q-R14 Store the run and exception details atomically (rolled back).
DECLARE @run INT,@started DATETIME2(0)=SYSDATETIME(),@issues INT=(SELECT COUNT(*) FROM @diff);
INSERT dbo.reconciliation_runs(runBy,startedAt,finishedAt,status,accountsChecked,transfersChecked,exceptionsFound)
VALUES(1,@started,SYSDATETIME(),IIF(@issues=0,'Pass','Exceptions'),
    (SELECT COUNT(*) FROM dbo.accounts),(SELECT COUNT(*) FROM dbo.transfers),@issues);
SET @run=SCOPE_IDENTITY();
INSERT dbo.reconciliation_exceptions(runId,exceptionType,accountId,transferId,expectedValue,actualValue)
SELECT @run,kind,accountId,transferId,expected,actual FROM @diff;
EXEC dbo.usp_WriteAudit 1,'ReconciliationRun','Reconciliation',@run;
ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
GO
-- Q-R15 Saved exceptions with public account and transfer references.
DECLARE @run INT=(SELECT MAX(runId) FROM dbo.reconciliation_runs WHERE status='Exceptions');
SELECT e.exceptionType,a.accountNumber,t.referenceNo,e.expectedValue,e.actualValue
FROM dbo.reconciliation_exceptions e LEFT JOIN dbo.accounts a ON a.accountId=e.accountId
LEFT JOIN dbo.transfers t ON t.transferId=e.transferId WHERE e.runId=@run ORDER BY e.exceptionId;
GO
-- Q-R16 Balance at the end of a chosen date.
DECLARE @number CHAR(12)='100000000002',@day DATE=CONVERT(date,SYSDATETIME());
SELECT a.accountNumber,COALESCE(lastEntry.balanceAfter,0) AS balanceAsOf
FROM dbo.accounts a OUTER APPLY (
    SELECT TOP(1) l.balanceAfter FROM dbo.ledger_entries l WHERE l.accountId=a.accountId AND l.postedAt<DATEADD(day,1,@day)
    ORDER BY l.postedAt DESC,l.entryId DESC
) lastEntry WHERE a.accountNumber=@number;

-- Q-R17 Statement with running balance in posting order.
DECLARE @first DATE=DATEADD(day,-29,@day);
SELECT e.postedAt,t.referenceNo,e.entryType,e.amount,e.balanceAfter
FROM dbo.ledger_entries e JOIN dbo.accounts a ON a.accountId=e.accountId JOIN dbo.transfers t ON t.transferId=e.transferId
WHERE a.accountNumber=@number AND e.postedAt>=@first AND e.postedAt<DATEADD(day,1,@day)
ORDER BY e.postedAt,e.entryId;
GO
