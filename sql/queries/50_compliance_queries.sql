USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET NOCOUNT ON;
-- Q-F01 Rules and their alert counts over the past 30 days.
SELECT r.ruleId,r.code,r.name,r.description,r.severity,r.windowMinutes,r.thresholdCount,
       r.thresholdAmount,r.isActive,COUNT(a.alertId) AS alertsLast30Days
FROM dbo.fraud_rules r LEFT JOIN dbo.alerts a ON a.ruleId=r.ruleId
    AND a.createdAt>=DATEADD(day,-30,SYSDATETIME())
GROUP BY r.ruleId,r.code,r.name,r.description,r.severity,r.windowMinutes,r.thresholdCount,r.thresholdAmount,r.isActive ORDER BY r.ruleId;
GO
-- Q-F02 Edit a rule and audit its new settings (rolled back).
BEGIN TRANSACTION;
DECLARE @rule TINYINT=1,@amount DECIMAL(18,2)=5500,@window INT=60,@severity VARCHAR(6)='Medium',@active BIT=1;
UPDATE dbo.fraud_rules SET thresholdAmount=@amount,windowMinutes=@window,severity=@severity,isActive=@active WHERE ruleId=@rule;
IF @@ROWCOUNT=1
BEGIN
    DECLARE @settings NVARCHAR(MAX)=(SELECT @amount amount,@window windowMinutes,@severity severity,@active isActive
                                    FOR JSON PATH,WITHOUT_ARRAY_WRAPPER);
    EXEC dbo.usp_WriteAudit 1,'FraudRuleChanged','FraudRule',@rule,'Success',@settings;
END;
ROLLBACK;
GO
-- Q-F03 LARGE_TRANSFER uses the configured threshold and completed outbound internal transfers.
SELECT t.transferId,t.referenceNo,t.sourceAccountId,t.amount,t.completedAt
FROM dbo.transfers t CROSS JOIN dbo.fraud_rules r
WHERE r.code='LARGE_TRANSFER' AND r.isActive=1 AND t.transferType='Internal' AND t.status IN('Completed','Reversed')
AND t.amount>=r.thresholdAmount;
GO
-- Q-F04 FAN_IN uses distinct senders in the configured window preceding each candidate credit.
SELECT t.transferId,t.destinationAccountId,t.completedAt,activity.senders
FROM dbo.transfers t CROSS JOIN dbo.fraud_rules r
CROSS APPLY (SELECT COUNT(DISTINCT sourceAccountId) senders FROM dbo.transfers x
    WHERE x.destinationAccountId=t.destinationAccountId AND x.transferType='Internal' AND x.status IN('Completed','Reversed')
    AND x.completedAt BETWEEN DATEADD(minute,-r.windowMinutes,t.completedAt) AND t.completedAt) activity
WHERE r.code='FAN_IN' AND r.isActive=1 AND t.transferType='Internal' AND t.status IN('Completed','Reversed')
AND activity.senders>=r.thresholdCount;
GO
-- Q-F05 VELOCITY uses the configured count in each sender's trailing window.
SELECT t.transferId,t.sourceAccountId,t.completedAt,activity.transfers
FROM dbo.transfers t CROSS JOIN dbo.fraud_rules r
CROSS APPLY (SELECT COUNT(*) transfers FROM dbo.transfers x
    WHERE x.sourceAccountId=t.sourceAccountId AND x.transferType='Internal' AND x.status IN('Completed','Reversed')
    AND x.completedAt BETWEEN DATEADD(minute,-r.windowMinutes,t.completedAt) AND t.completedAt) activity
WHERE r.code='VELOCITY' AND r.isActive=1 AND t.transferType='Internal' AND t.status IN('Completed','Reversed')
AND activity.transfers>=r.thresholdCount;
GO
-- Q-F06 Insert an alert and its supporting transfer atomically (rolled back).
BEGIN TRANSACTION;
DECLARE @transfer BIGINT,@account INT,@when DATETIME2(0),@rule TINYINT,@severity VARCHAR(6),@minutes INT;
SELECT TOP(1) @transfer=t.transferId,@account=t.sourceAccountId,@when=t.completedAt,
    @rule=r.ruleId,@severity=r.severity,@minutes=r.windowMinutes
