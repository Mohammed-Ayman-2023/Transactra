-- =====================================================================
-- Transactra Phase 2: Staff User & Role Administration (#31, FR-04)
-- Procedure: dbo.usp_ManageUser
-- Actions  : Create | SetRoles | Activate | Deactivate | Unlock
-- =====================================================================
USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ManageUser
    @ActorUserId  INT,
    @Action       VARCHAR(20),
    @UserId       INT = NULL,
    @Email        NVARCHAR(256) = NULL,
    @DisplayName  NVARCHAR(100) = NULL,
    @RolesCsv     VARCHAR(100) = NULL,
    @PasswordHash NVARCHAR(512) = NULL,
    @NewUserId    INT = NULL OUTPUT,
    @ResultCode   VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @NewUserId = NULL;
    SET @ResultCode = 'UNEXPECTED_ERROR';

    -- 1. Administrator-only authorization check
    IF NOT EXISTS (
        SELECT 1
        FROM dbo.users u
        JOIN dbo.user_roles ur ON ur.userId = u.userId
        JOIN dbo.roles r ON r.roleId = ur.roleId
        WHERE u.userId = @ActorUserId
          AND u.status = 'Active'
          AND r.name = 'Administrator'
    )
    BEGIN
        SET @ResultCode = 'FORBIDDEN';
        RETURN;
    END;

    IF @Action NOT IN ('Create', 'SetRoles', 'Activate', 'Deactivate', 'Unlock')
    BEGIN
        SET @ResultCode = 'INVALID_ACTION';
        RETURN;
    END;

    DECLARE @ownTran BIT = IIF(@@TRANCOUNT = 0, 1, 0);
    BEGIN TRY
        IF @ownTran = 1 BEGIN TRANSACTION;

        -- Serialize user/admin mutations across concurrent calls
        DECLARE @lock INT;
        EXEC @lock = sys.sp_getapplock @Resource = 'Transactra.Users.Manage',
                                       @LockMode = 'Exclusive',
                                       @LockOwner = 'Transaction';
        IF @lock < 0
        BEGIN
            IF @ownTran = 1 ROLLBACK TRANSACTION;
            SET @ResultCode = 'LOCK_TIMEOUT';
            RETURN;
        END;

        -- Parse requested roles (accept role names or numeric IDs)
        DECLARE @ParsedRoles TABLE (roleId TINYINT PRIMARY KEY, roleName VARCHAR(20));
        IF @Action IN ('Create', 'SetRoles')
        BEGIN
            IF NULLIF(LTRIM(RTRIM(@RolesCsv)), '') IS NULL
            BEGIN
                IF @ownTran = 1 ROLLBACK TRANSACTION;
                SET @ResultCode = 'INVALID_ROLES';
                RETURN;
            END;

            INSERT @ParsedRoles(roleId, roleName)
            SELECT DISTINCT r.roleId, r.name
            FROM STRING_SPLIT(@RolesCsv, ',') s
            JOIN dbo.roles r
              ON r.name = LTRIM(RTRIM(s.value))
              OR CONVERT(VARCHAR(10), r.roleId) = LTRIM(RTRIM(s.value))
            WHERE LTRIM(RTRIM(s.value)) <> '';

            DECLARE @TokenCount INT = (
                SELECT COUNT(DISTINCT LTRIM(RTRIM(value)))
                FROM STRING_SPLIT(@RolesCsv, ',')
                WHERE LTRIM(RTRIM(value)) <> ''
            );

            IF @TokenCount = 0 OR (SELECT COUNT(*) FROM @ParsedRoles) <> @TokenCount
            BEGIN
                IF @ownTran = 1 ROLLBACK TRANSACTION;
                SET @ResultCode = 'INVALID_ROLES';
                RETURN;
            END;

            -- Never mix Customer with staff roles; staff admin manages staff roles only
            IF EXISTS (SELECT 1 FROM @ParsedRoles WHERE roleId = 1)
            BEGIN
                IF @ownTran = 1 ROLLBACK TRANSACTION;
                SET @ResultCode = 'INVALID_ROLES';
                RETURN;
            END;
        END;

        IF @Action = 'Create'
        BEGIN
            SET @Email = LOWER(LTRIM(RTRIM(@Email)));
            SET @DisplayName = LTRIM(RTRIM(@DisplayName));

            IF NULLIF(@Email, '') IS NULL
               OR LEN(@DisplayName) NOT BETWEEN 2 AND 100
               OR NULLIF(@PasswordHash, '') IS NULL
            BEGIN
                IF @ownTran = 1 ROLLBACK TRANSACTION;
                SET @ResultCode = 'INVALID_INPUT';
                RETURN;
            END;

            IF EXISTS (SELECT 1 FROM dbo.users WHERE email = @Email)
            BEGIN
                IF @ownTran = 1 ROLLBACK TRANSACTION;
                SET @ResultCode = 'EMAIL_EXISTS';
                RETURN;
            END;

            INSERT dbo.users(email, displayName, passwordHash, status, mustChangePassword, createdAt)
            VALUES (@Email, @DisplayName, @PasswordHash, 'Active', 1, SYSUTCDATETIME());

            SET @NewUserId = SCOPE_IDENTITY();

            INSERT dbo.user_roles(userId, roleId, assignedBy, assignedAt)
            SELECT @NewUserId, roleId, @ActorUserId, SYSUTCDATETIME()
            FROM @ParsedRoles;

            DECLARE @CreatedRoles NVARCHAR(200) = (
                SELECT STRING_AGG(roleName, ',') WITHIN GROUP (ORDER BY roleName) FROM @ParsedRoles
            );
            DECLARE @CreateDetails NVARCHAR(MAX) = (
                SELECT @Email AS email, @DisplayName AS displayName,
                       @CreatedRoles AS afterRoles, CAST(1 AS BIT) AS mustChangePassword
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            );
            EXEC dbo.usp_WriteAudit @ActorUserId, 'UserCreated', 'User', @NewUserId, 'Success', @CreateDetails;
        END
        ELSE
        BEGIN
            IF @UserId IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.users WHERE userId = @UserId)
            BEGIN
                IF @ownTran = 1 ROLLBACK TRANSACTION;
                SET @ResultCode = 'NOT_FOUND';
                RETURN;
            END;

            DECLARE @TargetStatus VARCHAR(8);
            SELECT @TargetStatus = status FROM dbo.users WITH (UPDLOCK, HOLDLOCK) WHERE userId = @UserId;

            DECLARE @TargetIsActiveAdmin BIT = IIF(
                @TargetStatus = 'Active' AND EXISTS (
                    SELECT 1 FROM dbo.user_roles WHERE userId = @UserId AND roleId = 4
                ), 1, 0);

            DECLARE @ActiveAdminCount INT = (
                SELECT COUNT(*)
                FROM dbo.users u WITH (UPDLOCK, HOLDLOCK)
                JOIN dbo.user_roles ur WITH (UPDLOCK, HOLDLOCK) ON ur.userId = u.userId
                WHERE u.status = 'Active' AND ur.roleId = 4
            );

            IF @Action = 'SetRoles'
            BEGIN
                -- Cannot modify Customer roles via staff admin
                IF EXISTS (SELECT 1 FROM dbo.user_roles WHERE userId = @UserId AND roleId = 1)
                BEGIN
                    IF @ownTran = 1 ROLLBACK TRANSACTION;
                    SET @ResultCode = 'INVALID_ROLES';
                    RETURN;
                END;

                -- Self-demotion check
                IF @UserId = @ActorUserId AND NOT EXISTS (SELECT 1 FROM @ParsedRoles WHERE roleId = 4)
                BEGIN
                    IF @ownTran = 1 ROLLBACK TRANSACTION;
                    SET @ResultCode = 'SELF_DEMOTION';
                    RETURN;
                END;

                -- Last active admin check
                IF @TargetIsActiveAdmin = 1
                   AND @ActiveAdminCount <= 1
                   AND NOT EXISTS (SELECT 1 FROM @ParsedRoles WHERE roleId = 4)
                BEGIN
                    IF @ownTran = 1 ROLLBACK TRANSACTION;
                    SET @ResultCode = 'LAST_ADMIN';
                    RETURN;
                END;

                DECLARE @BeforeRoles NVARCHAR(200) = (
                    SELECT STRING_AGG(r.name, ',') WITHIN GROUP (ORDER BY r.name)
                    FROM dbo.user_roles ur JOIN dbo.roles r ON r.roleId = ur.roleId
                    WHERE ur.userId = @UserId
                );
                DECLARE @AfterRoles NVARCHAR(200) = (
                    SELECT STRING_AGG(roleName, ',') WITHIN GROUP (ORDER BY roleName) FROM @ParsedRoles
                );

                DELETE FROM dbo.user_roles WHERE userId = @UserId;
                INSERT dbo.user_roles(userId, roleId, assignedBy, assignedAt)
                SELECT @UserId, roleId, @ActorUserId, SYSUTCDATETIME() FROM @ParsedRoles;

                DECLARE @RoleDetails NVARCHAR(MAX) = (
                    SELECT @BeforeRoles AS beforeRoles, @AfterRoles AS afterRoles
                    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
                );
                EXEC dbo.usp_WriteAudit @ActorUserId, 'UserRolesChanged', 'User', @UserId, 'Success', @RoleDetails;
            END
            ELSE IF @Action = 'Activate'
            BEGIN
                UPDATE dbo.users SET status = 'Active' WHERE userId = @UserId;
                DECLARE @ActDetails NVARCHAR(MAX) = CONCAT(N'{"beforeStatus":"', @TargetStatus, N'","afterStatus":"Active"}');
                EXEC dbo.usp_WriteAudit @ActorUserId, 'UserStatusChanged', 'User', @UserId, 'Success', @ActDetails;
            END
            ELSE IF @Action = 'Deactivate'
            BEGIN
                -- Self-deactivation check
                IF @UserId = @ActorUserId
                BEGIN
                    IF @ownTran = 1 ROLLBACK TRANSACTION;
                    SET @ResultCode = 'SELF_DEACTIVATION';
                    RETURN;
                END;

                -- Last active admin check
                IF @TargetIsActiveAdmin = 1 AND @ActiveAdminCount <= 1
                BEGIN
                    IF @ownTran = 1 ROLLBACK TRANSACTION;
                    SET @ResultCode = 'LAST_ADMIN';
                    RETURN;
                END;

                UPDATE dbo.users SET status = 'Inactive' WHERE userId = @UserId;

                -- Unassign any open compliance cases owned by the deactivated analyst atomically
                UPDATE dbo.compliance_cases
                SET assignedTo = NULL
                WHERE assignedTo = @UserId AND status NOT IN ('Cleared', 'Closed');
                DECLARE @UnassignedCount INT = @@ROWCOUNT;

                DECLARE @DeactDetails NVARCHAR(MAX) = (
                    SELECT @TargetStatus AS beforeStatus, 'Inactive' AS afterStatus,
                           @UnassignedCount AS unassignedCases
                    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
                );
                EXEC dbo.usp_WriteAudit @ActorUserId, 'UserStatusChanged', 'User', @UserId, 'Success', @DeactDetails;
            END
            ELSE IF @Action = 'Unlock'
            BEGIN
                UPDATE dbo.users SET failedLoginCount = 0, lockoutEndAt = NULL WHERE userId = @UserId;
                EXEC dbo.usp_WriteAudit @ActorUserId, 'UserUnlocked', 'User', @UserId, 'Success',
                     N'{"clearedLockout":true}';
            END;
        END;

        IF @ownTran = 1 COMMIT TRANSACTION;
        SET @ResultCode = 'OK';
    END TRY
    BEGIN CATCH
        IF @ownTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SET @ResultCode = 'UNEXPECTED_ERROR';
        THROW;
    END CATCH;
