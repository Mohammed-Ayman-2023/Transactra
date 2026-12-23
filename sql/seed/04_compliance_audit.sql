USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRANSACTION;
DECLARE @lock INT;
EXEC @lock=sys.sp_getapplock @Resource='Transactra.Seed.Compliance',@LockMode='Exclusive',@LockOwner='Transaction';
IF @lock<0 THROW 51330,'Unable to lock the compliance seed.',1;
IF (SELECT COUNT(*) FROM dbo.fraud_rules WHERE ruleId BETWEEN 1 AND 5)<>5
   OR NOT EXISTS(SELECT 1 FROM dbo.accounts WHERE isInternal=0)
   OR NOT EXISTS(SELECT 1 FROM dbo.users WHERE userId=5)
    THROW 51331,'Run the reference, access and onboarding seeds first.',1;

DECLARE @anchor DATETIME2(0) = COALESCE((SELECT openedAt FROM dbo.compliance_cases WHERE caseNumber='CASE-2026-0001'),
    DATEADD(day,-12,CONVERT(datetime2(0),CONVERT(date,SYSDATETIME()))));
DECLARE @cases TABLE(slot INT PRIMARY KEY,caseNumber VARCHAR(15),title NVARCHAR(100),status VARCHAR(10),priority VARCHAR(6),assignedTo INT);
INSERT @cases VALUES
    (1,'CASE-2026-0001',N'Incoming transfers from several customers','Open','High',5),
    (2,'CASE-2026-0002',N'High value transfer review','Open','Medium',6),
    (3,'CASE-2026-0003',N'Outgoing transfer bursts','InReview','Medium',5),
    (4,'CASE-2026-0004',N'Recently opened account activity','InReview','High',6),
    (5,'CASE-2026-0005',N'Repeated round amounts','InReview','Low',5),
    (6,'CASE-2026-0006',N'Escalated burst of incoming transfers','Escalated','High',7),
    (7,'CASE-2026-0007',N'Verified shared household payments','Cleared','Medium',6),
    (8,'CASE-2026-0008',N'Confirmed synthetic pattern','Closed','High',5);
INSERT dbo.compliance_cases(caseNumber,title,status,priority,assignedTo,openedBy,openedAt,closedAt,resolution)
SELECT s.caseNumber,s.title,s.status,s.priority,s.assignedTo,5,DATEADD(hour,(s.slot-1)*8,@anchor),
       IIF(s.slot>=7,DATEADD(day,4,@anchor),NULL),
       CASE s.slot WHEN 7 THEN N'The transfer evidence showed routine fictional household payments.'
                   WHEN 8 THEN N'The linked fictional transfers supported the escalated pattern.' END
FROM @cases s WHERE NOT EXISTS(SELECT 1 FROM dbo.compliance_cases c WHERE c.caseNumber=s.caseNumber);

