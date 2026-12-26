-- =====================================================================
-- sql/procedures/40_transfers.sql   (Mohammed: access + transfers & ledger)
-- FR-01, FR-02 (usp_RegisterCustomer, usp_RecordLoginResult)
-- FR-15..FR-19 (usp_TransferFunds), FR-20 (usp_ReverseTransfer), FR-30 (usp_GenerateDemoData)
-- NFR-03/NFR-04: one transaction, accounts locked in accountId order, idempotency per user+key
-- =====================================================================
USE Transactra;
GO
CREATE OR ALTER PROCEDURE dbo.usp_RegisterCustomer
    @Email NVARCHAR(256), @DisplayName NVARCHAR(100), @PasswordHash NVARCHAR(512),
    @UserId INT OUTPUT, @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    SET @Email = LOWER(TRIM(@Email));
    IF EXISTS (SELECT 1 FROM dbo.users WHERE email = @Email) BEGIN SET @ResultCode = 'EMAIL_TAKEN'; RETURN; END;
    BEGIN TRAN;
        INSERT dbo.users(email, displayName, passwordHash) VALUES (@Email, @DisplayName, @PasswordHash);
        SET @UserId = SCOPE_IDENTITY();
        INSERT dbo.user_roles(userId, roleId) SELECT @UserId, roleId FROM dbo.roles WHERE name = 'Customer';
        EXEC dbo.usp_WriteAudit @UserId, 'UserRegistered', 'User', @UserId;
    COMMIT;
    SET @ResultCode = 'OK';
END;
GO
-- FR-02: count failures, lock for 15 minutes at the 5th, reset on success; every attempt audited
CREATE OR ALTER PROCEDURE dbo.usp_RecordLoginResult
    @UserId INT, @Success BIT, @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF @Success = 1
    BEGIN
        UPDATE dbo.users SET failedLoginCount = 0, lockoutEndAt = NULL WHERE userId = @UserId;
        EXEC dbo.usp_WriteAudit @UserId, 'LoginSucceeded', 'User', @UserId;
        SET @ResultCode = 'OK'; RETURN;
    END;
    UPDATE dbo.users
       SET failedLoginCount = IIF(failedLoginCount >= 4, 0, failedLoginCount + 1),
           lockoutEndAt = IIF(failedLoginCount >= 4, DATEADD(MINUTE, 15, SYSDATETIME()), lockoutEndAt)
     WHERE userId = @UserId;
    SET @ResultCode = IIF(EXISTS (SELECT 1 FROM dbo.users WHERE userId = @UserId AND lockoutEndAt > SYSDATETIME()), 'LOCKED_OUT', 'INVALID_CREDENTIALS');
    EXEC dbo.usp_WriteAudit @UserId, 'LoginFailed', 'User', @UserId, 'Denied', NULL;
END;
GO
-- FR-02: change password (the website verifies the current password with PasswordHasher first)
CREATE OR ALTER PROCEDURE dbo.usp_ChangePassword
    @UserId INT, @NewPasswordHash NVARCHAR(512), @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.users WHERE userId = @UserId AND status = 'Active') BEGIN SET @ResultCode = 'USER_NOT_FOUND'; RETURN; END;
    BEGIN TRAN;
        UPDATE dbo.users SET passwordHash = @NewPasswordHash, mustChangePassword = 0, failedLoginCount = 0, lockoutEndAt = NULL WHERE userId = @UserId;
        EXEC dbo.usp_WriteAudit @UserId, 'PasswordChanged', 'User', @UserId;
    COMMIT;
    SET @ResultCode = 'OK';
