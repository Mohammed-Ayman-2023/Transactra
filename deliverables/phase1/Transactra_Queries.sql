-- Transactra (CSAI 202) - all 78 application queries. Team: Mohammed Ayman, Youssef Mohamed Mahmoud, Ammar Khaled Mostafa
-- Sections: 10 access, 10 users, 20 onboarding, 30 accounts, 40 transfers, 50 compliance, 60 reporting. Every write ends in ROLLBACK.

-- ===== sql/queries/10_access_queries.sql =====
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

GO

-- ===== sql/queries/10_users_queries.sql =====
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

GO

-- ===== sql/queries/20_onboarding_queries.sql =====
USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO

-- Q-O01 Current application and document metadata for the signed-in customer.
-- Used by: Customer application status
-- Params: Actor user
-- Returns: Application reference and document metadata
DECLARE @ActorUserId INT=45;
SELECT a.referenceNo,a.status,a.revisionNo,a.submittedAt,a.decidedAt,a.decisionReason,d.documentType,d.referenceNumber,d.issueDate,d.expiryDate
FROM dbo.customers c JOIN dbo.kyc_applications a ON a.customerId=c.customerId
LEFT JOIN dbo.kyc_documents d ON d.applicationId=a.applicationId WHERE c.userId=@ActorUserId;
GO

-- Q-O02 Submit a fictional application for an eligible registered user.
-- Used by: Application form
-- Params: Actor, fictional identity and contact
-- Returns: New application reference and status
DECLARE @ActorUserId INT=49, @Name NVARCHAR(100)=N'Nadia Fawzy', @Identity CHAR(14)='99999000000049';
BEGIN TRANSACTION;
IF NOT EXISTS (SELECT 1 FROM dbo.customers WITH(UPDLOCK,HOLDLOCK) WHERE userId=@ActorUserId)
BEGIN
    INSERT dbo.customers(userId,fullName,dateOfBirth,phone,city,identityRef,status)
    VALUES(@ActorUserId,@Name,'19990101','01099900049',N'Giza',@Identity,'Pending');
    DECLARE @customer INT=SCOPE_IDENTITY();
    INSERT dbo.kyc_applications(customerId,status) VALUES(@customer,'Submitted');
    DECLARE @application INT=SCOPE_IDENTITY();
    INSERT dbo.kyc_documents VALUES(@application,'NationalID',N'DEMO-QO02','20240101','20340101');
    EXEC dbo.usp_WriteAudit @ActorUserId,'ApplicationSubmitted','Application',@application;
    SELECT a.referenceNo,c.fullName,a.status FROM dbo.kyc_applications a JOIN dbo.customers c ON c.customerId=a.customerId WHERE a.applicationId=@application;
END;
ROLLBACK;
GO

-- Q-O03 Correct and resubmit the customer's returned application.
-- Used by: Correct application
-- Params: Actor, application, city
-- Returns: Name, reference and new revision
DECLARE @ActorUserId INT=45, @application INT=37, @city NVARCHAR(50)=N'Giza';
BEGIN TRANSACTION;
UPDATE a SET revisionNo=revisionNo+1,status='Submitted',submittedAt=SYSUTCDATETIME(),
    reviewedBy=NULL,decidedBy=NULL,decidedAt=NULL,decisionReason=NULL
FROM dbo.kyc_applications a JOIN dbo.customers c ON c.customerId=a.customerId
WHERE a.applicationId=@application AND c.userId=@ActorUserId AND a.status='Returned';
IF @@ROWCOUNT=1
BEGIN
    UPDATE dbo.customers SET city=@city WHERE userId=@ActorUserId;
    DELETE dbo.kyc_documents WHERE applicationId=@application AND documentType='ProofOfAddress';
    INSERT dbo.kyc_documents VALUES(@application,'ProofOfAddress',N'DEMO-ADDRESS','20240101','20340101');
    EXEC dbo.usp_WriteAudit @ActorUserId,'ApplicationResubmitted','Application',@application;
    SELECT a.referenceNo,c.fullName,a.status,a.revisionNo FROM dbo.kyc_applications a JOIN dbo.customers c ON c.customerId=a.customerId WHERE a.applicationId=@application;
END;
ROLLBACK;
GO

-- Q-O04 Queue and current screening state.
-- Used by: Operations queue
-- Params: Optional application status and officer
-- Returns: Queue rows, reviewer and open match flag
DECLARE @status VARCHAR(11)=NULL, @officer INT=NULL;
SELECT a.referenceNo,c.fullName,c.city,a.status,a.submittedAt,a.revisionNo,u.displayName AS reviewer,
       DATEDIFF(day,a.submittedAt,SYSUTCDATETIME()) AS daysWaiting,
       CASE WHEN EXISTS(SELECT 1 FROM dbo.screening_results s WHERE s.applicationId=a.applicationId
            AND s.revisionNo=a.revisionNo AND s.outcome='PossibleMatch' AND s.disposition IS NULL) THEN 1 ELSE 0 END AS openMatch
FROM dbo.kyc_applications a JOIN dbo.customers c ON c.customerId=a.customerId
LEFT JOIN dbo.users u ON u.userId=a.reviewedBy
WHERE a.status IN ('Submitted','UnderReview') AND (@status IS NULL OR a.status=@status)
AND (@officer IS NULL OR a.reviewedBy=@officer) ORDER BY a.submittedAt;
GO

-- Q-O05 Start review for a submitted application.
-- Used by: Application details
-- Params: Application and officer
-- Returns: Reference, applicant, reviewer and state
BEGIN TRANSACTION;
DECLARE @app INT=35,@officer INT=2;
UPDATE dbo.kyc_applications SET reviewedBy=@officer,status='UnderReview' WHERE applicationId=@app AND status='Submitted';
SELECT a.referenceNo,c.fullName,a.status,u.displayName AS reviewer FROM dbo.kyc_applications a JOIN dbo.customers c ON c.customerId=a.customerId JOIN dbo.users u ON u.userId=a.reviewedBy WHERE a.applicationId=@app;
ROLLBACK;
GO

-- Q-O06 Applicant and document metadata.
-- Used by: Application details
-- Params: Application
-- Returns: Applicant and document expiry flags
DECLARE @app INT=36;
SELECT c.fullName,c.dateOfBirth,c.city,c.phone,d.documentType,d.referenceNumber,d.issueDate,d.expiryDate,
       IIF(d.expiryDate<=CONVERT(date,SYSUTCDATETIME()),'Expired','Current') AS documentStatus
FROM dbo.kyc_applications a JOIN dbo.customers c ON c.customerId=a.customerId
JOIN dbo.kyc_documents d ON d.applicationId=a.applicationId WHERE a.applicationId=@app;
GO

-- Q-O07 Screening results.
-- Used by: Application screening
-- Params: Application
-- Returns: Watchlist matches and dispositions
DECLARE @app INT=36;
SELECT a.referenceNo,w.fullName AS watchlistName,w.sourceLabel,s.runAt,s.outcome,s.disposition,s.dispositionReason
FROM dbo.screening_results s JOIN dbo.kyc_applications a ON a.applicationId=s.applicationId
LEFT JOIN dbo.watchlist_entries w ON w.entryId=s.entryId WHERE s.applicationId=@app;
GO

-- Q-O08 Candidate watchlist matches.
-- Used by: Application screening
-- Params: Applicant normalized name
-- Returns: Watchlist names with match reasons
DECLARE @name NVARCHAR(100)=UPPER((SELECT c.fullName FROM dbo.customers c JOIN dbo.kyc_applications a ON a.customerId=c.customerId WHERE a.applicationId=36));
SELECT fullName,sourceLabel,IIF(normalizedName=@name,'Exact name','Similar sounding name') AS reason
FROM dbo.watchlist_entries WHERE isActive=1 AND (normalizedName=@name OR DIFFERENCE(normalizedName,@name)=4);
GO

-- Q-O09 Save results for the current revision.
-- Used by: Application screening
-- Params: Application and officer
-- Returns: Saved outcomes and watchlist names
DECLARE @app INT=35,@officer INT=2;
DECLARE @name NVARCHAR(100)=(SELECT UPPER(c.fullName) FROM dbo.customers c JOIN dbo.kyc_applications a ON a.customerId=c.customerId WHERE a.applicationId=@app);
DECLARE @matches TABLE(entryId INT PRIMARY KEY,reason NVARCHAR(100));
INSERT @matches SELECT entryId,IIF(normalizedName=@name,'Exact name','Similar sounding name')
FROM dbo.watchlist_entries WHERE isActive=1 AND (normalizedName=@name OR DIFFERENCE(normalizedName,@name)=4);
BEGIN TRANSACTION;
DECLARE @revision SMALLINT=(SELECT revisionNo FROM dbo.kyc_applications WHERE applicationId=@app);
IF NOT EXISTS(SELECT 1 FROM dbo.screening_results WHERE applicationId=@app AND revisionNo=@revision)
BEGIN
    IF EXISTS(SELECT 1 FROM @matches)
        INSERT dbo.screening_results(applicationId,revisionNo,runBy,outcome,entryId,matchReason)
        SELECT @app,@revision,@officer,'PossibleMatch',entryId,reason FROM @matches;
    ELSE INSERT dbo.screening_results(applicationId,revisionNo,runBy,outcome) VALUES(@app,@revision,@officer,'Clear');
END;
SELECT a.referenceNo,s.outcome,w.fullName AS watchlistName FROM dbo.screening_results s JOIN dbo.kyc_applications a ON a.applicationId=s.applicationId
LEFT JOIN dbo.watchlist_entries w ON w.entryId=s.entryId WHERE s.applicationId=@app AND s.revisionNo=@revision;
ROLLBACK;
GO

-- Q-O10 Disposition one open match by its result key.
-- Used by: Application screening
-- Params: Application, officer and match
-- Returns: Disposition and watchlist name
DECLARE @app INT=36,@officer INT=2;
DECLARE @revision SMALLINT=(SELECT revisionNo FROM dbo.kyc_applications WHERE applicationId=@app);
BEGIN TRANSACTION;
DECLARE @screening INT=(SELECT MIN(screeningId) FROM dbo.screening_results WHERE applicationId=@app AND revisionNo=@revision AND outcome='PossibleMatch');
UPDATE dbo.screening_results SET disposition='FalsePositive',dispositionedBy=@officer,dispositionReason=N'Different fictional identity.'
WHERE screeningId=@screening AND disposition IS NULL;
SELECT a.referenceNo,w.fullName AS watchlistName,s.disposition,s.dispositionReason FROM dbo.screening_results s
JOIN dbo.kyc_applications a ON a.applicationId=s.applicationId JOIN dbo.watchlist_entries w ON w.entryId=s.entryId WHERE s.screeningId=@screening;
ROLLBACK;
GO

