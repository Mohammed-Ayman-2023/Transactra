USE Transactra;
GO
CREATE OR ALTER PROCEDURE dbo.usp_WriteAudit
    @ActorUserId INT, @ActionType VARCHAR(40), @EntityType VARCHAR(30),
    @EntityId VARCHAR(30) = NULL, @Outcome VARCHAR(7) = 'Success', @Details NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT dbo.audit_logs(performedBy, actionType, entityType, entityId, outcome, details)
    VALUES (@ActorUserId, @ActionType, @EntityType, @EntityId, @Outcome, @Details);
END;
GO
-- Preserve the compliance team's implementation on subsequent foundation runs.
IF OBJECT_ID('dbo.usp_EvaluateFraudRules', 'P') IS NULL
    EXEC(N'CREATE PROCEDURE dbo.usp_EvaluateFraudRules
        @TransferId BIGINT, @AlertsCreated INT OUTPUT, @ResultCode VARCHAR(30) OUTPUT
    AS BEGIN SET NOCOUNT ON; SET @AlertsCreated = 0; SET @ResultCode = ''OK''; END;');
GO
CREATE OR ALTER FUNCTION dbo.fn_MaskName(@Name NVARCHAR(100))
RETURNS NVARCHAR(100)
AS
BEGIN
    DECLARE @rest NVARCHAR(101) = TRIM(@Name) + ' ', @masked NVARCHAR(100) = N'';
    WHILE LEN(@rest) > 0
    BEGIN
        DECLARE @space INT = CHARINDEX(' ', @rest);
        SET @masked += CASE WHEN @masked = '' THEN LEFT(@rest, @space - 1) ELSE ' ' + LEFT(@rest, 1) + '***' END;
        SET @rest = LTRIM(SUBSTRING(@rest, @space + 1, 101));
    END;
    RETURN @masked;
END;
GO
