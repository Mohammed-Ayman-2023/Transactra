-- =====================================================================
-- Transactra (MySQL) seed: roles, KYC tiers, fraud rules, mock watchlist, staff users.
-- Port of sql/seed/00_reference.sql. Re-runnable: existing rows are left as they are.
-- All data is synthetic (NFR-07).
-- =====================================================================
USE Transactra;
SET NAMES utf8mb4;
START TRANSACTION;

INSERT INTO roles(roleId, name, description) VALUES
    (1, 'Customer', 'Applies for and uses fictional bank accounts'),
    (2, 'OperationsOfficer', 'Reviews applications and services accounts'),
    (3, 'ComplianceAnalyst', 'Reviews alerts and manages cases'),
    (4, 'Administrator', 'Manages staff and oversees all operations')
ON DUPLICATE KEY UPDATE roleId = roleId;

INSERT INTO kyc_tiers(tierId, name, maxSingleTransfer, dailyTransferLimit) VALUES
    (1, 'Tier 1', 5000, 10000),
    (2, 'Tier 2', 20000, 50000),
    (3, 'Tier 3', 100000, 250000)
ON DUPLICATE KEY UPDATE tierId = tierId;

INSERT INTO fraud_rules(ruleId, code, name, description, severity, thresholdCount, thresholdAmount, windowMinutes) VALUES
    (1, 'LARGE_TRANSFER', 'Large transfer', 'Outgoing transfer meets the amount threshold.', 'Medium', NULL, 5000, 60),
    (2, 'VELOCITY', 'Transfer velocity', 'One account sends several transfers within the window.', 'Medium', 4, NULL, 60),
    (3, 'FAN_IN', 'Fan-in activity', 'One recipient receives transfers from several distinct senders.', 'High', 4, NULL, 60),
    (4, 'NEW_ACCOUNT_LARGE', 'New account large transfer', 'A new account makes a large outgoing transfer.', 'High', NULL, 8000, 10080),
    (5, 'ROUND_AMOUNTS', 'Repeated round amounts', 'Several outgoing transfers use round-thousand amounts.', 'Low', 3, NULL, 1440)
ON DUPLICATE KEY UPDATE ruleId = ruleId;

INSERT INTO watchlist_entries(entryId, fullName, normalizedName, sourceLabel, isActive) VALUES
    (1, 'Hani Adel Mansour', 'HANI ADEL MANSOUR', 'Mock Sanctions List A', TRUE),
    (2, 'Mariam Khaled Nassar', 'MARIAM KHALED NASSAR', 'Mock Sanctions List A', TRUE),
    (3, 'Ayman Fathi Morsi', 'AYMAN FATHI MORSI', 'Mock Sanctions List A', TRUE),
    (4, 'Yasmine Farid Ragab', 'YASMINE FARID RAGAB', 'Mock Sanctions List A', TRUE),
    (5, 'Adel Kamal Badr', 'ADEL KAMAL BADR', 'Mock Sanctions List A', TRUE),
    (6, 'Huda Nabil Nassar', 'HUDA NABIL NASSAR', 'Mock Sanctions List A', TRUE),
    (7, 'Nabil Safwat Fahmy', 'NABIL SAFWAT FAHMY', 'Mock Sanctions List A', TRUE),
    (8, 'Amira Saad Hasan', 'AMIRA SAAD HASAN', 'Mock Sanctions List A', TRUE),
    (9, 'Ahmed Farouk Amin', 'AHMED FAROUK AMIN', 'Mock Sanctions List A', TRUE),
    (10, 'Salma Tarek Zayed', 'SALMA TAREK ZAYED', 'Mock Sanctions List A', TRUE),
    (11, 'Hesham Wael Younis', 'HESHAM WAEL YOUNIS', 'Mock Sanctions List A', TRUE),
    (12, 'Lobna Samir Azzam', 'LOBNA SAMIR AZZAM', 'Mock Sanctions List A', FALSE)
ON DUPLICATE KEY UPDATE entryId = entryId;

-- ASP.NET Core Identity PasswordHasher format; every seeded demo user shares this hash.
SET @demoHash = 'AQAAAAIAAYagAAAAEFaQ4bK4lcZOx7vacL+rzZV9+qV1cTw0pvmuHPEC8Yp8rF3ENvciiYPqq5LKv0U6pw==';
INSERT INTO users(userId, email, displayName, passwordHash, status, mustChangePassword) VALUES
    (1, 'admin@transactra.local', 'Nadia Samir', @demoHash, 'Active', TRUE),
    (2, 'omar.fathy@transactra.local', 'Omar Fathy', @demoHash, 'Active', FALSE),
    (3, 'nada.shaker@transactra.local', 'Nada Shaker', @demoHash, 'Active', FALSE),
    (4, 'hassan.adel@transactra.local', 'Hassan Adel', @demoHash, 'Active', FALSE),
    (5, 'aya.nabil@transactra.local', 'Aya Nabil', @demoHash, 'Active', FALSE),
    (6, 'kareem.anwar@transactra.local', 'Kareem Anwar', @demoHash, 'Active', FALSE),
    (7, 'laila.mostafa@transactra.local', 'Laila Mostafa', @demoHash, 'Active', FALSE),
    (8, 'tarek.zaki@transactra.local', 'Tarek Zaki', @demoHash, 'Inactive', FALSE)
ON DUPLICATE KEY UPDATE userId = userId;

INSERT INTO user_roles(userId, roleId, assignedBy) VALUES
    (1, 4, NULL), (2, 2, 1), (3, 2, 1), (4, 2, 1), (5, 3, 1), (6, 3, 1), (7, 4, 1), (7, 3, 1), (8, 2, 1)
ON DUPLICATE KEY UPDATE userId = userId;

COMMIT;