-- Match the official planted transfer patterns from #1 by exact referenceNo prefixes (never by assumed transferId).
-- Additional matched posted transfers fill up to 30 alert slots; falls back safely if no transfers are present yet.
DECLARE @candidates TABLE(slot INT PRIMARY KEY,ruleId TINYINT,accountId INT,transferId BIGINT,ended DATETIME2(0),started DATETIME2(0),isPlanted BIT);
;WITH planted AS (
    -- Official FAN_IN pattern: trigger on TRX-SEED-FANIN-5, target = destinationAccountId
    SELECT 3 AS ruleId, t.destinationAccountId AS accountId, t.transferId, t.completedAt AS ended,
           DATEADD(minute, -r.windowMinutes, t.completedAt) AS started, CAST(1 AS BIT) AS isPlanted, 1 AS ord
    FROM dbo.transfers t JOIN dbo.fraud_rules r ON r.code='FAN_IN'
    WHERE t.referenceNo = 'TRX-SEED-FANIN-5' AND t.status IN ('Completed','Reversed')
    UNION ALL
    -- Official VELOCITY pattern: trigger on TRX-SEED-VEL-5, target = sourceAccountId
    SELECT 2 AS ruleId, t.sourceAccountId AS accountId, t.transferId, t.completedAt AS ended,
           DATEADD(minute, -r.windowMinutes, t.completedAt) AS started, CAST(1 AS BIT) AS isPlanted, 2 AS ord
    FROM dbo.transfers t JOIN dbo.fraud_rules r ON r.code='VELOCITY'
    WHERE t.referenceNo = 'TRX-SEED-VEL-5' AND t.status IN ('Completed','Reversed')
    UNION ALL
    -- Official ROUND_AMOUNTS pattern: trigger on TRX-SEED-ROUND-3, target = sourceAccountId
    SELECT 5 AS ruleId, t.sourceAccountId AS accountId, t.transferId, t.completedAt AS ended,
           DATEADD(minute, -r.windowMinutes, t.completedAt) AS started, CAST(1 AS BIT) AS isPlanted, 3 AS ord
    FROM dbo.transfers t JOIN dbo.fraud_rules r ON r.code='ROUND_AMOUNTS'
    WHERE t.referenceNo = 'TRX-SEED-ROUND-3' AND t.status IN ('Completed','Reversed')
    UNION ALL
    -- Official LARGE_TRANSFER pattern: all TRX-SEED-LARGE-% transfers
    SELECT 1 AS ruleId, t.sourceAccountId AS accountId, t.transferId, t.completedAt AS ended,
           DATEADD(minute, -r.windowMinutes, t.completedAt) AS started, CAST(1 AS BIT) AS isPlanted, 4 AS ord
    FROM dbo.transfers t JOIN dbo.fraud_rules r ON r.code='LARGE_TRANSFER'
    WHERE t.referenceNo LIKE 'TRX-SEED-LARGE-%' AND t.status IN ('Completed','Reversed')
    UNION ALL
    -- Earlier FAN_IN / VELOCITY / ROUND_AMOUNTS planted rows for rich alert history if needed
    SELECT 3, t.destinationAccountId, t.transferId, t.completedAt, DATEADD(minute, -r.windowMinutes, t.completedAt), CAST(1 AS BIT), 5
    FROM dbo.transfers t JOIN dbo.fraud_rules r ON r.code='FAN_IN'
    WHERE t.referenceNo LIKE 'TRX-SEED-FANIN-%' AND t.referenceNo <> 'TRX-SEED-FANIN-5' AND t.status IN ('Completed','Reversed')
    UNION ALL
    SELECT 2, t.sourceAccountId, t.transferId, t.completedAt, DATEADD(minute, -r.windowMinutes, t.completedAt), CAST(1 AS BIT), 6
    FROM dbo.transfers t JOIN dbo.fraud_rules r ON r.code='VELOCITY'
    WHERE t.referenceNo LIKE 'TRX-SEED-VEL-%' AND t.referenceNo <> 'TRX-SEED-VEL-5' AND t.status IN ('Completed','Reversed')
    UNION ALL
    SELECT 5, t.sourceAccountId, t.transferId, t.completedAt, DATEADD(minute, -r.windowMinutes, t.completedAt), CAST(1 AS BIT), 7
    FROM dbo.transfers t JOIN dbo.fraud_rules r ON r.code='ROUND_AMOUNTS'
    WHERE t.referenceNo LIKE 'TRX-SEED-ROUND-%' AND t.referenceNo <> 'TRX-SEED-ROUND-3' AND t.status IN ('Completed','Reversed')
), posted AS (
    SELECT * FROM dbo.transfers WHERE transferType='Internal' AND status IN('Completed','Reversed')
), extra_matches AS (
    SELECT r.ruleId,target.accountId,t.transferId,t.completedAt AS ended,
           DATEADD(minute,-r.windowMinutes,t.completedAt) AS started, CAST(0 AS BIT) AS isPlanted, 10 AS ord
    FROM posted t CROSS JOIN dbo.fraud_rules r
    JOIN dbo.accounts source ON source.accountId=t.sourceAccountId
    CROSS APPLY (SELECT IIF(r.code='FAN_IN',t.destinationAccountId,t.sourceAccountId) AS accountId) target
    CROSS APPLY (
        SELECT COUNT(*) AS activity,COUNT(DISTINCT x.sourceAccountId) AS senders,
               COUNT(CASE WHEN x.amount%1000=0 THEN 1 END) AS roundAmounts
        FROM posted x
        WHERE x.completedAt BETWEEN DATEADD(minute,-r.windowMinutes,t.completedAt) AND t.completedAt
          AND ((r.code='FAN_IN' AND x.destinationAccountId=t.destinationAccountId)
               OR (r.code<>'FAN_IN' AND x.sourceAccountId=t.sourceAccountId))
    ) activity
    WHERE r.isActive=1 AND t.referenceNo NOT LIKE 'TRX-SEED-%' AND (
        (r.code='LARGE_TRANSFER' AND t.amount>=r.thresholdAmount)
        OR (r.code='VELOCITY' AND activity.activity>=r.thresholdCount)
        OR (r.code='FAN_IN' AND activity.senders>=r.thresholdCount)
        OR (r.code='NEW_ACCOUNT_LARGE' AND t.amount>=r.thresholdAmount
            AND t.completedAt BETWEEN source.openedAt AND DATEADD(minute,r.windowMinutes,source.openedAt))
        OR (r.code='ROUND_AMOUNTS' AND t.amount%1000=0 AND activity.roundAmounts>=r.thresholdCount)
    )
), combined AS (
    SELECT * FROM planted
    UNION ALL
    SELECT * FROM extra_matches
)
INSERT @candidates
SELECT TOP(30) ROW_NUMBER() OVER(ORDER BY ord, ruleId, ended, transferId), ruleId, accountId, transferId, ended, started, isPlanted
FROM combined ORDER BY ord, ruleId, ended, transferId;