END;
GO
-- FR-15..FR-19: validate, idempotency, lock in order, double-entry, audit, fraud rules
CREATE OR ALTER PROCEDURE dbo.usp_TransferFunds
    @ActorUserId INT, @FromAccountId INT, @ToAccountNumber CHAR(12), @Amount DECIMAL(18,2),
    @Description NVARCHAR(140), @IdempotencyKey UNIQUEIDENTIFIER,
    @ReferenceNo VARCHAR(20) OUTPUT, @NewBalance DECIMAL(18,2) OUTPUT, @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @hash BINARY(32) = HASHBYTES('SHA2_256', CONCAT(@FromAccountId, '|', @ToAccountNumber, '|', @Amount, '|', @Description));
    DECLARE @toId INT = (SELECT accountId FROM dbo.accounts WHERE accountNumber = @ToAccountNumber);
    DECLARE @transferId BIGINT, @code VARCHAR(30) = NULL;

    BEGIN TRAN;
    -- idempotency (FR-19): same user + key returns the first result; different request = conflict
    DECLARE @prevHash BINARY(32), @prevId BIGINT, @prevCode VARCHAR(30);
    SELECT @prevHash = requestHash, @prevId = transferId, @prevCode = resultCode
      FROM dbo.idempotency_records WITH (UPDLOCK, HOLDLOCK)
     WHERE userId = @ActorUserId AND idempotencyKey = @IdempotencyKey;
    IF @prevHash IS NOT NULL
    BEGIN
        COMMIT;
        IF @prevHash <> @hash BEGIN SET @ResultCode = 'IDEMPOTENCY_CONFLICT'; RETURN; END;
        SELECT @ReferenceNo = referenceNo FROM dbo.transfers WHERE transferId = @prevId;
        SELECT @NewBalance = balance FROM dbo.accounts WHERE accountId = @FromAccountId;
        SET @ResultCode = IIF(@prevCode = 'OK', 'ALREADY_PROCESSED', ISNULL(@prevCode, 'DUPLICATE_REQUEST')); RETURN;
    END;

    -- lock both accounts in accountId order (NFR-03: no deadlocks, no overspending)
    DECLARE @lock TABLE(accountId INT);
    INSERT @lock SELECT accountId FROM dbo.accounts WITH (UPDLOCK, ROWLOCK)
     WHERE accountId IN (@FromAccountId, ISNULL(@toId, -1)) ORDER BY accountId;

    -- validation (FR-16)
    DECLARE @fromStatus VARCHAR(6), @fromBal DECIMAL(18,2), @fromType VARCHAR(8), @ownerUser INT,
            @tierSingle DECIMAL(18,2), @tierDaily DECIMAL(18,2), @overdraft DECIMAL(18,2) = 0;
    SELECT @fromStatus = a.status, @fromBal = a.balance, @fromType = a.accountType, @ownerUser = c.userId,
           @tierSingle = t.maxSingleTransfer, @tierDaily = t.dailyTransferLimit, @overdraft = ISNULL(ch.overdraftLimit, 0)
      FROM dbo.accounts a JOIN dbo.customers c ON c.customerId = a.customerId
      JOIN dbo.kyc_tiers t ON t.tierId = c.tierId
      LEFT JOIN dbo.checking_accounts ch ON ch.accountId = a.accountId
     WHERE a.accountId = @FromAccountId;
    DECLARE @sentToday DECIMAL(18,2) = (SELECT ISNULL(SUM(amount), 0) FROM dbo.transfers
        WHERE sourceAccountId = @FromAccountId AND status = 'Completed' AND transferType = 'Internal'
          AND requestedAt >= CAST(SYSDATETIME() AS DATE));

    IF @ownerUser IS NULL OR @ownerUser <> @ActorUserId SET @code = 'NOT_ACCOUNT_OWNER';
    ELSE IF @toId IS NULL SET @code = 'RECIPIENT_NOT_FOUND';
    ELSE IF @toId = @FromAccountId SET @code = 'SAME_ACCOUNT';
    ELSE IF @fromStatus <> 'Active' SET @code = 'ACCOUNT_NOT_ACTIVE';
    ELSE IF (SELECT status FROM dbo.accounts WHERE accountId = @toId) <> 'Active' SET @code = 'RECIPIENT_NOT_ACTIVE';
    ELSE IF @Amount <= 0 SET @code = 'INVALID_AMOUNT';
    ELSE IF @Amount > @tierSingle SET @code = 'LIMIT_SINGLE_EXCEEDED';
    ELSE IF @sentToday + @Amount > @tierDaily SET @code = 'LIMIT_DAILY_EXCEEDED';
    ELSE IF @fromType = 'Savings' AND (SELECT COUNT(*) FROM dbo.transfers WHERE sourceAccountId = @FromAccountId
             AND status = 'Completed' AND requestedAt >= DATEFROMPARTS(YEAR(SYSDATETIME()), MONTH(SYSDATETIME()), 1))
             >= (SELECT monthlyWithdrawalLimit FROM dbo.savings_accounts WHERE accountId = @FromAccountId) SET @code = 'SAVINGS_WITHDRAWAL_LIMIT';
    ELSE IF @fromBal - @Amount < -@overdraft SET @code = 'INSUFFICIENT_FUNDS';
    ELSE IF EXISTS (SELECT 1 FROM dbo.wallet_accounts w JOIN dbo.accounts a ON a.accountId = w.accountId
                    WHERE w.accountId = @toId AND a.balance + @Amount > w.maxBalance) SET @code = 'WALLET_LIMIT_EXCEEDED';

    SET @ReferenceNo = CONCAT('TRX-', FORMAT(SYSDATETIME(), 'yyMMdd'), '-', RIGHT(CONVERT(VARCHAR(36), NEWID()), 8));
    IF @code IS NOT NULL
    BEGIN   -- Rejected: stored with its reason, never posted to the ledger.
            -- Attempts on someone else's account, an unknown/same recipient or an out-of-range amount
            -- are not stored as transfers (they would break table rules or show in the victim's history);
            -- they are still recorded in idempotency_records and audit_logs.
        IF @code NOT IN ('NOT_ACCOUNT_OWNER', 'RECIPIENT_NOT_FOUND', 'SAME_ACCOUNT') AND @Amount > 0 AND @Amount <= 1000000
        BEGIN
            INSERT dbo.transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description, status, rejectionCode, initiatedBy)
            VALUES (@ReferenceNo, 'Internal', @FromAccountId, @toId, @Amount, @Description, 'Rejected', @code, @ActorUserId);
            SET @transferId = SCOPE_IDENTITY();
        END
        ELSE SET @ReferenceNo = NULL;
        INSERT dbo.idempotency_records(userId, idempotencyKey, operationType, requestHash, resultStatus, resultCode, transferId)
        VALUES (@ActorUserId, @IdempotencyKey, 'Internal', @hash, 'Rejected', @code, @transferId);
        DECLARE @rejDetails NVARCHAR(MAX) = (SELECT @code AS rejectionCode, @FromAccountId AS fromAccountId, @ToAccountNumber AS toAccountNumber, @Amount AS amount FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
        DECLARE @rejOutcome VARCHAR(7) = IIF(@code = 'NOT_ACCOUNT_OWNER', 'Denied', 'Failed');
        DECLARE @rejEntity VARCHAR(30) = ISNULL(@ReferenceNo, CONVERT(VARCHAR(30), @FromAccountId));
        EXEC dbo.usp_WriteAudit @ActorUserId, 'TransferRejected', 'Transfer', @rejEntity, @rejOutcome, @rejDetails;
        COMMIT;
        SET @NewBalance = IIF(@code = 'NOT_ACCOUNT_OWNER', NULL, @fromBal); SET @ResultCode = @code; RETURN;
    END;

    -- Completed: transfer + both balances + Debit/Credit with running balance (FR-17, FR-18)
    INSERT dbo.transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description, status, initiatedBy, completedAt)
    VALUES (@ReferenceNo, 'Internal', @FromAccountId, @toId, @Amount, @Description, 'Completed', @ActorUserId, SYSDATETIME());
    SET @transferId = SCOPE_IDENTITY();
    UPDATE dbo.accounts SET balance = balance - @Amount WHERE accountId = @FromAccountId;
    UPDATE dbo.accounts SET balance = balance + @Amount WHERE accountId = @toId;
    INSERT dbo.ledger_entries(transferId, accountId, entryType, amount, balanceAfter)
    SELECT @transferId, @FromAccountId, 'Debit', @Amount, balance FROM dbo.accounts WHERE accountId = @FromAccountId
    UNION ALL
    SELECT @transferId, @toId, 'Credit', @Amount, balance FROM dbo.accounts WHERE accountId = @toId;
    INSERT dbo.idempotency_records(userId, idempotencyKey, operationType, requestHash, resultStatus, resultCode, transferId)
    VALUES (@ActorUserId, @IdempotencyKey, 'Internal', @hash, 'Completed', 'OK', @transferId);
    EXEC dbo.usp_WriteAudit @ActorUserId, 'TransferCompleted', 'Transfer', @ReferenceNo;
    DECLARE @alerts INT, @fraudCode VARCHAR(30);
    EXEC dbo.usp_EvaluateFraudRules @TransferId = @transferId, @AlertsCreated = @alerts OUTPUT, @ResultCode = @fraudCode OUTPUT;
    COMMIT;
    SELECT @NewBalance = balance FROM dbo.accounts WHERE accountId = @FromAccountId;
    SET @ResultCode = 'OK';
