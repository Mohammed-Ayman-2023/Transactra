USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER FUNCTION dbo.fn_HasActiveRole(@UserId INT, @Role VARCHAR(20))
RETURNS BIT
AS
BEGIN
    RETURN CASE WHEN EXISTS (
        SELECT 1 FROM dbo.users u JOIN dbo.user_roles ur ON ur.userId=u.userId
        JOIN dbo.roles r ON r.roleId=ur.roleId
        WHERE u.userId=@UserId AND u.status='Active' AND r.name=@Role
    ) THEN 1 ELSE 0 END;
END;
GO
CREATE OR ALTER PROCEDURE dbo.usp_SaveApplication
    @ActorUserId INT, @ApplicationId INT OUTPUT, @FullName NVARCHAR(100),
    @DateOfBirth DATE, @Phone CHAR(11), @City NVARCHAR(50), @IdentityRef CHAR(14),
    @DocumentsJson NVARCHAR(MAX), @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;
    DECLARE @today DATE=CONVERT(date,SYSUTCDATETIME()), @editing BIT=IIF(@ApplicationId IS NULL,0,1);
    SET @ResultCode='INVALID_INPUT';
    IF dbo.fn_HasActiveRole(@ActorUserId,'Customer')=0
    BEGIN
        SET @ResultCode='FORBIDDEN';
        RETURN;
    END;
    IF @DateOfBirth IS NULL OR @DateOfBirth>DATEADD(year,-18,@today)
    BEGIN
        SET @ResultCode='UNDER_18';
        RETURN;
    END;
    IF ISNULL(LEN(TRIM(@FullName)),0)<2 OR ISNULL(LEN(TRIM(@City)),0)=0
        OR ISNULL(@Phone,'') NOT LIKE '01[0125][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]'
        OR LEN(ISNULL(@IdentityRef,''))<>14 OR @IdentityRef LIKE '%[^0-9]%'
        RETURN;

    SET @ResultCode='INVALID_DOCUMENTS';
    IF ISNULL(ISJSON(@DocumentsJson),0)<>1 OR LEFT(LTRIM(@DocumentsJson),1)<>'[' RETURN;
    DECLARE @documents TABLE (kind NVARCHAR(MAX), referenceNo NVARCHAR(MAX), issued DATE, expires DATE);
    INSERT @documents SELECT kind,referenceNo,TRY_CONVERT(date,issued,23),TRY_CONVERT(date,expires,23)
    FROM OPENJSON(@DocumentsJson) WITH (
        kind NVARCHAR(MAX) '$.documentType', referenceNo NVARCHAR(MAX) '$.referenceNumber',
        issued NVARCHAR(40) '$.issueDate', expires NVARCHAR(40) '$.expiryDate'
    );
    IF (SELECT COUNT(*) FROM @documents) NOT BETWEEN 1 AND 3
        OR NOT EXISTS(SELECT 1 FROM @documents WHERE kind IN ('NationalID','Passport'))
        OR EXISTS(SELECT 1 FROM @documents WHERE kind IS NULL OR kind NOT IN ('NationalID','Passport','ProofOfAddress')
            OR ISNULL(LEN(TRIM(referenceNo)),0) NOT BETWEEN 1 AND 30 OR issued IS NULL OR expires IS NULL
            OR issued>@today OR expires<=@today OR expires<=issued)
        OR EXISTS(SELECT 1 FROM @documents GROUP BY CONVERT(NVARCHAR(14),kind) HAVING COUNT(*)>1)
        RETURN;

    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @customer INT, @status VARCHAR(8);
        SELECT @customer=customerId,@status=status FROM dbo.customers WITH(UPDLOCK,HOLDLOCK) WHERE userId=@ActorUserId;
        IF EXISTS(SELECT 1 FROM dbo.customers WITH(UPDLOCK,HOLDLOCK)
                  WHERE identityRef=@IdentityRef AND customerId<>ISNULL(@customer,0))
            SET @ResultCode='IDENTITY_IN_USE';
        ELSE IF @editing=1 AND NOT EXISTS(SELECT 1 FROM dbo.kyc_applications WITH(UPDLOCK,HOLDLOCK)
                          WHERE applicationId=@ApplicationId AND customerId=@customer AND status='Returned')
            SET @ResultCode='NOT_RETURNED';
        ELSE IF @editing=0 AND (@status IN ('Pending','Active') OR EXISTS(
                    SELECT 1 FROM dbo.kyc_applications WITH(UPDLOCK,HOLDLOCK)
                    WHERE customerId=@customer AND status IN ('Submitted','UnderReview','Returned','Approved')))
            SET @ResultCode='APPLICATION_IN_PROGRESS';
        ELSE IF @editing=0 AND EXISTS(SELECT 1 FROM dbo.kyc_applications WHERE customerId=@customer
                             AND status='Rejected' AND decidedAt>DATEADD(day,-30,SYSUTCDATETIME()))
            SET @ResultCode='REAPPLICATION_WAIT';
        ELSE
            SET @ResultCode='OK';

        IF @ResultCode<>'OK'
        BEGIN
            ROLLBACK;
            RETURN;
        END;

        IF @customer IS NULL
        BEGIN
            INSERT dbo.customers(userId,fullName,dateOfBirth,phone,city,identityRef,status)
            VALUES(@ActorUserId,TRIM(@FullName),@DateOfBirth,@Phone,TRIM(@City),@IdentityRef,'Pending');
            SET @customer=SCOPE_IDENTITY();
        END
        ELSE
            UPDATE dbo.customers SET fullName=TRIM(@FullName),dateOfBirth=@DateOfBirth,phone=@Phone,
                city=TRIM(@City),identityRef=@IdentityRef,status='Pending' WHERE customerId=@customer;

        IF @editing=1
        BEGIN
            UPDATE dbo.kyc_applications SET status='Submitted',revisionNo=revisionNo+1,
                submittedAt=SYSUTCDATETIME(),reviewedBy=NULL,decidedBy=NULL,decidedAt=NULL,decisionReason=NULL
            WHERE applicationId=@ApplicationId;
            DELETE dbo.kyc_documents WHERE applicationId=@ApplicationId;
        END
        ELSE
        BEGIN
            INSERT dbo.kyc_applications(customerId,status,submittedAt) VALUES(@customer,'Submitted',SYSUTCDATETIME());
            SET @ApplicationId=SCOPE_IDENTITY();
        END;

        INSERT dbo.kyc_documents(applicationId,documentType,referenceNumber,issueDate,expiryDate)
        SELECT @ApplicationId,kind,TRIM(referenceNo),issued,expires FROM @documents;
        DECLARE @action VARCHAR(40)=IIF(@editing=1,'ApplicationResubmitted','ApplicationSubmitted');
        EXEC dbo.usp_WriteAudit @ActorUserId,@action,'Application',@ApplicationId;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT>0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE dbo.usp_SubmitApplication
    @ActorUserId INT, @FullName NVARCHAR(100), @DateOfBirth DATE, @Phone CHAR(11), @City NVARCHAR(50),
    @IdentityRef CHAR(14), @DocumentsJson NVARCHAR(MAX), @ApplicationId INT OUTPUT, @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET @ApplicationId=NULL;
    EXEC dbo.usp_SaveApplication @ActorUserId,@ApplicationId OUTPUT,@FullName,@DateOfBirth,@Phone,@City,
        @IdentityRef,@DocumentsJson,@ResultCode OUTPUT;