DECLARE @slots TABLE(slot INT PRIMARY KEY, marker NVARCHAR(40), caseId INT NULL);
INSERT @slots
SELECT s.slot,CONCAT(N'P1 demo alert ',RIGHT(CONCAT('0',s.slot),2),N' | '),c.caseId
FROM (VALUES(1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12),(13),(14),(15),
    (16),(17),(18),(19),(20),(21),(22),(23),(24),(25),(26),(27),(28),(29),(30)) s(slot)
LEFT JOIN @cases sc ON sc.slot=CASE WHEN s.slot BETWEEN 16 AND 21 THEN s.slot-15
                                  WHEN s.slot BETWEEN 22 AND 27 THEN 7 WHEN s.slot>=28 THEN 8 END
LEFT JOIN dbo.compliance_cases c ON c.caseNumber=sc.caseNumber;

DECLARE @fallback TABLE(slot INT PRIMARY KEY, accountId INT);
INSERT @fallback
SELECT TOP(30) ROW_NUMBER() OVER(ORDER BY accountId),accountId
FROM dbo.accounts WHERE isInternal=0 ORDER BY accountId;
DECLARE @firstAccount INT=(SELECT MIN(accountId) FROM @fallback);

INSERT dbo.alerts(ruleId,accountId,caseId,severity,status,disposition,summary,windowStart,windowEnd,createdAt,closedAt,closedBy)
SELECT r.ruleId,COALESCE(m.accountId,f.accountId,@firstAccount),s.caseId,r.severity,
       CASE WHEN s.slot<=15 THEN 'New' WHEN s.slot<=21 THEN 'UnderReview' ELSE 'Closed' END,
       CASE WHEN s.slot BETWEEN 22 AND 27 THEN 'FalsePositive' WHEN s.slot>=28 THEN 'Suspicious' END,
       s.marker+CASE WHEN m.transferId IS NULL THEN CONCAT(N'Sample ',r.name,N'; awaiting transfer fixture.')
                     ELSE CONCAT(r.name,N' met the configured threshold in the transfer seed.') END,
       COALESCE(m.started,DATEADD(minute,-r.windowMinutes,ts.stamp)),
       COALESCE(m.ended,ts.stamp),ts.stamp,IIF(s.slot>21,DATEADD(hour,6,ts.stamp),NULL),IIF(s.slot>21,5,NULL)
