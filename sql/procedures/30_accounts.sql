USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE dbo.usp_OpenAccount
    @ActorUserId INT, @CustomerId INT, @AccountType VARCHAR(8), @OverdraftLimit DECIMAL(18,2),
    @InterestRateLabel NVARCHAR(20), @MaxBalance DECIMAL(18,2), @AccountNumber CHAR(12) OUTPUT,
    @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;
    SET @AccountNumber=NULL;
    SET @ResultCode='FORBIDDEN';
    IF dbo.fn_HasActiveRole(@ActorUserId,'OperationsOfficer')=0 RETURN;
    SET @ResultCode='INVALID_INPUT';
    IF ISNULL(@AccountType,'') NOT IN ('Checking','Savings','Wallet')
        OR (@AccountType='Checking' AND ISNULL(@OverdraftLimit,0) NOT BETWEEN 0 AND 5000)
        OR (@AccountType='Savings' AND NULLIF(TRIM(@InterestRateLabel),'') IS NULL)
        OR (@AccountType='Wallet' AND ISNULL(@MaxBalance,50000) NOT BETWEEN 0.01 AND 1000000) RETURN;

    BEGIN TRANSACTION;
    DECLARE @tier TINYINT;
    SELECT @tier=tierId FROM dbo.customers WITH(UPDLOCK,HOLDLOCK)
    WHERE customerId=@CustomerId AND status='Active';
    SET @ResultCode=CASE WHEN @tier IS NULL THEN 'CUSTOMER_NOT_ACTIVE'
        WHEN @AccountType='Checking' AND @tier=1 AND @OverdraftLimit>0 THEN 'OVERDRAFT_NOT_ALLOWED'
        WHEN (SELECT COUNT(*) FROM dbo.accounts WHERE customerId=@CustomerId AND accountType=@AccountType AND status<>'Closed')
             >= IIF(@AccountType='Savings',2,1) THEN 'ACCOUNT_LIMIT_REACHED'
        ELSE 'OK' END;
    IF @ResultCode<>'OK'
    BEGIN
        ROLLBACK;
        RETURN;
    END;

    DECLARE @prefix CHAR(2)=CASE @AccountType WHEN 'Checking' THEN '10' WHEN 'Savings' THEN '20' ELSE '30' END;
    DECLARE @latest CHAR(12);
    SELECT TOP(1) @latest=accountNumber FROM dbo.accounts WITH(UPDLOCK,HOLDLOCK)
    WHERE accountNumber LIKE @prefix+'%' ORDER BY accountNumber DESC;
    DECLARE @next BIGINT=COALESCE(CONVERT(BIGINT,RIGHT(@latest,10)),0)+1;
    IF @next>9999999999
    BEGIN
        SET @ResultCode='ACCOUNT_NUMBER_EXHAUSTED';
        ROLLBACK;
        RETURN;
    END;
    SET @AccountNumber=@prefix+RIGHT('0000000000'+CONVERT(VARCHAR(10),@next),10);
    INSERT dbo.accounts(accountNumber,customerId,accountType,openedAt)
    VALUES(@AccountNumber,@CustomerId,@AccountType,SYSUTCDATETIME());
    DECLARE @account INT=SCOPE_IDENTITY();
    IF @AccountType='Checking'
        INSERT dbo.checking_accounts(accountId,overdraftLimit) VALUES(@account,ISNULL(@OverdraftLimit,0));
    ELSE IF @AccountType='Savings'
        INSERT dbo.savings_accounts(accountId,interestRateLabel) VALUES(@account,TRIM(@InterestRateLabel));
    ELSE
        INSERT dbo.wallet_accounts(accountId,maxBalance) VALUES(@account,ISNULL(@MaxBalance,50000));
    EXEC dbo.usp_WriteAudit @ActorUserId,'AccountOpened','Account',@account;
    COMMIT;
