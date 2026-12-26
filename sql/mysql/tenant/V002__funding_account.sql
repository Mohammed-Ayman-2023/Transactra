-- Every organization needs the internal Bank Funding account (account 1): deposits are posted from it.
-- The training dataset creates the same account; whichever runs first wins.
INSERT INTO accounts(accountId, accountNumber, customerId, accountType, isInternal, status)
SELECT 1, '100000000001', NULL, 'Checking', TRUE, 'Active'
WHERE NOT EXISTS (SELECT 1 FROM accounts WHERE accountId = 1);
INSERT INTO checking_accounts(accountId, accountType, overdraftLimit)
SELECT 1, 'Checking', 0 WHERE NOT EXISTS (SELECT 1 FROM checking_accounts WHERE accountId = 1);
