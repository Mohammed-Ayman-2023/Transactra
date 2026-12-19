USE Transactra;
GO
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
-- Lock the seed range until commit so parallel seed runs cannot interleave.
DECLARE @lock INT;
EXEC @lock = sys.sp_getapplock @Resource='Transactra.Seed.Onboarding', @LockMode='Exclusive', @LockOwner='Transaction';
IF @lock < 0 THROW 51100, 'Could not lock the onboarding seed.', 1;
IF NOT EXISTS (SELECT 1 FROM dbo.users WHERE userId = 2)
    OR NOT EXISTS (SELECT 1 FROM dbo.roles WHERE roleId=1 AND name='Customer')
    OR (SELECT COUNT(*) FROM dbo.kyc_tiers WHERE tierId BETWEEN 1 AND 3) <> 3
    THROW 51101, 'Run 00_reference before this seed.', 1;
DECLARE @entry INT, @listed NVARCHAR(100);
SELECT TOP (1) @entry=entryId, @listed=fullName FROM dbo.watchlist_entries WHERE isActive=1 ORDER BY entryId;
IF @entry IS NULL THROW 51102, 'Seed an active fictional watchlist entry first.', 1;
DECLARE @today DATE = CONVERT(date,SYSDATETIME());
DECLARE @people TABLE (id INT PRIMARY KEY, fullName NVARCHAR(100), city NVARCHAR(50));
INSERT @people VALUES
    (1, N'Mona Hassan Shaker', N'Cairo'),
    (2, N'Omar Nabil Farid', N'Giza'),
    (3, N'Salma Adel Zaki', N'Alexandria'),
    (4, N'Karim Said Amin', N'Aswan'),
    (5, N'Nour Sami Khalil', N'Mansoura'),
    (6, N'Hana Tarek Fahmy', N'Cairo'),
    (7, N'Yara Hani Mansour', N'Giza'),
    (8, N'Ali Sherif Zayed', N'Alexandria'),
    (9, N'Nada Kamal Selim', N'Aswan'),
    (10, N'Hany Kamal Selim', N'Mansoura'),
    (11, N'Dina Kamal Selim', N'Cairo'),
    (12, N'Mariam Kamal Selim', N'Giza'),
    (13, @listed, N'Alexandria'),
    (14, N'Dalia Kamal Selim', N'Aswan'),
    (15, N'Farah Kamal Selim', N'Mansoura'),
    (16, N'Bassem Kamal Selim', N'Cairo'),
    (17, N'Nada Fawzy Selim', N'Giza'),
    (18, N'Hany Fawzy Selim', N'Alexandria'),
    (19, N'Dina Fawzy Selim', N'Aswan'),
    (20, N'Mariam Fawzy Selim', N'Mansoura'),
    (21, N'Mostafa Fawzy Selim', N'Cairo'),
    (22, N'Dalia Fawzy Selim', N'Giza'),
    (23, N'Farah Fawzy Selim', N'Alexandria'),
    (24, N'Bassem Fawzy Selim', N'Aswan'),
    (25, N'Nada Rashad Selim', N'Mansoura'),
    (26, N'Hany Rashad Selim', N'Cairo'),
    (27, N'Dina Rashad Selim', N'Giza'),
    (28, N'Mariam Rashad Selim', N'Alexandria'),
    (29, N'Mostafa Rashad Selim', N'Aswan'),
    (30, N'Dalia Rashad Selim', N'Mansoura'),
    (31, N'Farah Rashad Selim', N'Cairo'),
    (32, N'Bassem Rashad Selim', N'Giza'),
    (33, N'Nada Maher Selim', N'Alexandria'),
    (34, N'Hany Maher Selim', N'Aswan'),
    (35, N'Dina Maher Selim', N'Mansoura'),
    (36, @listed, N'Cairo'),
    (37, N'Mostafa Maher Selim', N'Giza'),
    (38, N'Dalia Maher Selim', N'Alexandria'),
    (39, N'Farah Maher Selim', N'Aswan'),
    (40, @listed, N'Mansoura');
DECLARE @demoHash NVARCHAR(512) = N'AQAAAAIAAYagAAAAEFaQ4bK4lcZOx7vacL+rzZV9+qV1cTw0pvmuHPEC8Yp8rF3ENvciiYPqq5LKv0U6pw==';
DECLARE @customerUsers TABLE (userId INT PRIMARY KEY, displayName NVARCHAR(100));
INSERT @customerUsers SELECT id+8,fullName FROM @people;
INSERT @customerUsers VALUES (49,N'Mona Adel'),(50,N'Yassin Nabil'),(51,N'Sara Ashraf');

SET IDENTITY_INSERT dbo.users ON;
INSERT dbo.users(userId,email,displayName,passwordHash,failedLoginCount,lockoutEndAt)
SELECT u.userId,CONCAT('customer',u.userId,'@transactra.local'),u.displayName,@demoHash,
       IIF(u.userId=20,5,0),IIF(u.userId=20,DATEADD(minute,15,SYSUTCDATETIME()),NULL)
FROM @customerUsers u WHERE NOT EXISTS(SELECT 1 FROM dbo.users WHERE userId=u.userId);
SET IDENTITY_INSERT dbo.users OFF;

INSERT dbo.user_roles(userId,roleId)
SELECT u.userId,1 FROM @customerUsers u
WHERE NOT EXISTS(SELECT 1 FROM dbo.user_roles WHERE userId=u.userId AND roleId=1);