FROM dbo.transfers t CROSS JOIN dbo.fraud_rules r
WHERE r.code='LARGE_TRANSFER' AND r.isActive=1 AND t.transferType='Internal' AND t.status='Completed'
AND t.amount>=r.thresholdAmount ORDER BY t.transferId;
IF @transfer IS NOT NULL
BEGIN
    INSERT dbo.alerts(ruleId,accountId,severity,status,summary,windowStart,windowEnd)
    VALUES(@rule,@account,@severity,'New',N'Outgoing transfer meets the configured amount.',DATEADD(minute,-@minutes,@when),@when);
    DECLARE @alert INT=SCOPE_IDENTITY();
    INSERT dbo.alert_transfers VALUES(@alert,@transfer);
    EXEC dbo.usp_WriteAudit NULL,'AlertCreated','Alert',@alert;
END;
ROLLBACK;
GO
-- Q-F07 Alert queue by severity and age.
DECLARE @severity VARCHAR(6)=NULL,@rule TINYINT=NULL,@status VARCHAR(11)=NULL;
SELECT a.alertId,a.severity,r.name,a.summary,ac.accountNumber,c.fullName,a.createdAt,a.status,cc.caseNumber
FROM dbo.alerts a JOIN dbo.fraud_rules r ON r.ruleId=a.ruleId JOIN dbo.accounts ac ON ac.accountId=a.accountId
LEFT JOIN dbo.customers c ON c.customerId=ac.customerId LEFT JOIN dbo.compliance_cases cc ON cc.caseId=a.caseId
WHERE (@severity IS NULL OR a.severity=@severity) AND (@rule IS NULL OR a.ruleId=@rule)
AND ((@status IS NULL AND a.status<>'Closed') OR @status=a.status)
ORDER BY CASE a.severity WHEN 'High' THEN 1 WHEN 'Medium' THEN 2 ELSE 3 END,a.createdAt,a.alertId;
GO
-- Q-F08 Alert detail and linked transfers.
DECLARE @alert INT=(SELECT MIN(alertId) FROM dbo.alerts WHERE status<>'Closed');
SELECT a.*,r.name AS ruleName,r.description,ac.accountNumber FROM dbo.alerts a
JOIN dbo.fraud_rules r ON r.ruleId=a.ruleId JOIN dbo.accounts ac ON ac.accountId=a.accountId WHERE a.alertId=@alert;
SELECT t.referenceNo,t.completedAt,src.accountNumber AS source,dst.accountNumber AS destination,t.amount,t.status
FROM dbo.alert_transfers x JOIN dbo.transfers t ON t.transferId=x.transferId
JOIN dbo.accounts src ON src.accountId=t.sourceAccountId JOIN dbo.accounts dst ON dst.accountId=t.destinationAccountId
WHERE x.alertId=@alert ORDER BY t.completedAt,t.transferId;

-- Q-F09 Close as false positive and keep the reason in the audit event (rolled back).
BEGIN TRANSACTION;
DECLARE @actor INT=5,@reason NVARCHAR(500)=N'Fictional activity reviewed and explained.';
UPDATE dbo.alerts SET status='Closed',disposition='FalsePositive',closedBy=@actor,closedAt=SYSDATETIME()
WHERE alertId=@alert AND status<>'Closed' AND LEN(TRIM(@reason)) BETWEEN 10 AND 500;
IF @@ROWCOUNT=1
BEGIN
    DECLARE @details NVARCHAR(MAX)=(SELECT @reason AS reason FOR JSON PATH,WITHOUT_ARRAY_WRAPPER);
    EXEC dbo.usp_WriteAudit @actor,'AlertClosed','Alert',@alert,'Success',@details;
END;
ROLLBACK;
GO

-- Q-F10 Case list with ownership, alert counts and age.
SELECT c.caseNumber,c.title,c.status,c.priority,u.displayName AS analyst,COUNT(a.alertId) AS alerts,
       DATEDIFF(day,c.openedAt,SYSDATETIME()) AS ageDays
FROM dbo.compliance_cases c LEFT JOIN dbo.users u ON u.userId=c.assignedTo
LEFT JOIN dbo.alerts a ON a.caseId=c.caseId
GROUP BY c.caseNumber,c.title,c.status,c.priority,u.displayName,c.openedAt
ORDER BY CASE WHEN c.status IN('Cleared','Closed') THEN 1 ELSE 0 END,c.openedAt,c.caseNumber;
GO
-- Q-F11 Open a case from an unassigned alert and track the link (rolled back).
BEGIN TRANSACTION;
DECLARE @actor INT=5,@alert INT,@case INT,@caseNumber VARCHAR(15)='CASE-2099-9999';
SELECT TOP(1) @alert=alertId FROM dbo.alerts WITH(UPDLOCK,HOLDLOCK)
WHERE caseId IS NULL AND status<>'Closed' ORDER BY alertId;
IF @alert IS NOT NULL
BEGIN
    INSERT dbo.compliance_cases(caseNumber,title,status,priority,assignedTo,openedBy)
    SELECT @caseNumber,N'Review fictional flagged transfers','Open',severity,@actor,@actor FROM dbo.alerts WHERE alertId=@alert;
    SET @case=SCOPE_IDENTITY();
    UPDATE dbo.alerts SET caseId=@case,status='UnderReview' WHERE alertId=@alert;
    INSERT dbo.case_notes(caseId,writtenBy,actionType,noteText)
    VALUES(@case,@actor,'AlertLinked',N'Linked the originating alert.');
    EXEC dbo.usp_WriteAudit @actor,'CaseOpened','Case',@case;
