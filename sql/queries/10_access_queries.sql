-- =====================================================================
-- sql/queries/10_access_queries.sql   (Mohammed, issue #38)
-- Q-A01..Q-A06: sign up, log in, lockout, change password (FR-01, FR-02, FR-03)
-- Every write is wrapped in BEGIN TRAN ... ROLLBACK so the file can be run end to end.
-- =====================================================================
USE Transactra;
GO
-- Q-A01  Find a user by email with their roles in one row          (FR-02, FR-03)
DECLARE @Email NVARCHAR(256) = N'admin@transactra.local';
SELECT u.userId, u.displayName, u.email, u.status, u.failedLoginCount, u.lockoutEndAt, u.mustChangePassword,
       STRING_AGG(r.name, ', ') WITHIN GROUP (ORDER BY r.name) AS roles
FROM dbo.users u
LEFT JOIN dbo.user_roles ur ON ur.userId = u.userId
LEFT JOIN dbo.roles r ON r.roleId = ur.roleId
WHERE u.email = @Email
GROUP BY u.userId, u.displayName, u.email, u.status, u.failedLoginCount, u.lockoutEndAt, u.mustChangePassword;
GO
-- Q-A02  Count a failed login; lock for 15 minutes at the 5th failure   (FR-02)
DECLARE @UserId INT = 9;
BEGIN TRAN;
    UPDATE dbo.users
       SET failedLoginCount = IIF(failedLoginCount >= 4, 0, failedLoginCount + 1),
           lockoutEndAt     = IIF(failedLoginCount >= 4, DATEADD(MINUTE, 15, SYSDATETIME()), lockoutEndAt)
     WHERE userId = @UserId;
    SELECT userId, displayName, failedLoginCount, lockoutEndAt FROM dbo.users WHERE userId = @UserId;
ROLLBACK;
GO
-- Q-A03  Reset the counter after a successful login                 (FR-02)
DECLARE @UserId INT = 9;
BEGIN TRAN;
    UPDATE dbo.users SET failedLoginCount = 0, lockoutEndAt = NULL WHERE userId = @UserId;
    SELECT userId, displayName, failedLoginCount, lockoutEndAt FROM dbo.users WHERE userId = @UserId;
ROLLBACK;
GO
-- Q-A04  Is this email already taken?                                (FR-01)
DECLARE @Email NVARCHAR(256) = N'admin@transactra.local';
SELECT CASE WHEN EXISTS (SELECT 1 FROM dbo.users WHERE email = LOWER(TRIM(@Email))) THEN 1 ELSE 0 END AS emailTaken;
GO
-- Q-A05  Register: insert user + give the Customer role             (FR-01)
DECLARE @Email NVARCHAR(256) = N'new.customer@example.test', @Name NVARCHAR(100) = N'Salma Adel Fawzy',
        @Hash NVARCHAR(512) = N'AQAAAAIAAYagAAAAE-demo-hash';
BEGIN TRAN;
    INSERT dbo.users(email, displayName, passwordHash) VALUES (@Email, @Name, @Hash);
    DECLARE @NewId INT = SCOPE_IDENTITY();
    INSERT dbo.user_roles(userId, roleId) SELECT @NewId, roleId FROM dbo.roles WHERE name = 'Customer';
    SELECT u.userId, u.displayName, u.email, r.name AS role
    FROM dbo.users u JOIN dbo.user_roles ur ON ur.userId = u.userId JOIN dbo.roles r ON r.roleId = ur.roleId
    WHERE u.userId = @NewId;
ROLLBACK;
GO
-- Q-A06  Save a new password hash and clear mustChangePassword     (FR-02)
DECLARE @UserId INT = 2, @Hash NVARCHAR(512) = N'AQAAAAIAAYagAAAAE-new-demo-hash';
BEGIN TRAN;
    UPDATE dbo.users SET passwordHash = @Hash, mustChangePassword = 0 WHERE userId = @UserId;
    SELECT userId, displayName, mustChangePassword, LEFT(passwordHash, 20) + '...' AS hashPrefix FROM dbo.users WHERE userId = @UserId;
ROLLBACK;
GO
