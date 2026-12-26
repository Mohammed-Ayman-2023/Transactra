USE Transactra;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
BEGIN TRANSACTION;
DECLARE @lock INT;
EXEC @lock=sys.sp_getapplock @Resource='Transactra.Seed.Reference', @LockMode='Exclusive', @LockOwner='Transaction';
IF @lock<0 THROW 51300,'Unable to lock reference seed.',1;

SET IDENTITY_INSERT dbo.roles ON;
INSERT dbo.roles(roleId,name,description) SELECT v.* FROM (VALUES
    (1,'Customer',N'Applies for and uses fictional bank accounts'),
    (2,'OperationsOfficer',N'Reviews applications and services accounts'),
    (3,'ComplianceAnalyst',N'Reviews alerts and manages cases'),
    (4,'Administrator',N'Manages staff and oversees all operations')) v(roleId,name,description)
WHERE NOT EXISTS (SELECT 1 FROM dbo.roles t WHERE t.roleId=v.roleId);
SET IDENTITY_INSERT dbo.roles OFF;

SET IDENTITY_INSERT dbo.kyc_tiers ON;
INSERT dbo.kyc_tiers(tierId,name,maxSingleTransfer,dailyTransferLimit) SELECT v.* FROM (VALUES
    (1,'Tier 1',5000,10000),
    (2,'Tier 2',20000,50000),
    (3,'Tier 3',100000,250000)) v(tierId,name,maxSingleTransfer,dailyTransferLimit)
WHERE NOT EXISTS (SELECT 1 FROM dbo.kyc_tiers t WHERE t.tierId=v.tierId);
SET IDENTITY_INSERT dbo.kyc_tiers OFF;

SET IDENTITY_INSERT dbo.fraud_rules ON;
INSERT dbo.fraud_rules(ruleId,code,name,description,severity,thresholdCount,thresholdAmount,windowMinutes) SELECT v.* FROM (VALUES
    (1,'LARGE_TRANSFER',N'Large transfer',N'Outgoing transfer meets the amount threshold.','Medium',NULL,5000,60),
    (2,'VELOCITY',N'Transfer velocity',N'One account sends several transfers within the window.','Medium',4,NULL,60),
    (3,'FAN_IN',N'Fan-in activity',N'One recipient receives transfers from several distinct senders.','High',4,NULL,60),
    (4,'NEW_ACCOUNT_LARGE',N'New account large transfer',N'A new account makes a large outgoing transfer.','High',NULL,8000,10080),
    (5,'ROUND_AMOUNTS',N'Repeated round amounts',N'Several outgoing transfers use round-thousand amounts.','Low',3,NULL,1440)) v(ruleId,code,name,description,severity,thresholdCount,thresholdAmount,windowMinutes)
WHERE NOT EXISTS (SELECT 1 FROM dbo.fraud_rules t WHERE t.ruleId=v.ruleId);
SET IDENTITY_INSERT dbo.fraud_rules OFF;

DECLARE @watchlist TABLE(entryId INT PRIMARY KEY, fullName NVARCHAR(100), isActive BIT);
INSERT @watchlist VALUES
    (1,N'Hani Adel Mansour',1),
    (2,N'Mariam Khaled Nassar',1),
    (3,N'Ayman Fathi Morsi',1),
    (4,N'Yasmine Farid Ragab',1),
    (5,N'Adel Kamal Badr',1),
    (6,N'Huda Nabil Nassar',1),
    (7,N'Nabil Safwat Fahmy',1),
    (8,N'Amira Saad Hasan',1),
    (9,N'Ahmed Farouk Amin',1),
    (10,N'Salma Tarek Zayed',1),
    (11,N'Hesham Wael Younis',1),
    (12,N'Lobna Samir Azzam',0);
SET IDENTITY_INSERT dbo.watchlist_entries ON;
INSERT dbo.watchlist_entries(entryId,fullName,normalizedName,sourceLabel,isActive)
SELECT entryId,fullName,UPPER(fullName),N'Mock Sanctions List A',isActive FROM @watchlist v
WHERE NOT EXISTS(SELECT 1 FROM dbo.watchlist_entries t WHERE t.entryId=v.entryId);
SET IDENTITY_INSERT dbo.watchlist_entries OFF;

DECLARE @demoHash NVARCHAR(512)=N'AQAAAAIAAYagAAAAEFaQ4bK4lcZOx7vacL+rzZV9+qV1cTw0pvmuHPEC8Yp8rF3ENvciiYPqq5LKv0U6pw==';
SET IDENTITY_INSERT dbo.users ON;
INSERT dbo.users(userId,email,displayName,passwordHash,status,mustChangePassword) SELECT v.* FROM (VALUES
    (1,N'admin@transactra.local',N'Nadia Samir',@demoHash,'Active',1),
    (2,N'omar.fathy@transactra.local',N'Omar Fathy',@demoHash,'Active',0),
    (3,N'nada.shaker@transactra.local',N'Nada Shaker',@demoHash,'Active',0),
    (4,N'hassan.adel@transactra.local',N'Hassan Adel',@demoHash,'Active',0),
    (5,N'aya.nabil@transactra.local',N'Aya Nabil',@demoHash,'Active',0),
    (6,N'kareem.anwar@transactra.local',N'Kareem Anwar',@demoHash,'Active',0),
    (7,N'laila.mostafa@transactra.local',N'Laila Mostafa',@demoHash,'Active',0),
    (8,N'tarek.zaki@transactra.local',N'Tarek Zaki',@demoHash,'Inactive',0)) v(userId,email,displayName,passwordHash,status,mustChangePassword)
WHERE NOT EXISTS (SELECT 1 FROM dbo.users t WHERE t.userId=v.userId);
SET IDENTITY_INSERT dbo.users OFF;

INSERT dbo.user_roles(userId,roleId,assignedBy)
SELECT v.userId,v.roleId,IIF(v.userId=1,NULL,1)
FROM (VALUES (1,4),(2,2),(3,2),(4,2),(5,3),(6,3),(7,4),(7,3),(8,2)) v(userId,roleId)
WHERE NOT EXISTS(SELECT 1 FROM dbo.user_roles t WHERE t.userId=v.userId AND t.roleId=v.roleId);
COMMIT;