END;
GO
CREATE OR ALTER PROCEDURE dbo.usp_ResubmitApplication
    @ActorUserId INT, @ApplicationId INT, @FullName NVARCHAR(100), @DateOfBirth DATE, @Phone CHAR(11), @City NVARCHAR(50),
    @IdentityRef CHAR(14), @DocumentsJson NVARCHAR(MAX), @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    IF @ApplicationId IS NULL
    BEGIN
        SET @ResultCode='NOT_RETURNED';
        RETURN;
    END;
    EXEC dbo.usp_SaveApplication @ActorUserId,@ApplicationId OUTPUT,@FullName,@DateOfBirth,@Phone,@City,
        @IdentityRef,@DocumentsJson,@ResultCode OUTPUT;
END;
GO
CREATE OR ALTER PROCEDURE dbo.usp_RunScreening
    @ActorUserId INT, @ApplicationId INT, @Matches INT OUTPUT, @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;
    SET @Matches=0;
    SET @ResultCode='FORBIDDEN';
    IF dbo.fn_HasActiveRole(@ActorUserId,'OperationsOfficer')=0 RETURN;

    BEGIN TRANSACTION;
    DECLARE @revision SMALLINT, @name NVARCHAR(100);
    SELECT @revision=a.revisionNo,@name=UPPER(c.fullName)
    FROM dbo.kyc_applications a WITH(UPDLOCK,HOLDLOCK) JOIN dbo.customers c ON c.customerId=a.customerId
    WHERE a.applicationId=@ApplicationId AND (a.status='Submitted' OR
        (a.status='UnderReview' AND a.reviewedBy=@ActorUserId));
    IF @revision IS NULL
    BEGIN
        SET @ResultCode='REVIEW_UNAVAILABLE';
        ROLLBACK;
        RETURN;
    END;

    IF EXISTS(SELECT 1 FROM dbo.screening_results WHERE applicationId=@ApplicationId AND revisionNo=@revision)
        SELECT @Matches=COUNT(*) FROM dbo.screening_results
        WHERE applicationId=@ApplicationId AND revisionNo=@revision AND outcome='PossibleMatch';
    ELSE
    BEGIN
        INSERT dbo.screening_results(applicationId,revisionNo,runAt,runBy,outcome,entryId,matchReason)
        SELECT @ApplicationId,@revision,SYSUTCDATETIME(),@ActorUserId,'PossibleMatch',entryId,
            IIF(normalizedName=@name,N'Exact normalized name',N'Similar sounding name')
        FROM dbo.watchlist_entries
        WHERE isActive=1 AND (normalizedName=@name OR DIFFERENCE(normalizedName,@name)=4);
        SET @Matches=@@ROWCOUNT;
        IF @Matches=0
            INSERT dbo.screening_results(applicationId,revisionNo,runAt,runBy,outcome)
            VALUES(@ApplicationId,@revision,SYSUTCDATETIME(),@ActorUserId,'Clear');

        EXEC dbo.usp_WriteAudit @ActorUserId,'ApplicationScreened','Application',@ApplicationId;
    END;
    UPDATE dbo.kyc_applications SET status='UnderReview',reviewedBy=@ActorUserId WHERE applicationId=@ApplicationId;
    SET @ResultCode='OK';
    COMMIT;
