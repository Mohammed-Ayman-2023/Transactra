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
