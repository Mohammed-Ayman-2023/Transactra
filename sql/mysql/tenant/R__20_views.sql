-- Applied to every organization database by the migration runner (src/Transactra.Web/Platform/Migrator.cs)
-- and by build_database_mysql.sql for the single-database build. No USE statement: runs in the current database.
-- =====================================================================
-- Transactra (MySQL): views.
-- Port of sql/views/accounts_views.sql, sql/views/reporting_views.sql and vw_AuditSearch
-- from sql/procedures/60_reporting.sql. OUTER APPLY -> LEFT JOIN LATERAL, TOP(1) -> LIMIT 1.
-- Dates use server local time (NOW()/CURDATE()), the same clock the transfer procedures use.
-- =====================================================================
CREATE OR REPLACE VIEW vw_CustomerSearch AS
SELECT c.customerId, c.userId, c.fullName, u.email, c.phone, c.city, c.status, c.riskLevel, c.tierId
FROM customers c JOIN users u ON u.userId = c.userId;

CREATE OR REPLACE VIEW vw_MyAccounts AS
SELECT a.accountId, a.customerId, c.userId, a.accountNumber, a.accountType, a.status, a.balance,
       COALESCE(k.overdraftLimit, 0) AS overdraftLimit, s.interestRateLabel, w.maxBalance,
       CASE WHEN a.status = 'Active' THEN a.balance + COALESCE(k.overdraftLimit, 0) ELSE 0 END AS available,
       t.maxSingleTransfer, t.dailyTransferLimit,
       CASE WHEN t.dailyTransferLimit > COALESCE(o.usedToday, 0)
            THEN t.dailyTransferLimit - COALESCE(o.usedToday, 0) ELSE 0 END AS remainingDaily,
       CASE WHEN s.monthlyWithdrawalLimit > o.withdrawals
            THEN s.monthlyWithdrawalLimit - o.withdrawals ELSE 0 END AS remainingWithdrawals
FROM accounts a
JOIN customers c ON c.customerId = a.customerId
LEFT JOIN kyc_tiers t ON t.tierId = c.tierId
LEFT JOIN checking_accounts k ON k.accountId = a.accountId
LEFT JOIN savings_accounts s ON s.accountId = a.accountId
LEFT JOIN wallet_accounts w ON w.accountId = a.accountId
LEFT JOIN LATERAL (
    SELECT SUM(CASE WHEN x.completedAt >= CURDATE() THEN x.amount ELSE 0 END) AS usedToday,
           COUNT(*) AS withdrawals
    FROM transfers x
    WHERE x.sourceAccountId = a.accountId AND x.transferType = 'Internal' AND x.status = 'Completed'
      AND x.completedAt >= DATE_FORMAT(CURDATE(), '%Y-%m-01')
      AND x.completedAt < CURDATE() + INTERVAL 1 DAY
) o ON TRUE;

CREATE OR REPLACE VIEW vw_DailyTransferVolume AS
SELECT CAST(t.completedAt AS DATE) AS `day`,
       COUNT(*) AS transfers,
       COALESCE(SUM(t.amount), 0) AS valueEGP
FROM transfers t
WHERE t.status IN ('Completed', 'Reversed') AND t.completedAt IS NOT NULL
GROUP BY CAST(t.completedAt AS DATE);

CREATE OR REPLACE VIEW vw_TransferStatusSummary AS
SELECT CAST(t.requestedAt AS DATE) AS `day`, t.transferType, t.status, t.rejectionCode,
       COUNT(*) AS transfers, COALESCE(SUM(t.amount), 0) AS valueEGP
FROM transfers t
GROUP BY CAST(t.requestedAt AS DATE), t.transferType, t.status, t.rejectionCode;

CREATE OR REPLACE VIEW vw_AlertsByRule AS
SELECT CAST(a.createdAt AS DATE) AS `day`, r.ruleId, r.code AS ruleCode, r.name AS ruleName, a.status,
       COUNT(*) AS alerts
FROM alerts a JOIN fraud_rules r ON r.ruleId = a.ruleId
GROUP BY CAST(a.createdAt AS DATE), r.ruleId, r.code, r.name, a.status;

CREATE OR REPLACE VIEW vw_CaseSummary AS
SELECT CAST(c.openedAt AS DATE) AS `day`, c.status, COALESCE(u.displayName, 'Unassigned') AS analyst,
       COUNT(*) AS cases,
       AVG(CASE WHEN c.closedAt IS NOT NULL THEN TIMESTAMPDIFF(HOUR, c.openedAt, c.closedAt) / 24.0 END) AS avgDaysToResolve,
       SUM(TIMESTAMPDIFF(HOUR, c.openedAt, c.closedAt)) AS resolvedHours,
       COUNT(c.closedAt) AS resolvedCases
FROM compliance_cases c LEFT JOIN users u ON u.userId = c.assignedTo
GROUP BY CAST(c.openedAt AS DATE), c.status, u.displayName;

CREATE OR REPLACE VIEW vw_BalanceSummary AS
SELECT a.accountType, IF(a.isInternal, 'Bank Funding', 'Customers') AS ownerGroup,
       COUNT(*) AS accounts, COALESCE(SUM(a.balance), 0) AS balanceEGP
FROM accounts a
GROUP BY a.accountType, a.isInternal;

CREATE OR REPLACE VIEW vw_ApplicationSummary AS
SELECT CAST(ka.submittedAt AS DATE) AS `day`, ka.status, COUNT(*) AS applications,
       AVG(CASE WHEN ka.decidedAt IS NOT NULL THEN TIMESTAMPDIFF(MINUTE, ka.submittedAt, ka.decidedAt) / 60.0 END) AS avgDecisionHours,
       SUM(TIMESTAMPDIFF(MINUTE, ka.submittedAt, ka.decidedAt)) AS decisionMinutes,
       COUNT(ka.decidedAt) AS decidedApplications
FROM kyc_applications ka
GROUP BY CAST(ka.submittedAt AS DATE), ka.status;

CREATE OR REPLACE VIEW vw_LatestReconciliation AS
SELECT r.runId, r.startedAt, r.finishedAt, r.status, u.displayName AS runBy,
       r.accountsChecked, r.transfersChecked, r.exceptionsFound
FROM reconciliation_runs r JOIN users u ON u.userId = r.runBy
ORDER BY r.startedAt DESC, r.runId DESC
LIMIT 1;

CREATE OR REPLACE VIEW vw_AuditSearch AS
SELECT l.auditId, l.occurredAt, l.performedBy, COALESCE(u.displayName, 'System') AS actorName,
       l.actionType, l.entityType, l.entityId, l.outcome, l.details
FROM audit_logs l LEFT JOIN users u ON u.userId = l.performedBy;