SET IDENTITY_INSERT dbo.customers ON;
INSERT dbo.customers(customerId,userId,fullName,dateOfBirth,phone,city,identityRef,riskLevel,tierId,status)
SELECT id,id+8,fullName,DATEADD(year,-IIF(id=38,17,22+id%27),@today),
       CONCAT('01',SUBSTRING('0125',1+id%4,1),RIGHT('00000000'+CAST(id AS VARCHAR(8)),8)),
       city,CONCAT('9999999999',RIGHT('0000'+CAST(id AS VARCHAR(4)),4)),
       CASE WHEN id BETWEEN 26 AND 34 AND id%5=0 THEN 'High'
            WHEN id<=34 THEN IIF(id%2=0,'Medium','Low') END,
       CASE WHEN id<=10 THEN 3 WHEN id<=25 THEN 2 WHEN id<=34 THEN 1 END,
       CASE WHEN id<=34 THEN 'Active' WHEN id<=37 THEN 'Pending' ELSE 'Rejected' END
FROM @people p WHERE NOT EXISTS (SELECT 1 FROM dbo.customers WHERE customerId=p.id);
SET IDENTITY_INSERT dbo.customers OFF;

SET IDENTITY_INSERT dbo.kyc_applications ON;
INSERT dbo.kyc_applications(applicationId,customerId,status,submittedAt,reviewedBy,decidedBy,decidedAt,decisionReason)
SELECT id,id,CASE WHEN id<=34 THEN 'Approved' WHEN id=35 THEN 'Submitted' WHEN id=36 THEN 'UnderReview' WHEN id=37 THEN 'Returned' ELSE 'Rejected' END,
       DATEADD(day,-45+id,@today),IIF(id=35,NULL,2),IIF(id IN(35,36),NULL,2),
       IIF(id IN(35,36),NULL,DATEADD(day,-44+id,@today)),
       CASE id WHEN 37 THEN N'Please supply proof of address.' WHEN 38 THEN N'Applicant is under eighteen.'
           WHEN 39 THEN N'Identity document has expired.' WHEN 40 THEN N'Confirmed synthetic watchlist match.' END
FROM @people p WHERE NOT EXISTS (SELECT 1 FROM dbo.kyc_applications WHERE applicationId=p.id);
SET IDENTITY_INSERT dbo.kyc_applications OFF;

INSERT dbo.kyc_documents(applicationId,documentType,referenceNumber,issueDate,expiryDate)
SELECT id,d.kind,CONCAT('DEMO-',id,'-',d.kind),DATEADD(year,-2,@today),DATEADD(year,IIF(id=39,-1,3),@today)
FROM @people p CROSS JOIN (VALUES('NationalID'),('Passport'),('ProofOfAddress')) d(kind)
WHERE (kind='NationalID' OR (kind='Passport' AND id%3=0) OR (kind='ProofOfAddress' AND id<>37))
AND NOT EXISTS (SELECT 1 FROM dbo.kyc_documents WHERE applicationId=p.id AND documentType=d.kind);

INSERT dbo.screening_results(applicationId,revisionNo,runAt,runBy,outcome,entryId,matchReason,disposition,dispositionReason,dispositionedBy)
SELECT id,1,DATEADD(day,-44+id,@today),2,IIF(id IN(13,36,40),'PossibleMatch','Clear'),
       IIF(id IN(13,36,40),@entry,NULL),IIF(id IN(13,36,40),'Exact fictional name',NULL),
       CASE id WHEN 13 THEN 'FalsePositive' WHEN 40 THEN 'TrueMatch' END,
       CASE id WHEN 13 THEN 'Different synthetic identity.' WHEN 40 THEN 'Confirmed synthetic identity.' END,
       IIF(id IN(13,40),2,NULL)
FROM @people p WHERE id<>35 AND NOT EXISTS (SELECT 1 FROM dbo.screening_results WHERE applicationId=p.id AND revisionNo=1);

DECLARE @accounts TABLE(id INT PRIMARY KEY, ownerId INT, kind VARCHAR(8));
INSERT @accounts VALUES(1,NULL,'Checking');
INSERT @accounts SELECT id+1,id,'Checking' FROM @people WHERE id<=34;
INSERT @accounts SELECT id+35,id,'Savings' FROM @people WHERE id<=20;
INSERT @accounts SELECT id+55,id,'Wallet' FROM @people WHERE id<=10;
SET IDENTITY_INSERT dbo.accounts ON;
INSERT dbo.accounts(accountId,accountNumber,customerId,accountType,isInternal,status,closedAt)
SELECT id, CONCAT(CASE kind WHEN 'Checking' THEN '10' WHEN 'Savings' THEN '20' ELSE '30' END,
       RIGHT('0000000000'+CAST(id AS VARCHAR(10)),10)),ownerId,kind,IIF(id=1,1,0),
       CASE WHEN id IN(54,64) THEN 'Frozen' WHEN id=55 THEN 'Closed' ELSE 'Active' END,
       IIF(id=55,SYSDATETIME(),NULL)
FROM @accounts a WHERE NOT EXISTS (SELECT 1 FROM dbo.accounts WHERE accountId=a.id);
SET IDENTITY_INSERT dbo.accounts OFF;
INSERT dbo.checking_accounts(accountId)
SELECT id FROM @accounts a WHERE kind='Checking'
AND NOT EXISTS (SELECT 1 FROM dbo.checking_accounts WHERE accountId=a.id);
INSERT dbo.savings_accounts(accountId,interestRateLabel)
SELECT id,N'Synthetic 3%' FROM @accounts a WHERE kind='Savings'
AND NOT EXISTS (SELECT 1 FROM dbo.savings_accounts WHERE accountId=a.id);
INSERT dbo.wallet_accounts(accountId)
SELECT id FROM @accounts a WHERE kind='Wallet'
AND NOT EXISTS (SELECT 1 FROM dbo.wallet_accounts WHERE accountId=a.id);
COMMIT;
