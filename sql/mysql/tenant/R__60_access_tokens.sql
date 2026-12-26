-- Applied to every organization database by the migration runner. Invitations, password resets and
-- "practice as" sign-ins for the training dataset. The website login can only EXECUTE these.
DELIMITER //

-- Issue a single-use token. Earlier unused tokens of the same purpose for the user are revoked.
DROP PROCEDURE IF EXISTS usp_CreateAuthToken//
CREATE PROCEDURE usp_CreateAuthToken(IN pActorUserId INT, IN pUserId INT, IN pPurpose VARCHAR(13),
    IN pTokenHash BINARY(32), IN pLifetimeMinutes INT, OUT pResultCode VARCHAR(30))
proc: BEGIN
    IF pPurpose NOT IN ('Invite', 'PasswordReset') OR pTokenHash IS NULL OR pLifetimeMinutes NOT BETWEEN 5 AND 20160 THEN
        SET pResultCode = 'INVALID_REQUEST'; LEAVE proc;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM users WHERE userId = pUserId AND status = 'Active') THEN
        SET pResultCode = 'USER_NOT_FOUND'; LEAVE proc;
    END IF;
    -- Invitations are issued by administrators; a password reset can be requested anonymously (pActorUserId NULL).
    IF pPurpose = 'Invite' AND NOT COALESCE(fn_HasActiveRole(pActorUserId, 'Administrator'), FALSE) THEN
        SET pResultCode = 'FORBIDDEN'; LEAVE proc;
    END IF;
    START TRANSACTION;
        UPDATE auth_tokens SET usedAt = NOW() WHERE userId = pUserId AND purpose = pPurpose AND usedAt IS NULL;
        INSERT INTO auth_tokens(userId, purpose, tokenHash, createdAt, expiresAt)
        VALUES (pUserId, pPurpose, pTokenHash, NOW(), NOW() + INTERVAL pLifetimeMinutes MINUTE);
        CALL usp_WriteAudit(pActorUserId, CONCAT(pPurpose, 'Issued'), 'User', CAST(pUserId AS CHAR), 'Success',
            JSON_OBJECT('expiresInMinutes', pLifetimeMinutes));
    COMMIT;
    SET pResultCode = 'OK';
END//

-- Redeem a token: sets the new password, clears any lockout and marks the token used.
DROP PROCEDURE IF EXISTS usp_ConsumeAuthToken//
CREATE PROCEDURE usp_ConsumeAuthToken(IN pTokenHash BINARY(32), IN pPurpose VARCHAR(13), IN pNewPasswordHash VARCHAR(512),
    OUT pUserId INT, OUT pResultCode VARCHAR(30))
proc: BEGIN
    DECLARE vTokenId BIGINT;
    DECLARE vExpires DATETIME;
    DECLARE vUsed DATETIME;
    SET pUserId = NULL;
    IF pNewPasswordHash IS NULL OR CHAR_LENGTH(pNewPasswordHash) < 20 THEN SET pResultCode = 'INVALID_REQUEST'; LEAVE proc; END IF;
    START TRANSACTION;
        SELECT tokenId, userId, expiresAt, usedAt INTO vTokenId, pUserId, vExpires, vUsed
        FROM auth_tokens WHERE tokenHash = pTokenHash AND purpose = pPurpose FOR UPDATE;
        IF vTokenId IS NULL THEN ROLLBACK; SET pUserId = NULL; SET pResultCode = 'TOKEN_INVALID'; LEAVE proc; END IF;
        IF vUsed IS NOT NULL OR vExpires <= NOW() THEN ROLLBACK; SET pUserId = NULL; SET pResultCode = 'TOKEN_EXPIRED'; LEAVE proc; END IF;
        IF NOT EXISTS (SELECT 1 FROM users WHERE userId = pUserId AND status = 'Active') THEN
            ROLLBACK; SET pUserId = NULL; SET pResultCode = 'USER_NOT_FOUND'; LEAVE proc;
        END IF;
        UPDATE auth_tokens SET usedAt = NOW() WHERE tokenId = vTokenId;
        UPDATE users SET passwordHash = pNewPasswordHash, mustChangePassword = FALSE, failedLoginCount = 0, lockoutEndAt = NULL
        WHERE userId = pUserId;
        CALL usp_WriteAudit(pUserId, CONCAT(pPurpose, 'Completed'), 'User', CAST(pUserId AS CHAR), 'Success', NULL);
    COMMIT;
    SET pResultCode = 'OK';
END//

-- Training: an administrator signs in as one of the seeded training personas. Only users created by the
-- training dataset (marked in training_personas) can be used, and every switch is audited.
DROP PROCEDURE IF EXISTS usp_StartPracticeSession//
CREATE PROCEDURE usp_StartPracticeSession(IN pActorUserId INT, IN pPersonaUserId INT, OUT pResultCode VARCHAR(30))
proc: BEGIN
    IF NOT COALESCE(fn_HasActiveRole(pActorUserId, 'Administrator'), FALSE) THEN
        CALL usp_WriteAudit(pActorUserId, 'PracticeAs', 'User', CAST(pPersonaUserId AS CHAR), 'Denied', NULL);
        SET pResultCode = 'FORBIDDEN'; LEAVE proc;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM training_personas p JOIN users u ON u.userId = p.userId
                   WHERE p.userId = pPersonaUserId AND u.status = 'Active') THEN
        SET pResultCode = 'USER_NOT_FOUND'; LEAVE proc;
    END IF;
    CALL usp_WriteAudit(pActorUserId, 'PracticeAs', 'User', CAST(pPersonaUserId AS CHAR), 'Success', NULL);
    SET pResultCode = 'OK';
END//

DELIMITER ;
