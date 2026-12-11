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

-- Q-O04 Queue and current screening state.
DECLARE @status VARCHAR(11)=NULL, @officer INT=NULL;
SELECT a.referenceNo,c.fullName,c.city,a.status,a.submittedAt,a.revisionNo,u.displayName AS reviewer,
       DATEDIFF(hour,a.submittedAt,SYSDATETIME()) AS ageHours,
       CASE WHEN EXISTS(SELECT 1 FROM dbo.screening_results s WHERE s.applicationId=a.applicationId
            AND s.revisionNo=a.revisionNo AND s.outcome='PossibleMatch' AND s.disposition IS NULL) THEN 1 ELSE 0 END AS openMatch
FROM dbo.kyc_applications a JOIN dbo.customers c ON c.customerId=a.customerId
LEFT JOIN dbo.users u ON u.userId=a.reviewedBy
WHERE a.status IN ('Submitted','UnderReview') AND (@status IS NULL OR a.status=@status)
AND (@officer IS NULL OR a.reviewedBy=@officer) ORDER BY a.submittedAt;
GO
-- Q-O05 Start review. Run the following examples together in one SSMS session.
BEGIN TRANSACTION;
DECLARE @app INT=35,@officer INT=2;
UPDATE dbo.kyc_applications SET reviewedBy=@officer,status='UnderReview' WHERE applicationId=@app AND status='Submitted';
-- Q-O06 Applicant and document metadata.
SELECT c.fullName,c.dateOfBirth,c.city,c.phone,d.* FROM dbo.kyc_applications a
JOIN dbo.customers c ON c.customerId=a.customerId JOIN dbo.kyc_documents d ON d.applicationId=a.applicationId WHERE a.applicationId=@app;
-- Q-O07 Screening results.
SELECT s.*,w.fullName,w.sourceLabel FROM dbo.screening_results s LEFT JOIN dbo.watchlist_entries w ON w.entryId=s.entryId WHERE applicationId=@app;
-- Q-O08 Candidate watchlist matches.
DECLARE @name NVARCHAR(100)=(SELECT UPPER(c.fullName) FROM dbo.customers c JOIN dbo.kyc_applications a ON a.customerId=c.customerId WHERE a.applicationId=@app);
DECLARE @matches TABLE(entryId INT PRIMARY KEY,reason NVARCHAR(100));
INSERT @matches SELECT entryId,IIF(normalizedName=@name,'Exact name','Similar sounding name')
FROM dbo.watchlist_entries WHERE isActive=1 AND (normalizedName=@name OR DIFFERENCE(normalizedName,@name)=4);
-- Q-O09 Save results for the current revision.
DECLARE @revision SMALLINT=(SELECT revisionNo FROM dbo.kyc_applications WHERE applicationId=@app);
IF NOT EXISTS(SELECT 1 FROM dbo.screening_results WHERE applicationId=@app AND revisionNo=@revision)
BEGIN
    IF EXISTS(SELECT 1 FROM @matches)
        INSERT dbo.screening_results(applicationId,revisionNo,runBy,outcome,entryId,matchReason)
        SELECT @app,@revision,@officer,'PossibleMatch',entryId,reason FROM @matches;
    ELSE INSERT dbo.screening_results(applicationId,revisionNo,runBy,outcome) VALUES(@app,@revision,@officer,'Clear');
END;
-- Q-O10 Disposition one open match by its result key.
DECLARE @screening INT=(SELECT MIN(screeningId) FROM dbo.screening_results WHERE applicationId=@app AND revisionNo=@revision AND outcome='PossibleMatch');
UPDATE dbo.screening_results SET disposition='FalsePositive',dispositionedBy=@officer,dispositionReason=N'Different fictional identity.'
WHERE screeningId=@screening AND disposition IS NULL;
-- Q-O11 Approve both records after current-revision screening and identity checks.
SAVE TRANSACTION before_decision;
DECLARE @tier TINYINT=1,@risk VARCHAR(6)='Low';
UPDATE a SET status='Approved',decidedAt=SYSDATETIME(),decidedBy=@officer,decisionReason=N'Identity checks completed.'
FROM dbo.kyc_applications a WHERE applicationId=@app AND reviewedBy=@officer AND status='UnderReview'
AND EXISTS(SELECT 1 FROM dbo.screening_results WHERE applicationId=@app AND revisionNo=a.revisionNo)
AND NOT EXISTS(SELECT 1 FROM dbo.screening_results WHERE applicationId=@app AND revisionNo=a.revisionNo AND outcome='PossibleMatch' AND ISNULL(disposition,'')<>'FalsePositive')
AND EXISTS(SELECT 1 FROM dbo.kyc_documents WHERE applicationId=@app AND documentType IN('NationalID','Passport') AND expiryDate>CONVERT(date,SYSDATETIME()));
IF @@ROWCOUNT=1 UPDATE c SET status='Active',tierId=@tier,riskLevel=@risk FROM dbo.customers c
JOIN dbo.kyc_applications a ON a.customerId=c.customerId WHERE a.applicationId=@app;
ROLLBACK TRANSACTION before_decision;
-- Q-O12 Reject or return. A true match permits rejection only.
DECLARE @decision VARCHAR(11)='Returned', @reason NVARCHAR(500)=N'Please correct the document metadata.';
UPDATE a SET status=@decision,decidedBy=@officer,decidedAt=SYSDATETIME(),decisionReason=@reason
FROM dbo.kyc_applications a WHERE applicationId=@app AND reviewedBy=@officer AND status='UnderReview'
AND @decision IN('Returned','Rejected') AND LEN(TRIM(@reason)) BETWEEN 10 AND 500
AND EXISTS(SELECT 1 FROM dbo.screening_results WHERE applicationId=@app AND revisionNo=a.revisionNo)
AND NOT EXISTS(SELECT 1 FROM dbo.screening_results WHERE applicationId=@app AND revisionNo=a.revisionNo AND outcome='PossibleMatch'
    AND (disposition IS NULL OR (disposition='TrueMatch' AND @decision<>'Rejected')));
IF @@ROWCOUNT=1 UPDATE c SET status=IIF(@decision='Returned','Pending','Rejected') FROM dbo.customers c
JOIN dbo.kyc_applications a ON a.customerId=c.customerId WHERE a.applicationId=@app;
ROLLBACK;
GO