END;
GO
-- FR-20: reversal = a new opposite transfer; the original rows are never edited (ledger is append-only)
CREATE OR ALTER PROCEDURE dbo.usp_ReverseTransfer
    @ActorUserId INT, @ReferenceNo VARCHAR(20), @Reason NVARCHAR(140),
    @ReversalRef VARCHAR(20) OUTPUT, @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    -- FR-20: only an active administrator may reverse (enforced here, not only by the website).
    IF dbo.fn_HasActiveRole(@ActorUserId, 'Administrator') = 0 BEGIN SET @ResultCode = 'FORBIDDEN'; RETURN; END;
    IF @Reason IS NULL OR LEN(TRIM(@Reason)) < 10 BEGIN SET @ResultCode = 'REASON_REQUIRED'; RETURN; END;
    -- Own transaction when called alone; a savepoint when the caller already has one, so a refusal
    -- never rolls back the caller's work.
    DECLARE @outerTran BIT = IIF(@@TRANCOUNT > 0, 1, 0);
    IF @outerTran = 1 SAVE TRAN reverse_transfer; ELSE BEGIN TRAN;
    DECLARE @id BIGINT, @src INT, @dst INT, @amt DECIMAL(18,2), @status VARCHAR(9), @type VARCHAR(8);
    SELECT @id = transferId, @src = sourceAccountId, @dst = destinationAccountId, @amt = amount, @status = status, @type = transferType
      FROM dbo.transfers WITH (UPDLOCK) WHERE referenceNo = @ReferenceNo;
    SET @ResultCode = CASE
        WHEN @id IS NULL THEN 'TRANSFER_NOT_FOUND'
        WHEN @status <> 'Completed' OR @type = 'Reversal' OR EXISTS (SELECT 1 FROM dbo.transfers WHERE reversalOfId = @id) THEN 'NOT_REVERSIBLE' END;
    IF @ResultCode IS NULL
    BEGIN
        DECLARE @lock TABLE(accountId INT);
        INSERT @lock SELECT accountId FROM dbo.accounts WITH (UPDLOCK, ROWLOCK) WHERE accountId IN (@src, @dst) ORDER BY accountId;
        IF (SELECT balance FROM dbo.accounts WHERE accountId = @dst) < @amt AND @dst <> 1 SET @ResultCode = 'INSUFFICIENT_FUNDS';
    END;
    IF @ResultCode IS NOT NULL
    BEGIN
        IF @outerTran = 1 ROLLBACK TRAN reverse_transfer; ELSE ROLLBACK;
        RETURN;
    END;
    SET @ReversalRef = CONCAT('REV-', FORMAT(SYSDATETIME(), 'yyMMdd'), '-', RIGHT(CONVERT(VARCHAR(36), NEWID()), 8));
    INSERT dbo.transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description, status, initiatedBy, reversalOfId, completedAt)
    VALUES (@ReversalRef, 'Reversal', @dst, @src, @amt, @Reason, 'Completed', @ActorUserId, @id, SYSDATETIME());
    DECLARE @newId BIGINT = SCOPE_IDENTITY();
    UPDATE dbo.transfers SET status = 'Reversed' WHERE transferId = @id;
    UPDATE dbo.accounts SET balance = balance - @amt WHERE accountId = @dst;
    UPDATE dbo.accounts SET balance = balance + @amt WHERE accountId = @src;
    INSERT dbo.ledger_entries(transferId, accountId, entryType, amount, balanceAfter)
    SELECT @newId, @dst, 'Debit', @amt, balance FROM dbo.accounts WHERE accountId = @dst
    UNION ALL SELECT @newId, @src, 'Credit', @amt, balance FROM dbo.accounts WHERE accountId = @src;
    DECLARE @revDetails NVARCHAR(MAX) = (SELECT @ReversalRef AS reversalRef, @amt AS amount, @Reason AS reason FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    EXEC dbo.usp_WriteAudit @ActorUserId, 'TransferReversed', 'Transfer', @ReferenceNo, 'Success', @revDetails;
    IF @outerTran = 0 COMMIT;
    SET @ResultCode = 'OK';
END;
GO
-- FR-30: generate N synthetic internal transfers through usp_TransferFunds (so every rule still applies)
CREATE OR ALTER PROCEDURE dbo.usp_GenerateDemoData
    @ActorUserId INT, @Count INT, @Created INT OUTPUT, @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF @Count NOT BETWEEN 1 AND 200 BEGIN SET @ResultCode = 'INVALID_COUNT'; RETURN; END;
    SET @Created = 0;
    DECLARE @i INT = 0;
    WHILE @i < @Count
    BEGIN
        DECLARE @from INT, @user INT, @to CHAR(12), @amt DECIMAL(18,2), @ref VARCHAR(20), @bal DECIMAL(18,2), @code VARCHAR(30);
        SELECT TOP 1 @from = a.accountId, @user = c.userId FROM dbo.accounts a JOIN dbo.customers c ON c.customerId = a.customerId
         WHERE a.accountType = 'Checking' AND a.status = 'Active' AND a.balance > 500 ORDER BY NEWID();
        SELECT TOP 1 @to = accountNumber FROM dbo.accounts WHERE accountType = 'Checking' AND status = 'Active' AND isInternal = 0 AND accountId <> @from ORDER BY NEWID();
        SET @amt = ROUND(50 + RAND() * 400, 2);
        DECLARE @key UNIQUEIDENTIFIER = NEWID();
        EXEC dbo.usp_TransferFunds @user, @from, @to, @amt, N'Generated demo transfer', @key, @ref OUTPUT, @bal OUTPUT, @code OUTPUT;
        IF @code = 'OK' SET @Created += 1;
        SET @i += 1;
    END;
    EXEC dbo.usp_WriteAudit @ActorUserId, 'DemoDataGenerated', 'Transfer', NULL, 'Success', NULL;
    SET @ResultCode = 'OK';
END;
GO