END;
GO
CREATE OR ALTER PROCEDURE dbo.usp_ChangeAccountStatus
    @ActorUserId INT, @AccountId INT, @NewStatus VARCHAR(6), @Reason NVARCHAR(500), @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;
    SET @ResultCode='INVALID_INPUT';
    IF ISNULL(@NewStatus,'') NOT IN ('Active','Frozen','Closed') OR ISNULL(LEN(TRIM(@Reason)),0)<10 RETURN;

    DECLARE @ownsTransaction BIT=IIF(@@TRANCOUNT=0,1,0);
    IF @ownsTransaction=1 BEGIN TRANSACTION;
    ELSE SAVE TRANSACTION ChangeAccountStatus;
    DECLARE @prior VARCHAR(6),@balance DECIMAL(18,2);
    SELECT @prior=status,@balance=balance FROM dbo.accounts WITH(UPDLOCK,HOLDLOCK)
    WHERE accountId=@AccountId AND isInternal=0;
    SET @ResultCode=CASE
        WHEN dbo.fn_HasActiveRole(@ActorUserId,'OperationsOfficer')=0 AND dbo.fn_HasActiveRole(@ActorUserId,'Administrator')=0
         AND NOT (@NewStatus='Frozen' AND dbo.fn_HasActiveRole(@ActorUserId,'ComplianceAnalyst')=1
          AND EXISTS(SELECT 1 FROM dbo.alerts a JOIN dbo.compliance_cases c ON c.caseId=a.caseId
                      WHERE a.accountId=@AccountId AND c.assignedTo=@ActorUserId
                        AND c.status NOT IN ('Cleared','Closed'))) THEN 'FORBIDDEN'
        WHEN @prior IS NULL THEN 'NOT_FOUND'
        WHEN NOT ((@prior='Active' AND @NewStatus='Frozen') OR (@prior='Frozen' AND @NewStatus='Active')
                  OR (@prior IN ('Active','Frozen') AND @NewStatus='Closed')) THEN 'INVALID_TRANSITION'
        WHEN @NewStatus='Closed' AND @balance<>0 THEN 'BALANCE_NOT_ZERO'
        WHEN @NewStatus='Closed' AND EXISTS(
            SELECT 1 FROM dbo.alerts a LEFT JOIN dbo.compliance_cases c ON c.caseId=a.caseId
            WHERE a.accountId=@AccountId AND (a.status<>'Closed' OR c.status NOT IN ('Cleared','Closed'))
        ) THEN 'ACCOUNT_UNDER_REVIEW'
        ELSE 'OK' END;
    IF @ResultCode<>'OK'
    BEGIN
        IF @ownsTransaction=1 ROLLBACK;
        ELSE ROLLBACK TRANSACTION ChangeAccountStatus;
        RETURN;
    END;
    UPDATE dbo.accounts SET status=@NewStatus,closedAt=IIF(@NewStatus='Closed',SYSUTCDATETIME(),NULL) WHERE accountId=@AccountId;
    DECLARE @details NVARCHAR(MAX)=(SELECT @prior oldStatus,@NewStatus newStatus,TRIM(@Reason) reason
                                    FOR JSON PATH,WITHOUT_ARRAY_WRAPPER);
    EXEC dbo.usp_WriteAudit @ActorUserId,'AccountStatusChanged','Account',@AccountId,'Success',@details;
    IF @ownsTransaction=1 COMMIT;