-- Q-O11 Approve both records after current-revision screening and identity checks.
-- Used by: Application decision
-- Params: Application, officer, risk and tier
-- Returns: Applicant and approval status
DECLARE @app INT=36,@officer INT=2;
BEGIN TRANSACTION;
-- Set up a dispositioned sample within this same rollback-only demonstration.
UPDATE dbo.screening_results SET disposition='FalsePositive',dispositionedBy=@officer,dispositionReason=N'Different fictional identity.'
WHERE applicationId=@app AND revisionNo=(SELECT revisionNo FROM dbo.kyc_applications WHERE applicationId=@app)
AND outcome='PossibleMatch' AND disposition IS NULL;
DECLARE @tier TINYINT=1,@risk VARCHAR(6)='Low';
UPDATE a SET status='Approved',decidedAt=SYSUTCDATETIME(),decidedBy=@officer,decisionReason=N'Identity checks completed.'
FROM dbo.kyc_applications a WHERE applicationId=@app AND reviewedBy=@officer AND status='UnderReview'
AND EXISTS(SELECT 1 FROM dbo.screening_results WHERE applicationId=@app AND revisionNo=a.revisionNo)
AND NOT EXISTS(SELECT 1 FROM dbo.screening_results WHERE applicationId=@app AND revisionNo=a.revisionNo AND outcome='PossibleMatch' AND ISNULL(disposition,'')<>'FalsePositive')
AND EXISTS(SELECT 1 FROM dbo.kyc_documents WHERE applicationId=@app AND documentType IN('NationalID','Passport') AND expiryDate>CONVERT(date,SYSUTCDATETIME()));
IF @@ROWCOUNT=1 UPDATE c SET status='Active',tierId=@tier,riskLevel=@risk FROM dbo.customers c
JOIN dbo.kyc_applications a ON a.customerId=c.customerId WHERE a.applicationId=@app;
SELECT a.referenceNo,c.fullName,a.status,a.decisionReason FROM dbo.kyc_applications a
JOIN dbo.customers c ON c.customerId=a.customerId WHERE a.applicationId=@app;
ROLLBACK;
GO

-- Q-O12 Reject or return. A true match permits rejection only.
-- Used by: Application decision
-- Params: Application, officer, decision and reason
-- Returns: Applicant and final decision
DECLARE @app INT=36,@officer INT=2;
BEGIN TRANSACTION;
-- Set up a dispositioned sample within this same rollback-only demonstration.
UPDATE dbo.screening_results SET disposition='FalsePositive',dispositionedBy=@officer,dispositionReason=N'Different fictional identity.'
WHERE applicationId=@app AND revisionNo=(SELECT revisionNo FROM dbo.kyc_applications WHERE applicationId=@app)
AND outcome='PossibleMatch' AND disposition IS NULL;
DECLARE @decision VARCHAR(11)='Returned', @reason NVARCHAR(500)=N'Please correct the document metadata.';
UPDATE a SET status=@decision,decidedBy=@officer,decidedAt=SYSUTCDATETIME(),decisionReason=@reason
FROM dbo.kyc_applications a WHERE applicationId=@app AND reviewedBy=@officer AND status='UnderReview'
AND @decision IN('Returned','Rejected') AND LEN(TRIM(@reason)) BETWEEN 10 AND 500
AND EXISTS(SELECT 1 FROM dbo.screening_results WHERE applicationId=@app AND revisionNo=a.revisionNo)
AND NOT EXISTS(SELECT 1 FROM dbo.screening_results WHERE applicationId=@app AND revisionNo=a.revisionNo AND outcome='PossibleMatch'
    AND (disposition IS NULL OR (disposition='TrueMatch' AND @decision<>'Rejected')));
IF @@ROWCOUNT=1 UPDATE c SET status=IIF(@decision='Returned','Pending','Rejected') FROM dbo.customers c
JOIN dbo.kyc_applications a ON a.customerId=c.customerId WHERE a.applicationId=@app;
SELECT a.referenceNo,c.fullName,a.status,a.decisionReason FROM dbo.kyc_applications a
JOIN dbo.customers c ON c.customerId=a.customerId WHERE a.applicationId=@app;
ROLLBACK;
GO

GO

-- ===== sql/queries/30_accounts_queries.sql =====
USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO

-- Q-C01 Accounts belonging to the signed-in customer and current allowances.
-- Used by: My accounts
-- Params: Actor and reporting date
-- Returns: Account numbers, balances, allowances and recent transfers
DECLARE @ActorUserId INT=9,@today DATE=CONVERT(date,SYSUTCDATETIME());
SELECT a.accountNumber,a.accountType,a.status,a.balance,k.overdraftLimit,s.interestRateLabel,w.maxBalance,
    CASE WHEN a.status='Active' THEN a.balance+ISNULL(k.overdraftLimit,0) ELSE 0 END AS available,
    t.maxSingleTransfer,t.dailyTransferLimit,t.dailyTransferLimit-ISNULL(activity.usedToday,0) AS remainingToday,
    s.monthlyWithdrawalLimit-activity.withdrawals AS remainingWithdrawals
FROM dbo.customers c JOIN dbo.accounts a ON a.customerId=c.customerId JOIN dbo.kyc_tiers t ON t.tierId=c.tierId
LEFT JOIN dbo.checking_accounts k ON k.accountId=a.accountId LEFT JOIN dbo.savings_accounts s ON s.accountId=a.accountId
LEFT JOIN dbo.wallet_accounts w ON w.accountId=a.accountId OUTER APPLY (
    SELECT SUM(CASE WHEN completedAt>=@today THEN amount ELSE 0 END) AS usedToday, COUNT(*) AS withdrawals
    FROM dbo.transfers WHERE transferType='Internal' AND status='Completed' AND sourceAccountId=a.accountId
      AND completedAt>=DATEFROMPARTS(YEAR(@today),MONTH(@today),1) AND completedAt<DATEADD(day,1,@today)
) activity WHERE c.userId=@ActorUserId;
SELECT a.accountNumber,recent.* FROM dbo.customers c JOIN dbo.accounts a ON a.customerId=c.customerId
OUTER APPLY (SELECT TOP (5) referenceNo,transferType,status,amount,requestedAt FROM dbo.transfers
    WHERE sourceAccountId=a.accountId OR destinationAccountId=a.accountId ORDER BY requestedAt DESC,transferId DESC) recent
WHERE c.userId=@ActorUserId ORDER BY a.accountNumber,recent.requestedAt DESC;
GO

-- Q-C02 Customer search by partial name, email, phone or account number.
-- Used by: Customer search
-- Params: Search term
-- Returns: Names and contact details
DECLARE @query NVARCHAR(100)=N'Mona';
SELECT c.fullName,u.email,c.phone,c.status FROM dbo.customers c JOIN dbo.users u ON c.userId=u.userId
WHERE c.fullName LIKE '%'+@query+'%' OR u.email LIKE '%'+@query+'%' OR c.phone LIKE '%'+@query+'%'
OR EXISTS(SELECT 1 FROM dbo.accounts WHERE customerId=c.customerId AND accountNumber LIKE '%'+@query+'%');
GO

-- Q-C03 Customer profile and accounts.
-- Used by: Customer profile
-- Params: Customer
-- Returns: Name, risk, tier and accounts
DECLARE @customer INT=1;
SELECT c.fullName,c.riskLevel,t.name,a.accountNumber,a.accountType,a.balance,a.status FROM dbo.customers c
LEFT JOIN dbo.kyc_tiers t ON t.tierId=c.tierId LEFT JOIN dbo.accounts a ON a.customerId=c.customerId WHERE c.customerId=@customer;
GO

-- Q-C04 Existing non-closed accounts by type.
-- Used by: Open account
-- Params: Customer
-- Returns: Existing account counts by type
DECLARE @customer INT=1;
SELECT accountType,COUNT(*) AS held FROM dbo.accounts WHERE customerId=@customer AND status<>'Closed' GROUP BY accountType;
GO

-- Q-C05 Open an eligible savings account and subtype atomically.
-- Used by: Open account
-- Params: Customer and savings options
-- Returns: Name and new account number
DECLARE @customer INT=1;
BEGIN TRANSACTION;
IF EXISTS(SELECT 1 FROM dbo.customers WITH (UPDLOCK,HOLDLOCK) WHERE customerId=@customer AND status='Active')
AND (SELECT COUNT(*) FROM dbo.accounts WITH (UPDLOCK,HOLDLOCK) WHERE customerId=@customer AND accountType='Savings' AND status<>'Closed')<2
BEGIN
    DECLARE @next BIGINT=(SELECT ISNULL(MAX(CONVERT(BIGINT,RIGHT(accountNumber,10))),0)+1 FROM dbo.accounts WITH(UPDLOCK,HOLDLOCK));
    DECLARE @number CHAR(12)=CONCAT('20',RIGHT('0000000000'+CONVERT(VARCHAR(10),@next),10));
    INSERT dbo.accounts(accountNumber,customerId,accountType) VALUES(@number,@customer,'Savings');
    DECLARE @account INT=SCOPE_IDENTITY();
    INSERT dbo.savings_accounts(accountId,interestRateLabel) VALUES(@account,N'Synthetic 3%');
    EXEC dbo.usp_WriteAudit 2,'AccountOpened','Account',@account;
    SELECT c.fullName,a.accountNumber,a.accountType,a.status FROM dbo.accounts a JOIN dbo.customers c ON c.customerId=a.customerId WHERE a.accountId=@account;
END;
ROLLBACK;
GO

-- Q-C06 Change status. Both write examples roll back so the query file can be replayed.
-- Used by: Change status
-- Params: Account, status and reason
-- Returns: Number and resulting account status
DECLARE @account INT=2,@status VARCHAR(6)='Frozen',@reason NVARCHAR(500)=N'Fictional servicing request.';
BEGIN TRANSACTION;
UPDATE a SET status=@status,closedAt=IIF(@status='Closed',SYSUTCDATETIME(),NULL)
FROM dbo.accounts a WHERE accountId=@account AND isInternal=0 AND LEN(TRIM(@reason)) BETWEEN 10 AND 500
AND ((status='Active' AND @status='Frozen') OR (status='Frozen' AND @status='Active') OR
    (status IN('Active','Frozen') AND @status='Closed' AND balance=0 AND NOT EXISTS
        (SELECT 1 FROM dbo.alerts al LEFT JOIN dbo.compliance_cases cc ON cc.caseId=al.caseId
         WHERE al.accountId=@account AND (al.status<>'Closed' OR cc.status NOT IN('Cleared','Closed')))));
