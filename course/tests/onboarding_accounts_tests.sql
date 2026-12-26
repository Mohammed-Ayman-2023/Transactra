USE Transactra;
GO
SET NOCOUNT, XACT_ABORT ON;
DECLARE @code VARCHAR(30), @id INT, @today DATE=CONVERT(date,SYSUTCDATETIME());
DECLARE @minor DATE=DATEADD(year,-17,@today), @adult DATE=DATEADD(year,-25,@today);
DECLARE @documents NVARCHAR(MAX)=(SELECT 'NationalID' documentType,N'TEST-DOC' referenceNumber,
    DATEADD(day,-1,@today) issueDate,DATEADD(year,1,@today) expiryDate FOR JSON PATH);

EXEC dbo.usp_SubmitApplication 49,N'Mona Test',@minor,'01090000499',N'Cairo','77777777700049',@documents,@id OUTPUT,@code OUTPUT;
IF @code<>'UNDER_18' THROW 50027,'Under-age submission was not refused.',1;

EXEC dbo.usp_SubmitApplication 43,N'Mona Test',@adult,'01090000499',N'Cairo','77777777700049',@documents,@id OUTPUT,@code OUTPUT;
IF @code<>'APPLICATION_IN_PROGRESS' THROW 50027,'Duplicate application was not refused.',1;

EXEC dbo.usp_DecideApplication 2,36,'Approve','Low',2,N'Fictional screening checks complete.',@code OUTPUT;
IF @code<>'OPEN_MATCH' THROW 50027,'An undispositioned match did not block approval.',1;

BEGIN TRANSACTION;
EXEC dbo.usp_SubmitApplication 49,N'Mona Test Applicant',@adult,'01090000499',N'Cairo','77777777700049',@documents,@id OUTPUT,@code OUTPUT;
IF @code<>'OK' THROW 50027,'Application submission failed.',1;
DECLARE @matches INT;
EXEC dbo.usp_RunScreening 2,@id,@matches OUTPUT,@code OUTPUT;
IF @code<>'OK' THROW 50027,'Screening failed.',1;
DECLARE @screening INT;
WHILE EXISTS(SELECT 1 FROM dbo.screening_results WHERE applicationId=@id AND outcome='PossibleMatch' AND disposition IS NULL)
BEGIN
    SELECT @screening=MIN(screeningId) FROM dbo.screening_results
    WHERE applicationId=@id AND outcome='PossibleMatch' AND disposition IS NULL;
    EXEC dbo.usp_DispositionMatch 2,@screening,'FalsePositive',N'Different fictional identity.',@code OUTPUT;
    IF @code<>'OK' THROW 50027,'Disposition failed.',1;
END;
EXEC dbo.usp_DecideApplication 2,@id,'Approve','Low',2,N'Fictional screening checks complete.',@code OUTPUT;
IF @code<>'OK' OR NOT EXISTS(SELECT 1 FROM dbo.customers WHERE userId=49 AND status='Active' AND tierId=2)
    THROW 50027,'Approval did not activate the customer.',1;
DECLARE @customer INT=(SELECT customerId FROM dbo.customers WHERE userId=49),@number CHAR(12),@saving CHAR(12),@wallet CHAR(12);
EXEC dbo.usp_OpenAccount 2,@customer,'Checking',0,NULL,NULL,@number OUTPUT,@code OUTPUT;
IF @code<>'OK' THROW 50028,'Opening a checking account failed.',1;
EXEC dbo.usp_OpenAccount 2,@customer,'Savings',0,N'Synthetic 3%',NULL,@saving OUTPUT,@code OUTPUT;
IF @code<>'OK' THROW 50028,'Opening a savings account failed.',1;
EXEC dbo.usp_OpenAccount 2,@customer,'Wallet',0,NULL,50000,@wallet OUTPUT,@code OUTPUT;
IF @code<>'OK' THROW 50028,'Opening a wallet failed.',1;
DECLARE @account INT=(SELECT accountId FROM dbo.accounts WHERE accountNumber=@number);
DECLARE @key UNIQUEIDENTIFIER=NEWID(), @reference VARCHAR(20), @retry VARCHAR(20);
EXEC dbo.usp_RecordDeposit 2,@account,12000,N'Synthetic salary',@key,@reference OUTPUT,@code OUTPUT;
IF @code<>'OK' THROW 50029,'First deposit failed.',1;
EXEC dbo.usp_RecordDeposit 2,@account,12000,N'Synthetic salary',@key,@retry OUTPUT,@code OUTPUT;
IF @code<>'OK' OR @retry<>@reference THROW 50029,'Deposit retry did not return its first reference.',1;
IF (SELECT balance FROM dbo.accounts WHERE accountId=@account)<>12000 THROW 50029,'Duplicate credit or missing deposit.',1;
IF (SELECT COUNT(*) FROM dbo.ledger_entries e JOIN dbo.transfers t ON t.transferId=e.transferId WHERE t.referenceNo=@reference)<>2
    THROW 50029,'Expected two ledger postings.',1;
IF (SELECT COUNT(*) FROM dbo.audit_logs WHERE entityType='Application' AND entityId=CONVERT(VARCHAR(30),@id)
    AND actionType IN ('ApplicationSubmitted','ApplicationScreened','ApplicationDecided'))<>3
    THROW 50030,'Required audit history not found.',1;

-- The procedure refuses the change and the test rolls back its fixtures.
EXEC dbo.usp_ChangeAccountStatus 2,@account,'Closed',N'Fictional account closure request.',@code OUTPUT;
IF @code<>'BALANCE_NOT_ZERO' THROW 50028,'Closing a funded account was not refused.',1;
IF @@TRANCOUNT>0 ROLLBACK;

DECLARE @number2 CHAR(12);
EXEC dbo.usp_OpenAccount 2,1,'Checking',0,NULL,NULL,@number2 OUTPUT,@code OUTPUT;
IF @code<>'ACCOUNT_LIMIT_REACHED' THROW 50028,'Second checking account was not refused.',1;
IF EXISTS(SELECT 1 FROM dbo.customers WHERE userId=49) THROW 50030,'Test fixtures were not rolled back.',1;
PRINT 'PASS: onboarding, open match, account types and limits, closure, idempotent deposit and audit.';
GO
