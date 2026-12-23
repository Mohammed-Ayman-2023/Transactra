-- =====================================================================
-- tests/sql/mysql/transfers_compliance_tests.sql: MySQL port of tests/sql/transfers_tests.sql plus
-- deposit, fraud engine, case, reconciliation and statement checks.
-- The procedures COMMIT their own work (MySQL has no nested transactions), so this test WRITES DATA:
-- run it on a scratch build, then rebuild with build_database_mysql.sql.
--   mysql -u root -p < tests/sql/mysql/transfers_compliance_tests.sql
-- =====================================================================
USE Transactra;
DELIMITER //
DROP PROCEDURE IF EXISTS test_transfers_compliance//
CREATE PROCEDURE test_transfers_compliance()
BEGIN
    DECLARE vFail INT DEFAULT 0;
    DECLARE vRef, vRef1, vRef2, vRev VARCHAR(20);
    DECLARE vBal, vTooMuch DECIMAL(18,2);
    DECLARE vCode VARCHAR(30);
    DECLARE vKey CHAR(36) DEFAULT UUID();
    DECLARE vN, vBefore, vI, vAlerts, vAlertId, vCaseId, vRunId INT;
    DECLARE vCaseNumber VARCHAR(15);
    DECLARE vTransferId BIGINT;
    DECLARE vAcc, vUid INT;

    DROP TEMPORARY TABLE IF EXISTS test_results;
    CREATE TEMPORARY TABLE test_results (n INT AUTO_INCREMENT PRIMARY KEY, result VARCHAR(200));

    -- 1 completed transfer posts exactly one Debit and one Credit
    CALL usp_TransferFunds(9, 2, '100000000012', 100.00, 'test', vKey, vRef, vBal, vCode);
    SET vN = (SELECT COUNT(*) FROM ledger_entries le JOIN transfers t ON t.transferId = le.transferId WHERE t.referenceNo = vRef);
    SET vRef1 = vRef;
    IF vCode = 'OK' AND vN = 2 THEN INSERT INTO test_results(result) VALUES ('PASS 1 double entry');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 1 ', COALESCE(vCode, 'NULL'), ' ', vN)); SET vFail = vFail + 1; END IF;

    -- 2 same key again -> no new transfer
    SET vBefore = (SELECT COUNT(*) FROM transfers);
    CALL usp_TransferFunds(9, 2, '100000000012', 100.00, 'test', vKey, vRef2, vBal, vCode);
    IF (SELECT COUNT(*) FROM transfers) = vBefore AND vRef2 = vRef1 AND vCode = 'ALREADY_PROCESSED' THEN
        INSERT INTO test_results(result) VALUES ('PASS 2 idempotent retry');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 2 ', COALESCE(vCode, 'NULL'))); SET vFail = vFail + 1; END IF;

    -- 3 same key, different amount -> conflict
    CALL usp_TransferFunds(9, 2, '100000000012', 999.00, 'test', vKey, vRef2, vBal, vCode);
    IF vCode = 'IDEMPOTENCY_CONFLICT' THEN INSERT INTO test_results(result) VALUES ('PASS 3 key conflict');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 3 ', COALESCE(vCode, 'NULL'))); SET vFail = vFail + 1; END IF;

    -- 4 above Tier 1 single limit (customer 26 = user 34, account 27) -> rejected, no ledger
    SET vKey = UUID();
    CALL usp_TransferFunds(34, 27, '100000000002', 6000.00, 'test', vKey, vRef, vBal, vCode);
    IF vCode = 'LIMIT_SINGLE_EXCEEDED' AND NOT EXISTS (SELECT 1 FROM ledger_entries le JOIN transfers t ON t.transferId = le.transferId
                                                       WHERE t.referenceNo = vRef) THEN
        INSERT INTO test_results(result) VALUES ('PASS 4 single limit');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 4 ', COALESCE(vCode, 'NULL'))); SET vFail = vFail + 1; END IF;

    -- 5 more than balance + overdraft (but within the tier's single limit) -> INSUFFICIENT_FUNDS, balance unchanged, no ledger.
    --   The account is chosen so that only the funds rule can reject the transfer.
    SELECT a.accountId, a.balance, c.userId, a.balance + ca.overdraftLimit + 1
      INTO vAcc, vBal, vUid, vTooMuch
      FROM accounts a
      JOIN customers c ON c.customerId = a.customerId
      JOIN kyc_tiers kt ON kt.tierId = c.tierId
      JOIN checking_accounts ca ON ca.accountId = a.accountId
     WHERE a.status = 'Active' AND a.balance > 10 AND a.accountNumber <> '100000000002'
       AND a.balance + ca.overdraftLimit + 1 < kt.maxSingleTransfer
     ORDER BY a.balance LIMIT 1;
    SET vKey = UUID();
    CALL usp_TransferFunds(vUid, vAcc, '100000000002', vTooMuch, 'test', vKey, vRef, vBal, vCode);
    IF vCode = 'INSUFFICIENT_FUNDS'
       AND (SELECT balance FROM accounts WHERE accountId = vAcc) = vTooMuch - 1 - (SELECT overdraftLimit FROM checking_accounts WHERE accountId = vAcc)
       AND NOT EXISTS (SELECT 1 FROM ledger_entries le JOIN transfers t ON t.transferId = le.transferId WHERE t.referenceNo = vRef) THEN
        INSERT INTO test_results(result) VALUES ('PASS 5 insufficient funds');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 5 ', COALESCE(vCode, 'NULL'))); SET vFail = vFail + 1; END IF;

    -- 6 someone else's account -> NOT_ACCOUNT_OWNER
    SET vKey = UUID();
    CALL usp_TransferFunds(9, 20, '100000000012', 10.00, 'test', vKey, vRef, vBal, vCode);
    IF vCode = 'NOT_ACCOUNT_OWNER' THEN INSERT INTO test_results(result) VALUES ('PASS 6 ownership');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 6 ', COALESCE(vCode, 'NULL'))); SET vFail = vFail + 1; END IF;

    -- 7/8 reversal: original becomes Reversed, reversing twice refused
    CALL usp_ReverseTransfer(1, vRef1, 'Customer dispute test', vRev, vCode);
    IF vCode = 'OK' AND (SELECT status FROM transfers WHERE referenceNo = vRef1) = 'Reversed' THEN
        INSERT INTO test_results(result) VALUES ('PASS 7 reversal');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 7 ', COALESCE(vCode, 'NULL'))); SET vFail = vFail + 1; END IF;
    CALL usp_ReverseTransfer(1, vRef1, 'Customer dispute test', vRev, vCode);
    IF vCode = 'NOT_REVERSIBLE' THEN INSERT INTO test_results(result) VALUES ('PASS 8 no double reversal');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 8 ', COALESCE(vCode, 'NULL'))); SET vFail = vFail + 1; END IF;
    -- 8b only an administrator may reverse (customer 9 tries to reverse its own transfer)
    CALL usp_ReverseTransfer(9, vRef1, 'Customer tries to reverse', vRev, vCode);
    IF vCode = 'FORBIDDEN' THEN INSERT INTO test_results(result) VALUES ('PASS 8b reversal is admin-only');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 8b ', COALESCE(vCode, 'NULL'))); SET vFail = vFail + 1; END IF;

    -- 11 deposit by an operations officer posts a funding Debit + customer Credit
    SET vKey = UUID();
    CALL usp_RecordDeposit(2, 3, 500.00, 'Test deposit', vKey, vRef, vCode);
    SET vN = (SELECT COUNT(*) FROM ledger_entries le JOIN transfers t ON t.transferId = le.transferId WHERE t.referenceNo = vRef);
    IF vCode = 'OK' AND vN = 2 THEN INSERT INTO test_results(result) VALUES ('PASS 11 deposit double entry');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 11 ', COALESCE(vCode, 'NULL'), ' ', vN)); SET vFail = vFail + 1; END IF;

    -- 12 a customer cannot record deposits
    SET vKey = UUID();
    CALL usp_RecordDeposit(9, 3, 500.00, 'Test deposit', vKey, vRef, vCode);
    IF vCode = 'FORBIDDEN' THEN INSERT INTO test_results(result) VALUES ('PASS 12 deposit role check');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 12 ', COALESCE(vCode, 'NULL'))); SET vFail = vFail + 1; END IF;

    -- 13 fraud engine: a 6000 EGP transfer from a Tier 3 customer raises LARGE_TRANSFER inside the transfer
    SET vAlerts = (SELECT COUNT(*) FROM alerts);
    SET vKey = UUID();
    CALL usp_TransferFunds(9, 2, '100000000005', 6000.00, 'Large test', vKey, vRef, vBal, vCode);
    SET vTransferId = (SELECT transferId FROM transfers WHERE referenceNo = vRef);
    SET vAlertId = (SELECT MAX(a.alertId) FROM alerts a JOIN alert_transfers x ON x.alertId = a.alertId
                    JOIN fraud_rules r ON r.ruleId = a.ruleId WHERE x.transferId = vTransferId AND r.code = 'LARGE_TRANSFER');
    IF vCode = 'OK' AND vAlertId IS NOT NULL AND (SELECT COUNT(*) FROM alerts) > vAlerts THEN
        INSERT INTO test_results(result) VALUES ('PASS 13 fraud rule alert');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 13 ', COALESCE(vCode, 'NULL'))); SET vFail = vFail + 1; END IF;

    -- 14 analyst opens a case from the alert; the alert moves to UnderReview
    CALL usp_CreateCase(5, 'Large transfer test case', 'High', CAST(vAlertId AS CHAR), vCaseId, vCaseNumber, vCode);
    IF vCode = 'OK' AND vCaseNumber LIKE CONCAT('CASE-', YEAR(NOW()), '-%')
       AND (SELECT status FROM alerts WHERE alertId = vAlertId) = 'UnderReview' THEN
        INSERT INTO test_results(result) VALUES (CONCAT('PASS 14 case opened ', vCaseNumber));
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 14 ', COALESCE(vCode, 'NULL'))); SET vFail = vFail + 1; END IF;

    -- 15 an alert already in a case cannot be linked again; a customer cannot open cases
    CALL usp_CreateCase(5, 'Duplicate test case', 'Low', CAST(vAlertId AS CHAR), vI, vCaseNumber, vCode);
    CALL usp_CreateCase(9, 'Customer test case', 'Low', CAST(vAlertId AS CHAR), vI, vCaseNumber, vRef2);
    IF vCode = 'ALERT_UNAVAILABLE' AND vRef2 = 'FORBIDDEN' THEN INSERT INTO test_results(result) VALUES ('PASS 15 case guards');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 15 ', COALESCE(vCode, 'NULL'), ' ', COALESCE(vRef2, 'NULL'))); SET vFail = vFail + 1; END IF;

    -- 16 closing the case closes its alerts
    CALL usp_UpdateCase(5, vCaseId, 'Close', 'Cleared', NULL, 'Verified as a legitimate synthetic payment.', vCode);
    IF vCode = 'OK' AND (SELECT status FROM alerts WHERE alertId = vAlertId) = 'Closed' THEN
        INSERT INTO test_results(result) VALUES ('PASS 16 case closed');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 16 ', COALESCE(vCode, 'NULL'))); SET vFail = vFail + 1; END IF;

    -- 9 books still balance: stored balance = ledger, global sum = 0
    IF NOT EXISTS (SELECT 1 FROM accounts a
                   LEFT JOIN (SELECT accountId, SUM(IF(entryType = 'Credit', amount, -amount)) s FROM ledger_entries GROUP BY accountId) l
                     ON l.accountId = a.accountId
                   WHERE a.balance <> COALESCE(l.s, 0))
       AND (SELECT SUM(balance) FROM accounts) = 0 THEN
        INSERT INTO test_results(result) VALUES ('PASS 9 reconciliation');
    ELSE INSERT INTO test_results(result) VALUES ('FAIL 9'); SET vFail = vFail + 1; END IF;

    -- 17 the reconciliation procedure agrees
    CALL usp_RunReconciliation(1, vRunId, vCode);
    IF vCode = 'OK' AND (SELECT status FROM reconciliation_runs WHERE runId = vRunId) = 'Pass' THEN
        INSERT INTO test_results(result) VALUES ('PASS 17 reconciliation run');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 17 ', COALESCE(vCode, 'NULL'))); SET vFail = vFail + 1; END IF;

    -- 18 statement closing balance equals the stored balance
    CALL usp_GetBalanceAsOf(1, 2, CURDATE(), vBal, vCode);
    IF vCode = 'OK' AND vBal = (SELECT balance FROM accounts WHERE accountId = 2) THEN
        INSERT INTO test_results(result) VALUES ('PASS 18 balance as of today');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 18 ', COALESCE(vCode, 'NULL'))); SET vFail = vFail + 1; END IF;

    -- 9b audit details are valid JSON for every audit row
    IF NOT EXISTS (SELECT 1 FROM audit_logs WHERE details IS NOT NULL AND NOT JSON_VALID(details)) THEN
        INSERT INTO test_results(result) VALUES ('PASS 9b audit JSON');
    ELSE INSERT INTO test_results(result) VALUES ('FAIL 9b'); SET vFail = vFail + 1; END IF;

    -- 10 lockout after 5 failures
    SET vI = 0;
    WHILE vI < 5 DO
        CALL usp_RecordLoginResult(10, FALSE, vCode);
        SET vI = vI + 1;
    END WHILE;
    IF vCode = 'LOCKED_OUT' THEN INSERT INTO test_results(result) VALUES ('PASS 10 lockout');
    ELSE INSERT INTO test_results(result) VALUES (CONCAT('FAIL 10 ', COALESCE(vCode, 'NULL'))); SET vFail = vFail + 1; END IF;

    -- 19 ledger rows are append-only
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION SET vN = -1;
        SET vN = 0;
        UPDATE ledger_entries SET amount = amount WHERE entryId = 1;
    END;
    IF vN = -1 THEN INSERT INTO test_results(result) VALUES ('PASS 19 ledger is append-only');
    ELSE INSERT INTO test_results(result) VALUES ('FAIL 19'); SET vFail = vFail + 1; END IF;

    INSERT INTO test_results(result) VALUES (CONCAT('Failures: ', vFail));
    SELECT result FROM test_results ORDER BY n;
    DROP TEMPORARY TABLE IF EXISTS test_results;
END//
DELIMITER ;
CALL test_transfers_compliance();
DROP PROCEDURE IF EXISTS test_transfers_compliance;