IF @@ROWCOUNT=1
BEGIN
    DECLARE @details NVARCHAR(MAX)=(SELECT @status AS status,@reason AS reason FOR JSON PATH,WITHOUT_ARRAY_WRAPPER);
    EXEC dbo.usp_WriteAudit 2,'AccountStatusChanged','Account',@account,'Success',@details;
END;
SELECT accountNumber,status FROM dbo.accounts WHERE accountId=@account;
ROLLBACK;
GO

-- Q-C07 Transfer limits and customer counts.
-- Used by: Tier configuration
-- Params: None
-- Returns: Limits and customer counts by tier
SELECT t.tierId,t.name,t.maxSingleTransfer,t.dailyTransferLimit,COUNT(c.customerId) AS customers
FROM dbo.kyc_tiers t LEFT JOIN dbo.customers c ON c.tierId=t.tierId GROUP BY t.tierId,t.name,t.maxSingleTransfer,t.dailyTransferLimit;
GO

-- Q-C08 Update limits while keeping tiers ordered.
-- Used by: Tier configuration
-- Params: Tier and limits
-- Returns: Updated limits
DECLARE @tier TINYINT=2,@single DECIMAL(18,2)=22000,@daily DECIMAL(18,2)=55000;
BEGIN TRANSACTION;
UPDATE t SET maxSingleTransfer=@single,dailyTransferLimit=@daily FROM dbo.kyc_tiers t
WHERE tierId=@tier AND @single>0 AND @daily BETWEEN @single AND 1000000 AND NOT EXISTS
(SELECT 1 FROM dbo.kyc_tiers other WITH(UPDLOCK,HOLDLOCK) WHERE
 (other.tierId<@tier AND (other.maxSingleTransfer>@single OR other.dailyTransferLimit>@daily)) OR
 (other.tierId>@tier AND (other.maxSingleTransfer<@single OR other.dailyTransferLimit<@daily)));
IF @@ROWCOUNT=1 EXEC dbo.usp_WriteAudit 1,'TierLimitsChanged','Tier',@tier;
SELECT name,maxSingleTransfer,dailyTransferLimit FROM dbo.kyc_tiers WHERE tierId=@tier;
ROLLBACK;
GO

-- Q-C09 Change an active customer's tier with a recorded reason.
-- Used by: Change customer tier
-- Params: Customer, tier and reason
-- Returns: Customer and updated tier
DECLARE @customer INT=1,@tier TINYINT=3,@reason NVARCHAR(500)=N'Fictional annual customer review.';
BEGIN TRANSACTION;
UPDATE dbo.customers SET tierId=@tier WHERE customerId=@customer AND status='Active'
AND (riskLevel<>'High' OR @tier=1) AND LEN(TRIM(@reason)) BETWEEN 10 AND 500;
IF @@ROWCOUNT=1
BEGIN
    DECLARE @details NVARCHAR(MAX)=(SELECT @reason AS reason,@tier AS tier FOR JSON PATH,WITHOUT_ARRAY_WRAPPER);
    EXEC dbo.usp_WriteAudit 1,'CustomerTierChanged','Customer',@customer,'Success',@details;
END;
SELECT c.fullName,t.name AS tier FROM dbo.customers c JOIN dbo.kyc_tiers t ON t.tierId=c.tierId WHERE c.customerId=@customer;
ROLLBACK;
GO

-- Q-C10 Synthetic funding example. Roll back the transfer, balance snapshots, ledger and request record together.
-- Used by: Record deposit
-- Params: Operator, funding account, destination, amount and description
-- Returns: Deposit reference
DECLARE @actor INT=2,@dest INT=2,@source INT=1,@amount DECIMAL(18,2)=250,@description NVARCHAR(140)=N'Salary (synthetic)',
    @key UNIQUEIDENTIFIER=NEWID(),@now DATETIME2(3)=SYSUTCDATETIME(),@transfer BIGINT,@reference VARCHAR(20);
DECLARE @hash BINARY(32)=HASHBYTES('SHA2_256',CONCAT('Deposit|',@dest,'|',@amount,'|',@description));
BEGIN TRANSACTION;
IF EXISTS(SELECT 1 FROM dbo.idempotency_records WITH(UPDLOCK,HOLDLOCK) WHERE userId=@actor AND idempotencyKey=@key)
BEGIN
    IF NOT EXISTS(SELECT 1 FROM dbo.idempotency_records WHERE userId=@actor AND idempotencyKey=@key AND requestHash=@hash)
        THROW 51200,'Request key already used for a different deposit.',1;
    SELECT t.referenceNo FROM dbo.idempotency_records r JOIN dbo.transfers t ON r.transferId=t.transferId
    WHERE r.userId=@actor AND r.idempotencyKey=@key;
END
ELSE
BEGIN
    IF NOT EXISTS(SELECT 1 FROM dbo.accounts WITH(UPDLOCK,HOLDLOCK) WHERE accountId=@source AND isInternal=1)
        THROW 51201,'Missing funding account.',1;
    IF NOT EXISTS(SELECT 1 FROM dbo.accounts a WITH(UPDLOCK,HOLDLOCK) LEFT JOIN dbo.wallet_accounts w ON w.accountId=a.accountId
        WHERE a.accountId=@dest AND a.isInternal=0 AND a.status='Active' AND (w.maxBalance IS NULL OR a.balance+@amount<=w.maxBalance))
        THROW 51202,'Destination cannot receive this deposit.',1;
    DECLARE @sequence INT=(SELECT ISNULL(MAX(TRY_CONVERT(INT,RIGHT(referenceNo,6))),0)+1 FROM dbo.transfers WITH(UPDLOCK,HOLDLOCK)
        WHERE referenceNo LIKE CONCAT('TRX-',CONVERT(CHAR(8),@now,112),'-%'));
    SET @reference=CONCAT('TRX-',CONVERT(CHAR(8),@now,112),'-',RIGHT('000000'+CONVERT(VARCHAR(10),@sequence),6));
    INSERT dbo.transfers(referenceNo,transferType,sourceAccountId,destinationAccountId,amount,description,status,initiatedBy,completedAt)
    VALUES(@reference,'Deposit',@source,@dest,@amount,@description,'Completed',@actor,@now);
    SET @transfer=SCOPE_IDENTITY();
    UPDATE dbo.accounts SET balance=balance+IIF(accountId=@source,-@amount,@amount) WHERE accountId IN(@source,@dest);
    INSERT dbo.ledger_entries(transferId,accountId,entryType,amount,balanceAfter)
    SELECT @transfer,accountId,IIF(accountId=@source,'Debit','Credit'),@amount,balance FROM dbo.accounts WHERE accountId IN(@source,@dest);
    INSERT dbo.idempotency_records(userId,idempotencyKey,operationType,requestHash,resultStatus,resultCode,transferId,createdAt)
    VALUES(@actor,@key,'Deposit',@hash,'Completed','OK',@transfer,@now);
    EXEC dbo.usp_WriteAudit @actor,'DepositRecorded','Transfer',@transfer;
    SELECT @reference AS depositReference;
END;
ROLLBACK;
GO

GO

-- ===== sql/queries/40_transfers_queries.sql =====
-- =====================================================================
-- sql/queries/40_transfers_queries.sql   (Mohammed, issue #38)
-- Q-T01..Q-T12: send money, validation, idempotency, locking, double entry,
-- history, receipt, reversal, demo data counts (FR-15..FR-21, FR-30)
-- Sample values follow the seed contract (#1): customer k = user k+8, checking account k+1.
-- Every write is wrapped in BEGIN TRAN ... ROLLBACK.
-- =====================================================================
USE Transactra;
GO
-- Q-T01  My active accounts with available balance ("From" list)     (FR-15)
DECLARE @UserId INT = 9;
SELECT a.accountId, a.accountNumber, a.accountType, a.balance,
       a.balance + ISNULL(ch.overdraftLimit, 0) AS available, c.fullName
FROM dbo.accounts a JOIN dbo.customers c ON c.customerId = a.customerId
LEFT JOIN dbo.checking_accounts ch ON ch.accountId = a.accountId
WHERE c.userId = @UserId AND a.status = 'Active'
ORDER BY a.accountType, a.accountNumber;
GO
-- Q-T02  Look up the recipient by account number, masked name         (FR-15, NFR-07)
DECLARE @Number CHAR(12) = '100000000012';
SELECT a.accountNumber, a.accountType, a.status, dbo.fn_MaskName(c.fullName) AS recipient
FROM dbo.accounts a JOIN dbo.customers c ON c.customerId = a.customerId
WHERE a.accountNumber = @Number;
GO
-- Q-T03  Validation data in one row                                   (FR-16)
DECLARE @From INT = 2, @To INT = 20;
SELECT fa.status AS fromStatus, fa.balance, ISNULL(ch.overdraftLimit, 0) AS overdraft, ta.status AS toStatus,
       t.name AS tier, t.maxSingleTransfer, t.dailyTransferLimit,
       (SELECT ISNULL(SUM(amount), 0) FROM dbo.transfers WHERE sourceAccountId = @From AND status = 'Completed'
          AND requestedAt >= CAST(SYSDATETIME() AS DATE)) AS sentToday,
       (SELECT COUNT(*) FROM dbo.transfers WHERE sourceAccountId = @From AND status = 'Completed'
          AND requestedAt >= DATEFROMPARTS(YEAR(SYSDATETIME()), MONTH(SYSDATETIME()), 1)) AS withdrawalsThisMonth,
       w.maxBalance AS recipientWalletMax
FROM dbo.accounts fa JOIN dbo.customers c ON c.customerId = fa.customerId JOIN dbo.kyc_tiers t ON t.tierId = c.tierId
LEFT JOIN dbo.checking_accounts ch ON ch.accountId = fa.accountId
JOIN dbo.accounts ta ON ta.accountId = @To LEFT JOIN dbo.wallet_accounts w ON w.accountId = ta.accountId
WHERE fa.accountId = @From;
GO
-- Q-T04  Idempotency check: has this user already used this key?     (FR-19)
DECLARE @UserId INT = 10;
DECLARE @Key UNIQUEIDENTIFIER = (SELECT TOP 1 idempotencyKey FROM dbo.idempotency_records WHERE userId = @UserId ORDER BY createdAt);
SELECT i.resultStatus, i.resultCode, t.referenceNo, i.createdAt, i.expiresAt
FROM dbo.idempotency_records i LEFT JOIN dbo.transfers t ON t.transferId = i.transferId
WHERE i.userId = @UserId AND i.idempotencyKey = @Key;
GO
-- Q-T05  Lock both accounts in accountId order                        (FR-17, NFR-03)
DECLARE @A INT = 20, @B INT = 2;
BEGIN TRAN;
    SELECT accountId, accountNumber, balance FROM dbo.accounts WITH (UPDLOCK, ROWLOCK)
    WHERE accountId IN (@A, @B) ORDER BY accountId;
ROLLBACK;
GO
-- Q-T06  Completed transfer: transfer + 2 balances + Debit/Credit + idempotency   (FR-17, FR-18, FR-19)
DECLARE @UserId INT = 9, @From INT = 2, @To INT = 20, @Amount DECIMAL(18,2) = 250.00;
BEGIN TRAN;
    INSERT dbo.transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description, status, initiatedBy, completedAt)
    VALUES ('TRX-QUERY-DEMO-01', 'Internal', @From, @To, @Amount, N'Query file demo', 'Completed', @UserId, SYSDATETIME());
    DECLARE @Id BIGINT = SCOPE_IDENTITY();
    UPDATE dbo.accounts SET balance = balance - @Amount WHERE accountId = @From;
    UPDATE dbo.accounts SET balance = balance + @Amount WHERE accountId = @To;
    INSERT dbo.ledger_entries(transferId, accountId, entryType, amount, balanceAfter)
    SELECT @Id, @From, 'Debit', @Amount, balance FROM dbo.accounts WHERE accountId = @From
    UNION ALL SELECT @Id, @To, 'Credit', @Amount, balance FROM dbo.accounts WHERE accountId = @To;
    INSERT dbo.idempotency_records(userId, idempotencyKey, operationType, requestHash, resultStatus, resultCode, transferId)
    VALUES (@UserId, NEWID(), 'Internal', HASHBYTES('SHA2_256', N'demo'), 'Completed', 'OK', @Id);
    -- debit = credit for this transfer
    SELECT t.referenceNo, SUM(IIF(le.entryType = 'Debit', le.amount, 0)) AS debit, SUM(IIF(le.entryType = 'Credit', le.amount, 0)) AS credit
    FROM dbo.transfers t JOIN dbo.ledger_entries le ON le.transferId = t.transferId WHERE t.transferId = @Id GROUP BY t.referenceNo;
ROLLBACK;
GO
-- Q-T07  Rejected transfer: stored with a code, no ledger rows       (FR-16)
DECLARE @UserId INT = 34, @From INT = 27, @To INT = 2;     -- customer 26 is Tier 1 (5,000 single limit)
BEGIN TRAN;
    INSERT dbo.transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description, status, rejectionCode, initiatedBy)
    VALUES ('TRX-QUERY-DEMO-02', 'Internal', @From, @To, 7000.00, N'Above Tier 1 single limit', 'Rejected', 'LIMIT_SINGLE_EXCEEDED', @UserId);
    SELECT t.referenceNo, t.status, t.rejectionCode, t.completedAt,
           (SELECT COUNT(*) FROM dbo.ledger_entries le WHERE le.transferId = t.transferId) AS ledgerRows
    FROM dbo.transfers t WHERE t.referenceNo = 'TRX-QUERY-DEMO-02';
