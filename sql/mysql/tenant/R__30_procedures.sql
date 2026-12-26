-- Applied to every organization database by the migration runner (src/Transactra.Web/Platform/Migrator.cs)
-- and by build_database_mysql.sql for the single-database build. No USE statement: runs in the current database.
-- =====================================================================
-- Transactra (MySQL): users, access, onboarding, accounts and transfers.
-- Port of sql/procedures/10_users.sql, 20_onboarding.sql, 30_accounts.sql, 40_transfers.sql.
--
-- Conventions
--   * Parameters are named p<Name>; the website passes @<Name> and Data/Db.cs maps it to p<Name>.
--     (The prefix stops a parameter from shadowing a column: MySQL names are case-insensitive.)
--   * Result codes are identical to the SQL Server version, so the website messages are unchanged.
--   * WITH (UPDLOCK, HOLDLOCK) -> SELECT ... FOR UPDATE inside the transaction (InnoDB, REPEATABLE READ).
--   * SET XACT_ABORT ON + TRY/CATCH -> EXIT HANDLER FOR SQLEXCEPTION: ROLLBACK; RESIGNAL.
--   * MySQL cannot nest transactions (START TRANSACTION commits the open one), so helper procedures
--     called inside another procedure's transaction (usp_SaveApplication, usp_EvaluateFraudRules,
--     usp_WriteAudit) never start or end a transaction themselves.
--   * Times use the server clock (NOW()), the clock the website shows (Egypt time).
-- =====================================================================
DELIMITER //