FROM @slots s LEFT JOIN @candidates m ON m.slot=s.slot LEFT JOIN @fallback f ON f.slot=s.slot
JOIN dbo.fraud_rules r ON r.ruleId=COALESCE(m.ruleId,1+(s.slot-1)%5)
CROSS APPLY (SELECT CASE WHEN s.slot BETWEEN 16 AND 21 THEN DATEADD(hour,(s.slot-16)*8-1,@anchor)
    WHEN s.slot BETWEEN 22 AND 27 THEN DATEADD(hour,46,@anchor) WHEN s.slot>=28 THEN DATEADD(hour,54,@anchor)
    ELSE COALESCE(m.ended,DATEADD(hour,s.slot,@anchor)) END AS stamp) ts
WHERE NOT EXISTS(SELECT 1 FROM dbo.alerts a WHERE LEFT(a.summary,LEN(s.marker)+1)=s.marker);

-- Enrich placeholders if transfers become available on a later run.
UPDATE a SET ruleId=m.ruleId,accountId=m.accountId,severity=r.severity,windowStart=m.started,windowEnd=m.ended,
    summary=CONCAT(s.marker,r.name,N' met the configured threshold in the transfer seed.')
FROM dbo.alerts a JOIN @slots s ON LEFT(a.summary,LEN(s.marker)+1)=s.marker
JOIN @candidates m ON m.slot=s.slot JOIN dbo.fraud_rules r ON r.ruleId=m.ruleId
WHERE a.summary LIKE N'%awaiting transfer fixture.' AND NOT EXISTS(SELECT 1 FROM dbo.alert_transfers x WHERE x.alertId=a.alertId);

-- Phase 1 queue includes the triggering transfer, and supporting transfers for aggregate rules.
INSERT dbo.alert_transfers(alertId,transferId)
SELECT a.alertId,t.transferId
FROM @slots s JOIN @candidates m ON m.slot=s.slot JOIN dbo.alerts a ON LEFT(a.summary,LEN(s.marker)+1)=s.marker
JOIN dbo.fraud_rules r ON r.ruleId=a.ruleId JOIN dbo.transfers t ON
    t.transferId=m.transferId OR (
        t.transferType='Internal' AND t.status IN('Completed','Reversed') AND t.completedAt BETWEEN a.windowStart AND a.windowEnd
        AND ((r.code='FAN_IN' AND t.destinationAccountId=a.accountId)
            OR (r.code='VELOCITY' AND t.sourceAccountId=a.accountId)
            OR (r.code='ROUND_AMOUNTS' AND t.sourceAccountId=a.accountId AND t.amount%1000=0))
    )
WHERE a.ruleId=m.ruleId AND a.windowEnd=m.ended AND a.accountId=m.accountId
AND NOT EXISTS(SELECT 1 FROM dbo.alert_transfers x WHERE x.alertId=a.alertId AND x.transferId=t.transferId);

INSERT dbo.case_notes(caseId,writtenBy,actionType,noteText,createdAt)
SELECT c.caseId,s.assignedTo,n.kind,n.note,DATEADD(hour,n.hours,c.openedAt)
FROM @cases s JOIN dbo.compliance_cases c ON c.caseNumber=s.caseNumber
CROSS APPLY (VALUES
    ('AlertLinked',N'Linked the original fictional activity alert.',1),
    ('Note',N'Reviewed account history and transfer evidence.',2),
    ('Reassigned',N'Assigned the case to the analyst on duty.',3),
    (CASE s.slot WHEN 4 THEN 'AccountFrozen' WHEN 6 THEN 'Escalation' ELSE 'StatusChange' END,
     CASE s.slot WHEN 4 THEN N'Recorded a historical freeze during the review.'
                 WHEN 6 THEN N'Escalated after examining the related transfers.'
                 ELSE N'Recorded the current review status.' END,4)) n(kind,note,hours)
WHERE NOT EXISTS(SELECT 1 FROM dbo.case_notes existing
    WHERE existing.caseId=c.caseId AND existing.actionType=n.kind AND existing.noteText=n.note);