ROLLBACK;
GO
-- Q-T08  History of one account (masked counterparty, signed amount, balance after)   (FR-21)
DECLARE @AccountId INT = 12, @FromDate DATE = '2026-11-01', @ToDate DATE = '2026-12-31';
SELECT le.postedAt, t.referenceNo, ISNULL(t.description, t.transferType) AS description,
       ISNULL(dbo.fn_MaskName(oc.fullName), N'Transactra Bank') AS counterparty,
       IIF(le.entryType = 'Debit', -le.amount, le.amount) AS signedAmount, le.balanceAfter, t.status
FROM dbo.ledger_entries le
JOIN dbo.transfers t ON t.transferId = le.transferId
JOIN dbo.accounts oa ON oa.accountId = IIF(le.entryType = 'Debit', t.destinationAccountId, t.sourceAccountId)
LEFT JOIN dbo.customers oc ON oc.customerId = oa.customerId
WHERE le.accountId = @AccountId AND le.postedAt >= @FromDate AND le.postedAt < DATEADD(DAY, 1, @ToDate)
ORDER BY le.postedAt DESC;
GO
-- Q-T09  Receipt by reference, only if the user owns one of the two accounts   (FR-21, NFR-06)
DECLARE @UserId INT = 11, @Ref VARCHAR(20) = 'TRX-SEED-FANIN-1';
SELECT t.referenceNo, t.transferType, t.status, t.amount, t.requestedAt, t.completedAt,
       ISNULL(sc.fullName, N'Transactra Bank') AS fromName, sa.accountNumber AS fromAccount,
       ISNULL(dbo.fn_MaskName(dc.fullName), N'Transactra Bank') AS toName, da.accountNumber AS toAccount
FROM dbo.transfers t
JOIN dbo.accounts sa ON sa.accountId = t.sourceAccountId LEFT JOIN dbo.customers sc ON sc.customerId = sa.customerId
JOIN dbo.accounts da ON da.accountId = t.destinationAccountId LEFT JOIN dbo.customers dc ON dc.customerId = da.customerId
WHERE t.referenceNo = @Ref AND (sc.userId = @UserId OR dc.userId = @UserId);
GO
-- Q-T10  Reversible transfers (Completed, not reversed yet)          (FR-20)
SELECT TOP 20 t.referenceNo, t.completedAt, sc.fullName AS sender, dc.fullName AS recipient, t.amount
FROM dbo.transfers t
JOIN dbo.accounts sa ON sa.accountId = t.sourceAccountId JOIN dbo.customers sc ON sc.customerId = sa.customerId
JOIN dbo.accounts da ON da.accountId = t.destinationAccountId JOIN dbo.customers dc ON dc.customerId = da.customerId
WHERE t.status = 'Completed' AND t.transferType = 'Internal'
  AND NOT EXISTS (SELECT 1 FROM dbo.transfers r WHERE r.reversalOfId = t.transferId)
ORDER BY t.completedAt DESC;
GO
-- Q-T11  Reverse: new opposite Reversal transfer + original set to Reversed   (FR-20)
DECLARE @Ref VARCHAR(20) = 'TRX-SEED-ROUND-1';
BEGIN TRAN;
    DECLARE @Id BIGINT, @Src INT, @Dst INT, @Amt DECIMAL(18,2);
    SELECT @Id = transferId, @Src = sourceAccountId, @Dst = destinationAccountId, @Amt = amount FROM dbo.transfers WHERE referenceNo = @Ref;
    INSERT dbo.transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description, status, initiatedBy, reversalOfId, completedAt)
    VALUES ('REV-QUERY-DEMO-01', 'Reversal', @Dst, @Src, @Amt, N'Reversal demo in query file', 'Completed', 1, @Id, SYSDATETIME());
    DECLARE @NewId BIGINT = SCOPE_IDENTITY();
    UPDATE dbo.transfers SET status = 'Reversed' WHERE transferId = @Id;
    UPDATE dbo.accounts SET balance = balance - @Amt WHERE accountId = @Dst;
    UPDATE dbo.accounts SET balance = balance + @Amt WHERE accountId = @Src;
    INSERT dbo.ledger_entries(transferId, accountId, entryType, amount, balanceAfter)
    SELECT @NewId, @Dst, 'Debit', @Amt, balance FROM dbo.accounts WHERE accountId = @Dst
    UNION ALL SELECT @NewId, @Src, 'Credit', @Amt, balance FROM dbo.accounts WHERE accountId = @Src;
    SELECT referenceNo, transferType, status, amount, reversalOfId FROM dbo.transfers WHERE transferId IN (@Id, @NewId);
ROLLBACK;
GO
-- Q-T12  Row count of every table (demo data screen)                 (FR-30)
SELECT t.name AS tableName, SUM(p.rows) AS rowsCount
FROM sys.tables t JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
GROUP BY t.name ORDER BY t.name;
GO

GO

-- ===== sql/queries/50_compliance_queries.sql =====
-- =====================================================================
-- Transactra Phase 1 Query Catalog: Fraud & Compliance (Q-F01 to Q-F15)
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
-- Q-F01  Rules with number of alerts each                        (FR-22)
-- Used by : Fraud Rules screen (/FraudRules)
-- Params  : none
-- Returns : rule metadata and total alert count per rule
-- =====================================================================
SELECT r.ruleId,
       r.code,
       r.name,
       r.description,
       r.severity,
       r.windowMinutes,
       r.thresholdCount,
       r.thresholdAmount,
       r.isActive,
       COUNT(a.alertId) AS totalAlerts
FROM dbo.fraud_rules r
LEFT JOIN dbo.alerts a ON a.ruleId = r.ruleId
GROUP BY r.ruleId, r.code, r.name, r.description, r.severity,
         r.windowMinutes, r.thresholdCount, r.thresholdAmount, r.isActive
ORDER BY r.ruleId;
GO