END;
GO
CREATE OR ALTER PROCEDURE dbo.usp_UpdateTier
    @ActorUserId INT, @TierId TINYINT, @MaxSingle DECIMAL(18,2), @DailyLimit DECIMAL(18,2), @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;
    SET @ResultCode='FORBIDDEN';
    IF dbo.fn_HasActiveRole(@ActorUserId,'Administrator')=0 RETURN;
    SET @ResultCode='INVALID_LIMITS';
    IF ISNULL(@MaxSingle,0)<=0 OR @DailyLimit IS NULL OR @DailyLimit NOT BETWEEN @MaxSingle AND 1000000 RETURN;

    BEGIN TRANSACTION;
    DECLARE @locked INT;
    SELECT @locked=COUNT(*) FROM dbo.kyc_tiers WITH(UPDLOCK,HOLDLOCK);
    IF NOT EXISTS(SELECT 1 FROM dbo.kyc_tiers WHERE tierId=@TierId)
       OR EXISTS(SELECT 1 FROM dbo.kyc_tiers WHERE
           (tierId<@TierId AND (maxSingleTransfer>@MaxSingle OR dailyTransferLimit>@DailyLimit))
           OR (tierId>@TierId AND (maxSingleTransfer<@MaxSingle OR dailyTransferLimit<@DailyLimit)))
    BEGIN
        ROLLBACK;
        RETURN;
    END;
    UPDATE dbo.kyc_tiers SET maxSingleTransfer=@MaxSingle,dailyTransferLimit=@DailyLimit WHERE tierId=@TierId;
    DECLARE @details NVARCHAR(MAX)=(SELECT @MaxSingle maxSingle,@DailyLimit dailyLimit FOR JSON PATH,WITHOUT_ARRAY_WRAPPER);
    EXEC dbo.usp_WriteAudit @ActorUserId,'TierLimitsChanged','Tier',@TierId,'Success',@details;
    SET @ResultCode='OK';
    COMMIT;
END;
GO
CREATE OR ALTER PROCEDURE dbo.usp_ChangeCustomerTier
    @ActorUserId INT, @CustomerId INT, @TierId TINYINT, @Reason NVARCHAR(500)=NULL,
    @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;
    SET @ResultCode='FORBIDDEN';
    IF dbo.fn_HasActiveRole(@ActorUserId,'Administrator')=0 RETURN;

    BEGIN TRANSACTION;
    UPDATE dbo.customers SET tierId=@TierId WHERE customerId=@CustomerId AND status='Active'
        AND (riskLevel<>'High' OR @TierId=1) AND EXISTS(SELECT 1 FROM dbo.kyc_tiers WHERE tierId=@TierId);
    IF @@ROWCOUNT=0
    BEGIN
        SET @ResultCode='TIER_NOT_ALLOWED';
        ROLLBACK;
        RETURN;
    END;
    DECLARE @details NVARCHAR(MAX)=(SELECT @TierId tierId,TRIM(@Reason) reason FOR JSON PATH,WITHOUT_ARRAY_WRAPPER);
    EXEC dbo.usp_WriteAudit @ActorUserId,'CustomerTierChanged','Customer',@CustomerId,'Success',@details;
    SET @ResultCode='OK';
    COMMIT;
