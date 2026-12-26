-- =====================================================================
-- Transactra Phase 1 Query Catalog: Users & Roles (Q-A07 to Q-A12)
-- Every block is self-contained: select a single block and press F5.
-- All write examples wrap changes in BEGIN TRANSACTION ... ROLLBACK.
-- =====================================================================
USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET NOCOUNT ON;
GO

-- =====================================================================
-- Q-A07  User list with roles in one column                      (FR-04)
-- Used by : Staff Users screen (/Users)
-- Params  : @Search, @RoleId, @Status
-- Returns : userId, displayName, email, status, lockoutEndAt, roles
-- =====================================================================
DECLARE @Search NVARCHAR(100) = NULL,
        @RoleId TINYINT = NULL,
        @Status VARCHAR(8) = NULL;

SELECT u.userId,
       u.displayName,
       u.email,
       u.status,
       u.lockoutEndAt,
       STRING_AGG(r.name, ', ') WITHIN GROUP (ORDER BY r.name) AS roles
FROM dbo.users u
LEFT JOIN dbo.user_roles ur ON ur.userId = u.userId
LEFT JOIN dbo.roles r ON r.roleId = ur.roleId
WHERE (@Search IS NULL OR u.displayName LIKE N'%' + @Search + N'%' OR u.email LIKE N'%' + @Search + N'%')
  AND (@Status IS NULL OR u.status = @Status)
  AND (@RoleId IS NULL OR EXISTS (SELECT 1 FROM dbo.user_roles x WHERE x.userId = u.userId AND x.roleId = @RoleId))
GROUP BY u.userId, u.displayName, u.email, u.status, u.lockoutEndAt
ORDER BY u.displayName, u.userId;
GO

