USE Transactra;
GO
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
-- Run in SSMS against seeded data. Write examples roll back their demonstration.
-- Q-O01 Current application and document metadata for the signed-in customer.
DECLARE @ActorUserId INT=45;
SELECT a.referenceNo,a.status,a.revisionNo,a.submittedAt,a.decidedAt,a.decisionReason,d.*
FROM dbo.customers c JOIN dbo.kyc_applications a ON a.customerId=c.customerId
LEFT JOIN dbo.kyc_documents d ON d.applicationId=a.applicationId WHERE c.userId=@ActorUserId;
GO
-- Q-O02 Submit a fictional application for an eligible registered user.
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
END;
ROLLBACK;
GO
-- Q-O03 Correct and resubmit the customer's returned application.
DECLARE @ActorUserId INT=45, @application INT=37, @city NVARCHAR(50)=N'Giza';
BEGIN TRANSACTION;
UPDATE a SET revisionNo=revisionNo+1,status='Submitted',submittedAt=SYSDATETIME(),
    reviewedBy=NULL,decidedBy=NULL,decidedAt=NULL,decisionReason=NULL
FROM dbo.kyc_applications a JOIN dbo.customers c ON c.customerId=a.customerId
WHERE a.applicationId=@application AND c.userId=@ActorUserId AND a.status='Returned';
IF @@ROWCOUNT=1
BEGIN
    UPDATE dbo.customers SET city=@city WHERE userId=@ActorUserId;
    DELETE dbo.kyc_documents WHERE applicationId=@application AND documentType='ProofOfAddress';
    INSERT dbo.kyc_documents VALUES(@application,'ProofOfAddress',N'DEMO-ADDRESS','20240101','20340101');
    EXEC dbo.usp_WriteAudit @ActorUserId,'ApplicationResubmitted','Application',@application;
END;
ROLLBACK;
GO