END;
GO

-- Read queries used by the MVC repository under app_web.
CREATE OR ALTER PROCEDURE dbo.usp_ListManagedUsers
    @Query NVARCHAR(100),
    @Status VARCHAR(8),
    @Role VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT u.userId,
           u.displayName,
           u.email,
           u.status,
           u.lockoutEndAt,
           u.mustChangePassword,
           STRING_AGG(r.name, ',') WITHIN GROUP (ORDER BY r.name) AS roles
    FROM dbo.users u
    LEFT JOIN dbo.user_roles ur ON ur.userId = u.userId
    LEFT JOIN dbo.roles r ON r.roleId = ur.roleId
    WHERE (@Query IS NULL OR u.displayName LIKE N'%' + @Query + N'%' OR u.email LIKE N'%' + @Query + N'%')
      AND (@Status IS NULL OR u.status = @Status)
      AND (@Role IS NULL OR EXISTS (
            SELECT 1 FROM dbo.user_roles x
            JOIN dbo.roles xr ON xr.roleId = x.roleId
            WHERE x.userId = u.userId AND xr.name = @Role))
    GROUP BY u.userId, u.displayName, u.email, u.status, u.lockoutEndAt, u.mustChangePassword
    ORDER BY u.displayName, u.userId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_GetManagedUser
    @UserId INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT u.userId,
           u.displayName,
           u.email,
           u.status,
           u.lockoutEndAt,
           u.mustChangePassword,
           STRING_AGG(r.name, ',') WITHIN GROUP (ORDER BY r.name) AS roles
    FROM dbo.users u
    LEFT JOIN dbo.user_roles ur ON ur.userId = u.userId
    LEFT JOIN dbo.roles r ON r.roleId = ur.roleId
    WHERE u.userId = @UserId
    GROUP BY u.userId, u.displayName, u.email, u.status, u.lockoutEndAt, u.mustChangePassword;
END;
GO