END;
GO
CREATE OR ALTER PROCEDURE dbo.usp_DispositionMatch
    @ActorUserId INT, @ScreeningId INT, @Disposition VARCHAR(13), @Reason NVARCHAR(500),
    @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;
    SET @ResultCode='FORBIDDEN';
    IF dbo.fn_HasActiveRole(@ActorUserId,'OperationsOfficer')=0 RETURN;
    SET @ResultCode='INVALID_INPUT';
    IF ISNULL(@Disposition,'') NOT IN ('FalsePositive','TrueMatch') OR ISNULL(LEN(TRIM(@Reason)),0)<10 RETURN;

    BEGIN TRANSACTION;
    DECLARE @application INT;
    SELECT @application=a.applicationId FROM dbo.kyc_applications a WITH(UPDLOCK,HOLDLOCK)
    JOIN dbo.screening_results s ON s.applicationId=a.applicationId AND s.revisionNo=a.revisionNo
    WHERE s.screeningId=@ScreeningId AND a.status='UnderReview' AND a.reviewedBy=@ActorUserId;
    UPDATE dbo.screening_results SET disposition=@Disposition,dispositionReason=TRIM(@Reason),dispositionedBy=@ActorUserId
    WHERE screeningId=@ScreeningId AND applicationId=@application AND outcome='PossibleMatch' AND disposition IS NULL;
    IF @@ROWCOUNT=0
    BEGIN
        SET @ResultCode='MATCH_UNAVAILABLE';
        ROLLBACK;
        RETURN;
    END;
    EXEC dbo.usp_WriteAudit @ActorUserId,'MatchDispositioned','Application',@application;
    SET @ResultCode='OK';
    COMMIT;