-- ---------------------------------------------------------------------
-- Access (FR-01, FR-02)
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS usp_RegisterCustomer//
CREATE PROCEDURE usp_RegisterCustomer(IN pEmail VARCHAR(256), IN pDisplayName VARCHAR(100),
    IN pPasswordHash VARCHAR(512), OUT pUserId INT, OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    SET pUserId = NULL;
    SET pEmail = LOWER(TRIM(pEmail));
    IF EXISTS (SELECT 1 FROM users WHERE email = pEmail) THEN
        SET pResultCode = 'EMAIL_TAKEN';
        LEAVE proc;
    END IF;
    START TRANSACTION;
    INSERT INTO users(email, displayName, passwordHash) VALUES (pEmail, pDisplayName, pPasswordHash);
    SET pUserId = LAST_INSERT_ID();
    INSERT INTO user_roles(userId, roleId) SELECT pUserId, roleId FROM roles WHERE name = 'Customer';
    CALL usp_WriteAudit(pUserId, 'UserRegistered', 'User', pUserId, 'Success', NULL);
    COMMIT;
    SET pResultCode = 'OK';
END//

-- Lock for 15 minutes at the 5th consecutive failure; reset on success; every attempt audited.
-- MySQL applies SET assignments left to right (SQL Server uses the old row values), so lockoutEndAt
-- must be assigned before failedLoginCount is reset.
DROP PROCEDURE IF EXISTS usp_RecordLoginResult//
CREATE PROCEDURE usp_RecordLoginResult(IN pUserId INT, IN pSuccess BOOLEAN, OUT pResultCode VARCHAR(30))
proc: BEGIN
    IF pSuccess THEN
        UPDATE users SET failedLoginCount = 0, lockoutEndAt = NULL WHERE userId = pUserId;
        CALL usp_WriteAudit(pUserId, 'LoginSucceeded', 'User', pUserId, 'Success', NULL);
        SET pResultCode = 'OK';
        LEAVE proc;
    END IF;
    UPDATE users
       SET lockoutEndAt = IF(failedLoginCount >= 4, NOW() + INTERVAL 15 MINUTE, lockoutEndAt),
           failedLoginCount = IF(failedLoginCount >= 4, 0, failedLoginCount + 1)
     WHERE userId = pUserId;
    SET pResultCode = IF(EXISTS (SELECT 1 FROM users WHERE userId = pUserId AND lockoutEndAt > NOW()),
                         'LOCKED_OUT', 'INVALID_CREDENTIALS');
    CALL usp_WriteAudit(pUserId, 'LoginFailed', 'User', pUserId, 'Denied', NULL);
END//

-- The website verifies the current password with PasswordHasher first.
DROP PROCEDURE IF EXISTS usp_ChangePassword//
CREATE PROCEDURE usp_ChangePassword(IN pUserId INT, IN pNewPasswordHash VARCHAR(512), OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    IF NOT EXISTS (SELECT 1 FROM users WHERE userId = pUserId AND status = 'Active') THEN
        SET pResultCode = 'USER_NOT_FOUND';
        LEAVE proc;
    END IF;
    START TRANSACTION;
    UPDATE users SET passwordHash = pNewPasswordHash, mustChangePassword = FALSE, failedLoginCount = 0, lockoutEndAt = NULL
     WHERE userId = pUserId;
    CALL usp_WriteAudit(pUserId, 'PasswordChanged', 'User', pUserId, 'Success', NULL);
    COMMIT;
    SET pResultCode = 'OK';
END//

-- ---------------------------------------------------------------------
-- Staff user & role administration (#31, FR-04): Create | SetRoles | Activate | Deactivate | Unlock
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS usp_ManageUser//
CREATE PROCEDURE usp_ManageUser(IN pActorUserId INT, IN pAction VARCHAR(20), IN pUserId INT,
    IN pEmail VARCHAR(256), IN pDisplayName VARCHAR(100), IN pRolesCsv VARCHAR(100), IN pPasswordHash VARCHAR(512),
    OUT pNewUserId INT, OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vLock TINYINT UNSIGNED;
    DECLARE vTokenCount INT DEFAULT 0;
    DECLARE vParsedCount INT DEFAULT 0;
    DECLARE vTargetStatus VARCHAR(8);
    DECLARE vTargetIsActiveAdmin BOOLEAN DEFAULT FALSE;
    DECLARE vActiveAdminCount INT DEFAULT 0;
    DECLARE vBeforeRoles VARCHAR(200);
    DECLARE vAfterRoles VARCHAR(200);
    DECLARE vUnassigned INT DEFAULT 0;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        DROP TEMPORARY TABLE IF EXISTS tmp_manage_roles;
        SET pResultCode = 'UNEXPECTED_ERROR';
        RESIGNAL;
    END;

    SET pNewUserId = NULL;
    SET pResultCode = 'UNEXPECTED_ERROR';

    IF NOT fn_HasActiveRole(pActorUserId, 'Administrator') THEN
        SET pResultCode = 'FORBIDDEN';
        LEAVE proc;
    END IF;
    IF pAction IS NULL OR pAction NOT IN ('Create', 'SetRoles', 'Activate', 'Deactivate', 'Unlock') THEN
        SET pResultCode = 'INVALID_ACTION';
        LEAVE proc;
    END IF;

    DROP TEMPORARY TABLE IF EXISTS tmp_manage_roles;
    CREATE TEMPORARY TABLE tmp_manage_roles (roleId TINYINT UNSIGNED PRIMARY KEY, roleName VARCHAR(20));

    START TRANSACTION;
    -- Serialize user/admin changes (sp_getapplock 'Transactra.Users.Manage'): every call locks this row.
    SELECT roleId INTO vLock FROM roles WHERE name = 'Administrator' FOR UPDATE;

    IF pAction IN ('Create', 'SetRoles') THEN
        IF NULLIF(TRIM(pRolesCsv), '') IS NULL THEN
            ROLLBACK; SET pResultCode = 'INVALID_ROLES'; LEAVE proc;
        END IF;

        INSERT IGNORE INTO tmp_manage_roles(roleId, roleName)
        SELECT DISTINCT r.roleId, r.name
        FROM JSON_TABLE(fn_CsvToJson(pRolesCsv), '$[*]' COLUMNS (v VARCHAR(100) PATH '$')) s
        JOIN roles r ON r.name = TRIM(s.v) OR CAST(r.roleId AS CHAR) = TRIM(s.v)
        WHERE TRIM(s.v) <> '';

        SET vTokenCount = (SELECT COUNT(DISTINCT TRIM(s.v))
                           FROM JSON_TABLE(fn_CsvToJson(pRolesCsv), '$[*]' COLUMNS (v VARCHAR(100) PATH '$')) s
                           WHERE TRIM(s.v) <> '');
        SET vParsedCount = (SELECT COUNT(*) FROM tmp_manage_roles);
        IF vTokenCount = 0 OR vParsedCount <> vTokenCount THEN
            ROLLBACK; SET pResultCode = 'INVALID_ROLES'; LEAVE proc;
        END IF;
        -- Never mix Customer with staff roles; staff admin manages staff roles only
        IF EXISTS (SELECT 1 FROM tmp_manage_roles WHERE roleId = 1) THEN
            ROLLBACK; SET pResultCode = 'INVALID_ROLES'; LEAVE proc;
        END IF;
        SET vAfterRoles = (SELECT GROUP_CONCAT(roleName ORDER BY roleName SEPARATOR ',') FROM tmp_manage_roles);
    END IF;

    IF pAction = 'Create' THEN
        SET pEmail = LOWER(TRIM(pEmail));
        SET pDisplayName = TRIM(pDisplayName);
        IF NULLIF(pEmail, '') IS NULL OR COALESCE(CHAR_LENGTH(pDisplayName), 0) NOT BETWEEN 2 AND 100
           OR NULLIF(pPasswordHash, '') IS NULL THEN
            ROLLBACK; SET pResultCode = 'INVALID_INPUT'; LEAVE proc;
        END IF;
        IF EXISTS (SELECT 1 FROM users WHERE email = pEmail) THEN
            ROLLBACK; SET pResultCode = 'EMAIL_EXISTS'; LEAVE proc;
        END IF;

        INSERT INTO users(email, displayName, passwordHash, status, mustChangePassword, createdAt)
        VALUES (pEmail, pDisplayName, pPasswordHash, 'Active', TRUE, NOW());
        SET pNewUserId = LAST_INSERT_ID();
        INSERT INTO user_roles(userId, roleId, assignedBy, assignedAt)
        SELECT pNewUserId, roleId, pActorUserId, NOW() FROM tmp_manage_roles;

        CALL usp_WriteAudit(pActorUserId, 'UserCreated', 'User', pNewUserId, 'Success',
            JSON_OBJECT('email', pEmail, 'displayName', pDisplayName, 'afterRoles', vAfterRoles, 'mustChangePassword', TRUE));
    ELSE
        SELECT status INTO vTargetStatus FROM users WHERE userId = pUserId FOR UPDATE;
        IF pUserId IS NULL OR vTargetStatus IS NULL THEN
            ROLLBACK; SET pResultCode = 'NOT_FOUND'; LEAVE proc;
        END IF;

        SET vTargetIsActiveAdmin = (vTargetStatus = 'Active'
            AND EXISTS (SELECT 1 FROM user_roles WHERE userId = pUserId AND roleId = 4));
        SET vActiveAdminCount = (SELECT COUNT(*) FROM users u JOIN user_roles ur ON ur.userId = u.userId
                                 WHERE u.status = 'Active' AND ur.roleId = 4);

        IF pAction = 'SetRoles' THEN
            -- Cannot modify Customer roles via staff admin
            IF EXISTS (SELECT 1 FROM user_roles WHERE userId = pUserId AND roleId = 1) THEN
                ROLLBACK; SET pResultCode = 'INVALID_ROLES'; LEAVE proc;
            END IF;
            IF pUserId = pActorUserId AND NOT EXISTS (SELECT 1 FROM tmp_manage_roles WHERE roleId = 4) THEN
                ROLLBACK; SET pResultCode = 'SELF_DEMOTION'; LEAVE proc;
            END IF;
            IF vTargetIsActiveAdmin AND vActiveAdminCount <= 1
               AND NOT EXISTS (SELECT 1 FROM tmp_manage_roles WHERE roleId = 4) THEN
                ROLLBACK; SET pResultCode = 'LAST_ADMIN'; LEAVE proc;
            END IF;

            SET vBeforeRoles = (SELECT GROUP_CONCAT(r.name ORDER BY r.name SEPARATOR ',')
                                FROM user_roles ur JOIN roles r ON r.roleId = ur.roleId WHERE ur.userId = pUserId);
            DELETE FROM user_roles WHERE userId = pUserId;
            INSERT INTO user_roles(userId, roleId, assignedBy, assignedAt)
            SELECT pUserId, roleId, pActorUserId, NOW() FROM tmp_manage_roles;
            CALL usp_WriteAudit(pActorUserId, 'UserRolesChanged', 'User', pUserId, 'Success',
                JSON_OBJECT('beforeRoles', vBeforeRoles, 'afterRoles', vAfterRoles));
        ELSEIF pAction = 'Activate' THEN
            UPDATE users SET status = 'Active' WHERE userId = pUserId;
            CALL usp_WriteAudit(pActorUserId, 'UserStatusChanged', 'User', pUserId, 'Success',
                JSON_OBJECT('beforeStatus', vTargetStatus, 'afterStatus', 'Active'));
        ELSEIF pAction = 'Deactivate' THEN
            IF pUserId = pActorUserId THEN
                ROLLBACK; SET pResultCode = 'SELF_DEACTIVATION'; LEAVE proc;
            END IF;
            IF vTargetIsActiveAdmin AND vActiveAdminCount <= 1 THEN
                ROLLBACK; SET pResultCode = 'LAST_ADMIN'; LEAVE proc;
            END IF;
            UPDATE users SET status = 'Inactive' WHERE userId = pUserId;
            -- Unassign open compliance cases owned by the deactivated analyst atomically
            SET vUnassigned = (SELECT COUNT(*) FROM compliance_cases
                               WHERE assignedTo = pUserId AND status NOT IN ('Cleared', 'Closed'));
            UPDATE compliance_cases SET assignedTo = NULL
             WHERE assignedTo = pUserId AND status NOT IN ('Cleared', 'Closed');
            CALL usp_WriteAudit(pActorUserId, 'UserStatusChanged', 'User', pUserId, 'Success',
                JSON_OBJECT('beforeStatus', vTargetStatus, 'afterStatus', 'Inactive', 'unassignedCases', vUnassigned));
        ELSEIF pAction = 'Unlock' THEN
            UPDATE users SET failedLoginCount = 0, lockoutEndAt = NULL WHERE userId = pUserId;
            CALL usp_WriteAudit(pActorUserId, 'UserUnlocked', 'User', pUserId, 'Success', '{"clearedLockout":true}');
        END IF;
    END IF;

    COMMIT;
    DROP TEMPORARY TABLE IF EXISTS tmp_manage_roles;
    SET pResultCode = 'OK';
END//

DROP PROCEDURE IF EXISTS usp_ListManagedUsers//
CREATE PROCEDURE usp_ListManagedUsers(IN pQuery VARCHAR(100), IN pStatus VARCHAR(8), IN pRole VARCHAR(20))
BEGIN
    SELECT u.userId, u.displayName, u.email, u.status, u.lockoutEndAt, u.mustChangePassword,
           GROUP_CONCAT(r.name ORDER BY r.name SEPARATOR ',') AS roles
    FROM users u
    LEFT JOIN user_roles ur ON ur.userId = u.userId
    LEFT JOIN roles r ON r.roleId = ur.roleId
    WHERE (pQuery IS NULL OR u.displayName LIKE CONCAT('%', pQuery, '%') OR u.email LIKE CONCAT('%', pQuery, '%'))
      AND (pStatus IS NULL OR u.status = pStatus)
      AND (pRole IS NULL OR EXISTS (SELECT 1 FROM user_roles x JOIN roles xr ON xr.roleId = x.roleId
                                    WHERE x.userId = u.userId AND xr.name = pRole))
    GROUP BY u.userId, u.displayName, u.email, u.status, u.lockoutEndAt, u.mustChangePassword
    ORDER BY u.displayName, u.userId;
END//

DROP PROCEDURE IF EXISTS usp_GetManagedUser//
CREATE PROCEDURE usp_GetManagedUser(IN pUserId INT)
BEGIN
    SELECT u.userId, u.displayName, u.email, u.status, u.lockoutEndAt, u.mustChangePassword,
           GROUP_CONCAT(r.name ORDER BY r.name SEPARATOR ',') AS roles
    FROM users u
    LEFT JOIN user_roles ur ON ur.userId = u.userId
    LEFT JOIN roles r ON r.roleId = ur.roleId
    WHERE u.userId = pUserId
    GROUP BY u.userId, u.displayName, u.email, u.status, u.lockoutEndAt, u.mustChangePassword;
END//

-- ---------------------------------------------------------------------
-- Onboarding / KYC (FR-05..FR-10)
-- ---------------------------------------------------------------------
-- Shared by usp_SubmitApplication (pApplicationId NULL) and usp_ResubmitApplication (Returned application).
DROP PROCEDURE IF EXISTS usp_SaveApplication//
CREATE PROCEDURE usp_SaveApplication(IN pActorUserId INT, INOUT pApplicationId INT, IN pFullName VARCHAR(100),
    IN pDateOfBirth DATE, IN pPhone CHAR(11), IN pCity VARCHAR(50), IN pIdentityRef CHAR(14),
    IN pDocumentsJson LONGTEXT, OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vToday DATE DEFAULT CURDATE();
    DECLARE vEditing BOOLEAN DEFAULT pApplicationId IS NOT NULL;
    DECLARE vCustomer INT;
    DECLARE vStatus VARCHAR(8);
    DECLARE vDocCount INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        DROP TEMPORARY TABLE IF EXISTS tmp_app_documents;
        RESIGNAL;
    END;

    SET pResultCode = 'INVALID_INPUT';
    IF NOT fn_HasActiveRole(pActorUserId, 'Customer') THEN
        SET pResultCode = 'FORBIDDEN'; LEAVE proc;
    END IF;
    IF pDateOfBirth IS NULL OR pDateOfBirth > vToday - INTERVAL 18 YEAR THEN
        SET pResultCode = 'UNDER_18'; LEAVE proc;
    END IF;
    IF COALESCE(CHAR_LENGTH(TRIM(pFullName)), 0) < 2 OR COALESCE(CHAR_LENGTH(TRIM(pCity)), 0) = 0
       OR NOT COALESCE(pPhone, '') REGEXP '^01[0125][0-9]{8}$'
       OR NOT COALESCE(pIdentityRef, '') REGEXP '^[0-9]{14}$' THEN
        LEAVE proc;
    END IF;

    SET pResultCode = 'INVALID_DOCUMENTS';
    IF pDocumentsJson IS NULL OR NOT JSON_VALID(pDocumentsJson) OR JSON_TYPE(pDocumentsJson) <> 'ARRAY' THEN
        LEAVE proc;
    END IF;
    DROP TEMPORARY TABLE IF EXISTS tmp_app_documents;
    CREATE TEMPORARY TABLE tmp_app_documents (kind VARCHAR(100), referenceNo VARCHAR(100), issued DATE, expires DATE);
    INSERT INTO tmp_app_documents(kind, referenceNo, issued, expires)
    SELECT j.kind, j.referenceNo,
           IF(j.issued REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}', STR_TO_DATE(LEFT(j.issued, 10), '%Y-%m-%d'), NULL),
           IF(j.expires REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}', STR_TO_DATE(LEFT(j.expires, 10), '%Y-%m-%d'), NULL)
    FROM JSON_TABLE(pDocumentsJson, '$[*]' COLUMNS (
        kind VARCHAR(100) PATH '$.documentType',
        referenceNo VARCHAR(100) PATH '$.referenceNumber',
        issued VARCHAR(40) PATH '$.issueDate',
        expires VARCHAR(40) PATH '$.expiryDate')) j;

    SET vDocCount = (SELECT COUNT(*) FROM tmp_app_documents);
    IF vDocCount NOT BETWEEN 1 AND 3
       OR NOT EXISTS (SELECT 1 FROM tmp_app_documents WHERE kind IN ('NationalID', 'Passport'))
       OR EXISTS (SELECT 1 FROM tmp_app_documents
                  WHERE kind IS NULL OR kind NOT IN ('NationalID', 'Passport', 'ProofOfAddress')
                     OR COALESCE(CHAR_LENGTH(TRIM(referenceNo)), 0) NOT BETWEEN 1 AND 30
                     OR issued IS NULL OR expires IS NULL
                     OR issued > vToday OR expires <= vToday OR expires <= issued)
       OR (SELECT COUNT(DISTINCT kind) FROM tmp_app_documents) <> vDocCount THEN
        DROP TEMPORARY TABLE IF EXISTS tmp_app_documents;
        LEAVE proc;
    END IF;

    START TRANSACTION;
    SELECT customerId, status INTO vCustomer, vStatus FROM customers WHERE userId = pActorUserId FOR UPDATE;
    IF EXISTS (SELECT 1 FROM customers WHERE identityRef = pIdentityRef AND customerId <> COALESCE(vCustomer, 0)) THEN
        SET pResultCode = 'IDENTITY_IN_USE';
    ELSEIF vEditing AND NOT EXISTS (SELECT 1 FROM kyc_applications WHERE applicationId = pApplicationId
                                       AND customerId = vCustomer AND status = 'Returned' FOR UPDATE) THEN
        SET pResultCode = 'NOT_RETURNED';
    ELSEIF NOT vEditing AND (vStatus IN ('Pending', 'Active') OR EXISTS (
               SELECT 1 FROM kyc_applications WHERE customerId = vCustomer
               AND status IN ('Submitted', 'UnderReview', 'Returned', 'Approved'))) THEN
        SET pResultCode = 'APPLICATION_IN_PROGRESS';
    ELSEIF NOT vEditing AND EXISTS (SELECT 1 FROM kyc_applications WHERE customerId = vCustomer
                                    AND status = 'Rejected' AND decidedAt > NOW() - INTERVAL 30 DAY) THEN
        SET pResultCode = 'REAPPLICATION_WAIT';
    ELSE
        SET pResultCode = 'OK';
    END IF;

    IF pResultCode <> 'OK' THEN
        ROLLBACK;
        DROP TEMPORARY TABLE IF EXISTS tmp_app_documents;
        LEAVE proc;
    END IF;

    IF vCustomer IS NULL THEN
        INSERT INTO customers(userId, fullName, dateOfBirth, phone, city, identityRef, status)
        VALUES (pActorUserId, TRIM(pFullName), pDateOfBirth, pPhone, TRIM(pCity), pIdentityRef, 'Pending');
        SET vCustomer = LAST_INSERT_ID();
    ELSE
        UPDATE customers SET fullName = TRIM(pFullName), dateOfBirth = pDateOfBirth, phone = pPhone,
            city = TRIM(pCity), identityRef = pIdentityRef, status = 'Pending'
         WHERE customerId = vCustomer;
    END IF;

    IF vEditing THEN
        UPDATE kyc_applications SET status = 'Submitted', revisionNo = revisionNo + 1, submittedAt = NOW(),
            reviewedBy = NULL, decidedBy = NULL, decidedAt = NULL, decisionReason = NULL
         WHERE applicationId = pApplicationId;
        DELETE FROM kyc_documents WHERE applicationId = pApplicationId;
    ELSE
        INSERT INTO kyc_applications(customerId, status, submittedAt) VALUES (vCustomer, 'Submitted', NOW());
        SET pApplicationId = LAST_INSERT_ID();
        UPDATE kyc_applications SET referenceNo = CONCAT('APP-', LPAD(pApplicationId, 6, '0'))
         WHERE applicationId = pApplicationId;
    END IF;

    INSERT INTO kyc_documents(applicationId, documentType, referenceNumber, issueDate, expiryDate)
    SELECT pApplicationId, kind, TRIM(referenceNo), issued, expires FROM tmp_app_documents;
    CALL usp_WriteAudit(pActorUserId, IF(vEditing, 'ApplicationResubmitted', 'ApplicationSubmitted'),
                        'Application', pApplicationId, 'Success', NULL);
    COMMIT;
    DROP TEMPORARY TABLE IF EXISTS tmp_app_documents;
END//

DROP PROCEDURE IF EXISTS usp_SubmitApplication//
CREATE PROCEDURE usp_SubmitApplication(IN pActorUserId INT, IN pFullName VARCHAR(100), IN pDateOfBirth DATE,
    IN pPhone CHAR(11), IN pCity VARCHAR(50), IN pIdentityRef CHAR(14), IN pDocumentsJson LONGTEXT,
    OUT pApplicationId INT, OUT pResultCode VARCHAR(30))
BEGIN
    DECLARE vApplication INT DEFAULT NULL;
    CALL usp_SaveApplication(pActorUserId, vApplication, pFullName, pDateOfBirth, pPhone, pCity,
                             pIdentityRef, pDocumentsJson, pResultCode);
    SET pApplicationId = vApplication;
END//

DROP PROCEDURE IF EXISTS usp_ResubmitApplication//
CREATE PROCEDURE usp_ResubmitApplication(IN pActorUserId INT, IN pApplicationId INT, IN pFullName VARCHAR(100),
    IN pDateOfBirth DATE, IN pPhone CHAR(11), IN pCity VARCHAR(50), IN pIdentityRef CHAR(14),
    IN pDocumentsJson LONGTEXT, OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vApplication INT DEFAULT pApplicationId;
    IF vApplication IS NULL THEN
        SET pResultCode = 'NOT_RETURNED';
        LEAVE proc;
    END IF;
    CALL usp_SaveApplication(pActorUserId, vApplication, pFullName, pDateOfBirth, pPhone, pCity,
                             pIdentityRef, pDocumentsJson, pResultCode);
END//

-- Watchlist screening. DIFFERENCE(a, b) = 4 in SQL Server means equal 4-character SOUNDEX codes, and
-- SQL Server's SOUNDEX stops at the first space (first word only). fn_Soundex4 reproduces that.
DROP FUNCTION IF EXISTS fn_Soundex4//
CREATE FUNCTION fn_Soundex4(pName VARCHAR(100)) RETURNS CHAR(4)
DETERMINISTIC NO SQL
BEGIN
    RETURN RPAD(LEFT(SOUNDEX(SUBSTRING_INDEX(TRIM(COALESCE(pName, '')), ' ', 1)), 4), 4, '0');
END//

DROP PROCEDURE IF EXISTS usp_RunScreening//
CREATE PROCEDURE usp_RunScreening(IN pActorUserId INT, IN pApplicationId INT, OUT pMatches INT,
    OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vRevision SMALLINT;
    DECLARE vName VARCHAR(100);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    SET pMatches = 0;
    SET pResultCode = 'FORBIDDEN';
    IF NOT fn_HasActiveRole(pActorUserId, 'OperationsOfficer') THEN LEAVE proc; END IF;

    START TRANSACTION;
    SELECT a.revisionNo, UPPER(c.fullName) INTO vRevision, vName
    FROM kyc_applications a JOIN customers c ON c.customerId = a.customerId
    WHERE a.applicationId = pApplicationId
      AND (a.status = 'Submitted' OR (a.status = 'UnderReview' AND a.reviewedBy = pActorUserId))
    FOR UPDATE OF a;
    IF vRevision IS NULL THEN
        ROLLBACK; SET pResultCode = 'REVIEW_UNAVAILABLE'; LEAVE proc;
    END IF;

    IF EXISTS (SELECT 1 FROM screening_results WHERE applicationId = pApplicationId AND revisionNo = vRevision) THEN
        SET pMatches = (SELECT COUNT(*) FROM screening_results
                        WHERE applicationId = pApplicationId AND revisionNo = vRevision AND outcome = 'PossibleMatch');
    ELSE
        INSERT INTO screening_results(applicationId, revisionNo, runAt, runBy, outcome, entryId, matchReason)
        SELECT pApplicationId, vRevision, NOW(), pActorUserId, 'PossibleMatch', entryId,
               IF(normalizedName = vName, 'Exact normalized name', 'Similar sounding name')
        FROM watchlist_entries
        WHERE isActive AND (normalizedName = vName OR fn_Soundex4(normalizedName) = fn_Soundex4(vName));
        SET pMatches = ROW_COUNT();
        IF pMatches = 0 THEN
            INSERT INTO screening_results(applicationId, revisionNo, runAt, runBy, outcome)
            VALUES (pApplicationId, vRevision, NOW(), pActorUserId, 'Clear');
        END IF;
        CALL usp_WriteAudit(pActorUserId, 'ApplicationScreened', 'Application', pApplicationId, 'Success', NULL);
    END IF;
    UPDATE kyc_applications SET status = 'UnderReview', reviewedBy = pActorUserId WHERE applicationId = pApplicationId;
    SET pResultCode = 'OK';
    COMMIT;
END//

DROP PROCEDURE IF EXISTS usp_DispositionMatch//
CREATE PROCEDURE usp_DispositionMatch(IN pActorUserId INT, IN pScreeningId INT, IN pDisposition VARCHAR(13),
    IN pReason VARCHAR(500), OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vApplication INT;
    DECLARE vOpen INT DEFAULT 0;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    SET pResultCode = 'FORBIDDEN';
    IF NOT fn_HasActiveRole(pActorUserId, 'OperationsOfficer') THEN LEAVE proc; END IF;
    SET pResultCode = 'INVALID_INPUT';
    IF COALESCE(pDisposition, '') NOT IN ('FalsePositive', 'TrueMatch') OR COALESCE(CHAR_LENGTH(TRIM(pReason)), 0) < 10 THEN
        LEAVE proc;
    END IF;

    START TRANSACTION;
    SELECT a.applicationId INTO vApplication
    FROM kyc_applications a JOIN screening_results s ON s.applicationId = a.applicationId AND s.revisionNo = a.revisionNo
    WHERE s.screeningId = pScreeningId AND a.status = 'UnderReview' AND a.reviewedBy = pActorUserId
    FOR UPDATE;
    SET vOpen = (SELECT COUNT(*) FROM screening_results WHERE screeningId = pScreeningId
                 AND applicationId = vApplication AND outcome = 'PossibleMatch' AND disposition IS NULL);
    IF vOpen = 0 THEN
        ROLLBACK; SET pResultCode = 'MATCH_UNAVAILABLE'; LEAVE proc;
    END IF;
    UPDATE screening_results SET disposition = pDisposition, dispositionReason = TRIM(pReason), dispositionedBy = pActorUserId
     WHERE screeningId = pScreeningId;
    CALL usp_WriteAudit(pActorUserId, 'MatchDispositioned', 'Application', vApplication, 'Success', NULL);
    SET pResultCode = 'OK';
    COMMIT;
END//

DROP PROCEDURE IF EXISTS usp_DecideApplication//
CREATE PROCEDURE usp_DecideApplication(IN pActorUserId INT, IN pApplicationId INT, IN pDecision VARCHAR(10),
    IN pRiskLevel VARCHAR(6), IN pTierId TINYINT UNSIGNED, IN pReason VARCHAR(500), OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vCustomer INT;
    DECLARE vRevision SMALLINT;
    DECLARE vState VARCHAR(11);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    SET pResultCode = 'FORBIDDEN';
    IF NOT fn_HasActiveRole(pActorUserId, 'OperationsOfficer') THEN LEAVE proc; END IF;
    SET pResultCode = 'INVALID_INPUT';
    IF COALESCE(pDecision, '') NOT IN ('Approve', 'Reject', 'Return') OR COALESCE(CHAR_LENGTH(TRIM(pReason)), 0) < 10 THEN
        LEAVE proc;
    END IF;
    IF pDecision = 'Approve' AND (COALESCE(pRiskLevel, '') NOT IN ('Low', 'Medium', 'High')
        OR COALESCE(pTierId, 0) NOT BETWEEN 1 AND 3 OR (pRiskLevel = 'High' AND pTierId <> 1)) THEN
        LEAVE proc;
    END IF;

    START TRANSACTION;
    SELECT customerId, revisionNo INTO vCustomer, vRevision FROM kyc_applications
    WHERE applicationId = pApplicationId AND status = 'UnderReview' AND reviewedBy = pActorUserId FOR UPDATE;
    SET pResultCode = CASE
        WHEN vCustomer IS NULL THEN 'REVIEW_UNAVAILABLE'
        WHEN NOT EXISTS (SELECT 1 FROM screening_results WHERE applicationId = pApplicationId AND revisionNo = vRevision)
            THEN 'SCREENING_REQUIRED'
        WHEN EXISTS (SELECT 1 FROM screening_results WHERE applicationId = pApplicationId AND revisionNo = vRevision
                     AND outcome = 'PossibleMatch' AND disposition IS NULL) THEN 'OPEN_MATCH'
        WHEN pDecision <> 'Reject' AND EXISTS (SELECT 1 FROM screening_results WHERE applicationId = pApplicationId
                     AND revisionNo = vRevision AND disposition = 'TrueMatch') THEN 'CONFIRMED_MATCH'
        WHEN pDecision = 'Approve' AND NOT EXISTS (SELECT 1 FROM kyc_documents WHERE applicationId = pApplicationId
                     AND documentType IN ('NationalID', 'Passport') AND expiryDate > CURDATE()) THEN 'EXPIRED_DOCUMENTS'
        ELSE 'OK' END;
    IF pResultCode <> 'OK' THEN
        ROLLBACK; LEAVE proc;
    END IF;

    SET vState = CASE pDecision WHEN 'Approve' THEN 'Approved' WHEN 'Return' THEN 'Returned' ELSE 'Rejected' END;
    UPDATE kyc_applications SET status = vState, decisionReason = TRIM(pReason), decidedBy = pActorUserId, decidedAt = NOW()
     WHERE applicationId = pApplicationId;
    UPDATE customers SET status = CASE pDecision WHEN 'Approve' THEN 'Active' WHEN 'Reject' THEN 'Rejected' ELSE 'Pending' END,
           riskLevel = IF(pDecision = 'Approve', pRiskLevel, NULL), tierId = IF(pDecision = 'Approve', pTierId, NULL)
     WHERE customerId = vCustomer;
    CALL usp_WriteAudit(pActorUserId, 'ApplicationDecided', 'Application', pApplicationId, 'Success',
                        JSON_OBJECT('decision', vState));
    COMMIT;
END//

DROP PROCEDURE IF EXISTS usp_StartApplicationReview//
CREATE PROCEDURE usp_StartApplicationReview(IN pActorUserId INT, IN pApplicationId INT, OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vFound INT DEFAULT 0;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    SET pResultCode = 'FORBIDDEN';
    IF NOT fn_HasActiveRole(pActorUserId, 'OperationsOfficer') THEN LEAVE proc; END IF;
    START TRANSACTION;
    -- Count matching rows explicitly: ROW_COUNT() after UPDATE counts changed rows, not matched rows.
    SELECT COUNT(*) INTO vFound FROM kyc_applications
    WHERE applicationId = pApplicationId AND status IN ('Submitted', 'UnderReview') FOR UPDATE;
    IF vFound = 0 THEN
        ROLLBACK; SET pResultCode = 'REVIEW_UNAVAILABLE'; LEAVE proc;
    END IF;
    UPDATE kyc_applications SET status = 'UnderReview', reviewedBy = pActorUserId WHERE applicationId = pApplicationId;
    CALL usp_WriteAudit(pActorUserId, 'ApplicationReviewStarted', 'Application', pApplicationId, 'Success', NULL);
    SET pResultCode = 'OK';
    COMMIT;
END//

DROP PROCEDURE IF EXISTS usp_ReadOnboarding//
CREATE PROCEDURE usp_ReadOnboarding(IN pActorUserId INT, IN pApplicationId INT, IN pPart VARCHAR(12))
proc: BEGIN
    -- SRS 2.3.1: operations review; compliance and administrators have read access to the queue and details
    DECLARE vStaff BOOLEAN;
    DECLARE vApplication INT DEFAULT pApplicationId;
    SET vStaff = fn_HasActiveRole(pActorUserId, 'OperationsOfficer') OR fn_HasActiveRole(pActorUserId, 'ComplianceAnalyst')
                 OR fn_HasActiveRole(pActorUserId, 'Administrator');
    IF NOT vStaff AND NOT fn_HasActiveRole(pActorUserId, 'Customer') THEN LEAVE proc; END IF;
    IF pPart = 'Queue' AND NOT vStaff THEN LEAVE proc; END IF;
    IF vApplication IS NULL AND pPart <> 'Queue' THEN
        SET vApplication = (SELECT a.applicationId FROM kyc_applications a JOIN customers c ON c.customerId = a.customerId
                            WHERE c.userId = pActorUserId ORDER BY a.applicationId DESC LIMIT 1);
    END IF;

    IF pPart IN ('Application', 'Queue') THEN
        SELECT a.applicationId, c.userId, a.status, a.revisionNo, a.submittedAt, a.reviewedBy, a.decisionReason,
               c.riskLevel, c.tierId, c.fullName, c.dateOfBirth, c.phone, c.city, c.identityRef, a.decidedAt,
               CASE WHEN EXISTS (SELECT 1 FROM screening_results s WHERE s.applicationId = a.applicationId
                                 AND s.revisionNo = a.revisionNo AND s.outcome = 'PossibleMatch' AND s.disposition IS NULL)
                    THEN 'Open match'
                    WHEN EXISTS (SELECT 1 FROM screening_results s WHERE s.applicationId = a.applicationId
                                 AND s.revisionNo = a.revisionNo)
                    THEN 'Screened' ELSE 'Not run' END AS screeningState
        FROM kyc_applications a JOIN customers c ON c.customerId = a.customerId
        WHERE (vStaff OR c.userId = pActorUserId)
          AND ((pPart = 'Queue' AND a.status IN ('Submitted', 'UnderReview')) OR a.applicationId = vApplication)
        ORDER BY a.submittedAt, a.applicationId;
    ELSEIF pPart = 'Documents' THEN
        SELECT d.documentType, d.referenceNumber, d.issueDate, d.expiryDate
        FROM kyc_documents d JOIN kyc_applications a ON a.applicationId = d.applicationId
        JOIN customers c ON c.customerId = a.customerId
        WHERE a.applicationId = vApplication AND (vStaff OR c.userId = pActorUserId);
    ELSEIF pPart = 'Screening' AND vStaff THEN
        SELECT s.screeningId, s.revisionNo, s.outcome, w.fullName, w.sourceLabel, s.matchReason, s.disposition, s.dispositionReason
        FROM screening_results s LEFT JOIN watchlist_entries w ON w.entryId = s.entryId
        WHERE s.applicationId = vApplication ORDER BY s.revisionNo, s.screeningId;
    ELSEIF pPart = 'Timeline' AND EXISTS (SELECT 1 FROM kyc_applications a JOIN customers c ON c.customerId = a.customerId
                                          WHERE a.applicationId = vApplication AND (vStaff OR c.userId = pActorUserId)) THEN
        SELECT actionType, occurredAt, JSON_UNQUOTE(JSON_EXTRACT(details, '$.decision')) AS decision
        FROM audit_logs
        WHERE entityType = 'Application' AND entityId = CAST(vApplication AS CHAR)
          AND actionType IN ('ApplicationSubmitted', 'ApplicationReviewStarted', 'ApplicationResubmitted', 'ApplicationDecided')
        ORDER BY occurredAt, auditId;
    END IF;
END//

-- ---------------------------------------------------------------------
-- Accounts (FR-11..FR-14)
-- ---------------------------------------------------------------------
DROP PROCEDURE IF EXISTS usp_OpenAccount//
CREATE PROCEDURE usp_OpenAccount(IN pActorUserId INT, IN pCustomerId INT, IN pAccountType VARCHAR(8),
    IN pOverdraftLimit DECIMAL(18,2), IN pInterestRateLabel VARCHAR(20), IN pMaxBalance DECIMAL(18,2),
    OUT pAccountNumber CHAR(12), OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vTier TINYINT UNSIGNED;
    DECLARE vPrefix CHAR(2);
    DECLARE vLatest CHAR(12);
    DECLARE vNext BIGINT;
    DECLARE vAccount INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    SET pAccountNumber = NULL;
    SET pResultCode = 'FORBIDDEN';
    IF NOT fn_HasActiveRole(pActorUserId, 'OperationsOfficer') THEN LEAVE proc; END IF;
    SET pResultCode = 'INVALID_INPUT';
    IF COALESCE(pAccountType, '') NOT IN ('Checking', 'Savings', 'Wallet')
       OR (pAccountType = 'Checking' AND COALESCE(pOverdraftLimit, 0) NOT BETWEEN 0 AND 5000)
       OR (pAccountType = 'Savings' AND NULLIF(TRIM(pInterestRateLabel), '') IS NULL)
       OR (pAccountType = 'Wallet' AND COALESCE(pMaxBalance, 50000) NOT BETWEEN 0.01 AND 1000000) THEN
        LEAVE proc;
    END IF;

    START TRANSACTION;
    SELECT tierId INTO vTier FROM customers WHERE customerId = pCustomerId AND status = 'Active' FOR UPDATE;
    SET pResultCode = CASE
        WHEN vTier IS NULL THEN 'CUSTOMER_NOT_ACTIVE'
        WHEN pAccountType = 'Checking' AND vTier = 1 AND pOverdraftLimit > 0 THEN 'OVERDRAFT_NOT_ALLOWED'
        WHEN (SELECT COUNT(*) FROM accounts WHERE customerId = pCustomerId AND accountType = pAccountType AND status <> 'Closed')
             >= IF(pAccountType = 'Savings', 2, 1) THEN 'ACCOUNT_LIMIT_REACHED'
        ELSE 'OK' END;
    IF pResultCode <> 'OK' THEN
        ROLLBACK; LEAVE proc;
    END IF;

    SET vPrefix = CASE pAccountType WHEN 'Checking' THEN '10' WHEN 'Savings' THEN '20' ELSE '30' END;
    -- Locks the numbering range so two concurrent openings cannot pick the same number.
    SELECT accountNumber INTO vLatest FROM accounts WHERE accountNumber LIKE CONCAT(vPrefix, '%')
    ORDER BY accountNumber DESC LIMIT 1 FOR UPDATE;
    SET vNext = COALESCE(CAST(RIGHT(vLatest, 10) AS UNSIGNED), 0) + 1;
    IF vNext > 9999999999 THEN
        ROLLBACK; SET pResultCode = 'ACCOUNT_NUMBER_EXHAUSTED'; LEAVE proc;
    END IF;
    SET pAccountNumber = CONCAT(vPrefix, LPAD(vNext, 10, '0'));
    INSERT INTO accounts(accountNumber, customerId, accountType, openedAt) VALUES (pAccountNumber, pCustomerId, pAccountType, NOW());
    SET vAccount = LAST_INSERT_ID();
    IF pAccountType = 'Checking' THEN
        INSERT INTO checking_accounts(accountId, overdraftLimit) VALUES (vAccount, COALESCE(pOverdraftLimit, 0));
    ELSEIF pAccountType = 'Savings' THEN
        INSERT INTO savings_accounts(accountId, interestRateLabel) VALUES (vAccount, TRIM(pInterestRateLabel));
    ELSE
        INSERT INTO wallet_accounts(accountId, maxBalance) VALUES (vAccount, COALESCE(pMaxBalance, 50000));
    END IF;
    CALL usp_WriteAudit(pActorUserId, 'AccountOpened', 'Account', vAccount, 'Success', NULL);
    COMMIT;
END//

DROP PROCEDURE IF EXISTS usp_ChangeAccountStatus//
CREATE PROCEDURE usp_ChangeAccountStatus(IN pActorUserId INT, IN pAccountId INT, IN pNewStatus VARCHAR(6),
    IN pReason VARCHAR(500), OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vPrior VARCHAR(6);
    DECLARE vBalance DECIMAL(18,2);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    SET pResultCode = 'INVALID_INPUT';
    IF COALESCE(pNewStatus, '') NOT IN ('Active', 'Frozen', 'Closed') OR COALESCE(CHAR_LENGTH(TRIM(pReason)), 0) < 10 THEN
        LEAVE proc;
    END IF;

    START TRANSACTION;
    SELECT status, balance INTO vPrior, vBalance FROM accounts WHERE accountId = pAccountId AND isInternal = FALSE FOR UPDATE;
    SET pResultCode = CASE
        WHEN NOT fn_HasActiveRole(pActorUserId, 'OperationsOfficer') AND NOT fn_HasActiveRole(pActorUserId, 'Administrator')
         AND NOT (pNewStatus = 'Frozen' AND fn_HasActiveRole(pActorUserId, 'ComplianceAnalyst')
              AND EXISTS (SELECT 1 FROM alerts a JOIN compliance_cases c ON c.caseId = a.caseId
                          WHERE a.accountId = pAccountId AND c.assignedTo = pActorUserId
                            AND c.status NOT IN ('Cleared', 'Closed'))) THEN 'FORBIDDEN'
        WHEN vPrior IS NULL THEN 'NOT_FOUND'
        WHEN NOT ((vPrior = 'Active' AND pNewStatus = 'Frozen') OR (vPrior = 'Frozen' AND pNewStatus = 'Active')
                  OR (vPrior IN ('Active', 'Frozen') AND pNewStatus = 'Closed')) THEN 'INVALID_TRANSITION'
        WHEN pNewStatus = 'Closed' AND vBalance <> 0 THEN 'BALANCE_NOT_ZERO'
        WHEN pNewStatus = 'Closed' AND EXISTS (
            SELECT 1 FROM alerts a LEFT JOIN compliance_cases c ON c.caseId = a.caseId
            WHERE a.accountId = pAccountId AND (a.status <> 'Closed' OR c.status NOT IN ('Cleared', 'Closed'))
        ) THEN 'ACCOUNT_UNDER_REVIEW'
        ELSE 'OK' END;
    IF pResultCode <> 'OK' THEN
        ROLLBACK; LEAVE proc;
    END IF;
    UPDATE accounts SET status = pNewStatus, closedAt = IF(pNewStatus = 'Closed', NOW(), NULL) WHERE accountId = pAccountId;
    CALL usp_WriteAudit(pActorUserId, 'AccountStatusChanged', 'Account', pAccountId, 'Success',
                        JSON_OBJECT('oldStatus', vPrior, 'newStatus', pNewStatus, 'reason', TRIM(pReason)));
    COMMIT;
END//

DROP PROCEDURE IF EXISTS usp_UpdateTier//
CREATE PROCEDURE usp_UpdateTier(IN pActorUserId INT, IN pTierId TINYINT UNSIGNED, IN pMaxSingle DECIMAL(18,2),
    IN pDailyLimit DECIMAL(18,2), OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vLocked INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    SET pResultCode = 'FORBIDDEN';
    IF NOT fn_HasActiveRole(pActorUserId, 'Administrator') THEN LEAVE proc; END IF;
    SET pResultCode = 'INVALID_LIMITS';
    IF COALESCE(pMaxSingle, 0) <= 0 OR pDailyLimit IS NULL OR pDailyLimit NOT BETWEEN pMaxSingle AND 1000000 THEN
        LEAVE proc;
    END IF;

    START TRANSACTION;
    SELECT COUNT(*) INTO vLocked FROM kyc_tiers FOR UPDATE;
    IF NOT EXISTS (SELECT 1 FROM kyc_tiers WHERE tierId = pTierId)
       OR EXISTS (SELECT 1 FROM kyc_tiers WHERE
           (tierId < pTierId AND (maxSingleTransfer > pMaxSingle OR dailyTransferLimit > pDailyLimit))
           OR (tierId > pTierId AND (maxSingleTransfer < pMaxSingle OR dailyTransferLimit < pDailyLimit))) THEN
        ROLLBACK; LEAVE proc;
    END IF;
    UPDATE kyc_tiers SET maxSingleTransfer = pMaxSingle, dailyTransferLimit = pDailyLimit WHERE tierId = pTierId;
    CALL usp_WriteAudit(pActorUserId, 'TierLimitsChanged', 'Tier', pTierId, 'Success',
                        JSON_OBJECT('maxSingle', pMaxSingle, 'dailyLimit', pDailyLimit));
    SET pResultCode = 'OK';
    COMMIT;
END//

DROP PROCEDURE IF EXISTS usp_ChangeCustomerTier//
CREATE PROCEDURE usp_ChangeCustomerTier(IN pActorUserId INT, IN pCustomerId INT, IN pTierId TINYINT UNSIGNED,
    IN pReason VARCHAR(500), OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vEligible INT DEFAULT 0;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    SET pResultCode = 'FORBIDDEN';
    IF NOT fn_HasActiveRole(pActorUserId, 'Administrator') THEN LEAVE proc; END IF;

    START TRANSACTION;
    SELECT COUNT(*) INTO vEligible FROM customers
    WHERE customerId = pCustomerId AND status = 'Active' AND (riskLevel <> 'High' OR pTierId = 1)
      AND EXISTS (SELECT 1 FROM kyc_tiers WHERE tierId = pTierId)
    FOR UPDATE;
    IF vEligible = 0 THEN
        ROLLBACK; SET pResultCode = 'TIER_NOT_ALLOWED'; LEAVE proc;
    END IF;
    UPDATE customers SET tierId = pTierId WHERE customerId = pCustomerId;
    CALL usp_WriteAudit(pActorUserId, 'CustomerTierChanged', 'Customer', pCustomerId, 'Success',
                        JSON_OBJECT('tierId', pTierId, 'reason', TRIM(pReason)));
    SET pResultCode = 'OK';
    COMMIT;
END//

-- Deposit from Bank Funding (account 1) with idempotency per (user, key).
DROP PROCEDURE IF EXISTS usp_RecordDeposit//
CREATE PROCEDURE usp_RecordDeposit(IN pActorUserId INT, IN pAccountId INT, IN pAmount DECIMAL(18,2),
    IN pDescription VARCHAR(140), IN pIdempotencyKey CHAR(36), OUT pReferenceNo VARCHAR(20), OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vHash BINARY(32);
    DECLARE vPriorHash BINARY(32);
    DECLARE vPriorType VARCHAR(8);
    DECLARE vPriorCode VARCHAR(30);
    DECLARE vTransfer BIGINT;
    DECLARE vNow DATETIME(3) DEFAULT NOW(3);
    DECLARE vFunding INT;
    DECLARE vDestinationBalance DECIMAL(18,2);
    DECLARE vWallet DECIMAL(18,2);
    DECLARE vPrefix VARCHAR(13);
    DECLARE vNext INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    SET pReferenceNo = NULL;
    SET pResultCode = 'FORBIDDEN';
    IF NOT fn_HasActiveRole(pActorUserId, 'OperationsOfficer') THEN LEAVE proc; END IF;
    SET pResultCode = 'INVALID_INPUT';
    IF COALESCE(pAmount, 0) NOT BETWEEN 0.01 AND 1000000 OR pIdempotencyKey IS NULL
       OR pIdempotencyKey = '00000000-0000-0000-0000-000000000000' OR NULLIF(TRIM(pDescription), '') IS NULL THEN
        LEAVE proc;
    END IF;

    SET vHash = UNHEX(SHA2(CONCAT('Deposit|', pAccountId, '|', pAmount, '|', TRIM(pDescription)), 256));
    START TRANSACTION;
    SELECT requestHash, operationType, resultCode, transferId INTO vPriorHash, vPriorType, vPriorCode, vTransfer
    FROM idempotency_records WHERE userId = pActorUserId AND idempotencyKey = pIdempotencyKey FOR UPDATE;
    IF vPriorHash IS NOT NULL THEN
        IF vPriorType <> 'Deposit' OR vPriorHash <> vHash THEN
            SET pResultCode = 'IDEMPOTENCY_MISMATCH';
        ELSE
            SET pReferenceNo = (SELECT referenceNo FROM transfers WHERE transferId = vTransfer);
            SET pResultCode = COALESCE(vPriorCode, 'REQUEST_IN_PROGRESS');
        END IF;
        COMMIT;
        LEAVE proc;
    END IF;

    SELECT accountId INTO vFunding FROM accounts WHERE accountId = 1 AND isInternal = TRUE AND status = 'Active' FOR UPDATE;
    SELECT a.balance, w.maxBalance INTO vDestinationBalance, vWallet
    FROM accounts a LEFT JOIN wallet_accounts w ON w.accountId = a.accountId
    WHERE a.accountId = pAccountId AND a.isInternal = FALSE AND a.status = 'Active'
    FOR UPDATE OF a;
    SET pResultCode = CASE WHEN vFunding IS NULL THEN 'FUNDING_NOT_FOUND'
        WHEN vDestinationBalance IS NULL THEN 'ACCOUNT_NOT_ACTIVE'
        WHEN vWallet IS NOT NULL AND vDestinationBalance + pAmount > vWallet THEN 'WALLET_MAX_EXCEEDED'
        ELSE 'OK' END;
    IF pResultCode <> 'OK' THEN
        ROLLBACK; LEAVE proc;
    END IF;

    SET vPrefix = CONCAT('TRX-', DATE_FORMAT(vNow, '%Y%m%d'), '-');
    SELECT COALESCE(MAX(CAST(RIGHT(referenceNo, 6) AS UNSIGNED)), 0) + 1 INTO vNext
    FROM transfers WHERE referenceNo LIKE CONCAT(vPrefix, '%') AND RIGHT(referenceNo, 6) REGEXP '^[0-9]{6}$'
    FOR UPDATE;
    IF vNext > 999999 THEN
        ROLLBACK; SET pResultCode = 'REFERENCE_EXHAUSTED'; LEAVE proc;
    END IF;
    SET pReferenceNo = CONCAT(vPrefix, LPAD(vNext, 6, '0'));
    INSERT INTO transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description,
                          status, initiatedBy, requestedAt, completedAt)
    VALUES (pReferenceNo, 'Deposit', vFunding, pAccountId, pAmount, TRIM(pDescription), 'Completed', pActorUserId, vNow, vNow);
    SET vTransfer = LAST_INSERT_ID();
    UPDATE accounts SET balance = balance + IF(accountId = vFunding, -pAmount, pAmount) WHERE accountId IN (vFunding, pAccountId);
    INSERT INTO ledger_entries(transferId, accountId, entryType, amount, balanceAfter, postedAt)
    SELECT vTransfer, accountId, IF(accountId = vFunding, 'Debit', 'Credit'), pAmount, balance, vNow
    FROM accounts WHERE accountId IN (vFunding, pAccountId);
    INSERT INTO idempotency_records(userId, idempotencyKey, operationType, requestHash, resultStatus, resultCode, transferId, createdAt)
    VALUES (pActorUserId, pIdempotencyKey, 'Deposit', vHash, 'Completed', 'OK', vTransfer, vNow);
    CALL usp_WriteAudit(pActorUserId, 'DepositRecorded', 'Transfer', vTransfer, 'Success', NULL);
    COMMIT;
END//

DROP PROCEDURE IF EXISTS usp_ReadAccounts//
CREATE PROCEDURE usp_ReadAccounts(IN pActorUserId INT, IN pPart VARCHAR(12), IN pCustomerId INT,
    IN pTerm VARCHAR(256), IN pNumber CHAR(12))
BEGIN
    DECLARE vOps BOOLEAN DEFAULT fn_HasActiveRole(pActorUserId, 'OperationsOfficer');
    DECLARE vAdmin BOOLEAN DEFAULT fn_HasActiveRole(pActorUserId, 'Administrator');
    DECLARE vCustomer BOOLEAN DEFAULT fn_HasActiveRole(pActorUserId, 'Customer');
    DECLARE vLimit INT DEFAULT IF(pPart = 'Activity', 5, 250);
    IF pPart = 'Tiers' AND vAdmin THEN
        SELECT tierId, maxSingleTransfer, dailyTransferLimit FROM kyc_tiers ORDER BY tierId;
    ELSEIF pPart = 'Options' AND vOps THEN
        SELECT a.accountId, a.accountNumber, a.customerId, c.fullName, a.accountType, a.status
        FROM accounts a JOIN customers c ON c.customerId = a.customerId
        WHERE a.status <> 'Closed' AND (pNumber IS NULL OR a.accountNumber = pNumber)
        ORDER BY c.fullName, a.accountNumber;
    ELSEIF pPart IN ('Customers', 'Profile') AND (vOps OR vAdmin OR (vCustomer AND pPart = 'Profile')) THEN
        SELECT c.customerId, c.fullName, c.email, c.phone, c.city, c.status, c.riskLevel, c.tierId,
               t.maxSingleTransfer, t.dailyTransferLimit
        FROM vw_CustomerSearch c LEFT JOIN kyc_tiers t ON t.tierId = c.tierId
        WHERE (vOps OR vAdmin OR c.userId = pActorUserId)
          AND (pCustomerId IS NULL OR c.customerId = pCustomerId)
          AND (pTerm IS NULL OR c.fullName LIKE CONCAT('%', pTerm, '%') OR c.email LIKE CONCAT('%', pTerm, '%')
               OR c.phone LIKE CONCAT('%', pTerm, '%')
               OR EXISTS (SELECT 1 FROM accounts a WHERE a.customerId = c.customerId AND a.accountNumber LIKE CONCAT('%', pTerm, '%')))
        ORDER BY c.fullName, c.customerId;
    ELSEIF pPart = 'Accounts' AND (vOps OR vCustomer) THEN
        SELECT accountId, accountNumber, customerId, accountType, status, balance, overdraftLimit, interestRateLabel,
               maxBalance, remainingDaily, remainingWithdrawals
        FROM vw_MyAccounts
        WHERE (vOps OR userId = pActorUserId) AND (pCustomerId IS NULL OR customerId = pCustomerId)
        ORDER BY accountNumber;
    ELSEIF pPart IN ('Activity', 'History') AND (vOps OR vCustomer) THEN
        SELECT t.referenceNo, t.requestedAt, COALESCE(t.description, t.transferType), t.amount,
               (t.sourceAccountId = a.accountId) AS outgoing
        FROM accounts a JOIN customers c ON c.customerId = a.customerId
        JOIN transfers t ON a.accountId IN (t.sourceAccountId, t.destinationAccountId)
        WHERE a.accountNumber = pNumber AND (vOps OR c.userId = pActorUserId)
          AND t.status IN ('Completed', 'Reversed')
        ORDER BY t.requestedAt DESC, t.transferId DESC
        LIMIT vLimit;
    END IF;
END//

-- ---------------------------------------------------------------------
-- Transfers & ledger (FR-15..FR-21, FR-30)
-- ---------------------------------------------------------------------
-- validate, idempotency, lock in order, double-entry, audit, fraud rules (all in one transaction)
DROP PROCEDURE IF EXISTS usp_TransferFunds//
CREATE PROCEDURE usp_TransferFunds(IN pActorUserId INT, IN pFromAccountId INT, IN pToAccountNumber CHAR(12),
    IN pAmount DECIMAL(18,2), IN pDescription VARCHAR(140), IN pIdempotencyKey CHAR(36),
    OUT pReferenceNo VARCHAR(20), OUT pNewBalance DECIMAL(18,2), OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vHash BINARY(32);
    DECLARE vToId INT;
    DECLARE vTransferId BIGINT;
    DECLARE vCode VARCHAR(30) DEFAULT NULL;
    DECLARE vPrevHash BINARY(32);
    DECLARE vPrevId BIGINT;
    DECLARE vPrevCode VARCHAR(30);
    DECLARE vLocked INT;
    DECLARE vFromStatus VARCHAR(6);
    DECLARE vFromBal DECIMAL(18,2);
    DECLARE vFromType VARCHAR(8);
    DECLARE vOwnerUser INT;
    DECLARE vTierSingle DECIMAL(18,2);
    DECLARE vTierDaily DECIMAL(18,2);
    DECLARE vOverdraft DECIMAL(18,2) DEFAULT 0;
    DECLARE vSentToday DECIMAL(18,2);
    DECLARE vAlerts INT;
    DECLARE vFraudCode VARCHAR(30);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;

    SET pReferenceNo = NULL;
    SET pNewBalance = NULL;
    SET vHash = UNHEX(SHA2(CONCAT(COALESCE(pFromAccountId, ''), '|', COALESCE(pToAccountNumber, ''), '|',
                                  COALESCE(pAmount, ''), '|', COALESCE(pDescription, '')), 256));
    SET vToId = (SELECT accountId FROM accounts WHERE accountNumber = pToAccountNumber);

    START TRANSACTION;
    -- idempotency (FR-19): same user + key returns the first result; different request = conflict
    SELECT requestHash, transferId, resultCode INTO vPrevHash, vPrevId, vPrevCode
    FROM idempotency_records WHERE userId = pActorUserId AND idempotencyKey = pIdempotencyKey FOR UPDATE;
    IF vPrevHash IS NOT NULL THEN
        COMMIT;
        IF vPrevHash <> vHash THEN
            SET pResultCode = 'IDEMPOTENCY_CONFLICT';
            LEAVE proc;
        END IF;
        SET pReferenceNo = (SELECT referenceNo FROM transfers WHERE transferId = vPrevId);
        SET pNewBalance = (SELECT balance FROM accounts WHERE accountId = pFromAccountId);
        SET pResultCode = IF(vPrevCode = 'OK', 'ALREADY_PROCESSED', COALESCE(vPrevCode, 'DUPLICATE_REQUEST'));
        LEAVE proc;
    END IF;

    -- lock both accounts in accountId order (NFR-03: no deadlocks, no overspending).
    -- InnoDB reads a primary-key IN list in ascending key order, so the locks are taken in accountId order.
    SELECT COUNT(*) INTO vLocked FROM accounts
    WHERE accountId IN (pFromAccountId, COALESCE(vToId, -1)) FOR UPDATE;

    -- validation (FR-16)
    SELECT a.status, a.balance, a.accountType, c.userId, t.maxSingleTransfer, t.dailyTransferLimit, COALESCE(ch.overdraftLimit, 0)
      INTO vFromStatus, vFromBal, vFromType, vOwnerUser, vTierSingle, vTierDaily, vOverdraft
    FROM accounts a
    JOIN customers c ON c.customerId = a.customerId
    JOIN kyc_tiers t ON t.tierId = c.tierId
    LEFT JOIN checking_accounts ch ON ch.accountId = a.accountId
    WHERE a.accountId = pFromAccountId;
    SET vSentToday = (SELECT COALESCE(SUM(amount), 0) FROM transfers
                      WHERE sourceAccountId = pFromAccountId AND status = 'Completed' AND transferType = 'Internal'
                        AND requestedAt >= CURDATE());

    IF vOwnerUser IS NULL OR vOwnerUser <> pActorUserId THEN SET vCode = 'NOT_ACCOUNT_OWNER';
    ELSEIF vToId IS NULL THEN SET vCode = 'RECIPIENT_NOT_FOUND';
    ELSEIF vToId = pFromAccountId THEN SET vCode = 'SAME_ACCOUNT';
    ELSEIF vFromStatus <> 'Active' THEN SET vCode = 'ACCOUNT_NOT_ACTIVE';
    ELSEIF (SELECT status FROM accounts WHERE accountId = vToId) <> 'Active' THEN SET vCode = 'RECIPIENT_NOT_ACTIVE';
    ELSEIF pAmount IS NULL OR pAmount <= 0 THEN SET vCode = 'INVALID_AMOUNT';
    ELSEIF pAmount > vTierSingle THEN SET vCode = 'LIMIT_SINGLE_EXCEEDED';
    ELSEIF vSentToday + pAmount > vTierDaily THEN SET vCode = 'LIMIT_DAILY_EXCEEDED';
    ELSEIF vFromType = 'Savings' AND (SELECT COUNT(*) FROM transfers WHERE sourceAccountId = pFromAccountId
             AND status = 'Completed' AND requestedAt >= DATE_FORMAT(CURDATE(), '%Y-%m-01'))
             >= (SELECT monthlyWithdrawalLimit FROM savings_accounts WHERE accountId = pFromAccountId) THEN
        SET vCode = 'SAVINGS_WITHDRAWAL_LIMIT';
    ELSEIF vFromBal - pAmount < -vOverdraft THEN SET vCode = 'INSUFFICIENT_FUNDS';
    ELSEIF EXISTS (SELECT 1 FROM wallet_accounts w JOIN accounts a ON a.accountId = w.accountId
                   WHERE w.accountId = vToId AND a.balance + pAmount > w.maxBalance) THEN
        SET vCode = 'WALLET_LIMIT_EXCEEDED';
    END IF;

    SET pReferenceNo = CONCAT('TRX-', DATE_FORMAT(NOW(), '%y%m%d'), '-', fn_RandomHex8());
    IF vCode IS NOT NULL THEN
        -- Rejected: stored with its reason, never posted to the ledger.
        -- Attempts on someone else's account, an unknown/same recipient or an out-of-range amount are not
        -- stored as transfers (they would break table rules or show in the victim's history); they are
        -- still recorded in idempotency_records and audit_logs.
        IF vCode NOT IN ('NOT_ACCOUNT_OWNER', 'RECIPIENT_NOT_FOUND', 'SAME_ACCOUNT') AND pAmount > 0 AND pAmount <= 1000000 THEN
            INSERT INTO transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description,
                                  status, rejectionCode, initiatedBy)
            VALUES (pReferenceNo, 'Internal', pFromAccountId, vToId, pAmount, pDescription, 'Rejected', vCode, pActorUserId);
            SET vTransferId = LAST_INSERT_ID();
        ELSE
            SET pReferenceNo = NULL;
        END IF;
        INSERT INTO idempotency_records(userId, idempotencyKey, operationType, requestHash, resultStatus, resultCode, transferId)
        VALUES (pActorUserId, pIdempotencyKey, 'Internal', vHash, 'Rejected', vCode, vTransferId);
        CALL usp_WriteAudit(pActorUserId, 'TransferRejected', 'Transfer', COALESCE(pReferenceNo, CAST(pFromAccountId AS CHAR)),
                            IF(vCode = 'NOT_ACCOUNT_OWNER', 'Denied', 'Failed'),
                            JSON_OBJECT('rejectionCode', vCode, 'fromAccountId', pFromAccountId,
                                        'toAccountNumber', pToAccountNumber, 'amount', pAmount));
        COMMIT;
        SET pNewBalance = IF(vCode = 'NOT_ACCOUNT_OWNER', NULL, vFromBal);
        SET pResultCode = vCode;
        LEAVE proc;
    END IF;

    -- Completed: transfer + both balances + Debit/Credit with running balance (FR-17, FR-18)
    INSERT INTO transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description,
                          status, initiatedBy, completedAt)
    VALUES (pReferenceNo, 'Internal', pFromAccountId, vToId, pAmount, pDescription, 'Completed', pActorUserId, NOW(3));
    SET vTransferId = LAST_INSERT_ID();
    UPDATE accounts SET balance = balance - pAmount WHERE accountId = pFromAccountId;
    UPDATE accounts SET balance = balance + pAmount WHERE accountId = vToId;
    INSERT INTO ledger_entries(transferId, accountId, entryType, amount, balanceAfter)
    SELECT vTransferId, pFromAccountId, 'Debit', pAmount, balance FROM accounts WHERE accountId = pFromAccountId
    UNION ALL
    SELECT vTransferId, vToId, 'Credit', pAmount, balance FROM accounts WHERE accountId = vToId;
    INSERT INTO idempotency_records(userId, idempotencyKey, operationType, requestHash, resultStatus, resultCode, transferId)
    VALUES (pActorUserId, pIdempotencyKey, 'Internal', vHash, 'Completed', 'OK', vTransferId);
    CALL usp_WriteAudit(pActorUserId, 'TransferCompleted', 'Transfer', pReferenceNo, 'Success', NULL);
    CALL usp_EvaluateFraudRules(vTransferId, vAlerts, vFraudCode);
    COMMIT;
    SET pNewBalance = (SELECT balance FROM accounts WHERE accountId = pFromAccountId);
    SET pResultCode = 'OK';
END//

-- reversal = a new opposite transfer; the original ledger rows are never edited (append-only)
DROP PROCEDURE IF EXISTS usp_ReverseTransfer//
CREATE PROCEDURE usp_ReverseTransfer(IN pActorUserId INT, IN pReferenceNo VARCHAR(20), IN pReason VARCHAR(140),
    OUT pReversalRef VARCHAR(20), OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vId BIGINT;
    DECLARE vSrc INT;
    DECLARE vDst INT;
    DECLARE vAmt DECIMAL(18,2);
    DECLARE vStatus VARCHAR(9);
    DECLARE vType VARCHAR(8);
    DECLARE vLocked INT;
    DECLARE vNewId BIGINT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    SET pReversalRef = NULL;
    -- FR-20: only an active administrator may reverse (enforced here, not only by the website).
    IF NOT fn_HasActiveRole(pActorUserId, 'Administrator') THEN
        SET pResultCode = 'FORBIDDEN';
        LEAVE proc;
    END IF;
    IF pReason IS NULL OR CHAR_LENGTH(TRIM(pReason)) < 10 THEN
        SET pResultCode = 'REASON_REQUIRED';
        LEAVE proc;
    END IF;
    START TRANSACTION;
    SELECT transferId, sourceAccountId, destinationAccountId, amount, status, transferType
      INTO vId, vSrc, vDst, vAmt, vStatus, vType
    FROM transfers WHERE referenceNo = pReferenceNo FOR UPDATE;
    IF vId IS NULL THEN
        ROLLBACK; SET pResultCode = 'TRANSFER_NOT_FOUND'; LEAVE proc;
    END IF;
    IF vStatus <> 'Completed' OR vType = 'Reversal' OR EXISTS (SELECT 1 FROM transfers WHERE reversalOfId = vId) THEN
        ROLLBACK; SET pResultCode = 'NOT_REVERSIBLE'; LEAVE proc;
    END IF;
    SELECT COUNT(*) INTO vLocked FROM accounts WHERE accountId IN (vSrc, vDst) FOR UPDATE;
    IF (SELECT balance FROM accounts WHERE accountId = vDst) < vAmt AND vDst <> 1 THEN
        ROLLBACK; SET pResultCode = 'INSUFFICIENT_FUNDS'; LEAVE proc;
    END IF;
    SET pReversalRef = CONCAT('REV-', DATE_FORMAT(NOW(), '%y%m%d'), '-', fn_RandomHex8());
    INSERT INTO transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description, status,
                          initiatedBy, reversalOfId, completedAt)
    VALUES (pReversalRef, 'Reversal', vDst, vSrc, vAmt, pReason, 'Completed', pActorUserId, vId, NOW(3));
    SET vNewId = LAST_INSERT_ID();
    UPDATE transfers SET status = 'Reversed' WHERE transferId = vId;
    UPDATE accounts SET balance = balance - vAmt WHERE accountId = vDst;
    UPDATE accounts SET balance = balance + vAmt WHERE accountId = vSrc;
    INSERT INTO ledger_entries(transferId, accountId, entryType, amount, balanceAfter)
    SELECT vNewId, vDst, 'Debit', vAmt, balance FROM accounts WHERE accountId = vDst
    UNION ALL SELECT vNewId, vSrc, 'Credit', vAmt, balance FROM accounts WHERE accountId = vSrc;
    CALL usp_WriteAudit(pActorUserId, 'TransferReversed', 'Transfer', pReferenceNo, 'Success',
                        JSON_OBJECT('reversalRef', pReversalRef, 'amount', vAmt, 'reason', pReason));
    COMMIT;
    SET pResultCode = 'OK';
END//

-- generate N synthetic internal transfers through usp_TransferFunds (so every rule still applies)
DROP PROCEDURE IF EXISTS usp_GenerateDemoData//
CREATE PROCEDURE usp_GenerateDemoData(IN pActorUserId INT, IN pCount INT, OUT pCreated INT, OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vI INT DEFAULT 0;
    DECLARE vFrom INT;
    DECLARE vUser INT;
    DECLARE vTo CHAR(12);
    DECLARE vAmt DECIMAL(18,2);
    DECLARE vRef VARCHAR(20);
    DECLARE vBal DECIMAL(18,2);
    DECLARE vCode VARCHAR(30);
    SET pCreated = 0;
    IF pCount IS NULL OR pCount NOT BETWEEN 1 AND 200 THEN
        SET pResultCode = 'INVALID_COUNT';
        LEAVE proc;
    END IF;
    WHILE vI < pCount DO
        SET vFrom = NULL; SET vUser = NULL; SET vTo = NULL;
        SELECT a.accountId, c.userId INTO vFrom, vUser FROM accounts a JOIN customers c ON c.customerId = a.customerId
        WHERE a.accountType = 'Checking' AND a.status = 'Active' AND a.balance > 500 ORDER BY RAND() LIMIT 1;
        SELECT accountNumber INTO vTo FROM accounts
        WHERE accountType = 'Checking' AND status = 'Active' AND isInternal = FALSE AND accountId <> vFrom
        ORDER BY RAND() LIMIT 1;
        SET vAmt = ROUND(50 + RAND() * 400, 2);
        IF vFrom IS NOT NULL AND vTo IS NOT NULL THEN
            CALL usp_TransferFunds(vUser, vFrom, vTo, vAmt, 'Generated demo transfer', UUID(), vRef, vBal, vCode);
            IF vCode = 'OK' THEN SET pCreated = pCreated + 1; END IF;
        END IF;
        SET vI = vI + 1;
    END WHILE;
    CALL usp_WriteAudit(pActorUserId, 'DemoDataGenerated', 'Transfer', NULL, 'Success', NULL);
    SET pResultCode = 'OK';
END//

-- Row counts for the Demo data page (sys.tables/sys.partitions in SQL Server; information_schema.tables
-- only has estimates for InnoDB, so the counts are exact here).
DROP PROCEDURE IF EXISTS usp_TableRowCounts//
CREATE PROCEDURE usp_TableRowCounts()
BEGIN
    SELECT 'accounts' AS tableName, COUNT(*) AS `rows` FROM accounts
    UNION ALL SELECT 'alert_transfers', COUNT(*) FROM alert_transfers
    UNION ALL SELECT 'alerts', COUNT(*) FROM alerts
    UNION ALL SELECT 'audit_logs', COUNT(*) FROM audit_logs
    UNION ALL SELECT 'case_notes', COUNT(*) FROM case_notes
    UNION ALL SELECT 'checking_accounts', COUNT(*) FROM checking_accounts
    UNION ALL SELECT 'compliance_cases', COUNT(*) FROM compliance_cases
    UNION ALL SELECT 'customers', COUNT(*) FROM customers
    UNION ALL SELECT 'fraud_rules', COUNT(*) FROM fraud_rules
    UNION ALL SELECT 'idempotency_records', COUNT(*) FROM idempotency_records
    UNION ALL SELECT 'kyc_applications', COUNT(*) FROM kyc_applications
    UNION ALL SELECT 'kyc_documents', COUNT(*) FROM kyc_documents
    UNION ALL SELECT 'kyc_tiers', COUNT(*) FROM kyc_tiers
    UNION ALL SELECT 'ledger_entries', COUNT(*) FROM ledger_entries
    UNION ALL SELECT 'reconciliation_exceptions', COUNT(*) FROM reconciliation_exceptions
    UNION ALL SELECT 'reconciliation_runs', COUNT(*) FROM reconciliation_runs
    UNION ALL SELECT 'roles', COUNT(*) FROM roles
    UNION ALL SELECT 'savings_accounts', COUNT(*) FROM savings_accounts
    UNION ALL SELECT 'screening_results', COUNT(*) FROM screening_results
    UNION ALL SELECT 'transfers', COUNT(*) FROM transfers
    UNION ALL SELECT 'user_roles', COUNT(*) FROM user_roles
    UNION ALL SELECT 'users', COUNT(*) FROM users
    UNION ALL SELECT 'wallet_accounts', COUNT(*) FROM wallet_accounts
    UNION ALL SELECT 'watchlist_entries', COUNT(*) FROM watchlist_entries;
END//

DELIMITER ;
