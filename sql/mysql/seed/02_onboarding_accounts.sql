-- =====================================================================
-- Transactra (MySQL) seed: 40 synthetic applicants, customer users 9-51, KYC applications,
-- documents, screening results and 64 customer accounts + the Bank Funding account (1).
-- Port of sql/seed/02_onboarding_accounts.sql. Run after 00_reference.sql. Re-runnable.
-- =====================================================================
USE Transactra;
SET NAMES utf8mb4;
START TRANSACTION;

SET @entry = (SELECT entryId FROM watchlist_entries WHERE isActive ORDER BY entryId LIMIT 1);
SET @listed = (SELECT fullName FROM watchlist_entries WHERE isActive ORDER BY entryId LIMIT 1);
SET @today = CURDATE();
SET @demoHash = 'AQAAAAIAAYagAAAAEFaQ4bK4lcZOx7vacL+rzZV9+qV1cTw0pvmuHPEC8Yp8rF3ENvciiYPqq5LKv0U6pw==';

DROP TEMPORARY TABLE IF EXISTS seed_people;
CREATE TEMPORARY TABLE seed_people (id INT PRIMARY KEY, fullName VARCHAR(100), city VARCHAR(50));
INSERT INTO seed_people VALUES
    (1, 'Mona Hassan Shaker', 'Cairo'), (2, 'Omar Nabil Farid', 'Giza'), (3, 'Salma Adel Zaki', 'Alexandria'),
    (4, 'Karim Said Amin', 'Aswan'), (5, 'Nour Sami Khalil', 'Mansoura'), (6, 'Hana Tarek Fahmy', 'Cairo'),
    (7, 'Yara Hani Mansour', 'Giza'), (8, 'Ali Sherif Zayed', 'Alexandria'), (9, 'Nada Kamal Selim', 'Aswan'),
    (10, 'Hany Kamal Selim', 'Mansoura'), (11, 'Dina Kamal Selim', 'Cairo'), (12, 'Mariam Kamal Selim', 'Giza'),
    (13, @listed, 'Alexandria'), (14, 'Dalia Kamal Selim', 'Aswan'), (15, 'Farah Kamal Selim', 'Mansoura'),
    (16, 'Bassem Kamal Selim', 'Cairo'), (17, 'Nada Fawzy Selim', 'Giza'), (18, 'Hany Fawzy Selim', 'Alexandria'),
    (19, 'Dina Fawzy Selim', 'Aswan'), (20, 'Mariam Fawzy Selim', 'Mansoura'), (21, 'Mostafa Fawzy Selim', 'Cairo'),
    (22, 'Dalia Fawzy Selim', 'Giza'), (23, 'Farah Fawzy Selim', 'Alexandria'), (24, 'Bassem Fawzy Selim', 'Aswan'),
    (25, 'Nada Rashad Selim', 'Mansoura'), (26, 'Hany Rashad Selim', 'Cairo'), (27, 'Dina Rashad Selim', 'Giza'),
    (28, 'Mariam Rashad Selim', 'Alexandria'), (29, 'Mostafa Rashad Selim', 'Aswan'), (30, 'Dalia Rashad Selim', 'Mansoura'),
    (31, 'Farah Rashad Selim', 'Cairo'), (32, 'Bassem Rashad Selim', 'Giza'), (33, 'Nada Maher Selim', 'Alexandria'),
    (34, 'Hany Maher Selim', 'Aswan'), (35, 'Dina Maher Selim', 'Mansoura'), (36, @listed, 'Cairo'),
    (37, 'Mostafa Maher Selim', 'Giza'), (38, 'Dalia Maher Selim', 'Alexandria'), (39, 'Farah Maher Selim', 'Aswan'),
    (40, @listed, 'Mansoura');

DROP TEMPORARY TABLE IF EXISTS seed_customer_users;
CREATE TEMPORARY TABLE seed_customer_users (userId INT PRIMARY KEY, displayName VARCHAR(100));
INSERT INTO seed_customer_users SELECT id + 8, fullName FROM seed_people;
INSERT INTO seed_customer_users VALUES (49, 'Mona Adel'), (50, 'Yassin Nabil'), (51, 'Sara Ashraf');

-- user 20 starts locked out (5 failed logins), for the lockout demo
INSERT INTO users(userId, email, displayName, passwordHash, failedLoginCount, lockoutEndAt)
SELECT u.userId, CONCAT('customer', u.userId, '@transactra.local'), u.displayName, @demoHash,
       IF(u.userId = 20, 5, 0), IF(u.userId = 20, NOW() + INTERVAL 15 MINUTE, NULL)
FROM seed_customer_users u WHERE NOT EXISTS (SELECT 1 FROM users x WHERE x.userId = u.userId);

INSERT INTO user_roles(userId, roleId)
SELECT u.userId, 1 FROM seed_customer_users u
WHERE NOT EXISTS (SELECT 1 FROM user_roles x WHERE x.userId = u.userId AND x.roleId = 1);

-- 1-34 approved (tier 3 / 2 / 1), 35-37 pending, 38-40 rejected (38 is under 18)
INSERT INTO customers(customerId, userId, fullName, dateOfBirth, phone, city, identityRef, riskLevel, tierId, status)
SELECT id, id + 8, fullName, @today - INTERVAL IF(id = 38, 17, 22 + id % 27) YEAR,
       CONCAT('01', SUBSTRING('0125', 1 + id % 4, 1), LPAD(id, 8, '0')),
       city, CONCAT('9999999999', LPAD(id, 4, '0')),
       CASE WHEN id BETWEEN 26 AND 34 AND id % 5 = 0 THEN 'High'
            WHEN id <= 34 THEN IF(id % 2 = 0, 'Medium', 'Low') END,
       CASE WHEN id <= 10 THEN 3 WHEN id <= 25 THEN 2 WHEN id <= 34 THEN 1 END,
       CASE WHEN id <= 34 THEN 'Active' WHEN id <= 37 THEN 'Pending' ELSE 'Rejected' END
