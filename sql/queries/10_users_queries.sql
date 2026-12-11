USE Transactra;
GO
SET XACT_ABORT ON;
SET NOCOUNT ON;
-- Q-A07 List users with ordered role names and optional filters.
DECLARE @search NVARCHAR(100)=NULL, @role TINYINT=NULL, @status VARCHAR(8)=NULL;
SELECT u.userId,u.displayName,u.email,u.status,u.lockoutEndAt,
       STRING_AGG(r.name,', ') WITHIN GROUP (ORDER BY r.name) roles
FROM dbo.users u LEFT JOIN dbo.user_roles ur ON ur.userId=u.userId LEFT JOIN dbo.roles r ON r.roleId=ur.roleId
WHERE (@search IS NULL OR u.displayName LIKE '%'+@search+'%' OR u.email LIKE '%'+@search+'%')
  AND (@status IS NULL OR u.status=@status)
  AND (@role IS NULL OR EXISTS (SELECT 1 FROM dbo.user_roles WHERE userId=u.userId AND roleId=@role))
GROUP BY u.userId,u.displayName,u.email,u.status,u.lockoutEndAt ORDER BY u.displayName,u.userId;
GO
-- Q-A08 Create a fictional staff user and assign roles. Bind an Identity hash from the caller.
-- The transaction rolls back, including its audit entries.
DECLARE @actor INT=1,@email NVARCHAR(256)=N'staff-query-example@transactra.local',
        @hash NVARCHAR(512)=(SELECT passwordHash FROM dbo.users WHERE userId=1);
DECLARE @roles TABLE(roleId TINYINT PRIMARY KEY);
INSERT @roles VALUES(3),(4);
BEGIN TRANSACTION;
IF NOT EXISTS (SELECT 1 FROM dbo.users u JOIN dbo.user_roles ur ON ur.userId=u.userId
               WHERE u.userId=@actor AND u.status='Active' AND ur.roleId=4)
    THROW 51310,'An active administrator is required.',1;
IF NOT EXISTS (SELECT 1 FROM @roles) OR EXISTS (SELECT 1 FROM @roles WHERE roleId NOT IN (2,3,4))
    THROW 51311,'Select staff roles only.',1;
INSERT dbo.users(email,displayName,passwordHash,mustChangePassword)
VALUES(@email,N'Demo Staff Query',@hash,1);
DECLARE @staff INT=SCOPE_IDENTITY();
INSERT dbo.user_roles(userId,roleId,assignedBy) SELECT @staff,roleId,@actor FROM @roles;
EXEC dbo.usp_WriteAudit @actor,'UserCreated','User',@staff;

-- Q-A09 Replace a staff user's role set.
DELETE FROM @roles WHERE roleId=4;
IF EXISTS (SELECT 1 FROM dbo.user_roles WHERE userId=@staff AND roleId=1)
    THROW 51312,'Customer roles cannot be edited here.',1;
-- Serialize admin-removal operations by counting active administrators under locks.
DECLARE @activeAdmins INT;
SELECT @activeAdmins=COUNT(*) FROM dbo.user_roles ur WITH(UPDLOCK,HOLDLOCK)
JOIN dbo.users u WITH(UPDLOCK,HOLDLOCK) ON u.userId=ur.userId WHERE ur.roleId=4 AND u.status='Active';
IF @activeAdmins<=1 AND NOT EXISTS(SELECT 1 FROM @roles WHERE roleId=4)
   AND EXISTS(SELECT 1 FROM dbo.user_roles ur JOIN dbo.users u ON u.userId=ur.userId
              WHERE ur.userId=@staff AND ur.roleId=4 AND u.status='Active')
    THROW 51313,'Keep at least one active administrator.',1;
DELETE FROM dbo.user_roles WHERE userId=@staff;
INSERT dbo.user_roles(userId,roleId,assignedBy) SELECT @staff,roleId,@actor FROM @roles;
EXEC dbo.usp_WriteAudit @actor,'UserRolesChanged','User',@staff;

-- Q-A10 Deactivate or activate.
DECLARE @newStatus VARCHAR(8)='Inactive';
SELECT @activeAdmins=COUNT(*) FROM dbo.user_roles ur WITH(UPDLOCK,HOLDLOCK)
JOIN dbo.users u WITH(UPDLOCK,HOLDLOCK) ON u.userId=ur.userId WHERE ur.roleId=4 AND u.status='Active';
IF @newStatus='Inactive' AND @activeAdmins<=1 AND EXISTS(
    SELECT 1 FROM dbo.user_roles ur JOIN dbo.users u ON u.userId=ur.userId
    WHERE ur.userId=@staff AND ur.roleId=4 AND u.status='Active')
    THROW 51313,'Keep at least one active administrator.',1;
UPDATE dbo.users SET status=@newStatus WHERE userId=@staff;
EXEC dbo.usp_WriteAudit @actor,'UserStatusChanged','User',@staff;

-- Q-A11 Unlock by clearing the failed count and lockout date.
UPDATE dbo.users SET failedLoginCount=0,lockoutEndAt=NULL WHERE userId=@staff;
EXEC dbo.usp_WriteAudit @actor,'UserUnlocked','User',@staff;

-- Q-A12 Count active administrators.
SELECT COUNT(*) AS activeAdministrators FROM dbo.users u
JOIN dbo.user_roles ur ON ur.userId=u.userId WHERE u.status='Active' AND ur.roleId=4;
ROLLBACK;