-- =====================================================================
-- Q-F02  Edit a rule's threshold / window / active flag          (FR-22)
-- Used by : Fraud Rules screen (/FraudRules)
-- Params  : @ActorUserId, @RuleId, @Amount, @WindowMinutes, @Severity, @IsActive
-- Returns : updated rule row (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 1,
        @RuleId TINYINT = 1,
        @Amount DECIMAL(18,2) = 5500.00,
        @WindowMinutes INT = 60,
        @Severity VARCHAR(6) = 'Medium',
        @IsActive BIT = 1;

BEGIN TRANSACTION;
UPDATE dbo.fraud_rules
SET thresholdAmount = @Amount,
    windowMinutes = @WindowMinutes,
    severity = @Severity,
    isActive = @IsActive
WHERE ruleId = @RuleId;

IF @@ROWCOUNT = 1
BEGIN
    DECLARE @Settings NVARCHAR(MAX) = (
        SELECT @Amount AS thresholdAmount, @WindowMinutes AS windowMinutes,
               @Severity AS severity, @IsActive AS isActive
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );
    EXEC dbo.usp_WriteAudit @ActorUserId, 'FraudRuleChanged', 'FraudRule', @RuleId, 'Success', @Settings;
END;

SELECT code, name, severity, thresholdAmount, thresholdCount, windowMinutes, isActive
FROM dbo.fraud_rules WHERE ruleId = @RuleId;
ROLLBACK;
GO

-- =====================================================================
-- Q-F03  LARGE_TRANSFER check for one transfer                   (FR-23)
-- Used by : usp_EvaluateFraudRules
-- Params  : @TransferId
-- Returns : matching transfer details if amount >= active rule threshold
-- =====================================================================
DECLARE @TransferId BIGINT = (
    SELECT TOP(1) transferId FROM dbo.transfers
    WHERE referenceNo LIKE 'TRX-SEED-LARGE-%' ORDER BY transferId
);

SELECT t.referenceNo,
       src.accountNumber AS sourceAccount,
       dst.accountNumber AS destinationAccount,
       t.amount,
       r.thresholdAmount,
       t.completedAt,
       CASE WHEN t.amount >= r.thresholdAmount THEN 1 ELSE 0 END AS triggered
FROM dbo.transfers t
JOIN dbo.accounts src ON src.accountId = t.sourceAccountId
JOIN dbo.accounts dst ON dst.accountId = t.destinationAccountId
CROSS JOIN dbo.fraud_rules r
WHERE t.transferId = @TransferId
  AND r.code = 'LARGE_TRANSFER'
  AND r.isActive = 1
  AND t.transferType = 'Internal'
  AND t.status IN ('Completed', 'Reversed')
  AND t.amount >= r.thresholdAmount;
GO

-- =====================================================================
-- Q-F04  FAN_IN check: distinct senders to one account in window (FR-23)
-- Used by : usp_EvaluateFraudRules
-- Params  : @TransferId
-- Returns : recipient account, sender count, and threshold if triggered
-- =====================================================================
DECLARE @TransferId BIGINT = (
    SELECT TOP(1) transferId FROM dbo.transfers
    WHERE referenceNo = 'TRX-SEED-FANIN-5' ORDER BY transferId
);

SELECT t.referenceNo,
       dst.accountNumber AS destinationAccount,
       t.completedAt AS windowEnd,
       DATEADD(minute, -r.windowMinutes, t.completedAt) AS windowStart,
       activity.distinctSenders,
       r.thresholdCount
FROM dbo.transfers t
JOIN dbo.accounts dst ON dst.accountId = t.destinationAccountId
CROSS JOIN dbo.fraud_rules r
CROSS APPLY (
    SELECT COUNT(DISTINCT x.sourceAccountId) AS distinctSenders
    FROM dbo.transfers x
    WHERE x.destinationAccountId = t.destinationAccountId
      AND x.transferType = 'Internal'
      AND x.status IN ('Completed', 'Reversed')
      AND x.requestedAt >= DATEADD(minute, -r.windowMinutes, t.requestedAt)
      AND x.requestedAt <= t.requestedAt
) activity
WHERE t.transferId = @TransferId
  AND r.code = 'FAN_IN'
  AND r.isActive = 1
  AND t.transferType = 'Internal'
  AND t.status IN ('Completed', 'Reversed')
  AND activity.distinctSenders >= r.thresholdCount;
GO

-- =====================================================================
-- Q-F05  VELOCITY check: outgoing transfers in window            (FR-23)
-- Used by : usp_EvaluateFraudRules
-- Params  : @TransferId
-- Returns : source account, outgoing count, and threshold if triggered
-- =====================================================================
DECLARE @TransferId BIGINT = (
    SELECT TOP(1) transferId FROM dbo.transfers
    WHERE referenceNo = 'TRX-SEED-VEL-5' ORDER BY transferId
);

SELECT t.referenceNo,
       src.accountNumber AS sourceAccount,
       t.completedAt AS windowEnd,
       DATEADD(minute, -r.windowMinutes, t.completedAt) AS windowStart,
       activity.outgoingCount,
       r.thresholdCount
FROM dbo.transfers t
JOIN dbo.accounts src ON src.accountId = t.sourceAccountId
CROSS JOIN dbo.fraud_rules r
CROSS APPLY (
    SELECT COUNT(*) AS outgoingCount
    FROM dbo.transfers x
    WHERE x.sourceAccountId = t.sourceAccountId
      AND x.transferType = 'Internal'
      AND x.status IN ('Completed', 'Reversed')
      AND x.requestedAt >= DATEADD(minute, -r.windowMinutes, t.requestedAt)
      AND x.requestedAt <= t.requestedAt
) activity
WHERE t.transferId = @TransferId
  AND r.code = 'VELOCITY'
  AND r.isActive = 1
  AND t.transferType = 'Internal'
  AND t.status IN ('Completed', 'Reversed')
  AND activity.outgoingCount >= r.thresholdCount;
GO

-- =====================================================================
-- Q-F06  Insert alert + alert_transfers, suppressing open dupes  (FR-23)
-- Used by : usp_EvaluateFraudRules
-- Params  : @TransferId
-- Returns : created alert and linked transfer reference (rolled back)
-- =====================================================================
DECLARE @TransferId BIGINT = (
    SELECT TOP(1) transferId FROM dbo.transfers
    WHERE referenceNo = 'TRX-SEED-LARGE-6' ORDER BY transferId
);

BEGIN TRANSACTION;
DECLARE @AccountId INT, @When DATETIME2(0), @RuleId TINYINT, @Severity VARCHAR(6),
        @WindowMinutes INT, @WindowStart DATETIME2(0), @InsertedAlertId INT;

SELECT @AccountId = t.sourceAccountId,
       @When = CAST(t.requestedAt AS DATETIME2(0)),
       @RuleId = r.ruleId,
       @Severity = r.severity,
       @WindowMinutes = r.windowMinutes,
       @WindowStart = DATEADD(minute, -r.windowMinutes, CAST(t.requestedAt AS DATETIME2(0)))
FROM dbo.transfers t
CROSS JOIN dbo.fraud_rules r
WHERE t.transferId = @TransferId
  AND r.code = 'LARGE_TRANSFER'
  AND r.isActive = 1
  AND t.transferType = 'Internal'
  AND t.status = 'Completed'
  AND t.amount >= r.thresholdAmount;

IF @RuleId IS NOT NULL
   AND NOT EXISTS (
       SELECT 1 FROM dbo.alerts a WITH (UPDLOCK, HOLDLOCK)
       WHERE a.ruleId = @RuleId
         AND a.accountId = @AccountId
         AND a.status IN ('New', 'UnderReview')
         AND a.windowEnd >= @WindowStart
         AND a.windowStart <= @When
   )
BEGIN
    INSERT dbo.alerts(ruleId, accountId, severity, status, summary, windowStart, windowEnd)
    VALUES (@RuleId, @AccountId, @Severity, 'New',
            N'Query example: outgoing transfer meets LARGE_TRANSFER threshold.',
            @WindowStart, @When);
    SET @InsertedAlertId = SCOPE_IDENTITY();
    INSERT dbo.alert_transfers(alertId, transferId) VALUES (@InsertedAlertId, @TransferId);
    EXEC dbo.usp_WriteAudit NULL, 'AlertCreated', 'Alert', @InsertedAlertId, 'Success',
         N'{"source":"Q-F06"}';
END;

SELECT COALESCE(r.name, N'Suppressed duplicate') AS result,
       ac.accountNumber,
       t.referenceNo,
       a.status
FROM (SELECT 1 AS dummy) d
LEFT JOIN dbo.alerts a ON a.alertId = @InsertedAlertId
LEFT JOIN dbo.fraud_rules r ON r.ruleId = a.ruleId
LEFT JOIN dbo.accounts ac ON ac.accountId = a.accountId
LEFT JOIN dbo.transfers t ON t.transferId = @TransferId;
ROLLBACK;
GO

-- =====================================================================
-- Q-F07  Alert queue (New / UnderReview), newest & severe first  (FR-24)
-- Used by : Alert Queue screen (/Alerts)
-- Params  : @Severity, @RuleId, @Status
-- Returns : alertId, severity, ruleName, maskedCustomer, accountNumber, status
-- =====================================================================
DECLARE @Severity VARCHAR(6) = NULL,
        @RuleId TINYINT = NULL,
        @Status VARCHAR(11) = NULL;

SELECT a.alertId,
       a.severity,
       r.name AS ruleName,
       a.summary,
       ac.accountNumber,
       dbo.fn_MaskName(c.fullName) AS maskedCustomer,
       a.createdAt,
       a.status,
       cc.caseNumber
FROM dbo.alerts a
JOIN dbo.fraud_rules r ON r.ruleId = a.ruleId
JOIN dbo.accounts ac ON ac.accountId = a.accountId
LEFT JOIN dbo.customers c ON c.customerId = ac.customerId
LEFT JOIN dbo.compliance_cases cc ON cc.caseId = a.caseId
WHERE (@Severity IS NULL OR a.severity = @Severity)
  AND (@RuleId IS NULL OR a.ruleId = @RuleId)
  AND ((@Status IS NULL AND a.status IN ('New', 'UnderReview')) OR a.status = @Status)
ORDER BY a.createdAt DESC,
         CASE a.severity WHEN 'High' THEN 1 WHEN 'Medium' THEN 2 ELSE 3 END,
         a.alertId DESC;
GO

-- =====================================================================
-- Q-F08  One alert with its linked transfers                     (FR-24)
-- Used by : Alert Detail screen (/Alerts/Details)
-- Params  : @AlertId
-- Returns : result set 1 = alert header; result set 2 = linked transfers
-- =====================================================================
DECLARE @AlertId INT = (
    SELECT TOP(1) a.alertId
    FROM dbo.alerts a
    JOIN dbo.alert_transfers x ON x.alertId = a.alertId
    ORDER BY a.alertId
);

SELECT a.alertId, r.name AS ruleName, r.description, a.severity, a.status,
       a.summary, ac.accountNumber, dbo.fn_MaskName(c.fullName) AS maskedCustomer,
       a.windowStart, a.windowEnd, a.createdAt, cc.caseNumber
FROM dbo.alerts a
JOIN dbo.fraud_rules r ON r.ruleId = a.ruleId
JOIN dbo.accounts ac ON ac.accountId = a.accountId
LEFT JOIN dbo.customers c ON c.customerId = ac.customerId
LEFT JOIN dbo.compliance_cases cc ON cc.caseId = a.caseId
WHERE a.alertId = @AlertId;

SELECT t.referenceNo, t.completedAt,
       src.accountNumber AS sourceAccount,
       dst.accountNumber AS destinationAccount,
       t.amount, t.status
FROM dbo.alert_transfers x
JOIN dbo.transfers t ON t.transferId = x.transferId
JOIN dbo.accounts src ON src.accountId = t.sourceAccountId
JOIN dbo.accounts dst ON dst.accountId = t.destinationAccountId
WHERE x.alertId = @AlertId
ORDER BY t.completedAt, t.transferId;
GO

-- =====================================================================
-- Q-F09  Close an alert (FalsePositive / Suspicious) with reason (FR-24)
-- Used by : usp_DismissAlert
-- Params  : @ActorUserId, @AlertId, @Disposition, @Reason
-- Returns : updated alert status and disposition (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 5,
        @AlertId INT = (SELECT MIN(alertId) FROM dbo.alerts WHERE status <> 'Closed'),
        @Disposition VARCHAR(13) = 'FalsePositive',
        @Reason NVARCHAR(500) = N'Fictional activity reviewed and explained.';

BEGIN TRANSACTION;
UPDATE dbo.alerts
SET status = 'Closed',
    disposition = @Disposition,
    closedBy = @ActorUserId,
    closedAt = SYSUTCDATETIME()
WHERE alertId = @AlertId
  AND status <> 'Closed'
  AND @Disposition IN ('FalsePositive', 'Suspicious')
  AND LEN(TRIM(@Reason)) BETWEEN 10 AND 500;

IF @@ROWCOUNT = 1
BEGIN
    DECLARE @Details NVARCHAR(MAX) = (
        SELECT @Disposition AS disposition, @Reason AS reason
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
    );
    EXEC dbo.usp_WriteAudit @ActorUserId, 'AlertClosed', 'Alert', @AlertId, 'Success', @Details;
END;

SELECT a.alertId, r.name AS ruleName, a.status, a.disposition, u.displayName AS closedBy, a.closedAt
FROM dbo.alerts a
JOIN dbo.fraud_rules r ON r.ruleId = a.ruleId
LEFT JOIN dbo.users u ON u.userId = a.closedBy
WHERE a.alertId = @AlertId;
ROLLBACK;
GO

-- =====================================================================
-- Q-F10  Case list with analyst name and days open               (FR-25)
-- Used by : Cases List screen (/Cases)
-- Params  : none
-- Returns : caseNumber, title, status, priority, analyst, alerts, daysOpen
-- =====================================================================
SELECT c.caseNumber,
       c.title,
       c.status,
       c.priority,
       COALESCE(u.displayName, N'Unassigned') AS analyst,
       COUNT(a.alertId) AS linkedAlerts,
       DATEDIFF(day, c.openedAt, COALESCE(c.closedAt, SYSUTCDATETIME())) AS daysOpen
FROM dbo.compliance_cases c
LEFT JOIN dbo.users u ON u.userId = c.assignedTo
LEFT JOIN dbo.alerts a ON a.caseId = c.caseId
GROUP BY c.caseNumber, c.title, c.status, c.priority, u.displayName, c.openedAt, c.closedAt
ORDER BY CASE WHEN c.status IN ('Cleared', 'Closed') THEN 1 ELSE 0 END,
         c.openedAt DESC,
         c.caseNumber;
GO

-- =====================================================================
-- Q-F11  Open a case from an alert and link them atomically      (FR-25)
-- Used by : usp_CreateCase
-- Params  : @ActorUserId, @AlertId, @CaseNumber
-- Returns : created case number and linked alert status (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 5,
        @AlertId INT = (SELECT TOP(1) alertId FROM dbo.alerts WHERE caseId IS NULL AND status = 'New' ORDER BY alertId),
        @CaseNumber VARCHAR(15) = 'CASE-2099-9999';

BEGIN TRANSACTION;
IF @AlertId IS NOT NULL
BEGIN
    INSERT dbo.compliance_cases(caseNumber, title, status, priority, assignedTo, openedBy)
    SELECT @CaseNumber, N'Review fictional flagged transfers', 'Open', severity, @ActorUserId, @ActorUserId
    FROM dbo.alerts WHERE alertId = @AlertId;

    DECLARE @NewCaseId INT = SCOPE_IDENTITY();
    UPDATE dbo.alerts SET caseId = @NewCaseId, status = 'UnderReview' WHERE alertId = @AlertId;
    INSERT dbo.case_notes(caseId, writtenBy, actionType, noteText)
    VALUES (@NewCaseId, @ActorUserId, 'AlertLinked', N'Linked the originating alert.');
    DECLARE @CaseJson NVARCHAR(MAX) = CONCAT(N'{"alertId":', @AlertId, N'}');
    EXEC dbo.usp_WriteAudit @ActorUserId, 'CaseOpened', 'Case', @CaseNumber, 'Success', @CaseJson;

    SELECT c.caseNumber, c.status, c.priority, u.displayName AS analyst, a.status AS alertStatus
    FROM dbo.compliance_cases c
    JOIN dbo.users u ON u.userId = c.assignedTo
    JOIN dbo.alerts a ON a.caseId = c.caseId
    WHERE c.caseId = @NewCaseId;
END;
ROLLBACK;
GO

-- =====================================================================
-- Q-F12  Case header + notes + linked alerts                     (FR-25)
-- Used by : Case Detail screen (/Cases/Details)
-- Params  : @CaseId
-- Returns : 3 result sets (header, append-only notes, linked alerts)
-- =====================================================================
DECLARE @CaseId INT = (SELECT MIN(caseId) FROM dbo.compliance_cases);

SELECT c.caseNumber, c.title, c.status, c.priority,
       COALESCE(u.displayName, N'Unassigned') AS analyst,
       opener.displayName AS openedBy, c.openedAt, c.closedAt, c.resolution
FROM dbo.compliance_cases c
LEFT JOIN dbo.users u ON u.userId = c.assignedTo
JOIN dbo.users opener ON opener.userId = c.openedBy
WHERE c.caseId = @CaseId;

SELECT n.actionType, n.noteText, n.createdAt, COALESCE(u.displayName, N'System') AS writtenBy
FROM dbo.case_notes n
LEFT JOIN dbo.users u ON u.userId = n.writtenBy
WHERE n.caseId = @CaseId
ORDER BY n.createdAt, n.noteId;

SELECT a.alertId, r.name AS ruleName, a.status, a.severity, a.summary,
       ac.accountNumber, ac.status AS accountStatus
FROM dbo.alerts a
JOIN dbo.fraud_rules r ON r.ruleId = a.ruleId
JOIN dbo.accounts ac ON ac.accountId = a.accountId
WHERE a.caseId = @CaseId;
GO

-- =====================================================================
-- Q-F13  Add an append-only case note                            (FR-25)
-- Used by : usp_AddCaseNote
-- Params  : @ActorUserId, @CaseId, @NoteText
-- Returns : inserted note row (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 5,
        @CaseId INT = (SELECT MIN(caseId) FROM dbo.compliance_cases),
        @NoteText NVARCHAR(1000) = N'Reviewed the fictional transaction evidence.';

BEGIN TRANSACTION;
INSERT dbo.case_notes(caseId, writtenBy, actionType, noteText)
VALUES (@CaseId, @ActorUserId, 'Note', @NoteText);

DECLARE @NoteId INT = SCOPE_IDENTITY();
EXEC dbo.usp_WriteAudit @ActorUserId, 'CaseNoteAdded', 'Case', @CaseId, 'Success', NULL;

SELECT c.caseNumber, n.actionType, n.noteText, u.displayName AS writtenBy, n.createdAt
FROM dbo.case_notes n
JOIN dbo.compliance_cases c ON c.caseId = n.caseId
LEFT JOIN dbo.users u ON u.userId = n.writtenBy
WHERE n.noteId = @NoteId;
ROLLBACK;
GO

-- =====================================================================
-- Q-F14  Close a case with resolution and close linked alerts    (FR-25)
-- Used by : usp_UpdateCase
-- Params  : @ActorUserId, @CaseId, @Resolution
-- Returns : closed case and linked alert statuses (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 5,
        @CaseId INT = (SELECT MIN(caseId) FROM dbo.compliance_cases WHERE status NOT IN ('Cleared', 'Closed')),
        @Resolution NVARCHAR(1000) = N'Fictional transfer patterns were confirmed and evidence was reviewed.';

BEGIN TRANSACTION;
UPDATE dbo.compliance_cases
SET status = 'Closed',
    closedAt = SYSUTCDATETIME(),
    resolution = @Resolution
WHERE caseId = @CaseId
  AND status NOT IN ('Cleared', 'Closed')
  AND LEN(TRIM(@Resolution)) >= 20;

IF @@ROWCOUNT = 1
BEGIN
    UPDATE dbo.alerts
    SET status = 'Closed', disposition = 'Suspicious',
        closedAt = SYSUTCDATETIME(), closedBy = @ActorUserId
    WHERE caseId = @CaseId AND status <> 'Closed';

    INSERT dbo.case_notes(caseId, writtenBy, actionType, noteText)
    VALUES (@CaseId, @ActorUserId, 'StatusChange', @Resolution);

    EXEC dbo.usp_WriteAudit @ActorUserId, 'CaseClosed', 'Case', @CaseId, 'Success', NULL;
END;

SELECT c.caseNumber, c.status AS caseStatus, a.alertId, a.status AS alertStatus, a.disposition
FROM dbo.compliance_cases c
LEFT JOIN dbo.alerts a ON a.caseId = c.caseId
WHERE c.caseId = @CaseId;
ROLLBACK;
GO

-- =====================================================================
-- Q-F15  Freeze linked account + append AccountFrozen note       (FR-25, FR-11)
-- Used by : usp_FreezeCaseAccount
-- Params  : @ActorUserId, @CaseId, @AccountId
-- Returns : frozen account number, status, and timeline note (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 5,
        @CaseId INT,
        @AccountId INT,
        @AccountNumber CHAR(12);

BEGIN TRANSACTION;
SELECT TOP(1) @CaseId = c.caseId, @AccountId = ac.accountId, @AccountNumber = ac.accountNumber
FROM dbo.compliance_cases c WITH (UPDLOCK, HOLDLOCK)
JOIN dbo.alerts a ON a.caseId = c.caseId
JOIN dbo.accounts ac WITH (UPDLOCK, HOLDLOCK) ON ac.accountId = a.accountId
WHERE c.assignedTo = @ActorUserId
  AND c.status NOT IN ('Cleared', 'Closed')
  AND ac.status = 'Active'
  AND ac.isInternal = 0
ORDER BY c.caseId, a.alertId;

UPDATE dbo.accounts SET status = 'Frozen'
WHERE accountId = @AccountId AND status = 'Active' AND isInternal = 0;

IF @@ROWCOUNT = 1
BEGIN
    INSERT dbo.case_notes(caseId, writtenBy, actionType, noteText)
    VALUES (@CaseId, @ActorUserId, 'AccountFrozen',
            CONCAT(N'Froze account ', @AccountNumber, N' pending review of fictional activity.'));
    DECLARE @FreezeJson NVARCHAR(MAX) = CONCAT(N'{"accountNumber":"', @AccountNumber, N'"}');
    EXEC dbo.usp_WriteAudit @ActorUserId, 'AccountFrozen', 'Case', @CaseId, 'Success', @FreezeJson;
END;

SELECT c.caseNumber, ac.accountNumber, ac.status AS accountStatus, n.actionType, n.noteText
FROM dbo.compliance_cases c
JOIN dbo.accounts ac ON ac.accountId = @AccountId
JOIN dbo.case_notes n ON n.caseId = c.caseId AND n.actionType = 'AccountFrozen'
WHERE c.caseId = @CaseId;
ROLLBACK;
GO

GO

-- ===== sql/queries/60_reporting_queries.sql =====
-- =====================================================================
-- Transactra Phase 1 Query Catalog: Reporting, Audit, Recon, History
-- Queries: Q-R01 to Q-R17
-- Every block is self-contained: select a single block and press F5.
-- Reconciliation checks Q-R11..Q-R13 return 0 rows on clean seed data.
-- All write examples wrap changes in BEGIN TRANSACTION ... ROLLBACK.
-- =====================================================================
USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET NOCOUNT ON;
GO

-- =====================================================================
-- Q-R01  Audit search by actor, action, entity, date range       (FR-26)
-- Used by : Audit History screen (/Audit)
-- Params  : @ActorUserId, @ByUserId, @EntityType, @ActionType, @Outcome, @From, @To
-- Returns : occurredAt, actorName, actionType, entityType, entityId, outcome, details
-- Note    : Administrator sees all events; ComplianceAnalyst sees Case only.
-- =====================================================================
DECLARE @ActorUserId INT = 1,
        @ByUserId INT = NULL,
        @EntityType VARCHAR(30) = NULL,
        @ActionType VARCHAR(40) = NULL,
        @Outcome VARCHAR(7) = NULL,
        @From DATE = DATEADD(day, -30, CONVERT(date, SYSUTCDATETIME())),
        @To DATE = CONVERT(date, SYSUTCDATETIME());

SELECT l.occurredAt,
       COALESCE(u.displayName, N'System') AS actor,
       l.actionType,
       l.entityType,
       l.entityId,
       l.outcome,
       l.details
FROM dbo.audit_logs l
LEFT JOIN dbo.users u ON u.userId = l.performedBy
WHERE l.occurredAt >= @From
  AND l.occurredAt < DATEADD(day, 1, @To)
  AND EXISTS (
      SELECT 1 FROM dbo.users caller
      JOIN dbo.user_roles r ON r.userId = caller.userId
      WHERE caller.userId = @ActorUserId
        AND caller.status = 'Active'
        AND (r.roleId = 4 OR (r.roleId = 3 AND l.entityType = 'Case'))
  )
  AND (@ByUserId IS NULL OR l.performedBy = @ByUserId)
  AND (@EntityType IS NULL OR l.entityType = @EntityType)
  AND (@ActionType IS NULL OR l.actionType = @ActionType)
  AND (@Outcome IS NULL OR l.outcome = @Outcome)
ORDER BY l.occurredAt DESC, l.auditId DESC;
GO

-- =====================================================================
-- Q-R02  Write an audit row via usp_WriteAudit                   (FR-26)
-- Used by : All mutating stored procedures
-- Params  : @ActorUserId, @ActionType, @EntityType, @EntityId, @Outcome, @Details
-- Returns : inserted audit event (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 1;

BEGIN TRANSACTION;
EXEC dbo.usp_WriteAudit @ActorUserId, 'AuditQueryExample', 'Reconciliation', NULL, 'Success',
     N'{"source":"Q-R02"}';
SELECT TOP(1) occurredAt, actionType, entityType, outcome, details
FROM dbo.audit_logs ORDER BY auditId DESC;
ROLLBACK;
GO

-- =====================================================================
-- Q-R03  (a) Transfers per day: count and value                  (FR-27)
-- Used by : Reports -> Daily Transfer Volume (/Reports?report=a)
-- Params  : @From (inclusive), @To (inclusive)
-- Returns : day, transferCount, valueEGP (includes zero-volume dates)
-- =====================================================================
DECLARE @From DATE = DATEADD(day, -29, CONVERT(date, SYSUTCDATETIME())),
        @To DATE = CONVERT(date, SYSUTCDATETIME());

;WITH days AS (
    SELECT @From AS day
    UNION ALL
    SELECT DATEADD(day, 1, day) FROM days WHERE day < @To
)
SELECT d.day,
       COUNT(t.transferId) AS transfers,
       COALESCE(SUM(t.amount), CAST(0 AS DECIMAL(18,2))) AS valueEGP
FROM days d
LEFT JOIN dbo.transfers t
    ON t.completedAt >= d.day
   AND t.completedAt < DATEADD(day, 1, d.day)
   AND t.status IN ('Completed', 'Reversed')
GROUP BY d.day
ORDER BY d.day
OPTION (MAXRECURSION 366);
GO

-- =====================================================================
-- Q-R04  (b) Transfers by type & status + top 5 rejection codes  (FR-27)
-- Used by : Reports -> Transfer Status Summary (/Reports?report=b)
-- Params  : @From (inclusive), @To (inclusive)
-- Returns : RS1 = type/status totals; RS2 = top 5 rejection codes
-- =====================================================================
DECLARE @From DATE = DATEADD(day, -29, CONVERT(date, SYSUTCDATETIME())),
        @To DATE = CONVERT(date, SYSUTCDATETIME());

SELECT transferType, status, COUNT(*) AS transfers, SUM(amount) AS valueEGP
FROM dbo.transfers
WHERE requestedAt >= @From AND requestedAt < DATEADD(day, 1, @To)
GROUP BY transferType, status
ORDER BY transferType, status;

SELECT TOP(5) rejectionCode, COUNT(*) AS rejections
FROM dbo.transfers
WHERE status = 'Rejected'
  AND requestedAt >= @From AND requestedAt < DATEADD(day, 1, @To)
GROUP BY rejectionCode
ORDER BY rejections DESC, rejectionCode;
GO

-- =====================================================================
-- Q-R05  (c) Alerts by rule/status + alerts per 100 transfers    (FR-27)
-- Used by : Reports -> Alerts by Rule (/Reports?report=c)
-- Params  : @From (inclusive), @To (inclusive)
-- Returns : RS1 = rule/status counts; RS2 = alertsPer100Transfers
-- =====================================================================
DECLARE @From DATE = DATEADD(day, -29, CONVERT(date, SYSUTCDATETIME())),
        @To DATE = CONVERT(date, SYSUTCDATETIME());

SELECT r.name AS ruleName, a.status, COUNT(*) AS alerts
FROM dbo.alerts a
JOIN dbo.fraud_rules r ON r.ruleId = a.ruleId
WHERE a.createdAt >= @From AND a.createdAt < DATEADD(day, 1, @To)
GROUP BY r.name, a.status
ORDER BY r.name, a.status;

SELECT CAST(
           CAST(COUNT(*) AS DECIMAL(18,2)) * 100.0 /
           NULLIF((
               SELECT COUNT(*) FROM dbo.transfers
               WHERE transferType = 'Internal' AND status = 'Completed'
                 AND completedAt >= @From AND completedAt < DATEADD(day, 1, @To)
           ), 0)
       AS DECIMAL(9,2)) AS alertsPer100Transfers
FROM dbo.alerts
WHERE createdAt >= @From AND createdAt < DATEADD(day, 1, @To);
GO

-- =====================================================================
-- Q-R06  (d) Cases by status/analyst + avg days to resolve       (FR-27)
-- Used by : Reports -> Case Summary (/Reports?report=d)
-- Params  : @From (inclusive), @To (inclusive)
-- Returns : status, analyst, caseCount, avgDaysToResolve
-- =====================================================================
DECLARE @From DATE = DATEADD(day, -29, CONVERT(date, SYSUTCDATETIME())),
        @To DATE = CONVERT(date, SYSUTCDATETIME());

SELECT c.status,
       COALESCE(u.displayName, N'Unassigned') AS analyst,
       COUNT(*) AS cases,
       AVG(CASE WHEN c.closedAt IS NOT NULL
                THEN DATEDIFF(hour, c.openedAt, c.closedAt) / 24.0 END) AS avgDaysToResolve
FROM dbo.compliance_cases c
LEFT JOIN dbo.users u ON u.userId = c.assignedTo
WHERE c.openedAt >= @From AND c.openedAt < DATEADD(day, 1, @To)
GROUP BY c.status, u.displayName
ORDER BY c.status, analyst;
GO

-- =====================================================================
-- Q-R07  (e) Balances by account type (Customers vs Bank Funding)(FR-27)
-- Used by : Reports -> Balance Summary (/Reports?report=e)
-- Params  : none (point-in-time snapshot of live accounts)
-- Returns : accountType, ownerGroup, accountCount, balanceEGP
-- =====================================================================
SELECT accountType,
       IIF(isInternal = 1, N'Bank Funding', N'Customers') AS ownerGroup,
       COUNT(*) AS accounts,
       SUM(balance) AS balanceEGP
FROM dbo.accounts
GROUP BY accountType, isInternal
ORDER BY accountType, ownerGroup;
GO

-- =====================================================================
-- Q-R08  (f) Applications by status + avg hours to decision      (FR-27)
-- Used by : Reports -> Application Summary (/Reports?report=f)
-- Params  : @From (inclusive), @To (inclusive)
-- Returns : status, applicationCount, avgDecisionHours
-- =====================================================================
DECLARE @From DATE = DATEADD(day, -45, CONVERT(date, SYSUTCDATETIME())),
        @To DATE = CONVERT(date, SYSUTCDATETIME());

SELECT status,
       COUNT(*) AS applications,
       AVG(CASE WHEN decidedAt IS NOT NULL
                THEN DATEDIFF(minute, submittedAt, decidedAt) / 60.0 END) AS avgDecisionHours
FROM dbo.kyc_applications
WHERE submittedAt >= @From AND submittedAt < DATEADD(day, 1, @To)
GROUP BY status
ORDER BY status;
GO

-- =====================================================================
-- Q-R09  (g) Latest reconciliation run and its exception count     (FR-27)
-- Used by : Reports -> Latest Reconciliation (/Reports?report=g)
-- Params  : none
-- Returns : latest run summary with runBy displayName
-- =====================================================================
SELECT TOP(1)
       r.runId, r.startedAt, r.finishedAt, r.status,
       u.displayName AS runBy,
       r.accountsChecked, r.transfersChecked, r.exceptionsFound
FROM dbo.reconciliation_runs r
JOIN dbo.users u ON u.userId = r.runBy
ORDER BY r.startedAt DESC, r.runId DESC;
GO

-- =====================================================================
-- Q-R10  Dashboard tiles (single row of scalar subqueries)       (FR-27)
-- Used by : Reports Dashboard (/Reports/Dashboard)
-- Params  : @Today (UTC calendar date)
-- Returns : 6 KPI tiles in one row
-- =====================================================================
DECLARE @Today DATE = CONVERT(date, SYSUTCDATETIME());

SELECT (SELECT COUNT(*) FROM dbo.transfers
        WHERE completedAt >= @Today AND completedAt < DATEADD(day, 1, @Today)
          AND status IN ('Completed', 'Reversed')) AS transfersToday,
       (SELECT COALESCE(SUM(amount), CAST(0 AS DECIMAL(18,2))) FROM dbo.transfers
        WHERE completedAt >= @Today AND completedAt < DATEADD(day, 1, @Today)
          AND status IN ('Completed', 'Reversed')) AS valueToday,
       (SELECT COUNT(*) FROM dbo.kyc_applications
        WHERE status IN ('Submitted', 'UnderReview')) AS applicationsWaiting,
       (SELECT COUNT(*) FROM dbo.alerts WHERE status = 'New') AS newAlerts,
       (SELECT COUNT(*) FROM dbo.compliance_cases
        WHERE status NOT IN ('Cleared', 'Closed')) AS openCases,
       (SELECT TOP(1) status FROM dbo.reconciliation_runs
        ORDER BY startedAt DESC, runId DESC) AS lastReconciliation;
GO

-- =====================================================================
-- Q-R11  Recon: stored balance vs ledger net per account         (FR-28)
-- Used by : usp_RunReconciliation
-- Params  : none
-- Returns : mismatches only (0 rows expected on clean seed data!)
-- =====================================================================
SELECT a.accountNumber,
       COALESCE(l.ledgerBalance, CAST(0 AS DECIMAL(18,2))) AS ledgerBalance,
       a.balance AS storedBalance,
       a.balance - COALESCE(l.ledgerBalance, CAST(0 AS DECIMAL(18,2))) AS difference
FROM dbo.accounts a
OUTER APPLY (
    SELECT SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END) AS ledgerBalance
    FROM dbo.ledger_entries
    WHERE accountId = a.accountId
) l
WHERE a.balance <> COALESCE(l.ledgerBalance, CAST(0 AS DECIMAL(18,2)));
GO

-- =====================================================================
-- Q-R12  Recon: posted transfers without exact 1 Debit + 1 Credit(FR-28)
-- Used by : usp_RunReconciliation
-- Params  : none
-- Returns : unbalanced transfers only (0 rows expected on clean data!)
-- =====================================================================
SELECT t.referenceNo,
       t.status,
       t.amount,
       COUNT(CASE WHEN e.entryType = 'Debit' AND e.accountId = t.sourceAccountId AND e.amount = t.amount THEN 1 END) AS debitLegs,
       COUNT(CASE WHEN e.entryType = 'Credit' AND e.accountId = t.destinationAccountId AND e.amount = t.amount THEN 1 END) AS creditLegs
FROM dbo.transfers t
LEFT JOIN dbo.ledger_entries e ON e.transferId = t.transferId
WHERE t.status IN ('Completed', 'Reversed')
GROUP BY t.transferId, t.referenceNo, t.status, t.amount
HAVING COUNT(CASE WHEN e.entryType = 'Debit' AND e.accountId = t.sourceAccountId AND e.amount = t.amount THEN 1 END) <> 1
    OR COUNT(CASE WHEN e.entryType = 'Credit' AND e.accountId = t.destinationAccountId AND e.amount = t.amount THEN 1 END) <> 1;
GO

-- =====================================================================
-- Q-R13  Recon: ledger rows on Rejected & global debit-credit=0  (FR-28)
-- Used by : usp_RunReconciliation
-- Params  : none
-- Returns : violations only (0 rows expected on clean seed data!)
-- =====================================================================
SELECT 'EntriesOnRejected' AS exceptionType,
       t.referenceNo,
       COUNT(*) AS ledgerRowCount,
       CAST(NULL AS DECIMAL(18,2)) AS globalNet
FROM dbo.transfers t
JOIN dbo.ledger_entries e ON e.transferId = t.transferId
WHERE t.status = 'Rejected'
GROUP BY t.referenceNo
UNION ALL
SELECT 'GlobalImbalance',
       NULL,
       0,
       COALESCE(SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END), 0)
FROM dbo.ledger_entries
HAVING COALESCE(SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END), 0) <> 0;
GO

-- =====================================================================
-- Q-R14  Store a reconciliation run + its exceptions atomically  (FR-28)
-- Used by : usp_RunReconciliation
-- Params  : @ActorUserId
-- Returns : stored run summary (rolled back)
-- =====================================================================
DECLARE @ActorUserId INT = 1;

SET TRANSACTION ISOLATION LEVEL SNAPSHOT;
BEGIN TRANSACTION;
DECLARE @Diff TABLE (
    kind VARCHAR(20), accountId INT NULL, transferId BIGINT NULL,
    expected DECIMAL(18,2) NULL, actual DECIMAL(18,2) NULL
);

INSERT @Diff
SELECT 'BalanceMismatch', a.accountId, NULL, COALESCE(l.total, 0), a.balance
FROM dbo.accounts a
OUTER APPLY (SELECT SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END) AS total
             FROM dbo.ledger_entries WHERE accountId = a.accountId) l
WHERE a.balance <> COALESCE(l.total, 0);

INSERT @Diff
SELECT 'UnbalancedTransfer', NULL, t.transferId, 2, COUNT(e.entryType)
FROM dbo.transfers t
LEFT JOIN dbo.ledger_entries e ON e.transferId = t.transferId AND e.amount = t.amount
    AND ((e.entryType = 'Debit' AND e.accountId = t.sourceAccountId)
      OR (e.entryType = 'Credit' AND e.accountId = t.destinationAccountId))
WHERE t.status IN ('Completed', 'Reversed')
GROUP BY t.transferId HAVING COUNT(e.entryType) <> 2;

INSERT @Diff
SELECT 'EntriesOnRejected', NULL, t.transferId, 0, COUNT(*)
FROM dbo.transfers t JOIN dbo.ledger_entries e ON e.transferId = t.transferId
WHERE t.status = 'Rejected' GROUP BY t.transferId;

DECLARE @GlobalNet DECIMAL(18,2) = (
    SELECT COALESCE(SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END), 0)
    FROM dbo.ledger_entries
);
IF @GlobalNet <> 0 INSERT @Diff VALUES ('GlobalImbalance', NULL, NULL, 0, @GlobalNet);

DECLARE @RunId INT, @Issues INT = (SELECT COUNT(*) FROM @Diff);
INSERT dbo.reconciliation_runs(runBy, startedAt, finishedAt, status, accountsChecked, transfersChecked, exceptionsFound)
VALUES (@ActorUserId, SYSUTCDATETIME(), SYSUTCDATETIME(), IIF(@Issues = 0, 'Pass', 'Exceptions'),
        (SELECT COUNT(*) FROM dbo.accounts), (SELECT COUNT(*) FROM dbo.transfers), @Issues);
SET @RunId = SCOPE_IDENTITY();

INSERT dbo.reconciliation_exceptions(runId, exceptionType, accountId, transferId, expectedValue, actualValue)
SELECT @RunId, kind, accountId, transferId, expected, actual FROM @Diff;

EXEC dbo.usp_WriteAudit @ActorUserId, 'ReconciliationRun', 'Reconciliation', @RunId, 'Success', NULL;

SELECT r.runId, r.status, r.accountsChecked, r.transfersChecked, r.exceptionsFound, u.displayName AS runBy
FROM dbo.reconciliation_runs r JOIN dbo.users u ON u.userId = r.runBy WHERE r.runId = @RunId;
ROLLBACK;
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
GO

-- =====================================================================
-- Q-R15  Exceptions of one reconciliation run                    (FR-28)
-- Used by : Reconciliation Detail screen (/Reconciliation/Details)
-- Params  : @RunId
-- Returns : exceptionType, accountNumber, referenceNo, expected, actual
-- =====================================================================
DECLARE @RunId INT = (SELECT MAX(runId) FROM dbo.reconciliation_runs WHERE status = 'Exceptions');

SELECT e.exceptionType,
       a.accountNumber,
       t.referenceNo,
       e.expectedValue,
       e.actualValue
FROM dbo.reconciliation_exceptions e
LEFT JOIN dbo.accounts a ON a.accountId = e.accountId
LEFT JOIN dbo.transfers t ON t.transferId = e.transferId
WHERE e.runId = @RunId
ORDER BY e.exceptionId;
GO

-- =====================================================================
-- Q-R16  Balance of an account as of a date                      (FR-29)
-- Used by : Account History screen (/AccountHistory)
-- Params  : @AccountNumber, @AsOf
-- Returns : accountNumber, asOfDate, balanceAsOf
-- =====================================================================
DECLARE @AccountNumber CHAR(12) = '100000000002',
        @AsOf DATE = CONVERT(date, SYSUTCDATETIME());

SELECT a.accountNumber,
       @AsOf AS asOfDate,
       COALESCE(lastEntry.balanceAfter, CAST(0 AS DECIMAL(18,2))) AS balanceAsOf
FROM dbo.accounts a
OUTER APPLY (
    SELECT TOP(1) l.balanceAfter
    FROM dbo.ledger_entries l
    WHERE l.accountId = a.accountId
      AND l.postedAt < DATEADD(day, 1, @AsOf)
    ORDER BY l.postedAt DESC, l.entryId DESC
) lastEntry
WHERE a.accountNumber = @AccountNumber;
GO

-- =====================================================================
-- Q-R17  Statement of an account (opening, entries, closing)     (FR-29)
-- Used by : Account History / Statement (/AccountHistory)
-- Params  : @AccountNumber, @From, @To
-- Returns : RS1 = opening/closing summary; RS2 = entries in posting order
-- =====================================================================
DECLARE @AccountNumber CHAR(12) = '100000000002',
        @From DATE = DATEADD(day, -30, CONVERT(date, SYSUTCDATETIME())),
        @To DATE = CONVERT(date, SYSUTCDATETIME());

SELECT a.accountNumber,
       @From AS fromDate,
       @To AS toDate,
       COALESCE(op.balanceAfter, CAST(0 AS DECIMAL(18,2))) AS openingBalance,
       COALESCE(cl.balanceAfter, CAST(0 AS DECIMAL(18,2))) AS closingBalance
FROM dbo.accounts a
OUTER APPLY (
    SELECT TOP(1) l.balanceAfter
    FROM dbo.ledger_entries l
    WHERE l.accountId = a.accountId AND l.postedAt < @From
    ORDER BY l.postedAt DESC, l.entryId DESC
) op
OUTER APPLY (
    SELECT TOP(1) l.balanceAfter
    FROM dbo.ledger_entries l
    WHERE l.accountId = a.accountId AND l.postedAt < DATEADD(day, 1, @To)
    ORDER BY l.postedAt DESC, l.entryId DESC
) cl
WHERE a.accountNumber = @AccountNumber;

SELECT e.postedAt,
       t.referenceNo,
       t.description,
       e.entryType,
       CASE e.entryType WHEN 'Credit' THEN e.amount ELSE -e.amount END AS signedAmount,
       e.balanceAfter
FROM dbo.ledger_entries e
JOIN dbo.accounts a ON a.accountId = e.accountId
JOIN dbo.transfers t ON t.transferId = e.transferId
WHERE a.accountNumber = @AccountNumber
  AND e.postedAt >= @From
  AND e.postedAt < DATEADD(day, 1, @To)
ORDER BY e.postedAt, e.entryId;
GO

GO