END;
GO
CREATE OR ALTER PROCEDURE dbo.usp_RecordDeposit
    @ActorUserId INT, @AccountId INT, @Amount DECIMAL(18,2), @Description NVARCHAR(140),
    @IdempotencyKey UNIQUEIDENTIFIER, @ReferenceNo VARCHAR(20) OUTPUT, @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;
    SET @ReferenceNo=NULL;
    SET @ResultCode='FORBIDDEN';
    IF dbo.fn_HasActiveRole(@ActorUserId,'OperationsOfficer')=0 RETURN;
    SET @ResultCode='INVALID_INPUT';
    IF ISNULL(@Amount,0) NOT BETWEEN 0.01 AND 1000000 OR @IdempotencyKey IS NULL
        OR @IdempotencyKey='00000000-0000-0000-0000-000000000000' OR NULLIF(TRIM(@Description),'') IS NULL RETURN;

    DECLARE @hash BINARY(32)=HASHBYTES('SHA2_256',CONCAT('Deposit|',@AccountId,'|',@Amount,'|',TRIM(@Description)));
    DECLARE @priorHash BINARY(32),@priorType VARCHAR(8),@transfer BIGINT,@now DATETIME2(3)=SYSUTCDATETIME();
    BEGIN TRANSACTION;
    SELECT @priorHash=requestHash,@priorType=operationType,@ResultCode=resultCode,@transfer=transferId
    FROM dbo.idempotency_records WITH(UPDLOCK,HOLDLOCK)
    WHERE userId=@ActorUserId AND idempotencyKey=@IdempotencyKey;

    IF @priorHash IS NOT NULL
    BEGIN
        IF @priorType<>'Deposit' OR @priorHash<>@hash SET @ResultCode='IDEMPOTENCY_MISMATCH';
        ELSE
        BEGIN
            SELECT @ReferenceNo=referenceNo FROM dbo.transfers WHERE transferId=@transfer;
            SET @ResultCode=COALESCE(@ResultCode,'REQUEST_IN_PROGRESS');
        END;
        COMMIT;
        RETURN;
    END;

    DECLARE @funding INT,@destinationBalance DECIMAL(18,2),@wallet DECIMAL(18,2);
    SELECT @funding=accountId FROM dbo.accounts WITH(UPDLOCK,HOLDLOCK) WHERE accountId=1 AND isInternal=1 AND status='Active';
    SELECT @destinationBalance=a.balance,@wallet=w.maxBalance
    FROM dbo.accounts a WITH(UPDLOCK,HOLDLOCK) LEFT JOIN dbo.wallet_accounts w ON w.accountId=a.accountId
    WHERE a.accountId=@AccountId AND a.isInternal=0 AND a.status='Active';
    SET @ResultCode=CASE WHEN @funding IS NULL THEN 'FUNDING_NOT_FOUND'
        WHEN @destinationBalance IS NULL THEN 'ACCOUNT_NOT_ACTIVE'
        WHEN @wallet IS NOT NULL AND @destinationBalance+@Amount>@wallet THEN 'WALLET_MAX_EXCEEDED'
        ELSE 'OK' END;
    IF @ResultCode<>'OK'
    BEGIN
        ROLLBACK;
        RETURN;
    END;

    DECLARE @prefix VARCHAR(13)=CONCAT('TRX-',CONVERT(CHAR(8),@now,112),'-'),@next INT;
    SELECT @next=COALESCE(MAX(TRY_CONVERT(INT,RIGHT(referenceNo,6))),0)+1
    FROM dbo.transfers WITH(UPDLOCK,HOLDLOCK) WHERE referenceNo LIKE @prefix+'%';
    IF @next>999999
    BEGIN
        SET @ResultCode='REFERENCE_EXHAUSTED';
        ROLLBACK;
        RETURN;
    END;
    SET @ReferenceNo=@prefix+RIGHT('000000'+CONVERT(VARCHAR(6),@next),6);
    INSERT dbo.transfers(referenceNo,transferType,sourceAccountId,destinationAccountId,amount,description,
                         status,initiatedBy,requestedAt,completedAt)
    VALUES(@ReferenceNo,'Deposit',@funding,@AccountId,@Amount,TRIM(@Description),
           'Completed',@ActorUserId,@now,@now);
    SET @transfer=SCOPE_IDENTITY();
    UPDATE dbo.accounts SET balance=balance+IIF(accountId=@funding,-@Amount,@Amount)
    WHERE accountId IN (@funding,@AccountId);
    INSERT dbo.ledger_entries(transferId,accountId,entryType,amount,balanceAfter,postedAt)
    SELECT @transfer,accountId,IIF(accountId=@funding,'Debit','Credit'),@Amount,balance,@now
    FROM dbo.accounts WHERE accountId IN (@funding,@AccountId);
    INSERT dbo.idempotency_records(userId,idempotencyKey,operationType,requestHash,resultStatus,resultCode,transferId,createdAt)
    VALUES(@ActorUserId,@IdempotencyKey,'Deposit',@hash,'Completed','OK',@transfer,@now);
    EXEC dbo.usp_WriteAudit @ActorUserId,'DepositRecorded','Transfer',@transfer;
    COMMIT;