FROM seed_people p WHERE NOT EXISTS (SELECT 1 FROM customers x WHERE x.customerId = p.id);

INSERT INTO kyc_applications(applicationId, referenceNo, customerId, status, submittedAt, reviewedBy, decidedBy, decidedAt, decisionReason)
SELECT id, CONCAT('APP-', LPAD(id, 6, '0')), id,
       CASE WHEN id <= 34 THEN 'Approved' WHEN id = 35 THEN 'Submitted' WHEN id = 36 THEN 'UnderReview'
            WHEN id = 37 THEN 'Returned' ELSE 'Rejected' END,
       @today - INTERVAL (45 - id) DAY, IF(id = 35, NULL, 2), IF(id IN (35, 36), NULL, 2),
       IF(id IN (35, 36), NULL, @today - INTERVAL (44 - id) DAY),
       CASE id WHEN 37 THEN 'Please supply proof of address.' WHEN 38 THEN 'Applicant is under eighteen.'
               WHEN 39 THEN 'Identity document has expired.' WHEN 40 THEN 'Confirmed synthetic watchlist match.' END
FROM seed_people p WHERE NOT EXISTS (SELECT 1 FROM kyc_applications x WHERE x.applicationId = p.id);

INSERT INTO kyc_documents(applicationId, documentType, referenceNumber, issueDate, expiryDate)
SELECT p.id, d.kind, CONCAT('DEMO-', p.id, '-', d.kind), @today - INTERVAL 2 YEAR,
       @today + INTERVAL IF(p.id = 39, -1, 3) YEAR
FROM seed_people p
CROSS JOIN (SELECT 'NationalID' AS kind UNION ALL SELECT 'Passport' UNION ALL SELECT 'ProofOfAddress') d
WHERE (d.kind = 'NationalID' OR (d.kind = 'Passport' AND p.id % 3 = 0) OR (d.kind = 'ProofOfAddress' AND p.id <> 37))
  AND NOT EXISTS (SELECT 1 FROM kyc_documents x WHERE x.applicationId = p.id AND x.documentType = d.kind);

INSERT INTO screening_results(applicationId, revisionNo, runAt, runBy, outcome, entryId, matchReason,
                              disposition, dispositionReason, dispositionedBy)
SELECT id, 1, @today - INTERVAL (44 - id) DAY, 2, IF(id IN (13, 36, 40), 'PossibleMatch', 'Clear'),
       IF(id IN (13, 36, 40), @entry, NULL), IF(id IN (13, 36, 40), 'Exact fictional name', NULL),
       CASE id WHEN 13 THEN 'FalsePositive' WHEN 40 THEN 'TrueMatch' END,
       CASE id WHEN 13 THEN 'Different synthetic identity.' WHEN 40 THEN 'Confirmed synthetic identity.' END,
       IF(id IN (13, 40), 2, NULL)
FROM seed_people p
WHERE id <> 35 AND NOT EXISTS (SELECT 1 FROM screening_results x WHERE x.applicationId = p.id AND x.revisionNo = 1);

-- Account 1 = Bank Funding (internal). Checking k+1, savings k+35 and wallet k+55 belong to customer k.
DROP TEMPORARY TABLE IF EXISTS seed_accounts;
CREATE TEMPORARY TABLE seed_accounts (id INT PRIMARY KEY, ownerId INT NULL, kind VARCHAR(8));
INSERT INTO seed_accounts VALUES (1, NULL, 'Checking');
INSERT INTO seed_accounts SELECT id + 1, id, 'Checking' FROM seed_people WHERE id <= 34;
INSERT INTO seed_accounts SELECT id + 35, id, 'Savings' FROM seed_people WHERE id <= 20;
INSERT INTO seed_accounts SELECT id + 55, id, 'Wallet' FROM seed_people WHERE id <= 10;

INSERT INTO accounts(accountId, accountNumber, customerId, accountType, isInternal, status, closedAt)
SELECT id, CONCAT(CASE kind WHEN 'Checking' THEN '10' WHEN 'Savings' THEN '20' ELSE '30' END, LPAD(id, 10, '0')),
       ownerId, kind, id = 1,
       CASE WHEN id IN (54, 64) THEN 'Frozen' WHEN id = 55 THEN 'Closed' ELSE 'Active' END,
       IF(id = 55, NOW(), NULL)
FROM seed_accounts a WHERE NOT EXISTS (SELECT 1 FROM accounts x WHERE x.accountId = a.id);

INSERT INTO checking_accounts(accountId)
SELECT id FROM seed_accounts a WHERE kind = 'Checking' AND NOT EXISTS (SELECT 1 FROM checking_accounts x WHERE x.accountId = a.id);
INSERT INTO savings_accounts(accountId, interestRateLabel)
SELECT id, 'Synthetic 3%' FROM seed_accounts a WHERE kind = 'Savings' AND NOT EXISTS (SELECT 1 FROM savings_accounts x WHERE x.accountId = a.id);
INSERT INTO wallet_accounts(accountId)
SELECT id FROM seed_accounts a WHERE kind = 'Wallet' AND NOT EXISTS (SELECT 1 FROM wallet_accounts x WHERE x.accountId = a.id);

DROP TEMPORARY TABLE IF EXISTS seed_people;
DROP TEMPORARY TABLE IF EXISTS seed_customer_users;
DROP TEMPORARY TABLE IF EXISTS seed_accounts;
COMMIT;
