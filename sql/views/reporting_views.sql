-- =====================================================================
-- Transactra Phase 2: Reporting Views (#34, FR-27)
-- Grants SELECT only on these views to app_web.
-- =====================================================================
USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

CREATE OR ALTER VIEW dbo.vw_DailyTransferVolume
AS
SELECT CAST(t.completedAt AS DATE) AS [day],
       COUNT(*) AS transfers,
       COALESCE(SUM(t.amount), CAST(0 AS DECIMAL(18,2))) AS valueEGP
FROM dbo.transfers t
WHERE t.status IN ('Completed', 'Reversed')
  AND t.completedAt IS NOT NULL
GROUP BY CAST(t.completedAt AS DATE);
GO

CREATE OR ALTER VIEW dbo.vw_TransferStatusSummary
AS
SELECT CAST(t.requestedAt AS DATE) AS [day],
       t.transferType,
       t.status,
       t.rejectionCode,
       COUNT(*) AS transfers,
       COALESCE(SUM(t.amount), CAST(0 AS DECIMAL(18,2))) AS valueEGP
FROM dbo.transfers t
GROUP BY CAST(t.requestedAt AS DATE), t.transferType, t.status, t.rejectionCode;
GO

CREATE OR ALTER VIEW dbo.vw_AlertsByRule
AS
SELECT CAST(a.createdAt AS DATE) AS [day],
       r.ruleId,
       r.code AS ruleCode,
       r.name AS ruleName,
       a.status,
       COUNT(*) AS alerts
FROM dbo.alerts a
JOIN dbo.fraud_rules r ON r.ruleId = a.ruleId
GROUP BY CAST(a.createdAt AS DATE), r.ruleId, r.code, r.name, a.status;
GO

CREATE OR ALTER VIEW dbo.vw_CaseSummary
AS
SELECT CAST(c.openedAt AS DATE) AS [day],
       c.status,
       COALESCE(u.displayName, N'Unassigned') AS analyst,
       COUNT(*) AS cases,
       AVG(CASE WHEN c.closedAt IS NOT NULL
                THEN DATEDIFF(hour, c.openedAt, c.closedAt) / 24.0 END) AS avgDaysToResolve,
       SUM(DATEDIFF_BIG(hour, c.openedAt, c.closedAt)) AS resolvedHours,
       COUNT(c.closedAt) AS resolvedCases
FROM dbo.compliance_cases c
LEFT JOIN dbo.users u ON u.userId = c.assignedTo
GROUP BY CAST(c.openedAt AS DATE), c.status, u.displayName;
GO

CREATE OR ALTER VIEW dbo.vw_BalanceSummary
AS
SELECT a.accountType,
       IIF(a.isInternal = 1, N'Bank Funding', N'Customers') AS ownerGroup,
       COUNT(*) AS accounts,
       COALESCE(SUM(a.balance), CAST(0 AS DECIMAL(18,2))) AS balanceEGP
FROM dbo.accounts a
GROUP BY a.accountType, a.isInternal;
GO

CREATE OR ALTER VIEW dbo.vw_ApplicationSummary
AS
SELECT CAST(ka.submittedAt AS DATE) AS [day],
       ka.status,
       COUNT(*) AS applications,
       AVG(CASE WHEN ka.decidedAt IS NOT NULL
                THEN DATEDIFF(minute, ka.submittedAt, ka.decidedAt) / 60.0 END) AS avgDecisionHours,
       SUM(DATEDIFF_BIG(minute, ka.submittedAt, ka.decidedAt)) AS decisionMinutes,
       COUNT(ka.decidedAt) AS decidedApplications
FROM dbo.kyc_applications ka
GROUP BY CAST(ka.submittedAt AS DATE), ka.status;
GO

CREATE OR ALTER VIEW dbo.vw_LatestReconciliation
AS
SELECT TOP(1)
       r.runId,
       r.startedAt,
       r.finishedAt,
       r.status,
       u.displayName AS runBy,
       r.accountsChecked,
       r.transfersChecked,
       r.exceptionsFound
FROM dbo.reconciliation_runs r
JOIN dbo.users u ON u.userId = r.runBy
ORDER BY r.startedAt DESC, r.runId DESC;
GO

GRANT SELECT ON dbo.vw_DailyTransferVolume   TO app_web;
GRANT SELECT ON dbo.vw_TransferStatusSummary TO app_web;
GRANT SELECT ON dbo.vw_AlertsByRule          TO app_web;
GRANT SELECT ON dbo.vw_CaseSummary           TO app_web;
GRANT SELECT ON dbo.vw_BalanceSummary        TO app_web;
GRANT SELECT ON dbo.vw_ApplicationSummary    TO app_web;
GRANT SELECT ON dbo.vw_LatestReconciliation  TO app_web;
GO
