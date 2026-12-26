-- =====================================================================
-- Training dataset 1/4: the eight demo staff members.
-- Loaded only when an organization asks for training data (fresh database).
-- The platform replaces every seeded password with an unusable one after loading,
-- so trainers sign in as these people through the audited 'Practice as' screen.
-- =====================================================================
SET NAMES utf8mb4;
START TRANSACTION;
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