END;
ROLLBACK;
GO
-- Q-F12 Case, timeline and linked alerts.
DECLARE @case INT=(SELECT MIN(caseId) FROM dbo.compliance_cases);
SELECT c.*,u.displayName AS analyst FROM dbo.compliance_cases c
LEFT JOIN dbo.users u ON u.userId=c.assignedTo WHERE c.caseId=@case;
SELECT n.actionType,n.noteText,n.createdAt,u.displayName FROM dbo.case_notes n
LEFT JOIN dbo.users u ON u.userId=n.writtenBy WHERE n.caseId=@case ORDER BY n.createdAt,n.noteId;
SELECT a.alertId,a.status,a.severity,a.summary,ac.accountNumber,ac.status AS accountStatus
FROM dbo.alerts a JOIN dbo.accounts ac ON ac.accountId=a.accountId WHERE a.caseId=@case;

-- Q-F13 Add a timeline note (rolled back).
DECLARE @actor INT=5;
BEGIN TRANSACTION;
IF @case IS NOT NULL
BEGIN
    INSERT dbo.case_notes(caseId,writtenBy,actionType,noteText)
    VALUES(@case,@actor,'Note',N'Reviewed the fictional transaction evidence.');
    EXEC dbo.usp_WriteAudit @actor,'CaseNoteAdded','Case',@case;
END;
ROLLBACK;
GO
-- Q-F14 Close a case with a resolution and close all remaining alerts atomically (rolled back).
DECLARE @actor INT=5,@case INT=(SELECT MIN(caseId) FROM dbo.compliance_cases WHERE status NOT IN('Closed','Cleared')),
        @resolution NVARCHAR(1000)=N'Fictional transfer patterns were confirmed and evidence was reviewed.';
BEGIN TRANSACTION;
UPDATE dbo.compliance_cases SET status='Closed',closedAt=SYSDATETIME(),resolution=@resolution
WHERE caseId=@case AND status NOT IN('Closed','Cleared') AND LEN(TRIM(@resolution))>=20;
IF @@ROWCOUNT=1
BEGIN
    UPDATE dbo.alerts SET status='Closed',disposition='Suspicious',closedAt=SYSDATETIME(),closedBy=@actor
    WHERE caseId=@case AND status<>'Closed';
    INSERT dbo.case_notes(caseId,writtenBy,actionType,noteText) VALUES(@case,@actor,'StatusChange',@resolution);
    EXEC dbo.usp_WriteAudit @actor,'CaseClosed','Case',@case;
END;
ROLLBACK;
GO
-- Q-F15 Freeze an active account linked to the analyst's open case (rolled back).
DECLARE @actor INT=5,@case INT,@account INT;
BEGIN TRANSACTION;
SELECT TOP(1) @case=c.caseId,@account=a.accountId FROM dbo.compliance_cases c WITH(UPDLOCK,HOLDLOCK)
JOIN dbo.alerts a ON a.caseId=c.caseId JOIN dbo.accounts ac ON ac.accountId=a.accountId
WHERE c.assignedTo=@actor AND c.status NOT IN('Cleared','Closed') AND ac.status='Active' AND ac.isInternal=0
ORDER BY c.caseId,a.alertId;
UPDATE dbo.accounts SET status='Frozen' WHERE accountId=@account AND status='Active' AND isInternal=0;
IF @@ROWCOUNT=1
BEGIN
    INSERT dbo.case_notes(caseId,writtenBy,actionType,noteText)
    VALUES(@case,@actor,'AccountFrozen',CONCAT(N'Froze account ',@account,N' pending review of fictional activity.'));
    EXEC dbo.usp_WriteAudit @actor,'AccountFrozen','Case',@case;
END;
ROLLBACK;
GO