DECLARE @runs TABLE(slot INT PRIMARY KEY,started DATETIME2(0),status VARCHAR(10),actor INT);
INSERT @runs VALUES(1,DATEADD(day,3,@anchor),'Pass',1),(2,DATEADD(day,5,@anchor),'Exceptions',7),(3,DATEADD(day,8,@anchor),'Pass',1);
INSERT dbo.reconciliation_runs(runBy,startedAt,finishedAt,status,accountsChecked,transfersChecked,exceptionsFound)
SELECT p.actor,p.started,DATEADD(second,12,p.started),p.status,
       (SELECT COUNT(*) FROM dbo.accounts),(SELECT COUNT(*) FROM dbo.transfers),IIF(p.slot=2,1,0)
FROM @runs p WHERE NOT EXISTS(SELECT 1 FROM dbo.reconciliation_runs r WHERE r.startedAt=p.started AND r.runBy=p.actor);
INSERT dbo.reconciliation_exceptions(runId,exceptionType,accountId,expectedValue,actualValue)
SELECT r.runId,'BalanceMismatch',@firstAccount,4500,4490
FROM @runs p JOIN dbo.reconciliation_runs r ON r.startedAt=p.started AND r.runBy=p.actor WHERE p.slot=2
AND NOT EXISTS(SELECT 1 FROM dbo.reconciliation_exceptions e WHERE e.runId=r.runId AND e.exceptionType='BalanceMismatch');

DECLARE @events TABLE(actor INT NULL, action VARCHAR(40), entity VARCHAR(30), ref VARCHAR(30), whenAt DATETIME2(0));
INSERT @events SELECT 1,'UserCreated','User',CONVERT(VARCHAR(30),userId),@anchor FROM dbo.users WHERE userId BETWEEN 2 AND 8;
INSERT @events SELECT TOP(12) decidedBy,'ApplicationDecided','Application',CONVERT(VARCHAR(30),applicationId),decidedAt
    FROM dbo.kyc_applications WHERE decidedBy IS NOT NULL ORDER BY applicationId;
INSERT @events SELECT TOP(10) 2,'AccountOpened','Account',accountNumber,openedAt FROM dbo.accounts WHERE isInternal=0 ORDER BY accountId;
INSERT @events SELECT TOP(10) initiatedBy,IIF(status='Rejected','TransferRejected','TransferCompleted'),'Transfer',referenceNo,requestedAt
    FROM dbo.transfers ORDER BY transferId;
INSERT @events SELECT NULL,'AlertCreated','Alert',CONVERT(VARCHAR(30),a.alertId),a.createdAt
    FROM dbo.alerts a JOIN @slots s ON LEFT(a.summary,LEN(s.marker)+1)=s.marker;
INSERT @events SELECT a.closedBy,'AlertClosed','Alert',CONVERT(VARCHAR(30),a.alertId),a.closedAt
    FROM dbo.alerts a JOIN @slots s ON LEFT(a.summary,LEN(s.marker)+1)=s.marker WHERE a.status='Closed';
INSERT @events SELECT c.openedBy,'CaseOpened','Case',c.caseNumber,c.openedAt FROM dbo.compliance_cases c JOIN @cases s ON s.caseNumber=c.caseNumber;
INSERT @events SELECT c.assignedTo,'CaseClosed','Case',c.caseNumber,c.closedAt
    FROM dbo.compliance_cases c JOIN @cases s ON s.caseNumber=c.caseNumber WHERE s.slot>=7;
INSERT @events SELECT r.runBy,'ReconciliationRun','Reconciliation',CONVERT(VARCHAR(30),r.runId),r.finishedAt
    FROM dbo.reconciliation_runs r JOIN @runs p ON p.started=r.startedAt AND p.actor=r.runBy;

INSERT dbo.audit_logs(performedBy,actionType,entityType,entityId,outcome,details,occurredAt)
SELECT e.actor,e.action,e.entity,e.ref,IIF(e.action='TransferRejected','Failed','Success'),
       N'{"source":"P1 compliance seed","fictional":true}',e.whenAt
FROM @events e WHERE NOT EXISTS(
    SELECT 1 FROM dbo.audit_logs l WHERE l.actionType=e.action AND l.entityType=e.entity AND l.entityId=e.ref
    AND l.details=N'{"source":"P1 compliance seed","fictional":true}');
COMMIT;