END;
GO
CREATE OR ALTER PROCEDURE dbo.usp_ReadAccounts
    @ActorUserId INT, @Part VARCHAR(12), @CustomerId INT=NULL, @Term NVARCHAR(256)=NULL,
    @Number CHAR(12)=NULL, @ResultCode VARCHAR(30)=NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @ops BIT=dbo.fn_HasActiveRole(@ActorUserId,'OperationsOfficer'),
            @admin BIT=dbo.fn_HasActiveRole(@ActorUserId,'Administrator'),
            @customer BIT=dbo.fn_HasActiveRole(@ActorUserId,'Customer');
    SET @ResultCode='FORBIDDEN';
    IF @Part='Tiers' AND @admin=1
        SELECT tierId,maxSingleTransfer,dailyTransferLimit FROM dbo.kyc_tiers ORDER BY tierId;
    ELSE IF @Part='Options' AND @ops=1
        SELECT a.accountId,a.accountNumber,a.customerId,c.fullName,a.accountType,a.status
        FROM dbo.accounts a JOIN dbo.customers c ON c.customerId=a.customerId
        WHERE a.status<>'Closed' AND (@Number IS NULL OR a.accountNumber=@Number) ORDER BY c.fullName,a.accountNumber;
    ELSE IF @Part IN ('Customers','Profile') AND (@ops=1 OR @admin=1 OR (@customer=1 AND @Part='Profile'))
        SELECT c.customerId,c.fullName,c.email,c.phone,c.city,c.status,c.riskLevel,c.tierId,t.maxSingleTransfer,t.dailyTransferLimit
        FROM dbo.vw_CustomerSearch c LEFT JOIN dbo.kyc_tiers t ON t.tierId=c.tierId
        WHERE (@ops=1 OR @admin=1 OR c.userId=@ActorUserId)
        AND (@CustomerId IS NULL OR c.customerId=@CustomerId)
        AND (@Term IS NULL OR c.fullName LIKE '%'+@Term+'%' OR c.email LIKE '%'+@Term+'%' OR c.phone LIKE '%'+@Term+'%'
            OR EXISTS(SELECT 1 FROM dbo.accounts a WHERE a.customerId=c.customerId AND a.accountNumber LIKE '%'+@Term+'%'))
        ORDER BY c.fullName,c.customerId;
    ELSE IF @Part='Accounts' AND (@ops=1 OR @customer=1)
        SELECT accountId,accountNumber,customerId,accountType,status,balance,overdraftLimit,interestRateLabel,maxBalance,
            remainingDaily,remainingWithdrawals
        FROM dbo.vw_MyAccounts
        WHERE (@ops=1 OR userId=@ActorUserId) AND (@CustomerId IS NULL OR customerId=@CustomerId)
        ORDER BY accountNumber;
    ELSE IF @Part IN ('Activity','History') AND (@ops=1 OR @customer=1)
        SELECT TOP (CASE WHEN @Part='Activity' THEN 5 ELSE 250 END)
            t.referenceNo,t.requestedAt,COALESCE(t.description,t.transferType),t.amount,
            CONVERT(BIT,IIF(t.sourceAccountId=a.accountId,1,0)) AS outgoing
        FROM dbo.accounts a JOIN dbo.customers c ON c.customerId=a.customerId
        JOIN dbo.transfers t ON a.accountId IN (t.sourceAccountId,t.destinationAccountId)
        WHERE a.accountNumber=@Number AND (@ops=1 OR c.userId=@ActorUserId)
        AND t.status IN ('Completed','Reversed') ORDER BY t.requestedAt DESC,t.transferId DESC;
    ELSE
        RETURN;
    SET @ResultCode='OK';
END;
GO
