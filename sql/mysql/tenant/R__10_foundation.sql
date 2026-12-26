-- Applied to every organization database by the migration runner (src/Transactra.Web/Platform/Migrator.cs)
-- and by build_database_mysql.sql for the single-database build. No USE statement: runs in the current database.
-- =====================================================================
-- Transactra (MySQL): shared helpers used by every procedure.
-- Port of sql/procedures/00_foundation.sql + fn_HasActiveRole from 20_onboarding.sql.
-- =====================================================================
DELIMITER //

-- Append one audit row. Callers always pass all six arguments (MySQL has no default parameters).
DROP PROCEDURE IF EXISTS usp_WriteAudit//
CREATE PROCEDURE usp_WriteAudit(IN pActorUserId INT, IN pActionType VARCHAR(40), IN pEntityType VARCHAR(30),
    IN pEntityId VARCHAR(30), IN pOutcome VARCHAR(7), IN pDetails LONGTEXT)
BEGIN
    INSERT INTO audit_logs(performedBy, actionType, entityType, entityId, outcome, details, occurredAt)
    VALUES (pActorUserId, pActionType, pEntityType, pEntityId, COALESCE(pOutcome, 'Success'), pDetails, NOW(3));
END//

-- 'Mona Hassan Shaker' -> 'Mona H*** S***'. NULL stays NULL so callers' COALESCE(..., 'Transactra Bank') works.
DROP FUNCTION IF EXISTS fn_MaskName//
CREATE FUNCTION fn_MaskName(pName VARCHAR(100)) RETURNS VARCHAR(100)
DETERMINISTIC NO SQL
BEGIN
    DECLARE vRest VARCHAR(101);
    DECLARE vMasked VARCHAR(100) DEFAULT '';
    DECLARE vSpace INT;
    IF pName IS NULL THEN RETURN NULL; END IF;
    SET vRest = CONCAT(TRIM(pName), ' ');
    WHILE CHAR_LENGTH(TRIM(vRest)) > 0 DO
        SET vSpace = LOCATE(' ', vRest);
        SET vMasked = CASE WHEN vMasked = '' THEN LEFT(vRest, vSpace - 1)
                           ELSE CONCAT(vMasked, ' ', LEFT(vRest, 1), '***') END;
        SET vRest = LTRIM(SUBSTRING(vRest, vSpace + 1));
    END WHILE;
    RETURN vMasked;
END//

DROP FUNCTION IF EXISTS fn_HasActiveRole//
CREATE FUNCTION fn_HasActiveRole(pUserId INT, pRole VARCHAR(20)) RETURNS BOOLEAN
READS SQL DATA
BEGIN
    RETURN EXISTS (
        SELECT 1 FROM users u
        JOIN user_roles ur ON ur.userId = u.userId
        JOIN roles r ON r.roleId = ur.roleId
        WHERE u.userId = pUserId AND u.status = 'Active' AND r.name = pRole);
END//

-- 'a, b ,c' -> '["a"," b ","c"]' for JSON_TABLE (replaces STRING_SPLIT). Quotes/backslashes are dropped.
DROP FUNCTION IF EXISTS fn_CsvToJson//
CREATE FUNCTION fn_CsvToJson(pCsv VARCHAR(1000)) RETURNS VARCHAR(2100)
DETERMINISTIC NO SQL
BEGIN
    RETURN CONCAT('["', REPLACE(REPLACE(REPLACE(COALESCE(pCsv, ''), '\\', ''), '"', ''), ',', '","'), '"]');
END//

-- Eight random upper-case hex characters (RIGHT(CONVERT(VARCHAR(36), NEWID()), 8) in SQL Server).
-- UUID() alone is not random enough here: its last characters are the server's node id.
DROP FUNCTION IF EXISTS fn_RandomHex8//
CREATE FUNCTION fn_RandomHex8() RETURNS CHAR(8)
NOT DETERMINISTIC NO SQL
BEGIN
    RETURN UPPER(LEFT(SHA2(CONCAT(UUID(), RAND()), 256), 8));
END//

DELIMITER ;