END;
GO
CREATE OR ALTER PROCEDURE dbo.usp_DecideApplication
    @ActorUserId INT, @ApplicationId INT, @Decision VARCHAR(10), @RiskLevel VARCHAR(6), @TierId TINYINT,
    @Reason NVARCHAR(500), @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;
    SET @ResultCode='FORBIDDEN';
    IF dbo.fn_HasActiveRole(@ActorUserId,'OperationsOfficer')=0 RETURN;
    SET @ResultCode='INVALID_INPUT';
    IF ISNULL(@Decision,'') NOT IN ('Approve','Reject','Return') OR ISNULL(LEN(TRIM(@Reason)),0)<10 RETURN;
    IF @Decision='Approve' AND (ISNULL(@RiskLevel,'') NOT IN ('Low','Medium','High')
        OR ISNULL(@TierId,0) NOT BETWEEN 1 AND 3 OR (@RiskLevel='High' AND @TierId<>1)) RETURN;

    BEGIN TRANSACTION;
    DECLARE @customer INT,@revision SMALLINT;
    SELECT @customer=customerId,@revision=revisionNo FROM dbo.kyc_applications WITH(UPDLOCK,HOLDLOCK)
    WHERE applicationId=@ApplicationId AND status='UnderReview' AND reviewedBy=@ActorUserId;
    SET @ResultCode=CASE
        WHEN @customer IS NULL THEN 'REVIEW_UNAVAILABLE'
        WHEN NOT EXISTS(SELECT 1 FROM dbo.screening_results WHERE applicationId=@ApplicationId AND revisionNo=@revision)
            THEN 'SCREENING_REQUIRED'
        WHEN EXISTS(SELECT 1 FROM dbo.screening_results WHERE applicationId=@ApplicationId AND revisionNo=@revision
                    AND outcome='PossibleMatch' AND disposition IS NULL) THEN 'OPEN_MATCH'
        WHEN @Decision<>'Reject' AND EXISTS(SELECT 1 FROM dbo.screening_results WHERE applicationId=@ApplicationId
                    AND revisionNo=@revision AND disposition='TrueMatch') THEN 'CONFIRMED_MATCH'
        WHEN @Decision='Approve' AND NOT EXISTS(SELECT 1 FROM dbo.kyc_documents WHERE applicationId=@ApplicationId
                    AND documentType IN ('NationalID','Passport') AND expiryDate>CONVERT(date,SYSUTCDATETIME()))
            THEN 'EXPIRED_DOCUMENTS'
        ELSE 'OK' END;
    IF @ResultCode<>'OK'
    BEGIN
        ROLLBACK;
        RETURN;
    END;

    DECLARE @state VARCHAR(11)=CASE @Decision WHEN 'Approve' THEN 'Approved' WHEN 'Return' THEN 'Returned' ELSE 'Rejected' END;
    UPDATE dbo.kyc_applications SET status=@state,decisionReason=TRIM(@Reason),decidedBy=@ActorUserId,
        decidedAt=SYSUTCDATETIME() WHERE applicationId=@ApplicationId;
    UPDATE dbo.customers SET status=CASE @Decision WHEN 'Approve' THEN 'Active' WHEN 'Reject' THEN 'Rejected' ELSE 'Pending' END,
        riskLevel=IIF(@Decision='Approve',@RiskLevel,NULL),tierId=IIF(@Decision='Approve',@TierId,NULL)
    WHERE customerId=@customer;
    DECLARE @details NVARCHAR(MAX)=(SELECT @state AS decision FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    EXEC dbo.usp_WriteAudit @ActorUserId,'ApplicationDecided','Application',@ApplicationId,'Success',@details;
    COMMIT;
END;
GO
CREATE OR ALTER PROCEDURE dbo.usp_StartApplicationReview
    @ActorUserId INT, @ApplicationId INT, @ResultCode VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT, XACT_ABORT ON;
    SET @ResultCode='FORBIDDEN';
    IF dbo.fn_HasActiveRole(@ActorUserId,'OperationsOfficer')=0 RETURN;
    BEGIN TRANSACTION;
    UPDATE dbo.kyc_applications SET status='UnderReview',reviewedBy=@ActorUserId
    WHERE applicationId=@ApplicationId AND status IN ('Submitted','UnderReview');
    IF @@ROWCOUNT=0
    BEGIN
        SET @ResultCode='REVIEW_UNAVAILABLE';
        ROLLBACK;
        RETURN;
    END;
    EXEC dbo.usp_WriteAudit @ActorUserId,'ApplicationReviewStarted','Application',@ApplicationId;
    SET @ResultCode='OK';
    COMMIT;
END;
GO
CREATE OR ALTER PROCEDURE dbo.usp_ReadOnboarding
    @ActorUserId INT, @ApplicationId INT = NULL, @Part VARCHAR(12), @ResultCode VARCHAR(30)=NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    -- SRS 2.3.1: operations review; compliance and administrators have read access to the queue and details
    DECLARE @staff BIT=IIF(dbo.fn_HasActiveRole(@ActorUserId,'OperationsOfficer')=1
        OR dbo.fn_HasActiveRole(@ActorUserId,'ComplianceAnalyst')=1 OR dbo.fn_HasActiveRole(@ActorUserId,'Administrator')=1,1,0);
    SET @ResultCode='FORBIDDEN';
    IF @staff=0 AND dbo.fn_HasActiveRole(@ActorUserId,'Customer')=0 RETURN;
    IF @Part='Queue' AND @staff=0 RETURN;
    IF @ApplicationId IS NULL AND @Part<>'Queue'
        SELECT TOP(1) @ApplicationId=a.applicationId FROM dbo.kyc_applications a
        JOIN dbo.customers c ON c.customerId=a.customerId WHERE c.userId=@ActorUserId
        ORDER BY a.applicationId DESC;

    IF @Part IN ('Application','Queue')
        SELECT a.applicationId,c.userId,a.status,a.revisionNo,a.submittedAt,a.reviewedBy,a.decisionReason,
             c.riskLevel,c.tierId,c.fullName,c.dateOfBirth,c.phone,c.city,c.identityRef,a.decidedAt,
             CASE WHEN EXISTS(SELECT 1 FROM dbo.screening_results s WHERE s.applicationId=a.applicationId
                               AND s.revisionNo=a.revisionNo AND s.outcome='PossibleMatch' AND s.disposition IS NULL)
                  THEN 'Open match'
                  WHEN EXISTS(SELECT 1 FROM dbo.screening_results s WHERE s.applicationId=a.applicationId AND s.revisionNo=a.revisionNo)
                  THEN 'Screened' ELSE 'Not run' END AS screeningState
        FROM dbo.kyc_applications a JOIN dbo.customers c ON c.customerId=a.customerId
        WHERE (@staff=1 OR c.userId=@ActorUserId)
          AND ((@Part='Queue' AND a.status IN ('Submitted','UnderReview')) OR a.applicationId=@ApplicationId)
        ORDER BY a.submittedAt,a.applicationId;
    ELSE IF @Part='Documents'
        SELECT d.documentType,d.referenceNumber,d.issueDate,d.expiryDate
        FROM dbo.kyc_documents d JOIN dbo.kyc_applications a ON a.applicationId=d.applicationId
        JOIN dbo.customers c ON c.customerId=a.customerId WHERE a.applicationId=@ApplicationId AND (@staff=1 OR c.userId=@ActorUserId);
    ELSE IF @Part='Screening' AND @staff=1
        SELECT s.screeningId,s.revisionNo,s.outcome,w.fullName,w.sourceLabel,s.matchReason,s.disposition,s.dispositionReason
        FROM dbo.screening_results s LEFT JOIN dbo.watchlist_entries w ON w.entryId=s.entryId
        WHERE s.applicationId=@ApplicationId ORDER BY s.revisionNo,s.screeningId;
    ELSE IF @Part='Timeline' AND EXISTS(SELECT 1 FROM dbo.kyc_applications a JOIN dbo.customers c ON c.customerId=a.customerId
                                        WHERE a.applicationId=@ApplicationId AND (@staff=1 OR c.userId=@ActorUserId))
        SELECT actionType,occurredAt,JSON_VALUE(details,'$.decision') AS decision
        FROM dbo.audit_logs WHERE entityType='Application' AND entityId=CONVERT(VARCHAR(30),@ApplicationId)
        AND actionType IN ('ApplicationSubmitted','ApplicationReviewStarted','ApplicationResubmitted','ApplicationDecided')
        ORDER BY occurredAt,auditId;
    SET @ResultCode='OK';
END;
GO
