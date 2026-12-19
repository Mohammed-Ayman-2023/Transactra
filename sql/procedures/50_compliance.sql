-- =====================================================================
-- Transactra Phase 2: Fraud Engine, Alerts & Cases (#32, #33)
-- Requirements: FR-22, FR-23, FR-24, FR-25
-- Procedures:
--   * dbo.usp_EvaluateFraudRules  (exact existing stub signature!)
--   * dbo.usp_UpdateFraudRule
--   * dbo.usp_DismissAlert
--   * dbo.usp_CreateCase
--   * dbo.usp_UpdateCase
--   * dbo.usp_AddCaseNote
--   * dbo.usp_FreezeCaseAccount
-- =====================================================================
USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

-- =====================================================================
-- 1. Fraud Rules Engine (preserves stub signature called by transfers)
-- =====================================================================
CREATE OR ALTER PROCEDURE dbo.usp_EvaluateFraudRules
    @TransferId    BIGINT,
    @AlertsCreated INT OUTPUT,
    @ResultCode    VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @AlertsCreated = 0;
    SET @ResultCode = 'OK';

    DECLARE @ownTran BIT = IIF(@@TRANCOUNT = 0, 1, 0);
    DECLARE @saveName SYSNAME = 'sp_EvalFraudRules';

    BEGIN TRY
        IF @ownTran = 1 BEGIN TRANSACTION;
        ELSE SAVE TRANSACTION @saveName;

        DECLARE @SrcId INT, @DstId INT, @Amount DECIMAL(18,2),
                @TransferType VARCHAR(8), @Status VARCHAR(9),
                @RequestedAt DATETIME2(3), @SrcOpenedAt DATETIME2(0);

        SELECT @SrcId = t.sourceAccountId,
               @DstId = t.destinationAccountId,
               @Amount = t.amount,
               @TransferType = t.transferType,
               @Status = t.status,
               @RequestedAt = t.requestedAt,
               @SrcOpenedAt = a.openedAt
        FROM dbo.transfers t
        JOIN dbo.accounts a ON a.accountId = t.sourceAccountId
        WHERE t.transferId = @TransferId;

        IF @SrcId IS NULL
        BEGIN
            IF @ownTran = 1 ROLLBACK TRANSACTION;
            SET @ResultCode = 'NOT_FOUND';
            RETURN;
        END;

        -- Only evaluate posted internal transfers
        IF @TransferType <> 'Internal' OR @Status NOT IN ('Completed', 'Reversed')
        BEGIN
            IF @ownTran = 1 COMMIT TRANSACTION;
            SET @ResultCode = 'OK';
            RETURN;
        END;

        DECLARE @WindowEnd DATETIME2(0) = CAST(@RequestedAt AS DATETIME2(0));
        DECLARE @RuleId TINYINT, @Code VARCHAR(20), @Name NVARCHAR(60),
                @Severity VARCHAR(6), @ThresholdCount INT, @ThresholdAmount DECIMAL(18,2),
                @WindowMinutes INT;

        DECLARE rule_cur CURSOR LOCAL FAST_FORWARD FOR
            SELECT ruleId, code, name, severity, thresholdCount, thresholdAmount, windowMinutes
            FROM dbo.fraud_rules
            WHERE isActive = 1
            ORDER BY ruleId;

        OPEN rule_cur;
        FETCH NEXT FROM rule_cur INTO @RuleId, @Code, @Name, @Severity, @ThresholdCount, @ThresholdAmount, @WindowMinutes;

        WHILE @@FETCH_STATUS = 0
        BEGIN
            DECLARE @TargetAccountId INT = IIF(@Code = 'FAN_IN', @DstId, @SrcId);
            DECLARE @WindowStart DATETIME2(0) = DATEADD(minute, -@WindowMinutes, @WindowEnd);
            DECLARE @WindowStart3 DATETIME2(3) = DATEADD(minute, -@WindowMinutes, @RequestedAt);
            DECLARE @Triggered BIT = 0;
            DECLARE @Summary NVARCHAR(300) = NULL;

            IF @Code = 'LARGE_TRANSFER'
            BEGIN
                IF @ThresholdAmount IS NOT NULL AND @Amount >= @ThresholdAmount
                BEGIN
                    SET @Triggered = 1;
                    SET @Summary = CONCAT(N'Large transfer of ', FORMAT(@Amount, 'N2'), N' EGP met threshold >= ', FORMAT(@ThresholdAmount, 'N2'), N' EGP.');
                END;
            END
            ELSE IF @Code = 'VELOCITY'
            BEGIN
                DECLARE @OutCount INT = (
                    SELECT COUNT(*) FROM dbo.transfers x
                    WHERE x.sourceAccountId = @SrcId
                      AND x.transferType = 'Internal'
                      AND x.status IN ('Completed', 'Reversed')
                      AND x.requestedAt >= @WindowStart3
                      AND x.requestedAt <= @RequestedAt
                );
                IF @ThresholdCount IS NOT NULL AND @OutCount >= @ThresholdCount
                BEGIN
                    SET @Triggered = 1;
                    SET @Summary = CONCAT(@OutCount, N' outgoing transfers within ', @WindowMinutes, N' minutes (threshold >= ', @ThresholdCount, N').');
                END;
            END
            ELSE IF @Code = 'FAN_IN'
            BEGIN
                DECLARE @DistinctSenders INT = (
                    SELECT COUNT(DISTINCT x.sourceAccountId) FROM dbo.transfers x
                    WHERE x.destinationAccountId = @DstId
                      AND x.transferType = 'Internal'
                      AND x.status IN ('Completed', 'Reversed')
                      AND x.requestedAt >= @WindowStart3
                      AND x.requestedAt <= @RequestedAt
                );
                IF @ThresholdCount IS NOT NULL AND @DistinctSenders >= @ThresholdCount
                BEGIN
                    SET @Triggered = 1;
                    SET @Summary = CONCAT(@DistinctSenders, N' distinct senders to account within ', @WindowMinutes, N' minutes (threshold >= ', @ThresholdCount, N').');
                END;
            END
            ELSE IF @Code = 'NEW_ACCOUNT_LARGE'
            BEGIN
                IF @ThresholdAmount IS NOT NULL
                   AND @Amount >= @ThresholdAmount
                   AND @RequestedAt >= CAST(@SrcOpenedAt AS DATETIME2(3))
                   AND @RequestedAt <= DATEADD(minute, @WindowMinutes, CAST(@SrcOpenedAt AS DATETIME2(3)))
                BEGIN
                    SET @Triggered = 1;
                    SET @Summary = CONCAT(N'New account sent ', FORMAT(@Amount, 'N2'), N' EGP within ', @WindowMinutes, N' minutes of opening.');
                END;
            END
            ELSE IF @Code = 'ROUND_AMOUNTS'
            BEGIN
                IF @Amount % 1000 = 0 AND @ThresholdCount IS NOT NULL
                BEGIN
                    DECLARE @RoundCount INT = (
                        SELECT COUNT(*) FROM dbo.transfers x
                        WHERE x.sourceAccountId = @SrcId
                          AND x.transferType = 'Internal'
                          AND x.status IN ('Completed', 'Reversed')
                          AND x.amount % 1000 = 0
                          AND x.requestedAt >= @WindowStart3
                          AND x.requestedAt <= @RequestedAt
                    );
                    IF @RoundCount >= @ThresholdCount
                    BEGIN
                        SET @Triggered = 1;
                        SET @Summary = CONCAT(@RoundCount, N' round-thousand outgoing transfers within ', @WindowMinutes, N' minutes (threshold >= ', @ThresholdCount, N').');
                    END;
                END;
            END;

            -- Suppress duplicate open alert for the same rule + account inside overlapping window
            IF @Triggered = 1
               AND NOT EXISTS (
                   SELECT 1
                   FROM dbo.alerts a WITH (UPDLOCK, HOLDLOCK)
                   WHERE a.ruleId = @RuleId
                     AND a.accountId = @TargetAccountId
                     AND a.status IN ('New', 'UnderReview')
                     AND a.windowEnd >= @WindowStart
                     AND a.windowStart <= @WindowEnd
               )
            BEGIN
                INSERT dbo.alerts(ruleId, accountId, severity, status, summary, windowStart, windowEnd, createdAt)
                VALUES (@RuleId, @TargetAccountId, @Severity, 'New', @Summary, @WindowStart, @WindowEnd, SYSUTCDATETIME());

                DECLARE @NewAlertId INT = SCOPE_IDENTITY();

                -- Link triggering transfer and supporting window transfers
                INSERT dbo.alert_transfers(alertId, transferId)
                SELECT DISTINCT @NewAlertId, t.transferId
                FROM dbo.transfers t
                WHERE t.transferId = @TransferId
                   OR (
                       t.transferType = 'Internal'
                       AND t.status IN ('Completed', 'Reversed')
                       AND t.requestedAt >= @WindowStart3
                       AND t.requestedAt <= @RequestedAt
                       AND (
                           (@Code = 'FAN_IN' AND t.destinationAccountId = @DstId)
                           OR (@Code = 'VELOCITY' AND t.sourceAccountId = @SrcId)
                           OR (@Code = 'ROUND_AMOUNTS' AND t.sourceAccountId = @SrcId AND t.amount % 1000 = 0)
                       )
                   );

                DECLARE @AuditJson NVARCHAR(MAX) = (
                    SELECT @Code AS ruleCode, @TransferId AS transferId, @TargetAccountId AS accountId, @Severity AS severity
                    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
                );
                EXEC dbo.usp_WriteAudit NULL, 'AlertCreated', 'Alert', @NewAlertId, 'Success', @AuditJson;

                SET @AlertsCreated += 1;
            END;

            FETCH NEXT FROM rule_cur INTO @RuleId, @Code, @Name, @Severity, @ThresholdCount, @ThresholdAmount, @WindowMinutes;
        END;

        CLOSE rule_cur;
        DEALLOCATE rule_cur;

        IF @ownTran = 1 COMMIT TRANSACTION;
        SET @ResultCode = 'OK';
    END TRY
    BEGIN CATCH
        IF CURSOR_STATUS('local', 'rule_cur') >= 0
        BEGIN
            CLOSE rule_cur;
            DEALLOCATE rule_cur;
        END;
        IF @ownTran = 1 AND @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1
            ROLLBACK TRANSACTION @saveName;
        SET @AlertsCreated = 0;
        SET @ResultCode = 'UNEXPECTED_ERROR';
        IF @ownTran = 1 THROW;
    END CATCH;
END;
GO

-- =====================================================================
-- 2. Update Fraud Rule (Administrator only)
-- =====================================================================
CREATE OR ALTER PROCEDURE dbo.usp_UpdateFraudRule
    @ActorUserId     INT,
    @RuleId          TINYINT,
    @Severity        VARCHAR(6),
    @WindowMinutes   INT,
    @ThresholdCount  INT = NULL,
    @ThresholdAmount DECIMAL(18,2) = NULL,
    @IsActive        BIT,
    @ResultCode      VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @ResultCode = 'UNEXPECTED_ERROR';

    IF NOT EXISTS (
        SELECT 1 FROM dbo.users u
        JOIN dbo.user_roles ur ON ur.userId = u.userId
        JOIN dbo.roles r ON r.roleId = ur.roleId
        WHERE u.userId = @ActorUserId AND u.status = 'Active' AND r.name = 'Administrator'
    )
    BEGIN
        SET @ResultCode = 'FORBIDDEN';
        RETURN;
    END;

    IF @Severity NOT IN ('Low', 'Medium', 'High')
       OR @WindowMinutes NOT BETWEEN 1 AND 10080
       OR (@ThresholdCount IS NOT NULL AND @ThresholdCount NOT BETWEEN 1 AND 100)
       OR (@ThresholdAmount IS NOT NULL AND (@ThresholdAmount < 1 OR @ThresholdAmount > 1000000))
    BEGIN
        SET @ResultCode = 'INVALID_INPUT';
        RETURN;
    END;

    IF NOT EXISTS (SELECT 1 FROM dbo.fraud_rules WHERE ruleId = @RuleId)
    BEGIN
        SET @ResultCode = 'NOT_FOUND';
        RETURN;
    END;

    DECLARE @ownTran BIT = IIF(@@TRANCOUNT = 0, 1, 0);
    BEGIN TRY
        IF @ownTran = 1 BEGIN TRANSACTION;

        DECLARE @BeforeJson NVARCHAR(MAX) = (
            SELECT code, severity, windowMinutes, thresholdCount, thresholdAmount, isActive
            FROM dbo.fraud_rules WHERE ruleId = @RuleId
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        );

        UPDATE dbo.fraud_rules
        SET severity = @Severity,
            windowMinutes = @WindowMinutes,
            thresholdCount = @ThresholdCount,
            thresholdAmount = @ThresholdAmount,
            isActive = @IsActive
        WHERE ruleId = @RuleId;

        DECLARE @AfterJson NVARCHAR(MAX) = (
            SELECT code, severity, windowMinutes, thresholdCount, thresholdAmount, isActive
            FROM dbo.fraud_rules WHERE ruleId = @RuleId
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        );

        DECLARE @Details NVARCHAR(MAX) = CONCAT(N'{"before":', @BeforeJson, N',"after":', @AfterJson, N'}');
        EXEC dbo.usp_WriteAudit @ActorUserId, 'FraudRuleChanged', 'FraudRule', @RuleId, 'Success', @Details;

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

-- =====================================================================
-- 3. Dismiss / Close Alert
-- =====================================================================
CREATE OR ALTER PROCEDURE dbo.usp_DismissAlert
    @ActorUserId INT,
    @AlertId     INT,
    @Disposition VARCHAR(13) = 'FalsePositive',
    @Reason      NVARCHAR(500),
    @ResultCode  VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @ResultCode = 'UNEXPECTED_ERROR';

    IF NOT EXISTS (
        SELECT 1 FROM dbo.users u
        JOIN dbo.user_roles ur ON ur.userId = u.userId
        JOIN dbo.roles r ON r.roleId = ur.roleId
        WHERE u.userId = @ActorUserId AND u.status = 'Active'
          AND r.name IN ('ComplianceAnalyst', 'Administrator')
    )
    BEGIN
        SET @ResultCode = 'FORBIDDEN';
        RETURN;
    END;

    SET @Reason = LTRIM(RTRIM(@Reason));
    IF @Disposition NOT IN ('FalsePositive', 'Suspicious') OR LEN(@Reason) < 10
    BEGIN
        SET @ResultCode = 'INVALID_INPUT';
        RETURN;
    END;

    DECLARE @ownTran BIT = IIF(@@TRANCOUNT = 0, 1, 0);
    BEGIN TRY
        IF @ownTran = 1 BEGIN TRANSACTION;

        DECLARE @Status VARCHAR(11);
        SELECT @Status = status FROM dbo.alerts WITH (UPDLOCK, HOLDLOCK) WHERE alertId = @AlertId;
        IF @Status IS NULL
        BEGIN
            IF @ownTran = 1 ROLLBACK TRANSACTION;
            SET @ResultCode = 'NOT_FOUND';
            RETURN;
        END;
        IF @Status = 'Closed'
        BEGIN
            IF @ownTran = 1 ROLLBACK TRANSACTION;
            SET @ResultCode = 'ALREADY_CLOSED';
            RETURN;
        END;

        UPDATE dbo.alerts
        SET status = 'Closed',
            disposition = @Disposition,
            closedBy = @ActorUserId,
            closedAt = SYSUTCDATETIME()
        WHERE alertId = @AlertId;

        DECLARE @Details NVARCHAR(MAX) = (
            SELECT @Disposition AS disposition, @Reason AS reason
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        );
        EXEC dbo.usp_WriteAudit @ActorUserId, 'AlertClosed', 'Alert', @AlertId, 'Success', @Details;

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

-- =====================================================================
-- 4. Create Compliance Case from one or more alerts
-- =====================================================================
CREATE OR ALTER PROCEDURE dbo.usp_CreateCase
    @ActorUserId INT,
    @Title       NVARCHAR(100),
    @Priority    VARCHAR(6),
    @AlertIdsCsv VARCHAR(200),
    @CaseId      INT = NULL OUTPUT,
    @CaseNumber  VARCHAR(15) = NULL OUTPUT,
    @ResultCode  VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @CaseId = NULL;
    SET @CaseNumber = NULL;
    SET @ResultCode = 'UNEXPECTED_ERROR';

    IF NOT EXISTS (
        SELECT 1 FROM dbo.users u
        JOIN dbo.user_roles ur ON ur.userId = u.userId
        JOIN dbo.roles r ON r.roleId = ur.roleId
        WHERE u.userId = @ActorUserId AND u.status = 'Active'
          AND r.name IN ('ComplianceAnalyst', 'Administrator')
    )
    BEGIN
        SET @ResultCode = 'FORBIDDEN';
        RETURN;
    END;

    SET @Title = LTRIM(RTRIM(@Title));
    IF LEN(@Title) < 5 OR @Priority NOT IN ('Low', 'Medium', 'High') OR NULLIF(LTRIM(RTRIM(@AlertIdsCsv)), '') IS NULL
    BEGIN
        SET @ResultCode = 'INVALID_INPUT';
        RETURN;
    END;

    DECLARE @AlertIds TABLE (alertId INT PRIMARY KEY);
    INSERT @AlertIds(alertId)
    SELECT DISTINCT TRY_CAST(LTRIM(RTRIM(value)) AS INT)
    FROM STRING_SPLIT(@AlertIdsCsv, ',')
    WHERE TRY_CAST(LTRIM(RTRIM(value)) AS INT) IS NOT NULL;

    IF NOT EXISTS (SELECT 1 FROM @AlertIds)
    BEGIN
        SET @ResultCode = 'INVALID_INPUT';
        RETURN;
    END;

    DECLARE @ownTran BIT = IIF(@@TRANCOUNT = 0, 1, 0);
    BEGIN TRY
        IF @ownTran = 1 BEGIN TRANSACTION;

        DECLARE @lock INT;
        EXEC @lock = sys.sp_getapplock @Resource = 'Transactra.Cases.Number',
                                       @LockMode = 'Exclusive',
                                       @LockOwner = 'Transaction';
        IF @lock < 0
        BEGIN
            IF @ownTran = 1 ROLLBACK TRANSACTION;
            SET @ResultCode = 'LOCK_TIMEOUT';
            RETURN;
        END;

        -- Validate every requested alert is open and not already linked
        DECLARE @EligibleCount INT = (
            SELECT COUNT(*)
            FROM @AlertIds i
            JOIN dbo.alerts a WITH (UPDLOCK, HOLDLOCK) ON a.alertId = i.alertId
            WHERE a.status = 'New' AND a.caseId IS NULL
        );

        IF @EligibleCount <> (SELECT COUNT(*) FROM @AlertIds)
        BEGIN
            IF @ownTran = 1 ROLLBACK TRANSACTION;
            SET @ResultCode = 'ALERT_UNAVAILABLE';
            RETURN;
        END;

        -- Generate unique CASE-YYYY-nnnn
        DECLARE @Prefix VARCHAR(10) = CONCAT('CASE-', YEAR(SYSUTCDATETIME()), '-');
        DECLARE @NextSeq INT = COALESCE((
            SELECT MAX(TRY_CAST(RIGHT(caseNumber, 4) AS INT))
            FROM dbo.compliance_cases
            WHERE caseNumber LIKE @Prefix + '%'
        ), 0) + 1;
        SET @CaseNumber = CONCAT(@Prefix, RIGHT('0000' + CONVERT(VARCHAR(10), @NextSeq), 4));

        INSERT dbo.compliance_cases(caseNumber, title, status, priority, assignedTo, openedBy, openedAt)
        VALUES (@CaseNumber, @Title, 'Open', @Priority, @ActorUserId, @ActorUserId, SYSUTCDATETIME());
        SET @CaseId = SCOPE_IDENTITY();

        UPDATE a
        SET a.caseId = @CaseId, a.status = 'UnderReview'
        FROM dbo.alerts a
        JOIN @AlertIds i ON i.alertId = a.alertId;

        INSERT dbo.case_notes(caseId, writtenBy, actionType, noteText, createdAt)
        VALUES (@CaseId, @ActorUserId, 'AlertLinked',
                CONCAT(N'Opened case and linked ', @EligibleCount, N' alert(s).'), SYSUTCDATETIME());

        DECLARE @CaseAudit NVARCHAR(MAX) = (
            SELECT @CaseNumber AS caseNumber, @AlertIdsCsv AS alertIds, @Priority AS priority
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        );
        EXEC dbo.usp_WriteAudit @ActorUserId, 'CaseOpened', 'Case', @CaseNumber, 'Success', @CaseAudit;

        IF @ownTran = 1 COMMIT TRANSACTION;
        SET @ResultCode = 'OK';
    END TRY
    BEGIN CATCH
        IF @ownTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SET @CaseId = NULL;
        SET @CaseNumber = NULL;
        SET @ResultCode = 'UNEXPECTED_ERROR';
        THROW;
    END CATCH;
END;
GO

-- =====================================================================
-- 5. Update Compliance Case (status transition, reassign, close)
-- =====================================================================
CREATE OR ALTER PROCEDURE dbo.usp_UpdateCase
    @ActorUserId INT,
    @CaseId      INT,
    @Action      VARCHAR(15), -- 'Status' | 'Reassign' | 'Close'
    @NewStatus   VARCHAR(10) = NULL,
    @AssignedTo  INT = NULL,
    @Resolution  NVARCHAR(1000) = NULL,
    @ResultCode  VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @ResultCode = 'UNEXPECTED_ERROR';

    DECLARE @IsAdmin BIT = IIF(EXISTS (
        SELECT 1 FROM dbo.users u
        JOIN dbo.user_roles ur ON ur.userId = u.userId
        JOIN dbo.roles r ON r.roleId = ur.roleId
        WHERE u.userId = @ActorUserId AND u.status = 'Active' AND r.name = 'Administrator'
    ), 1, 0);

    DECLARE @IsAnalyst BIT = IIF(EXISTS (
        SELECT 1 FROM dbo.users u
        JOIN dbo.user_roles ur ON ur.userId = u.userId
        JOIN dbo.roles r ON r.roleId = ur.roleId
        WHERE u.userId = @ActorUserId AND u.status = 'Active' AND r.name = 'ComplianceAnalyst'
    ), 1, 0);

    IF @IsAdmin = 0 AND @IsAnalyst = 0
    BEGIN
        SET @ResultCode = 'FORBIDDEN';
        RETURN;
    END;

    DECLARE @ownTran BIT = IIF(@@TRANCOUNT = 0, 1, 0);
    BEGIN TRY
        IF @ownTran = 1 BEGIN TRANSACTION;

        DECLARE @CaseNumber VARCHAR(15), @CurrentStatus VARCHAR(10), @CurrentAssigned INT;
        SELECT @CaseNumber = caseNumber, @CurrentStatus = status, @CurrentAssigned = assignedTo
        FROM dbo.compliance_cases WITH (UPDLOCK, HOLDLOCK)
        WHERE caseId = @CaseId;

        IF @CaseNumber IS NULL
        BEGIN
            IF @ownTran = 1 ROLLBACK TRANSACTION;
            SET @ResultCode = 'NOT_FOUND';
            RETURN;
        END;

        IF @CurrentStatus IN ('Cleared', 'Closed')
        BEGIN
            IF @ownTran = 1 ROLLBACK TRANSACTION;
            SET @ResultCode = 'CASE_CLOSED';
            RETURN;
        END;

        IF @Action = 'Reassign'
        BEGIN
            IF @AssignedTo IS NOT NULL AND NOT EXISTS (
                SELECT 1 FROM dbo.users u
                JOIN dbo.user_roles ur ON ur.userId = u.userId
                JOIN dbo.roles r ON r.roleId = ur.roleId
                WHERE u.userId = @AssignedTo AND u.status = 'Active'
                  AND r.name IN ('ComplianceAnalyst', 'Administrator')
            )
            BEGIN
                IF @ownTran = 1 ROLLBACK TRANSACTION;
                SET @ResultCode = 'INVALID_ASSIGNEE';
                RETURN;
            END;

            UPDATE dbo.compliance_cases SET assignedTo = @AssignedTo WHERE caseId = @CaseId;
            DECLARE @NewAnalystName NVARCHAR(100) = COALESCE(
                (SELECT displayName FROM dbo.users WHERE userId = @AssignedTo), N'Unassigned');

            INSERT dbo.case_notes(caseId, writtenBy, actionType, noteText, createdAt)
            VALUES (@CaseId, @ActorUserId, 'Reassigned',
                    CONCAT(N'Case assigned to ', @NewAnalystName, N'.'), SYSUTCDATETIME());

            DECLARE @ReassignJson NVARCHAR(MAX) = (SELECT @NewAnalystName AS assignedTo FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
            EXEC dbo.usp_WriteAudit @ActorUserId, 'CaseReassigned', 'Case', @CaseNumber, 'Success', @ReassignJson;
        END
        ELSE IF @Action = 'Status'
        BEGIN
            -- Validate allowed transitions: Open->InReview/Escalated, InReview->Escalated, Escalated->InReview
            IF @NewStatus NOT IN ('Open', 'InReview', 'Escalated')
               OR (@CurrentStatus = 'Open' AND @NewStatus NOT IN ('InReview', 'Escalated'))
               OR (@CurrentStatus = 'InReview' AND @NewStatus NOT IN ('Escalated', 'Open'))
               OR (@CurrentStatus = 'Escalated' AND @NewStatus NOT IN ('InReview'))
            BEGIN
                IF @ownTran = 1 ROLLBACK TRANSACTION;
                SET @ResultCode = 'INVALID_TRANSITION';
                RETURN;
            END;

            UPDATE dbo.compliance_cases SET status = @NewStatus WHERE caseId = @CaseId;
            DECLARE @NoteType VARCHAR(14) = IIF(@NewStatus = 'Escalated', 'Escalation', 'StatusChange');
            INSERT dbo.case_notes(caseId, writtenBy, actionType, noteText, createdAt)
            VALUES (@CaseId, @ActorUserId, @NoteType,
                    CONCAT(N'Status changed from ', @CurrentStatus, N' to ', @NewStatus, N'.'), SYSUTCDATETIME());

            DECLARE @StatusJson NVARCHAR(MAX) = (SELECT @CurrentStatus AS [from], @NewStatus AS [to] FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
            EXEC dbo.usp_WriteAudit @ActorUserId, 'CaseStatusChanged', 'Case', @CaseNumber, 'Success', @StatusJson;
        END
        ELSE IF @Action = 'Close'
        BEGIN
            SET @Resolution = LTRIM(RTRIM(@Resolution));
            IF @NewStatus NOT IN ('Cleared', 'Closed') OR LEN(@Resolution) < 20
            BEGIN
                IF @ownTran = 1 ROLLBACK TRANSACTION;
                SET @ResultCode = 'INVALID_INPUT';
                RETURN;
            END;

            UPDATE dbo.compliance_cases
            SET status = @NewStatus,
                closedAt = SYSUTCDATETIME(),
                resolution = @Resolution
            WHERE caseId = @CaseId;

            DECLARE @Disp VARCHAR(13) = IIF(@NewStatus = 'Cleared', 'FalsePositive', 'Suspicious');
            UPDATE dbo.alerts
            SET status = 'Closed',
                disposition = @Disp,
                closedAt = SYSUTCDATETIME(),
                closedBy = @ActorUserId
            WHERE caseId = @CaseId AND status <> 'Closed';

            INSERT dbo.case_notes(caseId, writtenBy, actionType, noteText, createdAt)
            VALUES (@CaseId, @ActorUserId, 'StatusChange',
                    CONCAT(N'Case ', @NewStatus, N': ', @Resolution), SYSUTCDATETIME());

            DECLARE @CloseDetails NVARCHAR(MAX) = (
                SELECT @NewStatus AS status, @Disp AS alertDisposition, @Resolution AS resolution
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            );
            EXEC dbo.usp_WriteAudit @ActorUserId, 'CaseClosed', 'Case', @CaseNumber, 'Success', @CloseDetails;
        END
        ELSE
        BEGIN
            IF @ownTran = 1 ROLLBACK TRANSACTION;
            SET @ResultCode = 'INVALID_ACTION';
            RETURN;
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

-- =====================================================================
-- 6. Add Append-Only Case Note
-- =====================================================================
CREATE OR ALTER PROCEDURE dbo.usp_AddCaseNote
    @ActorUserId INT,
    @CaseId      INT,
    @ActionType  VARCHAR(14) = 'Note',
    @NoteText    NVARCHAR(1000),
    @NoteId      INT = NULL OUTPUT,
    @ResultCode  VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @NoteId = NULL;
    SET @ResultCode = 'UNEXPECTED_ERROR';

    IF NOT EXISTS (
        SELECT 1 FROM dbo.users u
        JOIN dbo.user_roles ur ON ur.userId = u.userId
        JOIN dbo.roles r ON r.roleId = ur.roleId
        WHERE u.userId = @ActorUserId AND u.status = 'Active'
          AND r.name IN ('ComplianceAnalyst', 'Administrator')
    )
    BEGIN
        SET @ResultCode = 'FORBIDDEN';
        RETURN;
    END;

    SET @NoteText = LTRIM(RTRIM(@NoteText));
    IF LEN(@NoteText) < 3 OR @ActionType NOT IN ('Note', 'StatusChange', 'AlertLinked', 'Reassigned', 'AccountFrozen', 'Escalation')
    BEGIN
        SET @ResultCode = 'INVALID_INPUT';
        RETURN;
    END;

    DECLARE @CaseNumber VARCHAR(15) = (SELECT caseNumber FROM dbo.compliance_cases WHERE caseId = @CaseId);
    IF @CaseNumber IS NULL
    BEGIN
        SET @ResultCode = 'NOT_FOUND';
        RETURN;
    END;

    DECLARE @ownTran BIT = IIF(@@TRANCOUNT = 0, 1, 0);
    BEGIN TRY
        IF @ownTran = 1 BEGIN TRANSACTION;

        INSERT dbo.case_notes(caseId, writtenBy, actionType, noteText, createdAt)
        VALUES (@CaseId, @ActorUserId, @ActionType, @NoteText, SYSUTCDATETIME());
        SET @NoteId = SCOPE_IDENTITY();

        DECLARE @NoteJson NVARCHAR(MAX) = (SELECT @NoteId AS noteId, @ActionType AS actionType FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
        EXEC dbo.usp_WriteAudit @ActorUserId, 'CaseNoteAdded', 'Case', @CaseNumber, 'Success', @NoteJson;

        IF @ownTran = 1 COMMIT TRANSACTION;
        SET @ResultCode = 'OK';
    END TRY
    BEGIN CATCH
        IF @ownTran = 1 AND @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SET @NoteId = NULL;
        SET @ResultCode = 'UNEXPECTED_ERROR';
        THROW;
    END CATCH;
END;
GO

-- =====================================================================
-- 7. Freeze Eligible Linked Account from Case
-- =====================================================================
CREATE OR ALTER PROCEDURE dbo.usp_FreezeCaseAccount
    @ActorUserId INT,
    @CaseId      INT,
    @AccountId   INT,
    @Reason      NVARCHAR(500),
    @ResultCode  VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @ResultCode = 'UNEXPECTED_ERROR';

    IF NOT EXISTS (
        SELECT 1 FROM dbo.users u
        JOIN dbo.user_roles ur ON ur.userId = u.userId
        JOIN dbo.roles r ON r.roleId = ur.roleId
        WHERE u.userId = @ActorUserId AND u.status = 'Active'
          AND r.name IN ('ComplianceAnalyst', 'Administrator')
    )
    BEGIN
        SET @ResultCode = 'FORBIDDEN';
        RETURN;
    END;

    SET @Reason = LTRIM(RTRIM(@Reason));
    IF LEN(@Reason) < 10
    BEGIN
        SET @ResultCode = 'INVALID_INPUT';
        RETURN;
    END;

    DECLARE @ownTran BIT = IIF(@@TRANCOUNT = 0, 1, 0);
    BEGIN TRY
        IF @ownTran = 1 BEGIN TRANSACTION;

        DECLARE @CaseNumber VARCHAR(15), @CaseStatus VARCHAR(10), @AssignedTo INT;
        SELECT @CaseNumber = caseNumber, @CaseStatus = status, @AssignedTo = assignedTo
        FROM dbo.compliance_cases WITH (UPDLOCK, HOLDLOCK)
        WHERE caseId = @CaseId;

        IF @CaseNumber IS NULL
        BEGIN
            IF @ownTran = 1 ROLLBACK TRANSACTION;
            SET @ResultCode = 'NOT_FOUND';
            RETURN;
        END;

        IF @AssignedTo IS NULL OR @AssignedTo <> @ActorUserId
        BEGIN
            IF @ownTran = 1 ROLLBACK TRANSACTION;
            SET @ResultCode = 'FORBIDDEN';
            RETURN;
        END;

        IF @CaseStatus IN ('Cleared', 'Closed')
        BEGIN
            IF @ownTran = 1 ROLLBACK TRANSACTION;
            SET @ResultCode = 'CASE_CLOSED';
            RETURN;
        END;

        -- Verify the account is linked to this case via an alert
        IF NOT EXISTS (
            SELECT 1 FROM dbo.alerts a
            WHERE a.caseId = @CaseId AND a.accountId = @AccountId
        )
        BEGIN
            IF @ownTran = 1 ROLLBACK TRANSACTION;
            SET @ResultCode = 'ACCOUNT_NOT_LINKED';
            RETURN;
        END;

        DECLARE @AccountNumber CHAR(12), @AccountStatus VARCHAR(6), @IsInternal BIT;
        SELECT @AccountNumber = accountNumber, @AccountStatus = status, @IsInternal = isInternal
        FROM dbo.accounts WITH (UPDLOCK, HOLDLOCK)
        WHERE accountId = @AccountId;

        IF @AccountNumber IS NULL OR @IsInternal = 1 OR @AccountStatus <> 'Active'
        BEGIN
            IF @ownTran = 1 ROLLBACK TRANSACTION;
            SET @ResultCode = 'ACCOUNT_NOT_ACTIVE';
            RETURN;
        END;

        UPDATE dbo.accounts SET status = 'Frozen' WHERE accountId = @AccountId;

        INSERT dbo.case_notes(caseId, writtenBy, actionType, noteText, createdAt)
        VALUES (@CaseId, @ActorUserId, 'AccountFrozen',
                CONCAT(N'Froze account ', @AccountNumber, N': ', @Reason), SYSUTCDATETIME());

        DECLARE @Details NVARCHAR(MAX) = (
            SELECT @AccountNumber AS accountNumber, @Reason AS reason
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        );
        EXEC dbo.usp_WriteAudit @ActorUserId, 'AccountFrozen', 'Case', @CaseNumber, 'Success', @Details;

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
CREATE OR ALTER PROCEDURE dbo.usp_ListFraudRules
AS
BEGIN
    SET NOCOUNT ON;

    SELECT ruleId, code, name, description, severity, windowMinutes, thresholdCount, thresholdAmount, isActive
    FROM dbo.fraud_rules
    ORDER BY ruleId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_CountRecentAlertsByRule
AS
BEGIN
    SET NOCOUNT ON;

    SELECT ruleId, COUNT(*) AS cnt
    FROM dbo.alerts
    WHERE createdAt >= DATEADD(day, -30, SYSUTCDATETIME())
    GROUP BY ruleId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ListComplianceAlerts
    @Severity VARCHAR(6),
    @RuleId TINYINT,
    @Status VARCHAR(11)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT a.alertId, a.ruleId, a.severity, a.status, a.summary,
           ac.accountNumber, COALESCE(dbo.fn_MaskName(c.fullName), N'Internal') AS customerName,
           a.createdAt, a.caseId, a.disposition
    FROM dbo.alerts a
    JOIN dbo.accounts ac ON ac.accountId = a.accountId
    LEFT JOIN dbo.customers c ON c.customerId = ac.customerId
    WHERE (@Severity IS NULL OR a.severity = @Severity)
      AND (@RuleId IS NULL OR a.ruleId = @RuleId)
      AND ((@Status IS NULL AND a.status <> 'Closed')
        OR (@Status = 'All')
        OR a.status = @Status)
    ORDER BY CASE a.severity WHEN 'High' THEN 1 WHEN 'Medium' THEN 2 ELSE 3 END,
             a.createdAt DESC, a.alertId DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_GetComplianceAlert
    @AlertId INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT a.alertId, a.ruleId, a.severity, a.status, a.summary,
           ac.accountNumber, COALESCE(dbo.fn_MaskName(c.fullName), N'Internal') AS customerName,
           a.createdAt, a.caseId, a.disposition, cc.caseNumber,
           r.code, r.name, r.description, r.severity, r.windowMinutes, r.thresholdCount, r.thresholdAmount, r.isActive
    FROM dbo.alerts a
    JOIN dbo.fraud_rules r ON r.ruleId = a.ruleId
    JOIN dbo.accounts ac ON ac.accountId = a.accountId
    LEFT JOIN dbo.customers c ON c.customerId = ac.customerId
    LEFT JOIN dbo.compliance_cases cc ON cc.caseId = a.caseId
    WHERE a.alertId = @AlertId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ListAlertTransfers
    @AlertId INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT t.referenceNo, COALESCE(t.completedAt, t.requestedAt), src.accountNumber, dst.accountNumber, t.amount
    FROM dbo.alert_transfers x
    JOIN dbo.transfers t ON t.transferId = x.transferId
    JOIN dbo.accounts src ON src.accountId = t.sourceAccountId
    JOIN dbo.accounts dst ON dst.accountId = t.destinationAccountId
    WHERE x.alertId = @AlertId
    ORDER BY t.requestedAt, t.transferId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ListCaseAnalysts
AS
BEGIN
    SET NOCOUNT ON;

    SELECT DISTINCT u.userId, u.displayName
    FROM dbo.users u
    JOIN dbo.user_roles ur ON ur.userId = u.userId
    JOIN dbo.roles r ON r.roleId = ur.roleId
    WHERE u.status = 'Active' AND r.name IN ('ComplianceAnalyst', 'Administrator')
    ORDER BY u.displayName;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ListComplianceCases
AS
BEGIN
    SET NOCOUNT ON;

    SELECT c.caseId, c.caseNumber, c.title, c.status, c.priority, COALESCE(c.assignedTo, 0),
           c.openedAt, c.resolution, COUNT(a.alertId) AS alertCount
    FROM dbo.compliance_cases c
    LEFT JOIN dbo.alerts a ON a.caseId = c.caseId
    GROUP BY c.caseId, c.caseNumber, c.title, c.status, c.priority, c.assignedTo, c.openedAt, c.resolution
    ORDER BY CASE WHEN c.status IN ('Cleared', 'Closed') THEN 1 ELSE 0 END, c.openedAt DESC, c.caseId DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_GetComplianceCase
    @CaseId INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT caseId, caseNumber, title, status, priority, COALESCE(assignedTo, 0), openedAt, resolution
    FROM dbo.compliance_cases WHERE caseId = @CaseId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ListCaseNotes
    @CaseId INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT n.createdAt, COALESCE(u.displayName, N'System'), n.actionType, n.noteText
    FROM dbo.case_notes n
    LEFT JOIN dbo.users u ON u.userId = n.writtenBy
    WHERE n.caseId = @CaseId
    ORDER BY n.createdAt, n.noteId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ListCaseAlerts
    @CaseId INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT a.alertId, a.ruleId, a.severity, a.status, a.summary,
           ac.accountNumber, COALESCE(dbo.fn_MaskName(c.fullName), N'Internal'),
           a.createdAt, a.caseId, a.disposition, ac.status AS accountStatus
    FROM dbo.alerts a
    JOIN dbo.accounts ac ON ac.accountId = a.accountId
    LEFT JOIN dbo.customers c ON c.customerId = ac.customerId
    WHERE a.caseId = @CaseId
    ORDER BY a.alertId;
END;
GO
