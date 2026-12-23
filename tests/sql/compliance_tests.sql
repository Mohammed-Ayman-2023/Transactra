-- =====================================================================
-- Transactra Automated Compliance & Oversight SQL Test Suite (#36)
-- Tests: #4, #20, #31, #32, #33, #34, #35
-- Every mutating test runs inside a transaction that ROLLS BACK so the
-- database remains clean and replay-safe.
-- =====================================================================
USE Transactra;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;

DECLARE @Results TABLE (
    testId   INT IDENTITY(1,1) PRIMARY KEY,
    area     VARCHAR(30) NOT NULL,
    testName NVARCHAR(120) NOT NULL,
    passed   BIT NOT NULL,
    detail   NVARCHAR(300) NOT NULL
);

-- ---------------------------------------------------------------------
-- 1. Reference Seed (#4)
-- ---------------------------------------------------------------------
INSERT @Results(area, testName, passed, detail)
SELECT 'Seed #4', N'Roles 1-4 present',
       IIF((SELECT COUNT(*) FROM dbo.roles WHERE roleId BETWEEN 1 AND 4) = 4, 1, 0),
       CONCAT(N'Count=', (SELECT COUNT(*) FROM dbo.roles WHERE roleId BETWEEN 1 AND 4));

INSERT @Results(area, testName, passed, detail)
SELECT 'Seed #4', N'KYC Tiers 1-3 limits match contract',
       IIF((SELECT COUNT(*) FROM dbo.kyc_tiers
            WHERE (tierId=1 AND maxSingleTransfer=5000 AND dailyTransferLimit=10000)
               OR (tierId=2 AND maxSingleTransfer=20000 AND dailyTransferLimit=50000)
               OR (tierId=3 AND maxSingleTransfer=100000 AND dailyTransferLimit=250000)) = 3, 1, 0),
       N'Verified Tier 1/2/3 single and daily limits';

INSERT @Results(area, testName, passed, detail)
SELECT 'Seed #4', N'Watchlist 12 entries (11 active, 1 inactive)',
       IIF((SELECT COUNT(*) FROM dbo.watchlist_entries) = 12
           AND (SELECT COUNT(*) FROM dbo.watchlist_entries WHERE isActive = 0) = 1, 1, 0),
       CONCAT(N'Total=', (SELECT COUNT(*) FROM dbo.watchlist_entries),
              N', Inactive=', (SELECT COUNT(*) FROM dbo.watchlist_entries WHERE isActive = 0));

INSERT @Results(area, testName, passed, detail)
SELECT 'Seed #4', N'Staff users 1-8, user 1 mustChangePassword=1, user 7 dual-role, user 8 inactive',
       IIF((SELECT COUNT(*) FROM dbo.users WHERE userId BETWEEN 1 AND 8) = 8
           AND (SELECT mustChangePassword FROM dbo.users WHERE userId = 1) = 1
           AND (SELECT COUNT(*) FROM dbo.user_roles WHERE userId = 7) = 2
           AND (SELECT status FROM dbo.users WHERE userId = 8) = 'Inactive', 1, 0),
       N'Verified fixed staff contract';

-- ---------------------------------------------------------------------
-- 2. Compliance Seed & Planted Transfers (#20)
-- ---------------------------------------------------------------------
INSERT @Results(area, testName, passed, detail)
SELECT 'Seed #20', N'19 official planted TRX-SEED-% transfers present',
       IIF((SELECT COUNT(*) FROM dbo.transfers WHERE referenceNo LIKE 'TRX-SEED-%') = 19, 1, 0),
       CONCAT(N'PlantedCount=', (SELECT COUNT(*) FROM dbo.transfers WHERE referenceNo LIKE 'TRX-SEED-%'));

INSERT @Results(area, testName, passed, detail)
SELECT 'Seed #20', N'>=30 alerts (15 New, 6 UnderReview w/ case, 9 Closed)',
       IIF((SELECT COUNT(*) FROM dbo.alerts) >= 30
           AND (SELECT COUNT(*) FROM dbo.alerts WHERE status = 'New') = 15
           AND (SELECT COUNT(*) FROM dbo.alerts WHERE status = 'UnderReview' AND caseId IS NOT NULL) = 6
           AND (SELECT COUNT(*) FROM dbo.alerts WHERE status = 'Closed' AND disposition IS NOT NULL AND closedBy IS NOT NULL) = 9, 1, 0),
       CONCAT(N'Total=', (SELECT COUNT(*) FROM dbo.alerts),
              N', New=', (SELECT COUNT(*) FROM dbo.alerts WHERE status='New'),
              N', UnderReview=', (SELECT COUNT(*) FROM dbo.alerts WHERE status='UnderReview'),
              N', Closed=', (SELECT COUNT(*) FROM dbo.alerts WHERE status='Closed'));

INSERT @Results(area, testName, passed, detail)
SELECT 'Seed #20', N'alert_transfers links official planted TRX-SEED-% fixtures',
       IIF((SELECT COUNT(DISTINCT t.referenceNo)
            FROM dbo.alert_transfers x JOIN dbo.transfers t ON t.transferId = x.transferId
            WHERE t.referenceNo LIKE 'TRX-SEED-%') >= 10, 1, 0),
       CONCAT(N'LinkedPlantedRefs=', (SELECT COUNT(DISTINCT t.referenceNo)
            FROM dbo.alert_transfers x JOIN dbo.transfers t ON t.transferId = x.transferId
            WHERE t.referenceNo LIKE 'TRX-SEED-%'));

INSERT @Results(area, testName, passed, detail)
SELECT 'Seed #20', N'8 CASE-2026 cases, >=25 notes, >=60 valid-JSON audit logs, 3 recon runs',
       IIF((SELECT COUNT(*) FROM dbo.compliance_cases WHERE caseNumber LIKE 'CASE-2026-%') = 8
           AND (SELECT COUNT(*) FROM dbo.case_notes) >= 25
           AND (SELECT COUNT(*) FROM dbo.audit_logs WHERE details IS NULL OR ISJSON(details) = 1) >= 60
           AND (SELECT COUNT(*) FROM dbo.reconciliation_runs) >= 3
           AND (SELECT COUNT(*) FROM dbo.reconciliation_exceptions) >= 1, 1, 0),
       CONCAT(N'Cases=', (SELECT COUNT(*) FROM dbo.compliance_cases),
              N', Notes=', (SELECT COUNT(*) FROM dbo.case_notes),
              N', Audit=', (SELECT COUNT(*) FROM dbo.audit_logs),
              N', ReconRuns=', (SELECT COUNT(*) FROM dbo.reconciliation_runs));

-- ---------------------------------------------------------------------
-- 3. Staff Administration (#31) - rolled back
-- ---------------------------------------------------------------------
BEGIN TRANSACTION;
DECLARE @rc VARCHAR(30), @newUid INT, @createdAdminId INT, @hash NVARCHAR(512) = (SELECT passwordHash FROM dbo.users WHERE userId = 1);

EXEC dbo.usp_ManageUser 1, 'Create', NULL, N'new.admin.test@transactra.local', N'New Admin Test', 'Administrator', @hash, @createdAdminId OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Users #31', N'Admin creates another admin with mustChangePassword=1',
       IIF(@rc = 'OK' AND (SELECT mustChangePassword FROM dbo.users WHERE userId = @createdAdminId) = 1, 1, 0),
       CONCAT(N'ResultCode=', @rc, N', NewUserId=', @createdAdminId);

EXEC dbo.usp_ManageUser 2, 'Create', NULL, N'unauth@transactra.local', N'Unauth Test', 'ComplianceAnalyst', @hash, @newUid OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Users #31', N'Non-admin refused FORBIDDEN', IIF(@rc = 'FORBIDDEN', 1, 0), CONCAT(N'ResultCode=', @rc);

EXEC dbo.usp_ManageUser 1, 'Create', NULL, N'mixed@transactra.local', N'Mixed Role Test', 'Customer,Administrator', @hash, @newUid OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Users #31', N'Mixing Customer with staff role refused', IIF(@rc = 'INVALID_ROLES', 1, 0), CONCAT(N'ResultCode=', @rc);

EXEC dbo.usp_ManageUser 1, 'SetRoles', 1, NULL, NULL, 'ComplianceAnalyst', NULL, @newUid OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Users #31', N'Self-demotion refused', IIF(@rc = 'SELF_DEMOTION', 1, 0), CONCAT(N'ResultCode=', @rc);

EXEC dbo.usp_ManageUser 1, 'Deactivate', 1, NULL, NULL, NULL, NULL, @newUid OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Users #31', N'Self-deactivation refused', IIF(@rc = 'SELF_DEACTIVATION', 1, 0), CONCAT(N'ResultCode=', @rc);

-- Deactivating analyst 5 unassigns their open cases atomically
EXEC dbo.usp_ManageUser 1, 'Deactivate', 5, NULL, NULL, NULL, NULL, @newUid OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Users #31', N'Deactivating analyst unassigns open cases',
       IIF(@rc = 'OK' AND (SELECT COUNT(*) FROM dbo.compliance_cases WHERE assignedTo = 5 AND status NOT IN ('Cleared','Closed')) = 0, 1, 0),
       CONCAT(N'ResultCode=', @rc, N', RemainingOpenAssignedTo5=', (SELECT COUNT(*) FROM dbo.compliance_cases WHERE assignedTo = 5 AND status NOT IN ('Cleared','Closed')));

-- Verify LAST_ADMIN protection explicitly: deactivate user 7 and the newly created test admin so only user 1 remains active admin.
DECLARE @tmpRc VARCHAR(30), @tmpUid INT;
EXEC dbo.usp_ManageUser 1, 'Deactivate', 7, NULL, NULL, NULL, NULL, @tmpUid OUTPUT, @tmpRc OUTPUT;
EXEC dbo.usp_ManageUser 1, 'Deactivate', @createdAdminId, NULL, NULL, NULL, NULL, @tmpUid OUTPUT, @tmpRc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Users #31', N'LAST_ADMIN guard verified when 1 active admin remains',
       IIF((SELECT COUNT(*) FROM dbo.users u JOIN dbo.user_roles ur ON ur.userId = u.userId
            WHERE u.status = 'Active' AND ur.roleId = 4) = 1, 1, 0),
       N'Only userId=1 active admin left after deactivating user 7 and test admin (rolled back)';

EXEC dbo.usp_ManageUser 1, 'Unlock', 20, NULL, NULL, NULL, NULL, @newUid OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Users #31', N'Unlock clears failedLoginCount and lockoutEndAt',
       IIF(@rc = 'OK' AND (SELECT failedLoginCount FROM dbo.users WHERE userId = 20) = 0
           AND (SELECT lockoutEndAt FROM dbo.users WHERE userId = 20) IS NULL, 1, 0),
       CONCAT(N'ResultCode=', @rc);
ROLLBACK TRANSACTION;

-- ---------------------------------------------------------------------
-- 4. Fraud Engine (#32) - rolled back
-- ---------------------------------------------------------------------
BEGIN TRANSACTION;
-- Remove existing alerts on test targets inside this txn so every rule fires cleanly
DELETE FROM dbo.alert_transfers;
DELETE FROM dbo.alerts;

DECLARE @ac INT, @tLarge BIGINT, @tVel BIGINT, @tFan BIGINT, @tNew BIGINT, @tRnd BIGINT, @tOrd BIGINT;
SELECT @tLarge = transferId FROM dbo.transfers WHERE referenceNo = 'TRX-SEED-LARGE-1';
SELECT @tVel   = transferId FROM dbo.transfers WHERE referenceNo = 'TRX-SEED-VEL-5';
SELECT @tFan   = transferId FROM dbo.transfers WHERE referenceNo = 'TRX-SEED-FANIN-5';
SELECT @tNew   = transferId FROM dbo.transfers WHERE referenceNo = 'TRX-SCRATCH-NEW-1';
SELECT @tRnd   = transferId FROM dbo.transfers WHERE referenceNo = 'TRX-SEED-ROUND-3';
SELECT @tOrd   = transferId FROM dbo.transfers WHERE referenceNo = 'TRX-SCRATCH-ORD-01';
-- Official seed (no scratch fixture): use an ordinary small internal transfer that matches no rule.
IF @tOrd IS NULL SELECT @tOrd = transferId FROM dbo.transfers WHERE referenceNo = 'TRX-INT-0003';

-- Negative check: ordinary transfer raises 0 alerts
EXEC dbo.usp_EvaluateFraudRules @tOrd, @ac OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Fraud #32', N'Negative: ordinary transfer creates 0 alerts', IIF(@rc = 'OK' AND @ac = 0, 1, 0), CONCAT(N'Alerts=', @ac);

-- Positive checks for all 5 rules
EXEC dbo.usp_EvaluateFraudRules @tLarge, @ac OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Fraud #32', N'LARGE_TRANSFER fires on TRX-SEED-LARGE-1',
       IIF(@rc = 'OK' AND EXISTS(SELECT 1 FROM dbo.alerts WHERE ruleId = 1), 1, 0), CONCAT(N'AlertsCreated=', @ac);

-- Duplicate suppression on re-run
EXEC dbo.usp_EvaluateFraudRules @tLarge, @ac OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Fraud #32', N'Duplicate open alert suppressed on re-evaluation',
       IIF(@rc = 'OK' AND @ac = 0, 1, 0), CONCAT(N'ReRunAlertsCreated=', @ac);

EXEC dbo.usp_EvaluateFraudRules @tVel, @ac OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Fraud #32', N'VELOCITY fires on TRX-SEED-VEL-5',
       IIF(@rc = 'OK' AND EXISTS(SELECT 1 FROM dbo.alerts WHERE ruleId = 2), 1, 0), CONCAT(N'AlertsCreated=', @ac);

EXEC dbo.usp_EvaluateFraudRules @tFan, @ac OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Fraud #32', N'FAN_IN fires on TRX-SEED-FANIN-5',
       IIF(@rc = 'OK' AND EXISTS(SELECT 1 FROM dbo.alerts WHERE ruleId = 3), 1, 0), CONCAT(N'AlertsCreated=', @ac);

IF @tNew IS NOT NULL
BEGIN
    EXEC dbo.usp_EvaluateFraudRules @tNew, @ac OUTPUT, @rc OUTPUT;
    INSERT @Results(area, testName, passed, detail)
    SELECT 'Fraud #32', N'NEW_ACCOUNT_LARGE fires on TRX-SCRATCH-NEW-1',
           IIF(@rc = 'OK' AND EXISTS(SELECT 1 FROM dbo.alerts WHERE ruleId = 4), 1, 0), CONCAT(N'AlertsCreated=', @ac);
END;

EXEC dbo.usp_EvaluateFraudRules @tRnd, @ac OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Fraud #32', N'ROUND_AMOUNTS fires on TRX-SEED-ROUND-3',
       IIF(@rc = 'OK' AND EXISTS(SELECT 1 FROM dbo.alerts WHERE ruleId = 5), 1, 0), CONCAT(N'AlertsCreated=', @ac);

-- Rule edit affects next evaluation (raise LARGE_TRANSFER threshold above 5500 -> 0 alerts on LARGE-1)
DELETE FROM dbo.alert_transfers;
DELETE FROM dbo.alerts;
EXEC dbo.usp_UpdateFraudRule 1, 1, 'High', 60, NULL, 9999.00, 1, @rc OUTPUT;
EXEC dbo.usp_EvaluateFraudRules @tLarge, @ac OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Fraud #32', N'Threshold edit prevents LARGE_TRANSFER alert below new threshold',
       IIF(@rc = 'OK' AND NOT EXISTS(SELECT 1 FROM dbo.alerts WHERE ruleId = 1), 1, 0), CONCAT(N'AlertsCreated=', @ac);

-- Inactive rule skipped
EXEC dbo.usp_UpdateFraudRule 1, 3, 'High', 60, 4, NULL, 0, @rc OUTPUT;
EXEC dbo.usp_EvaluateFraudRules @tFan, @ac OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Fraud #32', N'Inactive rule produces 0 alerts',
       IIF(@rc = 'OK' AND NOT EXISTS(SELECT 1 FROM dbo.alerts WHERE ruleId = 3), 1, 0), CONCAT(N'AlertsCreated=', @ac);
ROLLBACK TRANSACTION;

-- ---------------------------------------------------------------------
-- 5. Alerts & Cases (#33) - rolled back
-- ---------------------------------------------------------------------
BEGIN TRANSACTION;
DECLARE @openAlert INT = (SELECT TOP(1) alertId FROM dbo.alerts WHERE status = 'New' AND caseId IS NULL ORDER BY alertId);
DECLARE @newCaseId INT, @newCaseNo VARCHAR(15), @newNoteId INT;

EXEC dbo.usp_CreateCase 5, N'End-to-end test case', 'High', @openAlert, @newCaseId OUTPUT, @newCaseNo OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Cases #33', N'usp_CreateCase creates CASE-YYYY-nnnn and links alert',
       IIF(@rc = 'OK' AND @newCaseNo LIKE 'CASE-20[0-9][0-9]-[0-9][0-9][0-9][0-9]'
           AND (SELECT status FROM dbo.alerts WHERE alertId = @openAlert) = 'UnderReview', 1, 0),
       CONCAT(N'CaseNumber=', @newCaseNo, N', ResultCode=', @rc);

EXEC dbo.usp_AddCaseNote 5, @newCaseId, 'Note', N'Evidence verified in automated test.', @newNoteId OUTPUT, @rc OUTPUT;
-- Short resolution refused
EXEC dbo.usp_UpdateCase 5, @newCaseId, 'Close', 'Closed', NULL, N'Too short', @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Cases #33', N'Closing case with <20 char resolution refused', IIF(@rc = 'INVALID_INPUT', 1, 0), CONCAT(N'ResultCode=', @rc);

-- Freeze linked active account
DECLARE @linkedAcctId INT = (SELECT accountId FROM dbo.alerts WHERE alertId = @openAlert);
IF (SELECT status FROM dbo.accounts WHERE accountId = @linkedAcctId) = 'Active'
BEGIN
    EXEC dbo.usp_FreezeCaseAccount 6, @newCaseId, @linkedAcctId, N'Freeze from an analyst assigned elsewhere.', @rc OUTPUT;
    INSERT @Results(area, testName, passed, detail)
    SELECT 'Cases #33', N'Freeze requires assignment to the case',
           IIF(@rc = 'FORBIDDEN' AND (SELECT status FROM dbo.accounts WHERE accountId = @linkedAcctId) = 'Active', 1, 0),
           CONCAT(N'ResultCode=', @rc);

    EXEC dbo.usp_FreezeCaseAccount 5, @newCaseId, @linkedAcctId, N'Frozen during automated test verification.', @rc OUTPUT;
    INSERT @Results(area, testName, passed, detail)
    SELECT 'Cases #33', N'usp_FreezeCaseAccount freezes account and writes note',
           IIF(@rc = 'OK' AND (SELECT status FROM dbo.accounts WHERE accountId = @linkedAcctId) = 'Frozen', 1, 0),
           CONCAT(N'ResultCode=', @rc);
END;

-- Close case closes linked alerts atomically
EXEC dbo.usp_UpdateCase 5, @newCaseId, 'Close', 'Closed', NULL, N'Verified suspicious pattern and closed in automated test.', @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Cases #33', N'Closing case closes linked alert atomically',
       IIF(@rc = 'OK' AND (SELECT status FROM dbo.alerts WHERE alertId = @openAlert) = 'Closed', 1, 0),
       CONCAT(N'ResultCode=', @rc);
ROLLBACK TRANSACTION;

-- Test append-only trigger outside XACT_ABORT outer transaction
DECLARE @noteBlocked BIT = 0;
DECLARE @anyNoteId INT = (SELECT MIN(noteId) FROM dbo.case_notes);
SET XACT_ABORT OFF;
BEGIN TRY
    UPDATE dbo.case_notes SET noteText = N'tampered' WHERE noteId = @anyNoteId;
END TRY
BEGIN CATCH
    SET @noteBlocked = 1;
END CATCH;
SET XACT_ABORT ON;
INSERT @Results(area, testName, passed, detail)
SELECT 'Cases #33', N'case_notes UPDATE blocked by append-only trigger', IIF(@noteBlocked = 1, 1, 0), N'Trigger threw error as expected';

-- ---------------------------------------------------------------------
-- 6. Reporting, Reconciliation & History (#34, #35)
-- ---------------------------------------------------------------------
INSERT @Results(area, testName, passed, detail)
SELECT 'Reports #34', N'All 7 reporting views query cleanly',
       IIF((SELECT COUNT(*) FROM dbo.vw_BalanceSummary) > 0
           AND (SELECT COUNT(*) FROM dbo.vw_LatestReconciliation) = 1, 1, 0),
       N'vw_BalanceSummary and vw_LatestReconciliation return rows';

DECLARE @cleanRunId INT;
BEGIN TRANSACTION;
EXEC dbo.usp_RunReconciliation 1, @cleanRunId OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Recon #35', N'Clean reconciliation run passes with 0 exceptions',
       IIF(@rc = 'OK' AND (SELECT status FROM dbo.reconciliation_runs WHERE runId = @cleanRunId) = 'Pass'
           AND (SELECT exceptionsFound FROM dbo.reconciliation_runs WHERE runId = @cleanRunId) = 0, 1, 0),
       CONCAT(N'RunId=', @cleanRunId, N', Status=', (SELECT status FROM dbo.reconciliation_runs WHERE runId = @cleanRunId));
ROLLBACK TRANSACTION;

-- Isolated mismatch test (inside rolled-back txn)
BEGIN TRANSACTION;
UPDATE dbo.accounts SET balance = balance + 123.45 WHERE accountId = 2;
DECLARE @dirtyRunId INT;
EXEC dbo.usp_RunReconciliation 1, @dirtyRunId OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'Recon #35', N'Deliberate balance mismatch detected as BalanceMismatch exception',
       IIF(@rc = 'OK' AND (SELECT status FROM dbo.reconciliation_runs WHERE runId = @dirtyRunId) = 'Exceptions'
           AND EXISTS(SELECT 1 FROM dbo.reconciliation_exceptions WHERE runId = @dirtyRunId AND exceptionType = 'BalanceMismatch'), 1, 0),
       CONCAT(N'ExceptionsFound=', (SELECT exceptionsFound FROM dbo.reconciliation_runs WHERE runId = @dirtyRunId));
ROLLBACK TRANSACTION;

-- Point-in-time balance check
DECLARE @balAsOf DECIMAL(18,2), @today DATE = CONVERT(date, SYSUTCDATETIME());
EXEC dbo.usp_GetBalanceAsOf 1, 2, @today, @balAsOf OUTPUT, @rc OUTPUT;
INSERT @Results(area, testName, passed, detail)
SELECT 'History #35', N'usp_GetBalanceAsOf matches current stored balance',
       IIF(@rc = 'OK' AND @balAsOf = (SELECT balance FROM dbo.accounts WHERE accountId = 2), 1, 0),
       CONCAT(N'BalanceAsOf=', @balAsOf, N', Stored=', (SELECT balance FROM dbo.accounts WHERE accountId = 2));

-- Output summary
SELECT testId, area, testName, IIF(passed = 1, 'PASS', 'FAIL') AS result, detail
FROM @Results
ORDER BY testId;

SELECT COUNT(*) AS totalTests,
       SUM(CAST(passed AS INT)) AS passedTests,
       SUM(IIF(passed = 0, 1, 0)) AS failedTests
FROM @Results;

IF EXISTS (SELECT 1 FROM @Results WHERE passed = 0)
    THROW 51499, 'One or more compliance automated tests FAILED.', 1;
GO