-- =====================================================================
-- Q-A08  Create a staff user + roles, mustChangePassword = 1     (FR-04)
-- Used by : Create Staff User screen (/Users/Create)
-- Params  : @ActorUserId, @Email, @DisplayName, @PasswordHash
-- Returns : newly created user row with assigned role names (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 1,
        @Email NVARCHAR(256) = N'staff-query-example@transactra.local',
        @DisplayName NVARCHAR(100) = N'Demo Staff Query',
        @PasswordHash NVARCHAR(512) = (SELECT passwordHash FROM dbo.users WHERE userId = 1);
DECLARE @Roles TABLE (roleId TINYINT PRIMARY KEY);
INSERT @Roles(roleId) VALUES (3), (4); -- ComplianceAnalyst + Administrator

BEGIN TRANSACTION;
IF NOT EXISTS (
    SELECT 1 FROM dbo.users u
    JOIN dbo.user_roles ur ON ur.userId = u.userId
    WHERE u.userId = @ActorUserId AND u.status = 'Active' AND ur.roleId = 4
)
    THROW 51310, 'An active administrator is required.', 1;
IF NOT EXISTS (SELECT 1 FROM @Roles) OR EXISTS (SELECT 1 FROM @Roles WHERE roleId NOT IN (2, 3, 4))
    THROW 51311, 'Select staff roles only (never mix Customer with staff).', 1;

INSERT dbo.users(email, displayName, passwordHash, status, mustChangePassword)
VALUES (@Email, @DisplayName, @PasswordHash, 'Active', 1);

DECLARE @NewUserId INT = SCOPE_IDENTITY();
INSERT dbo.user_roles(userId, roleId, assignedBy)
SELECT @NewUserId, roleId, @ActorUserId FROM @Roles;

EXEC dbo.usp_WriteAudit @ActorUserId, 'UserCreated', 'User', @NewUserId, 'Success',
     N'{"roles":"ComplianceAnalyst,Administrator","mustChangePassword":true}';

SELECT u.displayName, u.email, u.status, u.mustChangePassword,
       STRING_AGG(r.name, ', ') WITHIN GROUP (ORDER BY r.name) AS assignedRoles
FROM dbo.users u
JOIN dbo.user_roles ur ON ur.userId = u.userId
JOIN dbo.roles r ON r.roleId = ur.roleId
WHERE u.userId = @NewUserId
GROUP BY u.displayName, u.email, u.status, u.mustChangePassword;
ROLLBACK;
GO

-- =====================================================================
-- Q-A09  Replace a staff user's roles in one transaction         (FR-04)
-- Used by : Edit Staff Roles screen (/Users/EditRoles)
-- Params  : @ActorUserId, @TargetUserId, @Roles
-- Returns : user displayName, email, and updated role names (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 1,
        @TargetUserId INT = 6; -- Kareem Anwar (ComplianceAnalyst)
DECLARE @Roles TABLE (roleId TINYINT PRIMARY KEY);
INSERT @Roles(roleId) VALUES (2), (3); -- OperationsOfficer + ComplianceAnalyst

BEGIN TRANSACTION;
IF EXISTS (SELECT 1 FROM dbo.user_roles WHERE userId = @TargetUserId AND roleId = 1)
    THROW 51312, 'Customer roles cannot be edited here.', 1;
IF NOT EXISTS (SELECT 1 FROM @Roles) OR EXISTS (SELECT 1 FROM @Roles WHERE roleId NOT IN (2, 3, 4))
    THROW 51311, 'Select staff roles only.', 1;

-- Serialize admin-removal operations under locks to guarantee >= 1 active admin.
DECLARE @ActiveAdmins INT;
SELECT @ActiveAdmins = COUNT(*)
FROM dbo.user_roles ur WITH (UPDLOCK, HOLDLOCK)
JOIN dbo.users u WITH (UPDLOCK, HOLDLOCK) ON u.userId = ur.userId
WHERE ur.roleId = 4 AND u.status = 'Active';

IF @ActiveAdmins <= 1 AND NOT EXISTS (SELECT 1 FROM @Roles WHERE roleId = 4)
   AND EXISTS (
       SELECT 1 FROM dbo.user_roles ur
       JOIN dbo.users u ON u.userId = ur.userId
       WHERE ur.userId = @TargetUserId AND ur.roleId = 4 AND u.status = 'Active'
   )
    THROW 51313, 'Keep at least one active administrator.', 1;

DELETE FROM dbo.user_roles WHERE userId = @TargetUserId;
INSERT dbo.user_roles(userId, roleId, assignedBy)
SELECT @TargetUserId, roleId, @ActorUserId FROM @Roles;

EXEC dbo.usp_WriteAudit @ActorUserId, 'UserRolesChanged', 'User', @TargetUserId, 'Success',
     N'{"after":"ComplianceAnalyst,OperationsOfficer"}';

SELECT u.displayName, u.email,
       STRING_AGG(r.name, ', ') WITHIN GROUP (ORDER BY r.name) AS updatedRoles
FROM dbo.users u
JOIN dbo.user_roles ur ON ur.userId = u.userId
JOIN dbo.roles r ON r.roleId = ur.roleId
WHERE u.userId = @TargetUserId
GROUP BY u.displayName, u.email;
ROLLBACK;
GO

-- =====================================================================
-- Q-A10  Activate / deactivate a staff user                      (FR-04)
-- Used by : Staff Users screen (/Users)
-- Params  : @ActorUserId, @TargetUserId, @NewStatus
-- Returns : user displayName, email, new status (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 1,
        @TargetUserId INT = 6, -- Kareem Anwar
        @NewStatus VARCHAR(8) = 'Inactive';

BEGIN TRANSACTION;
DECLARE @ActiveAdmins INT;
SELECT @ActiveAdmins = COUNT(*)
FROM dbo.user_roles ur WITH (UPDLOCK, HOLDLOCK)
JOIN dbo.users u WITH (UPDLOCK, HOLDLOCK) ON u.userId = ur.userId
WHERE ur.roleId = 4 AND u.status = 'Active';

IF @NewStatus = 'Inactive' AND @TargetUserId = @ActorUserId
    THROW 51314, 'Administrators cannot deactivate themselves.', 1;
IF @NewStatus = 'Inactive' AND @ActiveAdmins <= 1 AND EXISTS (
    SELECT 1 FROM dbo.user_roles ur
    JOIN dbo.users u ON u.userId = ur.userId
    WHERE ur.userId = @TargetUserId AND ur.roleId = 4 AND u.status = 'Active'
)
    THROW 51313, 'Keep at least one active administrator.', 1;

UPDATE dbo.users SET status = @NewStatus WHERE userId = @TargetUserId;
IF @NewStatus = 'Inactive'
    UPDATE dbo.compliance_cases
    SET assignedTo = NULL
    WHERE assignedTo = @TargetUserId AND status NOT IN ('Cleared', 'Closed');

DECLARE @StatusJson NVARCHAR(MAX) = CONCAT(N'{"status":"', @NewStatus, N'"}');
EXEC dbo.usp_WriteAudit @ActorUserId, 'UserStatusChanged', 'User', @TargetUserId, 'Success', @StatusJson;

SELECT displayName, email, status FROM dbo.users WHERE userId = @TargetUserId;
ROLLBACK;
GO

-- =====================================================================
-- Q-A11  Unlock a locked user                                    (FR-04)
-- Used by : Staff Users screen (/Users)
-- Params  : @ActorUserId, @TargetUserId
-- Returns : user displayName, email, failedLoginCount, lockoutEndAt (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 1,
        @TargetUserId INT = 20; -- Seeded locked customer user in 02_onboarding_accounts.sql

BEGIN TRANSACTION;
-- Ensure a visible before-state even if user 20 was already unlocked.
UPDATE dbo.users SET failedLoginCount = 5, lockoutEndAt = DATEADD(minute, 15, SYSUTCDATETIME())
WHERE userId = @TargetUserId AND lockoutEndAt IS NULL;

UPDATE dbo.users SET failedLoginCount = 0, lockoutEndAt = NULL WHERE userId = @TargetUserId;
EXEC dbo.usp_WriteAudit @ActorUserId, 'UserUnlocked', 'User', @TargetUserId, 'Success',
     N'{"clearedLockout":true}';

SELECT displayName, email, status, failedLoginCount, lockoutEndAt
FROM dbo.users WHERE userId = @TargetUserId;
ROLLBACK;
GO

-- =====================================================================
-- Q-A12  Count active administrators (never allow 0)             (FR-04)
-- Used by : Guard check before role edits or deactivation
-- Params  : none
-- Returns : activeAdministrators count
-- =====================================================================
SELECT COUNT(*) AS activeAdministrators
FROM dbo.users u
JOIN dbo.user_roles ur ON ur.userId = u.userId
WHERE u.status = 'Active' AND ur.roleId = 4;
GO
