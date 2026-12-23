
-- ===== sql/schema/01_create_database.sql =====
USE master;
GO
IF DB_ID(N'Transactra') IS NULL CREATE DATABASE Transactra;
GO
ALTER DATABASE Transactra SET ALLOW_SNAPSHOT_ISOLATION ON;
GO

GO

-- ===== sql/schema/02_tables.sql =====
USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;

IF OBJECT_ID(N'dbo.users', N'U') IS NULL
CREATE TABLE dbo.users (
    userId INT IDENTITY(1,1) NOT NULL,
    email NVARCHAR(256) NOT NULL,
    displayName NVARCHAR(100) NOT NULL,
    passwordHash NVARCHAR(512) NOT NULL,
    status VARCHAR(8) NOT NULL CONSTRAINT DF_users_status DEFAULT ('Active'),
    failedLoginCount TINYINT NOT NULL CONSTRAINT DF_users_failedLoginCount DEFAULT (0),
    lockoutEndAt DATETIME2(0) NULL,
    mustChangePassword BIT NOT NULL CONSTRAINT DF_users_mustChangePassword DEFAULT (0),
    createdAt DATETIME2(0) NOT NULL CONSTRAINT DF_users_createdAt DEFAULT (SYSDATETIME()),
    CONSTRAINT PK_users PRIMARY KEY (userId),
    CONSTRAINT UQ_users_email UNIQUE (email),
    CONSTRAINT CK_users_status CHECK (status IN ('Active', 'Inactive')),
    CONSTRAINT CK_users_UserFields CHECK (LEN(displayName) BETWEEN 2 AND 100 AND failedLoginCount <= 5 AND email COLLATE Latin1_General_100_BIN2 = LOWER(email))
);

IF OBJECT_ID(N'dbo.roles', N'U') IS NULL
CREATE TABLE dbo.roles (
    roleId TINYINT IDENTITY(1,1) NOT NULL,
    name VARCHAR(20) NOT NULL,
    description NVARCHAR(200) NULL,
    CONSTRAINT PK_roles PRIMARY KEY (roleId),
    CONSTRAINT UQ_roles_name UNIQUE (name),
    CONSTRAINT CK_roles_name CHECK (name IN ('Customer', 'OperationsOfficer', 'ComplianceAnalyst', 'Administrator'))
);

IF OBJECT_ID(N'dbo.user_roles', N'U') IS NULL
CREATE TABLE dbo.user_roles (
    userId INT NOT NULL,
    roleId TINYINT NOT NULL,
    assignedAt DATETIME2(0) NOT NULL CONSTRAINT DF_user_roles_assignedAt DEFAULT (SYSDATETIME()),
    assignedBy INT NULL,
    CONSTRAINT PK_user_roles PRIMARY KEY (userId,roleId),
    CONSTRAINT FK_user_roles_userId FOREIGN KEY (userId) REFERENCES dbo.users(userId),
    CONSTRAINT FK_user_roles_roleId FOREIGN KEY (roleId) REFERENCES dbo.roles(roleId),
    CONSTRAINT FK_user_roles_assignedBy FOREIGN KEY (assignedBy) REFERENCES dbo.users(userId)
);

IF OBJECT_ID(N'dbo.kyc_tiers', N'U') IS NULL
CREATE TABLE dbo.kyc_tiers (
    tierId TINYINT IDENTITY(1,1) NOT NULL,
    name VARCHAR(10) NOT NULL,
    maxSingleTransfer DECIMAL(18,2) NOT NULL,
    dailyTransferLimit DECIMAL(18,2) NOT NULL,
    rowVer ROWVERSION NOT NULL,
    CONSTRAINT PK_kyc_tiers PRIMARY KEY (tierId),
    CONSTRAINT UQ_kyc_tiers_name UNIQUE (name),
    CONSTRAINT CK_kyc_tiers_Limits CHECK (tierId BETWEEN 1 AND 3 AND name = CONCAT('Tier ', tierId) AND maxSingleTransfer > 0 AND dailyTransferLimit BETWEEN maxSingleTransfer AND 1000000)
);

IF OBJECT_ID(N'dbo.customers', N'U') IS NULL
CREATE TABLE dbo.customers (
    customerId INT IDENTITY(1,1) NOT NULL,
    userId INT NOT NULL,
    fullName NVARCHAR(100) NOT NULL,
    dateOfBirth DATE NOT NULL,
    phone CHAR(11) NOT NULL,
    city NVARCHAR(50) NOT NULL,
    identityRef CHAR(14) NOT NULL,
    riskLevel VARCHAR(6) NULL,
    tierId TINYINT NULL,
    status VARCHAR(8) NOT NULL,
    rowVer ROWVERSION NOT NULL,
    CONSTRAINT PK_customers PRIMARY KEY (customerId),
    CONSTRAINT UQ_customers_userId UNIQUE (userId),
    CONSTRAINT FK_customers_userId FOREIGN KEY (userId) REFERENCES dbo.users(userId),
    CONSTRAINT UQ_customers_identityRef UNIQUE (identityRef),
    CONSTRAINT CK_customers_riskLevel CHECK (riskLevel IN ('Low', 'Medium', 'High')),
    CONSTRAINT FK_customers_tierId FOREIGN KEY (tierId) REFERENCES dbo.kyc_tiers(tierId),
    CONSTRAINT CK_customers_status CHECK (status IN ('Pending', 'Active', 'Rejected')),
    CONSTRAINT CK_customers_Identity CHECK (identityRef NOT LIKE '%[^0-9]%' AND phone LIKE '01[0125][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]'),
    CONSTRAINT CK_customers_Risk CHECK ((status <> 'Active' OR (riskLevel IS NOT NULL AND tierId IS NOT NULL)) AND (riskLevel <> 'High' OR tierId = 1))
);

IF OBJECT_ID(N'dbo.watchlist_entries', N'U') IS NULL
CREATE TABLE dbo.watchlist_entries (
    entryId INT IDENTITY(1,1) NOT NULL,
    fullName NVARCHAR(100) NOT NULL,
    normalizedName NVARCHAR(100) NOT NULL,
    sourceLabel NVARCHAR(50) NOT NULL,
    isActive BIT NOT NULL CONSTRAINT DF_watchlist_entries_isActive DEFAULT (1),
    CONSTRAINT PK_watchlist_entries PRIMARY KEY (entryId)
);

IF OBJECT_ID(N'dbo.kyc_applications', N'U') IS NULL
CREATE TABLE dbo.kyc_applications (
    applicationId INT IDENTITY(1,1) NOT NULL,
    referenceNo AS ('APP-' + RIGHT('000000' + CONVERT(VARCHAR(10), applicationId), 6)) PERSISTED,
    customerId INT NOT NULL,
    status VARCHAR(11) NOT NULL,
    revisionNo SMALLINT NOT NULL CONSTRAINT DF_kyc_applications_revisionNo DEFAULT (1),
    submittedAt DATETIME2(0) NOT NULL CONSTRAINT DF_kyc_applications_submittedAt DEFAULT (SYSDATETIME()),
    reviewedBy INT NULL,
    decidedBy INT NULL,
    decidedAt DATETIME2(0) NULL,
    decisionReason NVARCHAR(500) NULL,
    rowVer ROWVERSION NOT NULL,
    CONSTRAINT PK_kyc_applications PRIMARY KEY (applicationId),
    CONSTRAINT UQ_kyc_applications_referenceNo UNIQUE (referenceNo),
    CONSTRAINT FK_kyc_applications_customerId FOREIGN KEY (customerId) REFERENCES dbo.customers(customerId),
    CONSTRAINT CK_kyc_applications_status CHECK (status IN ('Submitted', 'UnderReview', 'Returned', 'Approved', 'Rejected')),
    CONSTRAINT FK_kyc_applications_reviewedBy FOREIGN KEY (reviewedBy) REFERENCES dbo.users(userId),
    CONSTRAINT FK_kyc_applications_decidedBy FOREIGN KEY (decidedBy) REFERENCES dbo.users(userId),
    CONSTRAINT CK_kyc_applications_Revision CHECK (revisionNo >= 1),
    CONSTRAINT CK_kyc_applications_Decision CHECK (status NOT IN ('Approved','Returned','Rejected') OR (decidedBy IS NOT NULL AND decidedAt IS NOT NULL)),
    CONSTRAINT CK_kyc_applications_Reason CHECK (status NOT IN ('Rejected','Returned') OR (decisionReason IS NOT NULL AND LEN(TRIM(decisionReason)) >= 10))
);

IF OBJECT_ID(N'dbo.kyc_documents', N'U') IS NULL
CREATE TABLE dbo.kyc_documents (
    applicationId INT NOT NULL,
    documentType VARCHAR(14) NOT NULL,
    referenceNumber NVARCHAR(30) NOT NULL,
    issueDate DATE NOT NULL,
    expiryDate DATE NOT NULL,
    CONSTRAINT PK_kyc_documents PRIMARY KEY (applicationId,documentType),
    CONSTRAINT FK_kyc_documents_applicationId FOREIGN KEY (applicationId) REFERENCES dbo.kyc_applications(applicationId),
    CONSTRAINT CK_kyc_documents_documentType CHECK (documentType IN ('NationalID', 'Passport', 'ProofOfAddress')),
    CONSTRAINT CK_kyc_documents_Dates CHECK (expiryDate > issueDate)
);

IF OBJECT_ID(N'dbo.screening_results', N'U') IS NULL
CREATE TABLE dbo.screening_results (
    screeningId INT IDENTITY(1,1) NOT NULL,
    applicationId INT NOT NULL,
    revisionNo SMALLINT NOT NULL,
    runAt DATETIME2(0) NOT NULL CONSTRAINT DF_screening_results_runAt DEFAULT (SYSDATETIME()),
    runBy INT NOT NULL,
    outcome VARCHAR(13) NOT NULL,
    entryId INT NULL,
    matchReason NVARCHAR(100) NULL,
    disposition VARCHAR(13) NULL,
    dispositionReason NVARCHAR(500) NULL,
    dispositionedBy INT NULL,
    CONSTRAINT PK_screening_results PRIMARY KEY (screeningId),
    CONSTRAINT FK_screening_results_applicationId FOREIGN KEY (applicationId) REFERENCES dbo.kyc_applications(applicationId),
    CONSTRAINT FK_screening_results_runBy FOREIGN KEY (runBy) REFERENCES dbo.users(userId),
    CONSTRAINT CK_screening_results_outcome CHECK (outcome IN ('Clear', 'PossibleMatch')),
    CONSTRAINT FK_screening_results_entryId FOREIGN KEY (entryId) REFERENCES dbo.watchlist_entries(entryId),
    CONSTRAINT CK_screening_results_disposition CHECK (disposition IN ('FalsePositive', 'TrueMatch')),
    CONSTRAINT FK_screening_results_dispositionedBy FOREIGN KEY (dispositionedBy) REFERENCES dbo.users(userId),
    CONSTRAINT CK_screening_results_Match CHECK ((outcome = 'Clear' AND entryId IS NULL AND matchReason IS NULL AND disposition IS NULL) OR (outcome = 'PossibleMatch' AND entryId IS NOT NULL AND matchReason IS NOT NULL)),
    CONSTRAINT CK_screening_results_DispositionFields CHECK ((disposition IS NULL AND dispositionReason IS NULL AND dispositionedBy IS NULL) OR (disposition IS NOT NULL AND dispositionReason IS NOT NULL AND LEN(TRIM(dispositionReason)) >= 10 AND dispositionedBy IS NOT NULL))
);

IF OBJECT_ID(N'dbo.accounts', N'U') IS NULL
CREATE TABLE dbo.accounts (
    accountId INT IDENTITY(1,1) NOT NULL,
    accountNumber CHAR(12) NOT NULL,
    customerId INT NULL,
    accountType VARCHAR(8) NOT NULL,
    status VARCHAR(6) NOT NULL CONSTRAINT DF_accounts_status DEFAULT ('Active'),
    currency CHAR(3) NOT NULL CONSTRAINT DF_accounts_currency DEFAULT ('EGP'),
    balance DECIMAL(18,2) NOT NULL CONSTRAINT DF_accounts_balance DEFAULT (0),
    isInternal BIT NOT NULL CONSTRAINT DF_accounts_isInternal DEFAULT (0),
    openedAt DATETIME2(0) NOT NULL CONSTRAINT DF_accounts_openedAt DEFAULT (SYSDATETIME()),
    closedAt DATETIME2(0) NULL,
    rowVer ROWVERSION NOT NULL,
    CONSTRAINT PK_accounts PRIMARY KEY (accountId),
    CONSTRAINT UQ_accounts_accountNumber UNIQUE (accountNumber),
    CONSTRAINT FK_accounts_customerId FOREIGN KEY (customerId) REFERENCES dbo.customers(customerId),
    CONSTRAINT CK_accounts_accountType CHECK (accountType IN ('Checking', 'Savings', 'Wallet')),
    CONSTRAINT CK_accounts_status CHECK (status IN ('Active', 'Frozen', 'Closed')),
    CONSTRAINT CK_accounts_currency CHECK (currency IN ('EGP')),
    CONSTRAINT UQ_accounts_accountId_accountType UNIQUE (accountId,accountType),
    CONSTRAINT CK_accounts_Number CHECK (accountNumber NOT LIKE '%[^0-9]%' AND LEFT(accountNumber,2) = CASE accountType WHEN 'Checking' THEN '10' WHEN 'Savings' THEN '20' ELSE '30' END),
    CONSTRAINT CK_accounts_Owner CHECK ((isInternal = 1 AND customerId IS NULL AND accountType = 'Checking') OR (isInternal = 0 AND customerId IS NOT NULL AND balance >= -5000)),
    CONSTRAINT CK_accounts_Closed CHECK ((status = 'Closed' AND closedAt IS NOT NULL AND balance = 0) OR (status <> 'Closed' AND closedAt IS NULL))
);

IF OBJECT_ID(N'dbo.checking_accounts', N'U') IS NULL
CREATE TABLE dbo.checking_accounts (
    accountId INT NOT NULL,
    accountType VARCHAR(8) NOT NULL CONSTRAINT DF_checking_accounts_accountType DEFAULT ('Checking'),
    overdraftLimit DECIMAL(18,2) NOT NULL CONSTRAINT DF_checking_accounts_overdraftLimit DEFAULT (0),
    CONSTRAINT PK_checking_accounts PRIMARY KEY (accountId),
    CONSTRAINT CK_checking_accounts_accountType CHECK (accountType IN ('Checking')),
    CONSTRAINT CK_checking_accounts_Limit CHECK (overdraftLimit BETWEEN 0 AND 5000),
    CONSTRAINT FK_checking_accounts_accounts FOREIGN KEY (accountId, accountType) REFERENCES dbo.accounts(accountId, accountType)
);

IF OBJECT_ID(N'dbo.savings_accounts', N'U') IS NULL
CREATE TABLE dbo.savings_accounts (
    accountId INT NOT NULL,
    accountType VARCHAR(8) NOT NULL CONSTRAINT DF_savings_accounts_accountType DEFAULT ('Savings'),
    interestRateLabel NVARCHAR(20) NOT NULL,
    monthlyWithdrawalLimit TINYINT NOT NULL CONSTRAINT DF_savings_accounts_monthlyWithdrawalLimit DEFAULT (6),
    CONSTRAINT PK_savings_accounts PRIMARY KEY (accountId),
    CONSTRAINT CK_savings_accounts_accountType CHECK (accountType IN ('Savings')),
    CONSTRAINT CK_savings_accounts_Limit CHECK (monthlyWithdrawalLimit BETWEEN 1 AND 31),
    CONSTRAINT FK_savings_accounts_accounts FOREIGN KEY (accountId, accountType) REFERENCES dbo.accounts(accountId, accountType)
);

IF OBJECT_ID(N'dbo.wallet_accounts', N'U') IS NULL
CREATE TABLE dbo.wallet_accounts (
    accountId INT NOT NULL,
    accountType VARCHAR(8) NOT NULL CONSTRAINT DF_wallet_accounts_accountType DEFAULT ('Wallet'),
    maxBalance DECIMAL(18,2) NOT NULL CONSTRAINT DF_wallet_accounts_maxBalance DEFAULT (50000),
    CONSTRAINT PK_wallet_accounts PRIMARY KEY (accountId),
    CONSTRAINT CK_wallet_accounts_accountType CHECK (accountType IN ('Wallet')),
    CONSTRAINT CK_wallet_accounts_Limit CHECK (maxBalance > 0 AND maxBalance <= 1000000),
    CONSTRAINT FK_wallet_accounts_accounts FOREIGN KEY (accountId, accountType) REFERENCES dbo.accounts(accountId, accountType)
);

IF OBJECT_ID(N'dbo.transfers', N'U') IS NULL
CREATE TABLE dbo.transfers (
    transferId BIGINT IDENTITY(1,1) NOT NULL,
    referenceNo VARCHAR(20) NOT NULL,
    transferType VARCHAR(8) NOT NULL,
    sourceAccountId INT NOT NULL,
    destinationAccountId INT NOT NULL,
    amount DECIMAL(18,2) NOT NULL,
    currency CHAR(3) NOT NULL CONSTRAINT DF_transfers_currency DEFAULT ('EGP'),
    description NVARCHAR(140) NULL,
    status VARCHAR(9) NOT NULL,
    rejectionCode VARCHAR(30) NULL,
    initiatedBy INT NOT NULL,
    reversalOfId BIGINT NULL,
    requestedAt DATETIME2(3) NOT NULL CONSTRAINT DF_transfers_requestedAt DEFAULT (SYSDATETIME()),
    completedAt DATETIME2(3) NULL,
    CONSTRAINT PK_transfers PRIMARY KEY (transferId),
    CONSTRAINT UQ_transfers_referenceNo UNIQUE (referenceNo),
    CONSTRAINT CK_transfers_transferType CHECK (transferType IN ('Internal', 'Deposit', 'Reversal')),
    CONSTRAINT FK_transfers_sourceAccountId FOREIGN KEY (sourceAccountId) REFERENCES dbo.accounts(accountId),
    CONSTRAINT FK_transfers_destinationAccountId FOREIGN KEY (destinationAccountId) REFERENCES dbo.accounts(accountId),
    CONSTRAINT CK_transfers_currency CHECK (currency IN ('EGP')),
    CONSTRAINT CK_transfers_status CHECK (status IN ('Completed', 'Rejected', 'Reversed')),
    CONSTRAINT FK_transfers_initiatedBy FOREIGN KEY (initiatedBy) REFERENCES dbo.users(userId),
    CONSTRAINT FK_transfers_reversalOfId FOREIGN KEY (reversalOfId) REFERENCES dbo.transfers(transferId),
    CONSTRAINT CK_transfers_AmountAndAccounts CHECK (amount > 0 AND amount <= 1000000 AND sourceAccountId <> destinationAccountId),
    CONSTRAINT CK_transfers_Completion CHECK ((status = 'Rejected' AND rejectionCode IS NOT NULL AND completedAt IS NULL) OR (status <> 'Rejected' AND rejectionCode IS NULL AND completedAt IS NOT NULL)),
    CONSTRAINT CK_transfers_Reversal CHECK ((transferType = 'Reversal' AND reversalOfId IS NOT NULL) OR (transferType <> 'Reversal' AND reversalOfId IS NULL))
);

IF OBJECT_ID(N'dbo.ledger_entries', N'U') IS NULL
CREATE TABLE dbo.ledger_entries (
    entryId BIGINT IDENTITY(1,1) NOT NULL,
    transferId BIGINT NOT NULL,
    accountId INT NOT NULL,
    entryType VARCHAR(6) NOT NULL,
    amount DECIMAL(18,2) NOT NULL,
    balanceAfter DECIMAL(18,2) NOT NULL,
    postedAt DATETIME2(3) NOT NULL CONSTRAINT DF_ledger_entries_postedAt DEFAULT (SYSDATETIME()),
    CONSTRAINT PK_ledger_entries PRIMARY KEY (transferId,entryType),
    CONSTRAINT UQ_ledger_entries_entryId UNIQUE (entryId),
    CONSTRAINT FK_ledger_entries_transferId FOREIGN KEY (transferId) REFERENCES dbo.transfers(transferId),
    CONSTRAINT FK_ledger_entries_accountId FOREIGN KEY (accountId) REFERENCES dbo.accounts(accountId),
    CONSTRAINT CK_ledger_entries_entryType CHECK (entryType IN ('Debit', 'Credit')),
    CONSTRAINT CK_ledger_entries_Amount CHECK (amount > 0 AND amount <= 1000000)
);

IF OBJECT_ID(N'dbo.idempotency_records', N'U') IS NULL
CREATE TABLE dbo.idempotency_records (
    userId INT NOT NULL,
    idempotencyKey UNIQUEIDENTIFIER NOT NULL,
    operationType VARCHAR(8) NOT NULL,
    requestHash BINARY(32) NOT NULL,
    resultStatus VARCHAR(10) NOT NULL,
    resultCode VARCHAR(30) NULL,
    transferId BIGINT NULL,
    createdAt DATETIME2(3) NOT NULL CONSTRAINT DF_idempotency_records_createdAt DEFAULT (SYSDATETIME()),
    expiresAt AS DATEADD(hour, 24, createdAt) PERSISTED,
    CONSTRAINT PK_idempotency_records PRIMARY KEY (userId,idempotencyKey),
    CONSTRAINT FK_idempotency_records_userId FOREIGN KEY (userId) REFERENCES dbo.users(userId),
    CONSTRAINT CK_idempotency_records_operationType CHECK (operationType IN ('Internal', 'Deposit', 'Reversal')),
    CONSTRAINT CK_idempotency_records_resultStatus CHECK (resultStatus IN ('InProgress', 'Completed', 'Rejected')),
    CONSTRAINT FK_idempotency_records_transferId FOREIGN KEY (transferId) REFERENCES dbo.transfers(transferId)
);

IF OBJECT_ID(N'dbo.fraud_rules', N'U') IS NULL
CREATE TABLE dbo.fraud_rules (
    ruleId TINYINT IDENTITY(1,1) NOT NULL,
    code VARCHAR(20) NOT NULL,
    name NVARCHAR(60) NOT NULL,
    description NVARCHAR(300) NOT NULL,
    severity VARCHAR(6) NOT NULL,
    thresholdCount INT NULL,
    thresholdAmount DECIMAL(18,2) NULL,
    windowMinutes INT NOT NULL,
    isActive BIT NOT NULL CONSTRAINT DF_fraud_rules_isActive DEFAULT (1),
    rowVer ROWVERSION NOT NULL,
    CONSTRAINT PK_fraud_rules PRIMARY KEY (ruleId),
    CONSTRAINT UQ_fraud_rules_code UNIQUE (code),
    CONSTRAINT CK_fraud_rules_severity CHECK (severity IN ('Low', 'Medium', 'High')),
    CONSTRAINT CK_fraud_rules_Thresholds CHECK (thresholdCount BETWEEN 1 AND 100 AND thresholdAmount BETWEEN 1 AND 1000000 AND windowMinutes BETWEEN 1 AND 10080)
);

IF OBJECT_ID(N'dbo.compliance_cases', N'U') IS NULL
CREATE TABLE dbo.compliance_cases (
    caseId INT IDENTITY(1,1) NOT NULL,
    caseNumber VARCHAR(15) NOT NULL,
    title NVARCHAR(100) NOT NULL,
    status VARCHAR(10) NOT NULL,
    priority VARCHAR(6) NOT NULL,
    assignedTo INT NULL,
    openedBy INT NOT NULL,
    openedAt DATETIME2(0) NOT NULL CONSTRAINT DF_compliance_cases_openedAt DEFAULT (SYSDATETIME()),
    closedAt DATETIME2(0) NULL,
    resolution NVARCHAR(1000) NULL,
    rowVer ROWVERSION NOT NULL,
    CONSTRAINT PK_compliance_cases PRIMARY KEY (caseId),
    CONSTRAINT UQ_compliance_cases_caseNumber UNIQUE (caseNumber),
    CONSTRAINT CK_compliance_cases_status CHECK (status IN ('Open', 'InReview', 'Escalated', 'Cleared', 'Closed')),
    CONSTRAINT CK_compliance_cases_priority CHECK (priority IN ('Low', 'Medium', 'High')),
    CONSTRAINT FK_compliance_cases_assignedTo FOREIGN KEY (assignedTo) REFERENCES dbo.users(userId),
    CONSTRAINT FK_compliance_cases_openedBy FOREIGN KEY (openedBy) REFERENCES dbo.users(userId),
    CONSTRAINT CK_compliance_cases_Resolution CHECK ((status IN ('Cleared','Closed') AND closedAt IS NOT NULL AND resolution IS NOT NULL AND LEN(TRIM(resolution)) >= 20) OR (status NOT IN ('Cleared','Closed') AND closedAt IS NULL))
);

IF OBJECT_ID(N'dbo.alerts', N'U') IS NULL
CREATE TABLE dbo.alerts (
    alertId INT IDENTITY(1,1) NOT NULL,
    ruleId TINYINT NOT NULL,
    accountId INT NOT NULL,
    caseId INT NULL,
    severity VARCHAR(6) NOT NULL,
    status VARCHAR(11) NOT NULL,
    disposition VARCHAR(13) NULL,
    summary NVARCHAR(300) NOT NULL,
    windowStart DATETIME2(0) NOT NULL,
    windowEnd DATETIME2(0) NOT NULL,
    createdAt DATETIME2(0) NOT NULL CONSTRAINT DF_alerts_createdAt DEFAULT (SYSDATETIME()),
    closedAt DATETIME2(0) NULL,
    closedBy INT NULL,
    CONSTRAINT PK_alerts PRIMARY KEY (alertId),
    CONSTRAINT FK_alerts_ruleId FOREIGN KEY (ruleId) REFERENCES dbo.fraud_rules(ruleId),
    CONSTRAINT FK_alerts_accountId FOREIGN KEY (accountId) REFERENCES dbo.accounts(accountId),
    CONSTRAINT FK_alerts_caseId FOREIGN KEY (caseId) REFERENCES dbo.compliance_cases(caseId),
    CONSTRAINT CK_alerts_severity CHECK (severity IN ('Low', 'Medium', 'High')),
    CONSTRAINT CK_alerts_status CHECK (status IN ('New', 'UnderReview', 'Closed')),
    CONSTRAINT CK_alerts_disposition CHECK (disposition IN ('FalsePositive', 'Suspicious')),
    CONSTRAINT FK_alerts_closedBy FOREIGN KEY (closedBy) REFERENCES dbo.users(userId),
    CONSTRAINT CK_alerts_Closure CHECK ((status = 'Closed' AND disposition IS NOT NULL AND closedAt IS NOT NULL AND closedBy IS NOT NULL) OR (status <> 'Closed' AND disposition IS NULL AND closedAt IS NULL AND closedBy IS NULL))
);

IF OBJECT_ID(N'dbo.alert_transfers', N'U') IS NULL
CREATE TABLE dbo.alert_transfers (
    alertId INT NOT NULL,
    transferId BIGINT NOT NULL,
    CONSTRAINT PK_alert_transfers PRIMARY KEY (alertId,transferId),
    CONSTRAINT FK_alert_transfers_alertId FOREIGN KEY (alertId) REFERENCES dbo.alerts(alertId),
    CONSTRAINT FK_alert_transfers_transferId FOREIGN KEY (transferId) REFERENCES dbo.transfers(transferId)
);

IF OBJECT_ID(N'dbo.case_notes', N'U') IS NULL
CREATE TABLE dbo.case_notes (
    noteId INT IDENTITY(1,1) NOT NULL,
    caseId INT NOT NULL,
    writtenBy INT NULL,
    actionType VARCHAR(14) NOT NULL,
    noteText NVARCHAR(1000) NOT NULL,
    createdAt DATETIME2(0) NOT NULL CONSTRAINT DF_case_notes_createdAt DEFAULT (SYSDATETIME()),
    CONSTRAINT PK_case_notes PRIMARY KEY (noteId),
    CONSTRAINT FK_case_notes_caseId FOREIGN KEY (caseId) REFERENCES dbo.compliance_cases(caseId),
    CONSTRAINT FK_case_notes_writtenBy FOREIGN KEY (writtenBy) REFERENCES dbo.users(userId),
    CONSTRAINT CK_case_notes_actionType CHECK (actionType IN ('Note', 'StatusChange', 'AlertLinked', 'Reassigned', 'AccountFrozen', 'Escalation'))
);

IF OBJECT_ID(N'dbo.audit_logs', N'U') IS NULL
CREATE TABLE dbo.audit_logs (
    auditId BIGINT IDENTITY(1,1) NOT NULL,
    performedBy INT NULL,
    actionType VARCHAR(40) NOT NULL,
    entityType VARCHAR(30) NOT NULL,
    entityId VARCHAR(30) NULL,
    outcome VARCHAR(7) NOT NULL,
    details NVARCHAR(MAX) NULL,
    occurredAt DATETIME2(3) NOT NULL CONSTRAINT DF_audit_logs_occurredAt DEFAULT (SYSDATETIME()),
    CONSTRAINT PK_audit_logs PRIMARY KEY (auditId),
    CONSTRAINT FK_audit_logs_performedBy FOREIGN KEY (performedBy) REFERENCES dbo.users(userId),
    CONSTRAINT CK_audit_logs_outcome CHECK (outcome IN ('Success', 'Denied', 'Failed')),
    CONSTRAINT CK_audit_logs_Json CHECK (details IS NULL OR ISJSON(details) = 1)
);

IF OBJECT_ID(N'dbo.reconciliation_runs', N'U') IS NULL
CREATE TABLE dbo.reconciliation_runs (
    runId INT IDENTITY(1,1) NOT NULL,
    runBy INT NOT NULL,
    startedAt DATETIME2(0) NOT NULL CONSTRAINT DF_reconciliation_runs_startedAt DEFAULT (SYSDATETIME()),
    finishedAt DATETIME2(0) NULL,
    status VARCHAR(10) NOT NULL,
    accountsChecked INT NOT NULL CONSTRAINT DF_reconciliation_runs_accountsChecked DEFAULT (0),
    transfersChecked INT NOT NULL CONSTRAINT DF_reconciliation_runs_transfersChecked DEFAULT (0),
    exceptionsFound INT NOT NULL CONSTRAINT DF_reconciliation_runs_exceptionsFound DEFAULT (0),
    CONSTRAINT PK_reconciliation_runs PRIMARY KEY (runId),
    CONSTRAINT FK_reconciliation_runs_runBy FOREIGN KEY (runBy) REFERENCES dbo.users(userId),
    CONSTRAINT CK_reconciliation_runs_status CHECK (status IN ('Running', 'Pass', 'Exceptions', 'Failed')),
    CONSTRAINT CK_reconciliation_runs_Counts CHECK (accountsChecked >= 0 AND transfersChecked >= 0 AND exceptionsFound >= 0),
    CONSTRAINT CK_reconciliation_runs_Finished CHECK ((status = 'Running' AND finishedAt IS NULL) OR (status <> 'Running' AND finishedAt IS NOT NULL))
);

IF OBJECT_ID(N'dbo.reconciliation_exceptions', N'U') IS NULL
CREATE TABLE dbo.reconciliation_exceptions (
    exceptionId INT IDENTITY(1,1) NOT NULL,
    runId INT NOT NULL,
    exceptionType VARCHAR(20) NOT NULL,
    accountId INT NULL,
    transferId BIGINT NULL,
    expectedValue DECIMAL(18,2) NULL,
    actualValue DECIMAL(18,2) NULL,
    CONSTRAINT PK_reconciliation_exceptions PRIMARY KEY (exceptionId),
    CONSTRAINT FK_reconciliation_exceptions_runId FOREIGN KEY (runId) REFERENCES dbo.reconciliation_runs(runId),
    CONSTRAINT CK_reconciliation_exceptions_exceptionType CHECK (exceptionType IN ('BalanceMismatch', 'UnbalancedTransfer', 'EntriesOnRejected', 'MissingReversal', 'GlobalImbalance', 'BalanceChainBreak')),
    CONSTRAINT FK_reconciliation_exceptions_accountId FOREIGN KEY (accountId) REFERENCES dbo.accounts(accountId),
    CONSTRAINT FK_reconciliation_exceptions_transferId FOREIGN KEY (transferId) REFERENCES dbo.transfers(transferId)
);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.kyc_applications') AND name = 'UQ_KYCApplication_OneInProgress')
    CREATE UNIQUE INDEX UQ_KYCApplication_OneInProgress ON dbo.kyc_applications(customerId) WHERE status IN ('Submitted','UnderReview','Returned');

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.accounts') AND name = 'UQ_Account_OpenChecking')
    CREATE UNIQUE INDEX UQ_Account_OpenChecking ON dbo.accounts(customerId) WHERE accountType = 'Checking' AND customerId IS NOT NULL AND status IN ('Active','Frozen');

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.accounts') AND name = 'UQ_Account_OpenWallet')
    CREATE UNIQUE INDEX UQ_Account_OpenWallet ON dbo.accounts(customerId) WHERE accountType = 'Wallet' AND customerId IS NOT NULL AND status IN ('Active','Frozen');

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.transfers') AND name = 'UQ_Transfer_ReversalOf')
    CREATE UNIQUE INDEX UQ_Transfer_ReversalOf ON dbo.transfers(reversalOfId) WHERE reversalOfId IS NOT NULL AND status <> 'Rejected';

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.reconciliation_runs') AND name = 'UQ_ReconciliationRun_OneRunning')
    CREATE UNIQUE INDEX UQ_ReconciliationRun_OneRunning ON dbo.reconciliation_runs(status) WHERE status = 'Running';

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.watchlist_entries') AND name = 'IX_Watchlist_Name')
    CREATE INDEX IX_Watchlist_Name ON dbo.watchlist_entries(normalizedName);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.transfers') AND name = 'IX_Transfer_source')
    CREATE INDEX IX_Transfer_source ON dbo.transfers(sourceAccountId, requestedAt);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.transfers') AND name = 'IX_Transfer_destination')
    CREATE INDEX IX_Transfer_destination ON dbo.transfers(destinationAccountId, requestedAt);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.ledger_entries') AND name = 'IX_Ledger_Account')
    CREATE INDEX IX_Ledger_Account ON dbo.ledger_entries(accountId, entryId) INCLUDE (entryType, amount, balanceAfter, postedAt);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.idempotency_records') AND name = 'IX_Idempotency_Expires')
    CREATE INDEX IX_Idempotency_Expires ON dbo.idempotency_records(expiresAt);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.alerts') AND name = 'IX_Alert_Queue')
    CREATE INDEX IX_Alert_Queue ON dbo.alerts(status, severity, createdAt);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.audit_logs') AND name = 'IX_Audit_Entity')
    CREATE INDEX IX_Audit_Entity ON dbo.audit_logs(entityType, entityId);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.audit_logs') AND name = 'IX_Audit_Time')
    CREATE INDEX IX_Audit_Time ON dbo.audit_logs(occurredAt);
GO
CREATE OR ALTER TRIGGER dbo.trg_LedgerEntry_Immutable ON dbo.ledger_entries
INSTEAD OF UPDATE, DELETE AS
BEGIN
    THROW 51000, 'ledger_entries is append-only.', 1;
END;
GO
CREATE OR ALTER TRIGGER dbo.trg_AuditLog_Immutable ON dbo.audit_logs
INSTEAD OF UPDATE, DELETE AS
BEGIN
    THROW 51000, 'audit_logs is append-only.', 1;
END;
GO
CREATE OR ALTER TRIGGER dbo.trg_CaseNote_Immutable ON dbo.case_notes
INSTEAD OF UPDATE, DELETE AS
BEGIN
    THROW 51000, 'case_notes is append-only.', 1;
END;
GO
COMMIT;



GO

-- ===== sql/schema/03_security.sql =====
USE Transactra;
GO
IF DATABASE_PRINCIPAL_ID('app_web') IS NULL CREATE ROLE app_web;
GRANT EXECUTE ON SCHEMA::dbo TO app_web;
DENY INSERT, UPDATE, DELETE ON dbo.accounts TO app_web;
DENY INSERT, UPDATE, DELETE ON dbo.transfers TO app_web;
DENY INSERT, UPDATE, DELETE ON dbo.ledger_entries TO app_web;
DENY INSERT, UPDATE, DELETE ON dbo.idempotency_records TO app_web;
DENY INSERT, UPDATE, DELETE ON dbo.audit_logs TO app_web;
DENY INSERT, UPDATE, DELETE ON dbo.case_notes TO app_web;
-- After provisioning the transactra_web login with a deployment-specific credential:
-- CREATE LOGIN transactra_web WITH PASSWORD = '<supply securely at deployment>';
-- CREATE USER transactra_web FOR LOGIN transactra_web;
-- ALTER ROLE app_web ADD MEMBER transactra_web;

GO

-- ===== sql/schema/04_indexes.sql =====
USE Transactra;
GO

-- Q-R03 reads completed transfers in a reporting date range.
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.transfers') AND name='IX_transfers_completedAt_reporting')
    CREATE INDEX IX_transfers_completedAt_reporting ON dbo.transfers(completedAt) INCLUDE (amount,status);
GO

GO

-- ===== sql/procedures/00_foundation.sql =====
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

GO

-- ===== sql/procedures/10_users.sql =====
-- =====================================================================
-- Transactra Phase 2: Staff User & Role Administration (#31, FR-04)
-- Procedure: dbo.usp_ManageUser
-- Actions  : Create | SetRoles | Activate | Deactivate | Unlock
-- =====================================================================
USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ManageUser
    @ActorUserId  INT,
    @Action       VARCHAR(20),
    @UserId       INT = NULL,
    @Email        NVARCHAR(256) = NULL,
    @DisplayName  NVARCHAR(100) = NULL,
    @RolesCsv     VARCHAR(100) = NULL,
    @PasswordHash NVARCHAR(512) = NULL,
    @NewUserId    INT = NULL OUTPUT,
    @ResultCode   VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @NewUserId = NULL;
    SET @ResultCode = 'UNEXPECTED_ERROR';

    -- 1. Administrator-only authorization check
    IF NOT EXISTS (
        SELECT 1
        FROM dbo.users u
        JOIN dbo.user_roles ur ON ur.userId = u.userId
        JOIN dbo.roles r ON r.roleId = ur.roleId
        WHERE u.userId = @ActorUserId
          AND u.status = 'Active'
          AND r.name = 'Administrator'
    )
    BEGIN
        SET @ResultCode = 'FORBIDDEN';
        RETURN;
    END;

    IF @Action NOT IN ('Create', 'SetRoles', 'Activate', 'Deactivate', 'Unlock')
    BEGIN
        SET @ResultCode = 'INVALID_ACTION';
        RETURN;
    END;

    DECLARE @ownTran BIT = IIF(@@TRANCOUNT = 0, 1, 0);
    BEGIN TRY
        IF @ownTran = 1 BEGIN TRANSACTION;

        -- Serialize user/admin mutations across concurrent calls
        DECLARE @lock INT;
        EXEC @lock = sys.sp_getapplock @Resource = 'Transactra.Users.Manage',
                                       @LockMode = 'Exclusive',
                                       @LockOwner = 'Transaction';
        IF @lock < 0
        BEGIN
            IF @ownTran = 1 ROLLBACK TRANSACTION;
            SET @ResultCode = 'LOCK_TIMEOUT';
            RETURN;
        END;

        -- Parse requested roles (accept role names or numeric IDs)
        DECLARE @ParsedRoles TABLE (roleId TINYINT PRIMARY KEY, roleName VARCHAR(20));
        IF @Action IN ('Create', 'SetRoles')
        BEGIN
            IF NULLIF(LTRIM(RTRIM(@RolesCsv)), '') IS NULL
            BEGIN
                IF @ownTran = 1 ROLLBACK TRANSACTION;
                SET @ResultCode = 'INVALID_ROLES';
                RETURN;
            END;

            INSERT @ParsedRoles(roleId, roleName)
            SELECT DISTINCT r.roleId, r.name
            FROM STRING_SPLIT(@RolesCsv, ',') s
            JOIN dbo.roles r
              ON r.name = LTRIM(RTRIM(s.value))
              OR CONVERT(VARCHAR(10), r.roleId) = LTRIM(RTRIM(s.value))
            WHERE LTRIM(RTRIM(s.value)) <> '';

            DECLARE @TokenCount INT = (
                SELECT COUNT(DISTINCT LTRIM(RTRIM(value)))
                FROM STRING_SPLIT(@RolesCsv, ',')
                WHERE LTRIM(RTRIM(value)) <> ''
            );

            IF @TokenCount = 0 OR (SELECT COUNT(*) FROM @ParsedRoles) <> @TokenCount
            BEGIN
                IF @ownTran = 1 ROLLBACK TRANSACTION;
                SET @ResultCode = 'INVALID_ROLES';
                RETURN;
            END;

            -- Never mix Customer with staff roles; staff admin manages staff roles only
            IF EXISTS (SELECT 1 FROM @ParsedRoles WHERE roleId = 1)
            BEGIN
                IF @ownTran = 1 ROLLBACK TRANSACTION;
                SET @ResultCode = 'INVALID_ROLES';
                RETURN;
            END;
        END;

        IF @Action = 'Create'
        BEGIN
            SET @Email = LOWER(LTRIM(RTRIM(@Email)));
            SET @DisplayName = LTRIM(RTRIM(@DisplayName));

            IF NULLIF(@Email, '') IS NULL
               OR LEN(@DisplayName) NOT BETWEEN 2 AND 100
               OR NULLIF(@PasswordHash, '') IS NULL
            BEGIN
                IF @ownTran = 1 ROLLBACK TRANSACTION;
                SET @ResultCode = 'INVALID_INPUT';
                RETURN;
            END;

            IF EXISTS (SELECT 1 FROM dbo.users WHERE email = @Email)
            BEGIN
                IF @ownTran = 1 ROLLBACK TRANSACTION;
                SET @ResultCode = 'EMAIL_EXISTS';
                RETURN;
            END;

            INSERT dbo.users(email, displayName, passwordHash, status, mustChangePassword, createdAt)
            VALUES (@Email, @DisplayName, @PasswordHash, 'Active', 1, SYSUTCDATETIME());

            SET @NewUserId = SCOPE_IDENTITY();

            INSERT dbo.user_roles(userId, roleId, assignedBy, assignedAt)
            SELECT @NewUserId, roleId, @ActorUserId, SYSUTCDATETIME()
            FROM @ParsedRoles;

            DECLARE @CreatedRoles NVARCHAR(200) = (
                SELECT STRING_AGG(roleName, ',') WITHIN GROUP (ORDER BY roleName) FROM @ParsedRoles
            );
            DECLARE @CreateDetails NVARCHAR(MAX) = (
                SELECT @Email AS email, @DisplayName AS displayName,
                       @CreatedRoles AS afterRoles, CAST(1 AS BIT) AS mustChangePassword
                FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
            );
            EXEC dbo.usp_WriteAudit @ActorUserId, 'UserCreated', 'User', @NewUserId, 'Success', @CreateDetails;
        END
        ELSE
        BEGIN
            IF @UserId IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.users WHERE userId = @UserId)
            BEGIN
                IF @ownTran = 1 ROLLBACK TRANSACTION;
                SET @ResultCode = 'NOT_FOUND';
                RETURN;
            END;

            DECLARE @TargetStatus VARCHAR(8);
            SELECT @TargetStatus = status FROM dbo.users WITH (UPDLOCK, HOLDLOCK) WHERE userId = @UserId;

            DECLARE @TargetIsActiveAdmin BIT = IIF(
                @TargetStatus = 'Active' AND EXISTS (
                    SELECT 1 FROM dbo.user_roles WHERE userId = @UserId AND roleId = 4
                ), 1, 0);

            DECLARE @ActiveAdminCount INT = (
                SELECT COUNT(*)
                FROM dbo.users u WITH (UPDLOCK, HOLDLOCK)
                JOIN dbo.user_roles ur WITH (UPDLOCK, HOLDLOCK) ON ur.userId = u.userId
                WHERE u.status = 'Active' AND ur.roleId = 4
            );

            IF @Action = 'SetRoles'
            BEGIN
                -- Cannot modify Customer roles via staff admin
                IF EXISTS (SELECT 1 FROM dbo.user_roles WHERE userId = @UserId AND roleId = 1)
                BEGIN
                    IF @ownTran = 1 ROLLBACK TRANSACTION;
                    SET @ResultCode = 'INVALID_ROLES';
                    RETURN;
                END;

                -- Self-demotion check
                IF @UserId = @ActorUserId AND NOT EXISTS (SELECT 1 FROM @ParsedRoles WHERE roleId = 4)
                BEGIN
                    IF @ownTran = 1 ROLLBACK TRANSACTION;
                    SET @ResultCode = 'SELF_DEMOTION';
                    RETURN;
                END;

                -- Last active admin check
                IF @TargetIsActiveAdmin = 1
                   AND @ActiveAdminCount <= 1
                   AND NOT EXISTS (SELECT 1 FROM @ParsedRoles WHERE roleId = 4)
                BEGIN
                    IF @ownTran = 1 ROLLBACK TRANSACTION;
                    SET @ResultCode = 'LAST_ADMIN';
                    RETURN;
                END;

                DECLARE @BeforeRoles NVARCHAR(200) = (
                    SELECT STRING_AGG(r.name, ',') WITHIN GROUP (ORDER BY r.name)
                    FROM dbo.user_roles ur JOIN dbo.roles r ON r.roleId = ur.roleId
                    WHERE ur.userId = @UserId
                );
                DECLARE @AfterRoles NVARCHAR(200) = (
                    SELECT STRING_AGG(roleName, ',') WITHIN GROUP (ORDER BY roleName) FROM @ParsedRoles
                );

                DELETE FROM dbo.user_roles WHERE userId = @UserId;
                INSERT dbo.user_roles(userId, roleId, assignedBy, assignedAt)
                SELECT @UserId, roleId, @ActorUserId, SYSUTCDATETIME() FROM @ParsedRoles;

                DECLARE @RoleDetails NVARCHAR(MAX) = (
                    SELECT @BeforeRoles AS beforeRoles, @AfterRoles AS afterRoles
                    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
                );
                EXEC dbo.usp_WriteAudit @ActorUserId, 'UserRolesChanged', 'User', @UserId, 'Success', @RoleDetails;
            END
            ELSE IF @Action = 'Activate'
            BEGIN
                UPDATE dbo.users SET status = 'Active' WHERE userId = @UserId;
                DECLARE @ActDetails NVARCHAR(MAX) = CONCAT(N'{"beforeStatus":"', @TargetStatus, N'","afterStatus":"Active"}');
                EXEC dbo.usp_WriteAudit @ActorUserId, 'UserStatusChanged', 'User', @UserId, 'Success', @ActDetails;
            END
            ELSE IF @Action = 'Deactivate'
            BEGIN
                -- Self-deactivation check
                IF @UserId = @ActorUserId
                BEGIN
                    IF @ownTran = 1 ROLLBACK TRANSACTION;
                    SET @ResultCode = 'SELF_DEACTIVATION';
                    RETURN;
                END;

                -- Last active admin check
                IF @TargetIsActiveAdmin = 1 AND @ActiveAdminCount <= 1
                BEGIN
                    IF @ownTran = 1 ROLLBACK TRANSACTION;
                    SET @ResultCode = 'LAST_ADMIN';
                    RETURN;
                END;

                UPDATE dbo.users SET status = 'Inactive' WHERE userId = @UserId;

                -- Unassign any open compliance cases owned by the deactivated analyst atomically
                UPDATE dbo.compliance_cases
                SET assignedTo = NULL
                WHERE assignedTo = @UserId AND status NOT IN ('Cleared', 'Closed');
                DECLARE @UnassignedCount INT = @@ROWCOUNT;

                DECLARE @DeactDetails NVARCHAR(MAX) = (
                    SELECT @TargetStatus AS beforeStatus, 'Inactive' AS afterStatus,
                           @UnassignedCount AS unassignedCases
                    FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
                );
                EXEC dbo.usp_WriteAudit @ActorUserId, 'UserStatusChanged', 'User', @UserId, 'Success', @DeactDetails;
            END
            ELSE IF @Action = 'Unlock'
            BEGIN
                UPDATE dbo.users SET failedLoginCount = 0, lockoutEndAt = NULL WHERE userId = @UserId;
                EXEC dbo.usp_WriteAudit @ActorUserId, 'UserUnlocked', 'User', @UserId, 'Success',
                     N'{"clearedLockout":true}';
            END;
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

-- Read queries used by the MVC repository under app_web.
CREATE OR ALTER PROCEDURE dbo.usp_ListManagedUsers
    @Query NVARCHAR(100),
    @Status VARCHAR(8),
    @Role VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT u.userId,
           u.displayName,
           u.email,
           u.status,
           u.lockoutEndAt,
           u.mustChangePassword,
           STRING_AGG(r.name, ',') WITHIN GROUP (ORDER BY r.name) AS roles
    FROM dbo.users u
    LEFT JOIN dbo.user_roles ur ON ur.userId = u.userId
    LEFT JOIN dbo.roles r ON r.roleId = ur.roleId
    WHERE (@Query IS NULL OR u.displayName LIKE N'%' + @Query + N'%' OR u.email LIKE N'%' + @Query + N'%')
      AND (@Status IS NULL OR u.status = @Status)
      AND (@Role IS NULL OR EXISTS (
            SELECT 1 FROM dbo.user_roles x
            JOIN dbo.roles xr ON xr.roleId = x.roleId
            WHERE x.userId = u.userId AND xr.name = @Role))
    GROUP BY u.userId, u.displayName, u.email, u.status, u.lockoutEndAt, u.mustChangePassword
    ORDER BY u.displayName, u.userId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_GetManagedUser
    @UserId INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT u.userId,
           u.displayName,
           u.email,
           u.status,
           u.lockoutEndAt,
           u.mustChangePassword,
           STRING_AGG(r.name, ',') WITHIN GROUP (ORDER BY r.name) AS roles
    FROM dbo.users u
    LEFT JOIN dbo.user_roles ur ON ur.userId = u.userId
    LEFT JOIN dbo.roles r ON r.roleId = ur.roleId
    WHERE u.userId = @UserId
    GROUP BY u.userId, u.displayName, u.email, u.status, u.lockoutEndAt, u.mustChangePassword;
END;
GO

GO

-- ===== sql/procedures/20_onboarding.sql =====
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

GO

-- ===== sql/views/accounts_views.sql =====
USE Transactra;
GO
CREATE OR ALTER VIEW dbo.vw_CustomerSearch
AS
SELECT c.customerId,c.userId,c.fullName,u.email,c.phone,c.city,c.status,c.riskLevel,c.tierId
FROM dbo.customers c JOIN dbo.users u ON u.userId=c.userId;
GO
CREATE OR ALTER VIEW dbo.vw_MyAccounts
AS
SELECT a.accountId,a.customerId,c.userId,a.accountNumber,a.accountType,a.status,a.balance,
    ISNULL(k.overdraftLimit,0) AS overdraftLimit,s.interestRateLabel,w.maxBalance,
    CASE WHEN a.status='Active' THEN a.balance+ISNULL(k.overdraftLimit,0) ELSE 0 END AS available,
    t.maxSingleTransfer,t.dailyTransferLimit,
    CASE WHEN t.dailyTransferLimit>ISNULL(outgoing.usedToday,0) THEN t.dailyTransferLimit-ISNULL(outgoing.usedToday,0) ELSE 0 END AS remainingDaily,
    CASE WHEN s.monthlyWithdrawalLimit>outgoing.withdrawals THEN s.monthlyWithdrawalLimit-outgoing.withdrawals ELSE 0 END AS remainingWithdrawals
FROM dbo.accounts a JOIN dbo.customers c ON c.customerId=a.customerId
LEFT JOIN dbo.kyc_tiers t ON t.tierId=c.tierId
LEFT JOIN dbo.checking_accounts k ON k.accountId=a.accountId
LEFT JOIN dbo.savings_accounts s ON s.accountId=a.accountId
LEFT JOIN dbo.wallet_accounts w ON w.accountId=a.accountId
OUTER APPLY (
    SELECT SUM(CASE WHEN completedAt>=CONVERT(date,SYSUTCDATETIME()) THEN amount ELSE 0 END) AS usedToday,
           COUNT(*) AS withdrawals
    FROM dbo.transfers WHERE sourceAccountId=a.accountId AND transferType='Internal' AND status='Completed'
    AND completedAt>=DATEFROMPARTS(YEAR(SYSUTCDATETIME()),MONTH(SYSUTCDATETIME()),1)
    AND completedAt<DATEADD(day,1,CONVERT(date,SYSUTCDATETIME()))
) outgoing;
GO
GRANT SELECT ON dbo.vw_MyAccounts TO app_web;
GRANT SELECT ON dbo.vw_CustomerSearch TO app_web;
GO

GO

-- ===== sql/procedures/30_accounts.sql =====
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

GO

-- ===== sql/procedures/40_transfers.sql =====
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

GO

-- ===== sql/procedures/50_compliance.sql =====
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

GO

-- ===== sql/views/reporting_views.sql =====
-- =====================================================================
-- Transactra Phase 2: Reporting Views (#34, FR-27)
-- Grants SELECT only on these views to app_web.
-- =====================================================================
USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

CREATE OR ALTER VIEW dbo.vw_DailyTransferVolume
AS
SELECT CAST(t.completedAt AS DATE) AS [day],
       COUNT(*) AS transfers,
       COALESCE(SUM(t.amount), CAST(0 AS DECIMAL(18,2))) AS valueEGP
FROM dbo.transfers t
WHERE t.status IN ('Completed', 'Reversed')
  AND t.completedAt IS NOT NULL
GROUP BY CAST(t.completedAt AS DATE);
GO

CREATE OR ALTER VIEW dbo.vw_TransferStatusSummary
AS
SELECT CAST(t.requestedAt AS DATE) AS [day],
       t.transferType,
       t.status,
       t.rejectionCode,
       COUNT(*) AS transfers,
       COALESCE(SUM(t.amount), CAST(0 AS DECIMAL(18,2))) AS valueEGP
FROM dbo.transfers t
GROUP BY CAST(t.requestedAt AS DATE), t.transferType, t.status, t.rejectionCode;
GO

CREATE OR ALTER VIEW dbo.vw_AlertsByRule
AS
SELECT CAST(a.createdAt AS DATE) AS [day],
       r.ruleId,
       r.code AS ruleCode,
       r.name AS ruleName,
       a.status,
       COUNT(*) AS alerts
FROM dbo.alerts a
JOIN dbo.fraud_rules r ON r.ruleId = a.ruleId
GROUP BY CAST(a.createdAt AS DATE), r.ruleId, r.code, r.name, a.status;
GO

CREATE OR ALTER VIEW dbo.vw_CaseSummary
AS
SELECT CAST(c.openedAt AS DATE) AS [day],
       c.status,
       COALESCE(u.displayName, N'Unassigned') AS analyst,
       COUNT(*) AS cases,
       AVG(CASE WHEN c.closedAt IS NOT NULL
                THEN DATEDIFF(hour, c.openedAt, c.closedAt) / 24.0 END) AS avgDaysToResolve,
       SUM(DATEDIFF_BIG(hour, c.openedAt, c.closedAt)) AS resolvedHours,
       COUNT(c.closedAt) AS resolvedCases
FROM dbo.compliance_cases c
LEFT JOIN dbo.users u ON u.userId = c.assignedTo
GROUP BY CAST(c.openedAt AS DATE), c.status, u.displayName;
GO

CREATE OR ALTER VIEW dbo.vw_BalanceSummary
AS
SELECT a.accountType,
       IIF(a.isInternal = 1, N'Bank Funding', N'Customers') AS ownerGroup,
       COUNT(*) AS accounts,
       COALESCE(SUM(a.balance), CAST(0 AS DECIMAL(18,2))) AS balanceEGP
FROM dbo.accounts a
GROUP BY a.accountType, a.isInternal;
GO

CREATE OR ALTER VIEW dbo.vw_ApplicationSummary
AS
SELECT CAST(ka.submittedAt AS DATE) AS [day],
       ka.status,
       COUNT(*) AS applications,
       AVG(CASE WHEN ka.decidedAt IS NOT NULL
                THEN DATEDIFF(minute, ka.submittedAt, ka.decidedAt) / 60.0 END) AS avgDecisionHours,
       SUM(DATEDIFF_BIG(minute, ka.submittedAt, ka.decidedAt)) AS decisionMinutes,
       COUNT(ka.decidedAt) AS decidedApplications
FROM dbo.kyc_applications ka
GROUP BY CAST(ka.submittedAt AS DATE), ka.status;
GO

CREATE OR ALTER VIEW dbo.vw_LatestReconciliation
AS
SELECT TOP(1)
       r.runId,
       r.startedAt,
       r.finishedAt,
       r.status,
       u.displayName AS runBy,
       r.accountsChecked,
       r.transfersChecked,
       r.exceptionsFound
FROM dbo.reconciliation_runs r
JOIN dbo.users u ON u.userId = r.runBy
ORDER BY r.startedAt DESC, r.runId DESC;
GO

GRANT SELECT ON dbo.vw_DailyTransferVolume   TO app_web;
GRANT SELECT ON dbo.vw_TransferStatusSummary TO app_web;
GRANT SELECT ON dbo.vw_AlertsByRule          TO app_web;
GRANT SELECT ON dbo.vw_CaseSummary           TO app_web;
GRANT SELECT ON dbo.vw_BalanceSummary        TO app_web;
GRANT SELECT ON dbo.vw_ApplicationSummary    TO app_web;
GRANT SELECT ON dbo.vw_LatestReconciliation  TO app_web;
GO

GO

-- ===== sql/procedures/60_reporting.sql =====
-- =====================================================================
-- Transactra Phase 2: Reconciliation, History & Audit (#35)
-- Requirements: FR-26, FR-28, FR-29
-- Objects:
--   * dbo.vw_AuditSearch
--   * dbo.usp_RunReconciliation
--   * dbo.usp_GetBalanceAsOf
--   * dbo.usp_GetStatement
-- =====================================================================
USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO

-- =====================================================================
-- 1. Audit Search View (private projection for usp_SearchAudit)
-- =====================================================================
CREATE OR ALTER VIEW dbo.vw_AuditSearch
AS
SELECT l.auditId,
       l.occurredAt,
       l.performedBy,
       COALESCE(u.displayName, N'System') AS actorName,
       l.actionType,
       l.entityType,
       l.entityId,
       l.outcome,
       l.details
FROM dbo.audit_logs l
LEFT JOIN dbo.users u ON u.userId = l.performedBy;
GO

REVOKE SELECT ON dbo.vw_AuditSearch FROM app_web;
GO

-- =====================================================================
-- 2. Run Reconciliation on a single consistent SNAPSHOT
-- =====================================================================
CREATE OR ALTER PROCEDURE dbo.usp_RunReconciliation
    @ActorUserId INT,
    @RunId       INT = NULL OUTPUT,
    @ResultCode  VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @RunId = NULL;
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

    DECLARE @prevIso INT = (SELECT transaction_isolation_level FROM sys.dm_exec_sessions WHERE session_id = @@SPID);
    DECLARE @ownTran BIT = IIF(@@TRANCOUNT = 0, 1, 0);

    BEGIN TRY
        IF @ownTran = 1
        BEGIN
            SET TRANSACTION ISOLATION LEVEL SNAPSHOT;
            BEGIN TRANSACTION;
        END;

        -- Only one active reconciliation run at a time
        DECLARE @lock INT;
        EXEC @lock = sys.sp_getapplock @Resource = 'Transactra.Reconciliation.Run',
                                       @LockMode = 'Exclusive',
                                       @LockOwner = 'Transaction',
                                       @LockTimeout = 0;
        IF @lock < 0
        BEGIN
            IF @ownTran = 1
            BEGIN
                ROLLBACK TRANSACTION;
                SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
            END;
            SET @ResultCode = 'ALREADY_RUNNING';
            RETURN;
        END;

        DECLARE @StartedAt DATETIME2(0) = SYSUTCDATETIME();
        DECLARE @Diff TABLE (
            exceptionType VARCHAR(20) NOT NULL,
            accountId     INT NULL,
            transferId    BIGINT NULL,
            expectedValue DECIMAL(18,2) NULL,
            actualValue   DECIMAL(18,2) NULL
        );

        -- Q-R11: Stored balance vs ledger net per account
        INSERT @Diff(exceptionType, accountId, transferId, expectedValue, actualValue)
        SELECT 'BalanceMismatch', a.accountId, NULL, COALESCE(l.netBalance, 0), a.balance
        FROM dbo.accounts a
        OUTER APPLY (
            SELECT SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END) AS netBalance
            FROM dbo.ledger_entries
            WHERE accountId = a.accountId
        ) l
        WHERE a.balance <> COALESCE(l.netBalance, 0);

        -- Q-R12: Completed/Reversed transfers without exact 1 Debit + 1 Credit
        INSERT @Diff(exceptionType, accountId, transferId, expectedValue, actualValue)
        SELECT 'UnbalancedTransfer', NULL, t.transferId, 2,
               COUNT(CASE WHEN (e.entryType = 'Debit' AND e.accountId = t.sourceAccountId AND e.amount = t.amount)
                            OR (e.entryType = 'Credit' AND e.accountId = t.destinationAccountId AND e.amount = t.amount)
                          THEN 1 END)
        FROM dbo.transfers t
        LEFT JOIN dbo.ledger_entries e ON e.transferId = t.transferId
        WHERE t.status IN ('Completed', 'Reversed')
        GROUP BY t.transferId
        HAVING COUNT(CASE WHEN e.entryType = 'Debit' AND e.accountId = t.sourceAccountId AND e.amount = t.amount THEN 1 END) <> 1
            OR COUNT(CASE WHEN e.entryType = 'Credit' AND e.accountId = t.destinationAccountId AND e.amount = t.amount THEN 1 END) <> 1;

        -- Q-R13a: Ledger rows on Rejected transfers
        INSERT @Diff(exceptionType, accountId, transferId, expectedValue, actualValue)
        SELECT 'EntriesOnRejected', NULL, t.transferId, 0, COUNT(*)
        FROM dbo.transfers t
        JOIN dbo.ledger_entries e ON e.transferId = t.transferId
        WHERE t.status = 'Rejected'
        GROUP BY t.transferId;

        -- Q-R13b: Global debit - credit imbalance
        DECLARE @GlobalNet DECIMAL(18,2) = (
            SELECT COALESCE(SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END), 0)
            FROM dbo.ledger_entries
        );
        IF @GlobalNet <> 0
            INSERT @Diff(exceptionType, accountId, transferId, expectedValue, actualValue)
            VALUES ('GlobalImbalance', NULL, NULL, 0, @GlobalNet);

        DECLARE @AccountsChecked INT = (SELECT COUNT(*) FROM dbo.accounts);
        DECLARE @TransfersChecked INT = (SELECT COUNT(*) FROM dbo.transfers);
        DECLARE @ExceptionsFound INT = (SELECT COUNT(*) FROM @Diff);
        DECLARE @RunStatus VARCHAR(10) = IIF(@ExceptionsFound = 0, 'Pass', 'Exceptions');

        INSERT dbo.reconciliation_runs(runBy, startedAt, finishedAt, status, accountsChecked, transfersChecked, exceptionsFound)
        VALUES (@ActorUserId, @StartedAt, SYSUTCDATETIME(), @RunStatus, @AccountsChecked, @TransfersChecked, @ExceptionsFound);
        SET @RunId = SCOPE_IDENTITY();

        IF @ExceptionsFound > 0
            INSERT dbo.reconciliation_exceptions(runId, exceptionType, accountId, transferId, expectedValue, actualValue)
            SELECT @RunId, exceptionType, accountId, transferId, expectedValue, actualValue
            FROM @Diff;

        DECLARE @AuditJson NVARCHAR(MAX) = (
            SELECT @RunId AS runId, @RunStatus AS status, @AccountsChecked AS accountsChecked,
                   @TransfersChecked AS transfersChecked, @ExceptionsFound AS exceptionsFound
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        );
        EXEC dbo.usp_WriteAudit @ActorUserId, 'ReconciliationRun', 'Reconciliation', @RunId, 'Success', @AuditJson;

        IF @ownTran = 1
        BEGIN
            COMMIT TRANSACTION;
            SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
        END;
        SET @ResultCode = 'OK';
    END TRY
    BEGIN CATCH
        IF @ownTran = 1
        BEGIN
            IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
            SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
        END;
        SET @RunId = NULL;
        SET @ResultCode = 'UNEXPECTED_ERROR';
        THROW;
    END CATCH;
END;
GO

-- =====================================================================
-- 3. Point-in-time Balance As Of Date
-- =====================================================================
CREATE OR ALTER PROCEDURE dbo.usp_GetBalanceAsOf
    @ActorUserId INT,
    @AccountId   INT,
    @AsOf        DATE,
    @Balance     DECIMAL(18,2) = NULL OUTPUT,
    @ResultCode  VARCHAR(30) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @Balance = NULL;
    SET @ResultCode = 'UNEXPECTED_ERROR';

    -- Authorized for Administrator, OperationsOfficer, ComplianceAnalyst
    IF NOT EXISTS (
        SELECT 1 FROM dbo.users u
        JOIN dbo.user_roles ur ON ur.userId = u.userId
        JOIN dbo.roles r ON r.roleId = ur.roleId
        WHERE u.userId = @ActorUserId AND u.status = 'Active'
          AND r.name IN ('Administrator', 'OperationsOfficer', 'ComplianceAnalyst')
    )
    BEGIN
        SET @ResultCode = 'FORBIDDEN';
        RETURN;
    END;

    IF NOT EXISTS (SELECT 1 FROM dbo.accounts WHERE accountId = @AccountId)
    BEGIN
        SET @ResultCode = 'NOT_FOUND';
        RETURN;
    END;

    DECLARE @EndExclusive DATETIME2(3) = DATEADD(day, 1, CAST(@AsOf AS DATETIME2(3)));

    SELECT @Balance = COALESCE((
        SELECT TOP(1) l.balanceAfter
        FROM dbo.ledger_entries l
        WHERE l.accountId = @AccountId
          AND l.postedAt < @EndExclusive
        ORDER BY l.postedAt DESC, l.entryId DESC
    ), CAST(0 AS DECIMAL(18,2)));

    SET @ResultCode = 'OK';
END;
GO

-- =====================================================================
-- 4. Account Statement (RS1: opening/closing, RS2: entries)
-- =====================================================================
CREATE OR ALTER PROCEDURE dbo.usp_GetStatement
    @ActorUserId INT,
    @AccountId   INT,
    @From        DATE,
    @To          DATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (
        SELECT 1 FROM dbo.users u
        JOIN dbo.user_roles ur ON ur.userId = u.userId
        JOIN dbo.roles r ON r.roleId = ur.roleId
        WHERE u.userId = @ActorUserId AND u.status = 'Active'
          AND r.name IN ('Administrator', 'OperationsOfficer', 'ComplianceAnalyst')
    )
        THROW 51400, 'Forbidden.', 1;

    DECLARE @FromStart DATETIME2(3) = CAST(@From AS DATETIME2(3));
    DECLARE @ToEndExclusive DATETIME2(3) = DATEADD(day, 1, CAST(@To AS DATETIME2(3)));

    SELECT a.accountNumber,
           a.accountType,
           @From AS fromDate,
           @To AS toDate,
           COALESCE(op.balanceAfter, CAST(0 AS DECIMAL(18,2))) AS openingBalance,
           COALESCE(cl.balanceAfter, CAST(0 AS DECIMAL(18,2))) AS closingBalance
    FROM dbo.accounts a
    OUTER APPLY (
        SELECT TOP(1) l.balanceAfter
        FROM dbo.ledger_entries l
        WHERE l.accountId = a.accountId AND l.postedAt < @FromStart
        ORDER BY l.postedAt DESC, l.entryId DESC
    ) op
    OUTER APPLY (
        SELECT TOP(1) l.balanceAfter
        FROM dbo.ledger_entries l
        WHERE l.accountId = a.accountId AND l.postedAt < @ToEndExclusive
        ORDER BY l.postedAt DESC, l.entryId DESC
    ) cl
    WHERE a.accountId = @AccountId;

    SELECT e.postedAt,
           t.referenceNo,
           COALESCE(t.description, N'') AS description,
           e.entryType,
           CASE e.entryType WHEN 'Credit' THEN e.amount ELSE -e.amount END AS signedAmount,
           e.balanceAfter
    FROM dbo.ledger_entries e
    JOIN dbo.transfers t ON t.transferId = e.transferId
    WHERE e.accountId = @AccountId
      AND e.postedAt >= @FromStart
      AND e.postedAt < @ToEndExclusive
    ORDER BY e.postedAt, e.entryId;
END;
GO

-- Read queries used by the MVC repository under app_web.
CREATE OR ALTER PROCEDURE dbo.usp_GetDashboardTotals
    @Today DATE
AS
BEGIN
    SET NOCOUNT ON;

    SELECT (SELECT COUNT(*) FROM dbo.transfers
            WHERE completedAt >= @Today AND completedAt < DATEADD(day, 1, @Today)
              AND status IN ('Completed', 'Reversed')) AS transfersToday,
           (SELECT COALESCE(SUM(amount), CAST(0 AS DECIMAL(18,2))) FROM dbo.transfers
            WHERE completedAt >= @Today AND completedAt < DATEADD(day, 1, @Today)
              AND status IN ('Completed', 'Reversed')) AS valueToday,
           (SELECT COUNT(*) FROM dbo.kyc_applications
            WHERE status IN ('Submitted', 'UnderReview')) AS waiting,
           (SELECT COUNT(*) FROM dbo.alerts WHERE status = 'New') AS newAlerts,
           (SELECT COUNT(*) FROM dbo.compliance_cases
            WHERE status NOT IN ('Cleared', 'Closed')) AS openCases,
           (SELECT TOP(1) status FROM dbo.vw_LatestReconciliation) AS lastRecon;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_CountCompletedInternalTransfers
    @From DATE,
    @To DATE
AS
BEGIN
    SET NOCOUNT ON;

    SELECT COUNT(*) FROM dbo.transfers
    WHERE transferType = 'Internal' AND status = 'Completed'
      AND completedAt >= @From AND completedAt < DATEADD(day, 1, @To);
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ListReconciliationRuns
AS
BEGIN
    SET NOCOUNT ON;

    SELECT r.runId, r.startedAt, u.displayName, r.status, r.accountsChecked, r.transfersChecked, r.exceptionsFound
    FROM dbo.reconciliation_runs r
    JOIN dbo.users u ON u.userId = r.runBy
    ORDER BY r.startedAt DESC, r.runId DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_GetReconciliationRun
    @RunId INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT r.runId, r.startedAt, u.displayName, r.status, r.accountsChecked, r.transfersChecked, r.exceptionsFound
    FROM dbo.reconciliation_runs r
    JOIN dbo.users u ON u.userId = r.runBy
    WHERE r.runId = @RunId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ListReconciliationExceptions
    @RunId INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT e.exceptionType, a.accountNumber, t.referenceNo, e.expectedValue, e.actualValue
    FROM dbo.reconciliation_exceptions e
    LEFT JOIN dbo.accounts a ON a.accountId = e.accountId
    LEFT JOIN dbo.transfers t ON t.transferId = e.transferId
    WHERE e.runId = @RunId
    ORDER BY e.exceptionId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ListOversightAccounts
AS
BEGIN
    SET NOCOUNT ON;

    SELECT accountNumber FROM dbo.accounts ORDER BY accountId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_FindOversightAccount
    @Number CHAR(12)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT accountId FROM dbo.accounts WHERE accountNumber = @Number;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_SearchAudit
    @ActorUserId INT,
    @From DATE,
    @To DATE,
    @Actor NVARCHAR(100),
    @Entity VARCHAR(30),
    @Action VARCHAR(40),
    @Outcome VARCHAR(7)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT occurredAt, actorName, actionType, entityType, COALESCE(entityId, ''), outcome, COALESCE(details, '')
    FROM dbo.vw_AuditSearch audit
    WHERE EXISTS (
        SELECT 1 FROM dbo.users u
        JOIN dbo.user_roles ur ON ur.userId = u.userId
        JOIN dbo.roles r ON r.roleId = ur.roleId
        WHERE u.userId = @ActorUserId AND u.status = 'Active'
          AND (r.name = 'Administrator' OR (r.name = 'ComplianceAnalyst' AND audit.entityType = 'Case'))
    )
      AND (@From IS NULL OR occurredAt >= @From)
      AND (@To IS NULL OR occurredAt < DATEADD(day, 1, @To))
      AND (@Actor IS NULL OR actorName = @Actor)
      AND (@Entity IS NULL OR entityType = @Entity)
      AND (@Action IS NULL OR actionType = @Action)
      AND (@Outcome IS NULL OR outcome = @Outcome)
    ORDER BY occurredAt DESC, auditId DESC;
END;
GO

GO

-- ===== sql/seed/00_reference.sql =====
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

GO

-- ===== sql/seed/02_onboarding_accounts.sql =====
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

GO

-- ===== sql/seed/03_transfers.sql =====
-- =====================================================================
-- sql/seed/03_transfers.sql  (Mohammed, issue #9)  - GENERATED by tools/seed/gen_transfers.py
-- Funding deposits, the 19 planted transfers of the seed contract (#1),
-- ordinary transfers (some Rejected), 2 reversals, idempotency records.
-- Rules kept: each posted transfer has exactly one Debit + one Credit,
-- balanceAfter is the running balance, accounts.balance = ledger,
-- all balances sum to 0, tier limits and wallet caps respected.
-- Run after 00_reference.sql and 02_onboarding_accounts.sql. Re-runnable.
-- =====================================================================
USE Transactra;
GO
SET NOCOUNT ON; SET XACT_ABORT ON;
IF EXISTS (SELECT 1 FROM dbo.transfers WHERE referenceNo = 'TRX-DEP-0001')
BEGIN PRINT '03_transfers.sql already applied - skipped.'; RETURN; END;
IF EXISTS (SELECT 1 FROM dbo.transfers WHERE referenceNo LIKE 'TRX-SEED-%')
    THROW 51300, 'Planted transfers already exist (scratch fixture?). Use a fresh database: never run both transfer seeds.', 1;
BEGIN TRAN;
DECLARE @t TABLE(ref VARCHAR(20) PRIMARY KEY, typ VARCHAR(8), src INT, dst INT, amt DECIMAL(18,2), descr NVARCHAR(140),
                 status VARCHAR(9), code VARCHAR(30), byUser INT, revRef VARCHAR(20), atTime DATETIME2(3), sb DECIMAL(18,2), db DECIMAL(18,2));
INSERT @t VALUES
('TRX-DEP-0001','Deposit',1,2,25000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T09:50:00',-25000.00,25000.00),
('TRX-DEP-0002','Deposit',1,2,30000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T10:40:00',-55000.00,55000.00),
('TRX-DEP-0003','Deposit',1,3,40000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T11:30:00',-95000.00,40000.00),
('TRX-DEP-0004','Deposit',1,3,40000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T12:20:00',-135000.00,80000.00),
('TRX-DEP-0005','Deposit',1,4,40000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T13:10:00',-175000.00,40000.00),
('TRX-DEP-0006','Deposit',1,4,25000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T14:00:00',-200000.00,65000.00),
('TRX-DEP-0007','Deposit',1,5,25000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T14:50:00',-225000.00,25000.00),
('TRX-DEP-0008','Deposit',1,5,40000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T15:40:00',-265000.00,65000.00),
('TRX-DEP-0009','Deposit',1,6,40000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T16:30:00',-305000.00,40000.00),
('TRX-DEP-0010','Deposit',1,6,40000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T17:20:00',-345000.00,80000.00),
('TRX-DEP-0011','Deposit',1,7,30000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T18:10:00',-375000.00,30000.00),
('TRX-DEP-0012','Deposit',1,7,40000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T19:00:00',-415000.00,70000.00),
('TRX-DEP-0013','Deposit',1,8,40000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T19:50:00',-455000.00,40000.00),
('TRX-DEP-0014','Deposit',1,8,40000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T20:40:00',-495000.00,80000.00),
('TRX-DEP-0015','Deposit',1,9,30000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T21:30:00',-525000.00,30000.00),
('TRX-DEP-0016','Deposit',1,9,40000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T22:20:00',-565000.00,70000.00),
('TRX-DEP-0017','Deposit',1,10,30000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-18T23:10:00',-595000.00,30000.00),
('TRX-DEP-0018','Deposit',1,10,25000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T00:00:00',-620000.00,55000.00),
('TRX-DEP-0019','Deposit',1,11,25000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T00:50:00',-645000.00,25000.00),
('TRX-DEP-0020','Deposit',1,11,40000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T01:40:00',-685000.00,65000.00),
('TRX-DEP-0021','Deposit',1,12,6000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T02:30:00',-691000.00,6000.00),
('TRX-DEP-0022','Deposit',1,12,6000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T03:20:00',-697000.00,12000.00),
('TRX-DEP-0023','Deposit',1,13,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T04:10:00',-705000.00,8000.00),
('TRX-DEP-0024','Deposit',1,13,6000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T05:00:00',-711000.00,14000.00),
('TRX-DEP-0025','Deposit',1,14,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T05:50:00',-719000.00,8000.00),
('TRX-DEP-0026','Deposit',1,14,6000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T06:40:00',-725000.00,14000.00),
('TRX-DEP-0027','Deposit',1,15,12000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T07:30:00',-737000.00,12000.00),
('TRX-DEP-0028','Deposit',1,15,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T08:20:00',-745000.00,20000.00),
('TRX-DEP-0029','Deposit',1,16,12000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T09:10:00',-757000.00,12000.00),
('TRX-DEP-0030','Deposit',1,16,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T10:00:00',-765000.00,20000.00),
('TRX-DEP-0031','Deposit',1,17,6000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T10:50:00',-771000.00,6000.00),
('TRX-DEP-0032','Deposit',1,17,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T11:40:00',-779000.00,14000.00),
('TRX-DEP-0033','Deposit',1,18,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T12:30:00',-787000.00,8000.00),
('TRX-DEP-0034','Deposit',1,18,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T13:20:00',-795000.00,16000.00),
('TRX-DEP-0035','Deposit',1,19,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T14:10:00',-803000.00,8000.00),
('TRX-DEP-0036','Deposit',1,19,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T15:00:00',-811000.00,16000.00),
('TRX-DEP-0037','Deposit',1,20,12000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T15:50:00',-823000.00,12000.00),
('TRX-DEP-0038','Deposit',1,20,12000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T16:40:00',-835000.00,24000.00),
('TRX-DEP-0039','Deposit',1,21,12000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T17:30:00',-847000.00,12000.00),
('TRX-DEP-0040','Deposit',1,21,6000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T18:20:00',-853000.00,18000.00),
('TRX-DEP-0041','Deposit',1,22,12000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T19:10:00',-865000.00,12000.00),
('TRX-DEP-0042','Deposit',1,22,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T20:00:00',-873000.00,20000.00),
('TRX-DEP-0043','Deposit',1,23,6000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T20:50:00',-879000.00,6000.00),
('TRX-DEP-0044','Deposit',1,23,12000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T21:40:00',-891000.00,18000.00),
('TRX-DEP-0045','Deposit',1,24,12000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T22:30:00',-903000.00,12000.00),
('TRX-DEP-0046','Deposit',1,24,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-19T23:20:00',-911000.00,20000.00),
('TRX-DEP-0047','Deposit',1,25,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T00:10:00',-919000.00,8000.00),
('TRX-DEP-0048','Deposit',1,25,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T01:00:00',-927000.00,16000.00),
('TRX-DEP-0049','Deposit',1,26,6000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T01:50:00',-933000.00,6000.00),
('TRX-DEP-0050','Deposit',1,26,12000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T02:40:00',-945000.00,18000.00);
INSERT @t VALUES
('TRX-DEP-0051','Deposit',1,27,12000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T03:30:00',-957000.00,12000.00),
('TRX-DEP-0052','Deposit',1,27,12000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T04:20:00',-969000.00,24000.00),
('TRX-DEP-0053','Deposit',1,28,12000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T05:10:00',-981000.00,12000.00),
('TRX-DEP-0054','Deposit',1,28,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T06:00:00',-989000.00,20000.00),
('TRX-DEP-0055','Deposit',1,29,6000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T06:50:00',-995000.00,6000.00),
('TRX-DEP-0056','Deposit',1,29,12000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T07:40:00',-1007000.00,18000.00),
('TRX-DEP-0057','Deposit',1,30,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T08:30:00',-1015000.00,8000.00),
('TRX-DEP-0058','Deposit',1,30,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T09:20:00',-1023000.00,16000.00),
('TRX-DEP-0059','Deposit',1,31,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T10:10:00',-1031000.00,8000.00),
('TRX-DEP-0060','Deposit',1,31,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T11:00:00',-1039000.00,16000.00),
('TRX-DEP-0061','Deposit',1,32,6000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T11:50:00',-1045000.00,6000.00),
('TRX-DEP-0062','Deposit',1,32,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T12:40:00',-1053000.00,14000.00),
('TRX-DEP-0063','Deposit',1,33,12000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T13:30:00',-1065000.00,12000.00),
('TRX-DEP-0064','Deposit',1,33,12000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T14:20:00',-1077000.00,24000.00),
('TRX-DEP-0065','Deposit',1,34,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T15:10:00',-1085000.00,8000.00),
('TRX-DEP-0066','Deposit',1,34,6000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T16:00:00',-1091000.00,14000.00),
('TRX-DEP-0067','Deposit',1,35,8000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T16:50:00',-1099000.00,8000.00),
('TRX-DEP-0068','Deposit',1,35,12000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T17:40:00',-1111000.00,20000.00),
('TRX-DEP-0069','Deposit',1,36,7000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T18:30:00',-1118000.00,7000.00),
('TRX-DEP-0070','Deposit',1,37,4500.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T19:20:00',-1122500.00,4500.00),
('TRX-DEP-0071','Deposit',1,38,4500.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T20:10:00',-1127000.00,4500.00),
('TRX-DEP-0072','Deposit',1,39,7000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T21:00:00',-1134000.00,7000.00),
('TRX-DEP-0073','Deposit',1,40,4500.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T21:50:00',-1138500.00,4500.00),
('TRX-DEP-0074','Deposit',1,41,4500.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T22:40:00',-1143000.00,4500.00),
('TRX-DEP-0075','Deposit',1,42,7000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-20T23:30:00',-1150000.00,7000.00),
('TRX-DEP-0076','Deposit',1,43,4500.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T00:20:00',-1154500.00,4500.00),
('TRX-DEP-0077','Deposit',1,44,7000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T01:10:00',-1161500.00,7000.00),
('TRX-DEP-0078','Deposit',1,45,7000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T02:00:00',-1168500.00,7000.00),
('TRX-DEP-0079','Deposit',1,46,3000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T02:50:00',-1171500.00,3000.00),
('TRX-DEP-0080','Deposit',1,47,7000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T03:40:00',-1178500.00,7000.00),
('TRX-DEP-0081','Deposit',1,48,3000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T04:30:00',-1181500.00,3000.00),
('TRX-DEP-0082','Deposit',1,49,3000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T05:20:00',-1184500.00,3000.00),
('TRX-DEP-0083','Deposit',1,50,3000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T06:10:00',-1187500.00,3000.00),
('TRX-DEP-0084','Deposit',1,51,7000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T07:00:00',-1194500.00,7000.00),
('TRX-DEP-0085','Deposit',1,52,7000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T07:50:00',-1201500.00,7000.00),
('TRX-DEP-0086','Deposit',1,53,7000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T08:40:00',-1208500.00,7000.00),
('TRX-DEP-0087','Deposit',1,56,3000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T09:30:00',-1211500.00,3000.00),
('TRX-DEP-0088','Deposit',1,57,7000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T10:20:00',-1218500.00,7000.00),
('TRX-DEP-0089','Deposit',1,58,7000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T11:10:00',-1225500.00,7000.00),
('TRX-DEP-0090','Deposit',1,59,4500.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T12:00:00',-1230000.00,4500.00),
('TRX-DEP-0091','Deposit',1,60,4500.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T12:50:00',-1234500.00,4500.00),
('TRX-DEP-0092','Deposit',1,61,3000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T13:40:00',-1237500.00,3000.00),
('TRX-DEP-0093','Deposit',1,62,4500.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T14:30:00',-1242000.00,4500.00),
('TRX-DEP-0094','Deposit',1,63,3000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T15:20:00',-1245000.00,3000.00),
('TRX-DEP-0095','Deposit',1,65,3000.00,N'Synthetic salary deposit','Completed',NULL,2,NULL,'2026-11-21T16:10:00',-1248000.00,3000.00),
('TRX-INT-0032','Internal',18,28,538.70,N'Gift','Completed',NULL,25,NULL,'2026-11-23T08:06:00',15461.30,20538.70),
('TRX-INT-0014','Internal',14,26,1700.23,N'Rent share','Rejected','LIMIT_DAILY_EXCEEDED',21,NULL,'2026-11-23T09:24:00',NULL,NULL),
('TRX-INT-0025','Internal',15,16,928.32,N'Gift','Completed',NULL,22,NULL,'2026-11-23T09:56:00',19071.68,20928.32),
('TRX-INT-0058','Internal',12,35,1079.59,N'Dinner','Completed',NULL,19,NULL,'2026-11-23T10:20:00',10920.41,21079.59),
('TRX-INT-0080','Internal',10,8,199.17,N'Course fees','Reversed',NULL,17,NULL,'2026-11-23T12:26:00',54800.83,80199.17);
INSERT @t VALUES
('TRX-INT-0073','Internal',27,13,1369.01,N'Dinner','Reversed',NULL,34,NULL,'2026-11-23T12:35:00',22630.99,15369.01),
('TRX-INT-0026','Internal',28,13,399.03,N'Course fees','Completed',NULL,35,NULL,'2026-11-23T13:54:00',20139.67,15768.04),
('TRX-INT-0008','Internal',2,7,1092.93,N'Trip share','Completed',NULL,9,NULL,'2026-11-23T15:37:00',53907.07,71092.93),
('TRX-INT-0015','Internal',24,3,703.41,N'Gift','Completed',NULL,31,NULL,'2026-11-23T16:30:00',19296.59,80703.41),
('TRX-INT-0076','Internal',19,22,1527.53,N'Course fees','Completed',NULL,26,NULL,'2026-11-23T20:13:00',14472.47,21527.53),
('TRX-INT-0097','Internal',32,2,1163.10,N'Utilities','Completed',NULL,39,NULL,'2026-11-24T09:22:00',12836.90,55070.17),
('TRX-INT-0121','Internal',17,14,1544.71,N'Course fees','Completed',NULL,24,NULL,'2026-11-24T12:48:00',12455.29,15544.71),
('TRX-INT-0158','Internal',30,33,745.75,N'Rent share','Completed',NULL,37,NULL,'2026-11-24T15:30:00',15254.25,24745.75),
('TRX-INT-0081','Internal',22,18,357.16,N'Shared groceries','Completed',NULL,29,NULL,'2026-11-24T18:31:00',21170.37,15818.46),
('TRX-INT-0019','Internal',14,13,1777.10,N'Rent share','Completed',NULL,21,NULL,'2026-11-24T18:34:00',13767.61,17545.14),
('TRX-INT-0055','Internal',18,21,1298.83,N'Dinner','Completed',NULL,25,NULL,'2026-11-24T19:37:00',14519.63,19298.83),
('TRX-INT-0036','Internal',20,24,897.40,N'Rent share','Completed',NULL,27,NULL,'2026-11-24T19:45:00',23102.60,20193.99),
('TRX-INT-0075','Internal',23,2,1252.56,N'Utilities','Completed',NULL,30,NULL,'2026-11-24T20:14:00',16747.44,56322.73),
('TRX-INT-0157','Internal',29,10,945.51,N'Rent share','Completed',NULL,36,NULL,'2026-11-25T08:43:00',17054.49,55746.34),
('TRX-INT-0064','Internal',31,24,1856.31,N'Trip share','Completed',NULL,38,NULL,'2026-11-25T09:49:00',14143.69,22050.30),
('TRX-INT-0102','Internal',30,32,467.89,N'Trip share','Completed',NULL,37,NULL,'2026-11-25T11:47:00',14786.36,13304.79),
('TRX-INT-0060','Internal',2,25,504.82,N'Dinner','Completed',NULL,9,NULL,'2026-11-25T13:19:00',55817.91,16504.82),
('TRX-INT-0077','Internal',19,25,454.02,N'Trip share','Rejected','LIMIT_SINGLE_EXCEEDED',26,NULL,'2026-11-25T16:44:00',NULL,NULL),
('TRX-INT-0079','Internal',12,21,1387.06,N'Utilities','Completed',NULL,19,NULL,'2026-11-25T17:26:00',9533.35,20685.89),
('TRX-INT-0129','Internal',3,24,351.92,N'Course fees','Completed',NULL,10,NULL,'2026-11-25T19:48:00',80351.49,22402.22),
('TRX-INT-0054','Internal',12,34,1423.99,N'Gift','Completed',NULL,19,NULL,'2026-11-26T09:09:00',8109.36,15423.99),
('TRX-INT-0152','Internal',7,8,339.16,N'Course fees','Completed',NULL,14,NULL,'2026-11-26T11:25:00',70753.77,80538.33),
('TRX-INT-0061','Internal',17,10,311.16,N'Trip share','Completed',NULL,24,NULL,'2026-11-26T13:31:00',12144.13,56057.50),
('TRX-INT-0133','Internal',18,17,555.67,N'Gift','Rejected','LIMIT_SINGLE_EXCEEDED',25,NULL,'2026-11-26T14:56:00',NULL,NULL),
('TRX-INT-0016','Internal',30,22,1137.48,N'Trip share','Completed',NULL,37,NULL,'2026-11-26T15:29:00',13648.88,22307.85),
('TRX-INT-0063','Internal',32,33,559.71,N'Gift','Rejected','RECIPIENT_NOT_ACTIVE',39,NULL,'2026-11-26T16:33:00',NULL,NULL),
('TRX-INT-0141','Internal',22,12,174.53,N'Dinner','Completed',NULL,29,NULL,'2026-11-26T17:35:00',22133.32,8283.89),
('TRX-INT-0120','Internal',27,9,833.63,N'Rent share','Completed',NULL,34,NULL,'2026-11-26T20:26:00',21797.36,70833.63),
('TRX-INT-0173','Internal',9,6,247.85,N'Course fees','Completed',NULL,16,NULL,'2026-11-26T20:50:00',70585.78,80247.85),
('TRX-INT-0010','Internal',19,24,1302.95,N'Course fees','Completed',NULL,26,NULL,'2026-11-27T08:20:00',13169.52,23705.17),
('TRX-INT-0043','Internal',27,18,149.54,N'Course fees','Completed',NULL,34,NULL,'2026-11-27T11:01:00',21647.82,14669.17),
('TRX-INT-0096','Internal',31,28,1392.37,N'Rent share','Completed',NULL,38,NULL,'2026-11-27T13:09:00',12751.32,21532.04),
('TRX-INT-0078','Internal',2,8,1798.70,N'Dinner','Completed',NULL,9,NULL,'2026-11-27T13:14:00',54019.21,82337.03),
('TRX-INT-0137','Internal',35,21,156.12,N'Course fees','Completed',NULL,42,NULL,'2026-11-27T14:16:00',20923.47,20842.01),
('TRX-INT-0174','Internal',26,4,1120.09,N'Rent share','Completed',NULL,33,NULL,'2026-11-27T15:53:00',16879.91,66120.09),
('TRX-INT-0086','Internal',23,25,1657.03,N'Dinner','Completed',NULL,30,NULL,'2026-11-28T09:35:00',15090.41,18161.85),
('TRX-INT-0151','Internal',27,32,457.33,N'Rent share','Completed',NULL,34,NULL,'2026-11-28T14:32:00',21190.49,13762.12),
('TRX-INT-0159','Internal',5,28,242.26,N'Utilities','Completed',NULL,12,NULL,'2026-11-28T14:40:00',64757.74,21774.30),
('TRX-INT-0130','Internal',11,22,325.36,N'Rent share','Completed',NULL,18,NULL,'2026-11-28T15:35:00',64674.64,22458.68),
('TRX-INT-0042','Internal',16,10,1297.58,N'Course fees','Rejected','LIMIT_DAILY_EXCEEDED',23,NULL,'2026-11-28T16:01:00',NULL,NULL),
('TRX-INT-0145','Internal',14,21,1312.85,N'Dinner','Completed',NULL,21,NULL,'2026-11-28T21:27:00',12454.76,22154.86),
('TRX-INT-0050','Internal',32,21,850.76,N'Shared groceries','Completed',NULL,39,NULL,'2026-11-29T10:40:00',12911.36,23005.62),
('TRX-INT-0171','Internal',18,2,258.67,N'Dinner','Completed',NULL,25,NULL,'2026-11-29T11:03:00',14410.50,54277.88),
('TRX-INT-0072','Internal',33,35,1273.84,N'Rent share','Completed',NULL,40,NULL,'2026-11-29T14:22:00',23471.91,22197.31),
('TRX-INT-0083','Internal',27,21,1570.59,N'Trip share','Completed',NULL,34,NULL,'2026-11-29T17:03:00',19619.90,24576.21),
('TRX-INT-0119','Internal',9,25,1107.30,N'Shared groceries','Rejected','RECIPIENT_NOT_ACTIVE',16,NULL,'2026-11-29T17:04:00',NULL,NULL),
('TRX-INT-0166','Internal',17,2,720.99,N'Gift','Completed',NULL,24,NULL,'2026-11-29T17:38:00',11423.14,54998.87),
('TRX-INT-0007','Internal',25,8,852.13,N'Shared groceries','Rejected','RECIPIENT_NOT_ACTIVE',32,NULL,'2026-11-29T19:54:00',NULL,NULL),
('TRX-INT-0009','Internal',7,14,199.49,N'Course fees','Completed',NULL,14,NULL,'2026-11-30T09:39:00',70554.28,12654.25),
('TRX-INT-0127','Internal',13,12,474.87,N'Trip share','Completed',NULL,20,NULL,'2026-11-30T10:35:00',17070.27,8758.76);
INSERT @t VALUES
('TRX-INT-0070','Internal',11,19,1119.11,N'Rent share','Rejected','LIMIT_DAILY_EXCEEDED',18,NULL,'2026-11-30T13:09:00',NULL,NULL),
('TRX-INT-0095','Internal',3,21,1700.69,N'Rent share','Completed',NULL,10,NULL,'2026-11-30T16:23:00',78650.80,26276.90),
('TRX-INT-0125','Internal',5,24,945.96,N'Dinner','Completed',NULL,12,NULL,'2026-11-30T16:25:00',63811.78,24651.13),
('TRX-INT-0150','Internal',26,25,792.68,N'Trip share','Completed',NULL,33,NULL,'2026-11-30T16:37:00',16087.23,18954.53),
('TRX-INT-0048','Internal',27,25,610.86,N'Trip share','Completed',NULL,34,NULL,'2026-11-30T16:53:00',19009.04,19565.39),
('TRX-INT-0114','Internal',17,27,1630.22,N'Shared groceries','Completed',NULL,24,NULL,'2026-11-30T16:55:00',9792.92,20639.26),
('TRX-INT-0115','Internal',4,33,900.57,N'Trip share','Completed',NULL,11,NULL,'2026-11-30T17:11:00',65219.52,24372.48),
('TRX-INT-0047','Internal',32,5,1654.55,N'Utilities','Completed',NULL,39,NULL,'2026-11-30T18:32:00',11256.81,65466.33),
('TRX-INT-0147','Internal',21,28,1689.72,N'Trip share','Rejected','RECIPIENT_NOT_ACTIVE',28,NULL,'2026-11-30T19:40:00',NULL,NULL),
('TRX-INT-0142','Internal',20,27,1303.15,N'Dinner','Completed',NULL,27,NULL,'2026-11-30T21:44:00',21799.45,21942.41),
('TRX-INT-0003','Internal',14,20,386.72,N'Course fees','Completed',NULL,21,NULL,'2026-12-01T08:02:00',12267.53,22186.17),
('TRX-INT-0031','Internal',12,18,852.72,N'Trip share','Completed',NULL,19,NULL,'2026-12-01T09:00:00',7906.04,15263.22),
('TRX-INT-0028','Internal',10,8,424.87,N'Utilities','Rejected','INSUFFICIENT_FUNDS',17,NULL,'2026-12-01T09:27:00',NULL,NULL),
('TRX-INT-0109','Internal',35,8,263.37,N'Rent share','Completed',NULL,42,NULL,'2026-12-01T12:02:00',21933.94,82600.40),
('TRX-INT-0044','Internal',32,28,1800.73,N'Course fees','Completed',NULL,39,NULL,'2026-12-01T13:08:00',9456.08,23575.03),
('TRX-INT-0045','Internal',4,34,1046.40,N'Utilities','Completed',NULL,11,NULL,'2026-12-01T13:40:00',64173.12,16470.39),
('TRX-INT-0062','Internal',6,26,1272.63,N'Gift','Completed',NULL,13,NULL,'2026-12-01T17:19:00',78975.22,17359.86),
('TRX-INT-0030','Internal',34,22,233.77,N'Gift','Completed',NULL,41,NULL,'2026-12-01T17:53:00',16236.62,22692.45),
('TRX-INT-0128','Internal',23,27,420.67,N'Rent share','Completed',NULL,30,NULL,'2026-12-01T18:41:00',14669.74,22363.08),
('TRX-INT-0004','Internal',25,14,950.65,N'Trip share','Completed',NULL,32,NULL,'2026-12-01T19:31:00',18614.74,13218.18),
('TRX-INT-0169','Internal',26,24,137.84,N'Shared groceries','Completed',NULL,33,NULL,'2026-12-01T20:30:00',17222.02,24788.97),
('TRX-INT-0065','Internal',33,21,522.37,N'Gift','Completed',NULL,40,NULL,'2026-12-01T20:42:00',23850.11,26799.27),
('TRX-INT-0161','Internal',11,21,893.68,N'Rent share','Rejected','LIMIT_SINGLE_EXCEEDED',18,NULL,'2026-12-01T20:51:00',NULL,NULL),
('TRX-INT-0172','Internal',35,5,1676.03,N'Dinner','Completed',NULL,42,NULL,'2026-12-02T10:06:00',20257.91,67142.36),
('TRX-INT-0052','Internal',13,7,1421.19,N'Dinner','Completed',NULL,20,NULL,'2026-12-02T13:34:00',15649.08,71975.47),
('TRX-INT-0113','Internal',23,11,693.61,N'Shared groceries','Completed',NULL,30,NULL,'2026-12-02T15:15:00',13976.13,65368.25),
('TRX-INT-0056','Internal',12,20,755.86,N'Shared groceries','Rejected','INSUFFICIENT_FUNDS',19,NULL,'2026-12-02T16:18:00',NULL,NULL),
('TRX-INT-0124','Internal',15,2,197.62,N'Gift','Completed',NULL,22,NULL,'2026-12-02T17:41:00',18874.06,55196.49),
('TRX-INT-0037','Internal',20,23,1543.72,N'Rent share','Completed',NULL,27,NULL,'2026-12-02T19:49:00',20642.45,15519.85),
('TRX-INT-0092','Internal',4,19,367.76,N'Course fees','Completed',NULL,11,NULL,'2026-12-02T21:11:00',63805.36,13537.28),
('TRX-INT-0111','Internal',3,11,307.17,N'Rent share','Completed',NULL,10,NULL,'2026-12-03T10:01:00',78343.63,65675.42),
('TRX-INT-0069','Internal',23,9,1662.87,N'Gift','Completed',NULL,30,NULL,'2026-12-03T12:53:00',13856.98,72248.65),
('TRX-INT-0005','Internal',4,20,1565.18,N'Shared groceries','Completed',NULL,11,NULL,'2026-12-03T15:58:00',62240.18,22207.63),
('TRX-INT-0155','Internal',14,33,341.81,N'Gift','Completed',NULL,21,NULL,'2026-12-03T17:11:00',12876.37,24191.92),
('TRX-INT-0038','Internal',21,28,156.08,N'Gift','Completed',NULL,28,NULL,'2026-12-03T17:57:00',26643.19,23731.11),
('TRX-INT-0132','Internal',23,34,1333.34,N'Rent share','Completed',NULL,30,NULL,'2026-12-04T09:47:00',12523.64,17569.96),
('TRX-INT-0022','Internal',21,13,945.77,N'Trip share','Completed',NULL,28,NULL,'2026-12-04T10:16:00',25697.42,16594.85),
('TRX-INT-0106','Internal',31,19,311.28,N'Dinner','Completed',NULL,38,NULL,'2026-12-04T15:08:00',12440.04,13848.56),
('TRX-INT-0049','Internal',14,25,934.46,N'Trip share','Rejected','LIMIT_SINGLE_EXCEEDED',21,NULL,'2026-12-04T15:40:00',NULL,NULL),
('TRX-INT-0175','Internal',20,28,1605.65,N'Shared groceries','Rejected','RECIPIENT_NOT_ACTIVE',27,NULL,'2026-12-04T16:43:00',NULL,NULL),
('TRX-INT-0101','Internal',29,31,1843.81,N'Utilities','Completed',NULL,36,NULL,'2026-12-04T19:13:00',15210.68,14283.85),
('TRX-INT-0057','Internal',32,29,1725.79,N'Course fees','Completed',NULL,39,NULL,'2026-12-04T20:49:00',7730.29,16936.47),
('TRX-INT-0165','Internal',30,12,669.96,N'Gift','Completed',NULL,37,NULL,'2026-12-04T21:33:00',12978.92,8576.00),
('TRX-INT-0167','Internal',26,8,1887.00,N'Trip share','Completed',NULL,33,NULL,'2026-12-04T21:52:00',15335.02,84487.40),
('TRX-SEED-FANIN-1','Internal',3,12,1500.00,N'Planted fanin pattern','Completed',NULL,10,NULL,'2026-12-05T21:00:00',76843.63,10076.00),
('TRX-SEED-FANIN-2','Internal',4,12,1500.00,N'Planted fanin pattern','Completed',NULL,11,NULL,'2026-12-05T21:08:00',60740.18,11576.00),
('TRX-SEED-FANIN-3','Internal',5,12,1500.00,N'Planted fanin pattern','Completed',NULL,12,NULL,'2026-12-05T21:16:00',65642.36,13076.00),
('TRX-SEED-FANIN-4','Internal',6,12,1500.00,N'Planted fanin pattern','Completed',NULL,13,NULL,'2026-12-05T21:24:00',77475.22,14576.00),
('TRX-SEED-FANIN-5','Internal',7,12,1500.00,N'Planted fanin pattern','Completed',NULL,14,NULL,'2026-12-05T21:32:00',70475.47,16076.00),
('TRX-INT-0160','Internal',35,17,1813.12,N'Rent share','Completed',NULL,42,NULL,'2026-12-06T09:22:00',18444.79,11606.04);
INSERT @t VALUES
('TRX-INT-0041','Internal',10,24,545.96,N'Shared groceries','Completed',NULL,17,NULL,'2026-12-06T14:24:00',55511.54,25334.93),
('TRX-INT-0126','Internal',4,2,279.09,N'Utilities','Rejected','LIMIT_DAILY_EXCEEDED',11,NULL,'2026-12-06T14:35:00',NULL,NULL),
('TRX-INT-0013','Internal',21,34,384.39,N'Trip share','Completed',NULL,28,NULL,'2026-12-06T14:51:00',25313.03,17954.35),
('TRX-INT-0012','Internal',20,7,1784.40,N'Trip share','Completed',NULL,27,NULL,'2026-12-06T18:10:00',20423.23,72259.87),
('TRX-INT-0094','Internal',13,11,991.74,N'Course fees','Completed',NULL,20,NULL,'2026-12-06T18:39:00',15603.11,66667.16),
('TRX-INT-0035','Internal',15,31,332.60,N'Gift','Rejected','RECIPIENT_NOT_ACTIVE',22,NULL,'2026-12-06T18:56:00',NULL,NULL),
('TRX-INT-0164','Internal',31,20,1667.04,N'Dinner','Completed',NULL,38,NULL,'2026-12-06T19:54:00',12616.81,22090.27),
('TRX-INT-0163','Internal',18,22,1662.81,N'Gift','Completed',NULL,25,NULL,'2026-12-06T21:39:00',13600.41,24355.26),
('TRX-INT-0093','Internal',24,10,1353.51,N'Trip share','Completed',NULL,31,NULL,'2026-12-07T10:11:00',23981.42,56865.05),
('TRX-INT-0023','Internal',28,20,1044.42,N'Shared groceries','Completed',NULL,35,NULL,'2026-12-07T10:20:00',22686.69,23134.69),
('TRX-INT-0006','Internal',34,18,1619.54,N'Shared groceries','Completed',NULL,41,NULL,'2026-12-07T10:27:00',16334.81,15219.95),
('TRX-INT-0144','Internal',18,24,1025.43,N'Rent share','Completed',NULL,25,NULL,'2026-12-07T11:11:00',14194.52,25006.85),
('TRX-INT-0088','Internal',15,3,883.60,N'Trip share','Completed',NULL,22,NULL,'2026-12-07T11:13:00',17990.46,77727.23),
('TRX-INT-0067','Internal',13,14,1346.71,N'Gift','Completed',NULL,20,NULL,'2026-12-07T11:55:00',14256.40,14223.08),
('TRX-INT-0108','Internal',7,31,1590.20,N'Course fees','Completed',NULL,14,NULL,'2026-12-07T13:34:00',70669.67,14207.01),
('TRX-INT-0107','Internal',16,24,1246.82,N'Rent share','Completed',NULL,23,NULL,'2026-12-07T14:38:00',19681.50,26253.67),
('TRX-INT-0156','Internal',17,11,1750.19,N'Course fees','Completed',NULL,24,NULL,'2026-12-07T15:54:00',9855.85,68417.35),
('TRX-INT-0110','Internal',6,35,807.50,N'Utilities','Completed',NULL,13,NULL,'2026-12-07T17:06:00',76667.72,19252.29),
('TRX-INT-0154','Internal',23,11,297.19,N'Rent share','Rejected','LIMIT_DAILY_EXCEEDED',30,NULL,'2026-12-07T18:26:00',NULL,NULL),
('TRX-SEED-VEL-1','Internal',14,15,600.00,N'Planted vel pattern','Completed',NULL,21,NULL,'2026-12-08T10:00:00',13623.08,18590.46),
('TRX-SEED-VEL-2','Internal',14,16,600.00,N'Planted vel pattern','Completed',NULL,21,NULL,'2026-12-08T10:05:00',13023.08,20281.50),
('TRX-SEED-VEL-3','Internal',14,17,600.00,N'Planted vel pattern','Completed',NULL,21,NULL,'2026-12-08T10:10:00',12423.08,10455.85),
('TRX-SEED-VEL-4','Internal',14,18,600.00,N'Planted vel pattern','Completed',NULL,21,NULL,'2026-12-08T10:15:00',11823.08,14794.52),
('TRX-SEED-VEL-5','Internal',14,19,600.00,N'Planted vel pattern','Completed',NULL,21,NULL,'2026-12-08T10:20:00',11223.08,14448.56),
('TRX-INT-0149','Internal',24,26,869.88,N'Shared groceries','Completed',NULL,31,NULL,'2026-12-09T11:00:00',25383.79,16204.90),
('TRX-INT-0089','Internal',35,10,1653.14,N'Trip share','Completed',NULL,42,NULL,'2026-12-09T11:50:00',17599.15,58518.19),
('TRX-INT-0118','Internal',20,17,1485.24,N'Trip share','Completed',NULL,27,NULL,'2026-12-09T13:17:00',21649.45,11941.09),
('TRX-INT-0040','Internal',4,10,1273.25,N'Utilities','Completed',NULL,11,NULL,'2026-12-09T13:38:00',59466.93,59791.44),
('TRX-INT-0085','Internal',7,34,990.84,N'Utilities','Completed',NULL,14,NULL,'2026-12-09T17:20:00',69678.83,17325.65),
('TRX-INT-0059','Internal',3,9,1373.80,N'Trip share','Completed',NULL,10,NULL,'2026-12-09T18:56:00',76353.43,73622.45),
('TRX-INT-0051','Internal',2,24,1535.75,N'Utilities','Completed',NULL,9,NULL,'2026-12-09T19:26:00',53660.74,26919.54),
('TRX-INT-0024','Internal',9,35,1572.75,N'Trip share','Completed',NULL,16,NULL,'2026-12-09T20:17:00',72049.70,19171.90),
('TRX-INT-0087','Internal',18,35,1242.36,N'Course fees','Completed',NULL,25,NULL,'2026-12-09T21:24:00',13552.16,20414.26),
('TRX-SEED-LARGE-1','Internal',2,20,5500.00,N'Planted large pattern','Completed',NULL,9,NULL,'2026-12-10T12:00:00',48160.74,27149.45),
('TRX-SEED-LARGE-2','Internal',3,21,6000.00,N'Planted large pattern','Completed',NULL,10,NULL,'2026-12-10T13:00:00',70353.43,31313.03),
('TRX-SEED-LARGE-3','Internal',4,22,7250.00,N'Planted large pattern','Completed',NULL,11,NULL,'2026-12-10T14:00:00',52216.93,31605.26),
('TRX-SEED-LARGE-4','Internal',5,23,8000.00,N'Planted large pattern','Completed',NULL,12,NULL,'2026-12-10T15:00:00',57642.36,20523.64),
('TRX-SEED-LARGE-5','Internal',6,24,9000.00,N'Planted large pattern','Completed',NULL,13,NULL,'2026-12-10T16:00:00',67667.72,35919.54),
('TRX-SEED-LARGE-6','Internal',7,25,9500.00,N'Planted large pattern','Completed',NULL,14,NULL,'2026-12-10T17:00:00',60178.83,28114.74),
('TRX-INT-0053','Internal',15,21,797.44,N'Course fees','Completed',NULL,22,NULL,'2026-12-11T08:25:00',17793.02,32110.47),
('TRX-INT-0138','Internal',2,30,524.81,N'Gift','Completed',NULL,9,NULL,'2026-12-11T09:06:00',47635.93,13503.73),
('TRX-INT-0135','Internal',13,31,1302.79,N'Trip share','Completed',NULL,20,NULL,'2026-12-11T09:15:00',12953.61,15509.80),
('TRX-INT-0011','Internal',16,32,1679.27,N'Course fees','Completed',NULL,23,NULL,'2026-12-11T10:38:00',18602.23,9409.56),
('TRX-INT-0027','Internal',19,15,597.22,N'Course fees','Completed',NULL,26,NULL,'2026-12-11T12:36:00',13851.34,18390.24),
('TRX-INT-0068','Internal',24,28,394.79,N'Utilities','Completed',NULL,31,NULL,'2026-12-11T14:13:00',35524.75,23081.48),
('TRX-INT-0168','Internal',30,22,145.72,N'Gift','Rejected','INSUFFICIENT_FUNDS',37,NULL,'2026-12-11T14:22:00',NULL,NULL),
('TRX-INT-0116','Internal',9,32,1063.25,N'Shared groceries','Completed',NULL,16,NULL,'2026-12-11T14:30:00',70986.45,10472.81),
('TRX-INT-0017','Internal',12,11,891.82,N'Gift','Completed',NULL,19,NULL,'2026-12-11T16:13:00',15184.18,69309.17),
('TRX-SEED-ROUND-1','Internal',9,10,1000.00,N'Planted round pattern','Completed',NULL,16,NULL,'2026-12-12T09:00:00',69986.45,60791.44),
('TRX-SEED-ROUND-2','Internal',9,10,2000.00,N'Planted round pattern','Completed',NULL,16,NULL,'2026-12-12T15:00:00',67986.45,62791.44);
INSERT @t VALUES
('TRX-SEED-ROUND-3','Internal',9,10,3000.00,N'Planted round pattern','Completed',NULL,16,NULL,'2026-12-12T20:00:00',64986.45,65791.44),
('TRX-INT-0153','Internal',24,35,538.31,N'Gift','Completed',NULL,31,NULL,'2026-12-13T09:26:00',34986.44,20952.57),
('TRX-INT-0104','Internal',13,15,1721.08,N'Shared groceries','Completed',NULL,20,NULL,'2026-12-13T14:12:00',11232.53,20111.32),
('TRX-INT-0090','Internal',22,25,1215.12,N'Course fees','Completed',NULL,29,NULL,'2026-12-13T14:34:00',30390.14,29329.86),
('TRX-INT-0146','Internal',30,26,225.33,N'Gift','Completed',NULL,37,NULL,'2026-12-13T15:43:00',13278.40,16430.23),
('TRX-INT-0020','Internal',3,10,1518.03,N'Course fees','Completed',NULL,10,NULL,'2026-12-13T16:13:00',68835.40,67309.47),
('TRX-INT-0143','Internal',10,23,489.64,N'Course fees','Completed',NULL,17,NULL,'2026-12-13T16:25:00',66819.83,21013.28),
('TRX-INT-0123','Internal',4,14,203.69,N'Rent share','Completed',NULL,11,NULL,'2026-12-13T18:30:00',52013.24,11426.77),
('TRX-INT-0099','Internal',7,29,1602.93,N'Dinner','Completed',NULL,14,NULL,'2026-12-14T14:12:00',58575.90,18539.40),
('TRX-INT-0071','Internal',3,23,289.11,N'Trip share','Completed',NULL,10,NULL,'2026-12-14T14:21:00',68546.29,21302.39),
('TRX-INT-0136','Internal',12,34,240.18,N'Rent share','Completed',NULL,19,NULL,'2026-12-14T15:07:00',14944.00,17565.83),
('TRX-INT-0100','Internal',17,16,782.78,N'Course fees','Completed',NULL,24,NULL,'2026-12-14T15:13:00',11158.31,19385.01),
('TRX-INT-0033','Internal',9,8,1878.78,N'Trip share','Completed',NULL,16,NULL,'2026-12-14T16:36:00',63107.67,86366.18),
('TRX-INT-0084','Internal',6,34,1647.27,N'Shared groceries','Rejected','INSUFFICIENT_FUNDS',13,NULL,'2026-12-14T16:49:00',NULL,NULL),
('TRX-INT-0091','Internal',11,10,1547.30,N'Trip share','Rejected','RECIPIENT_NOT_ACTIVE',18,NULL,'2026-12-14T17:03:00',NULL,NULL),
('TRX-INT-0018','Internal',31,16,1094.29,N'Rent share','Completed',NULL,38,NULL,'2026-12-14T19:04:00',14415.51,20479.30),
('TRX-INT-0046','Internal',22,5,1237.59,N'Dinner','Completed',NULL,29,NULL,'2026-12-14T21:00:00',29152.55,58879.95),
('TRX-INT-0021','Internal',10,12,814.15,N'Shared groceries','Rejected','LIMIT_SINGLE_EXCEEDED',17,NULL,'2026-12-14T21:11:00',NULL,NULL),
('TRX-INT-0148','Internal',34,20,1020.73,N'Trip share','Completed',NULL,41,NULL,'2026-12-14T21:39:00',16545.10,28170.18),
('TRX-INT-0131','Internal',26,7,865.16,N'Course fees','Completed',NULL,33,NULL,'2026-12-15T15:40:00',15565.07,59441.06),
('TRX-INT-0002','Internal',21,34,1694.32,N'Shared groceries','Completed',NULL,28,NULL,'2026-12-15T15:51:00',30416.15,18239.42),
('TRX-INT-0122','Internal',4,24,1809.65,N'Utilities','Completed',NULL,11,NULL,'2026-12-15T15:53:00',50203.59,36796.09),
('TRX-INT-0001','Internal',31,32,1116.44,N'Utilities','Completed',NULL,38,NULL,'2026-12-15T16:16:00',13299.07,11589.25),
('TRX-INT-0103','Internal',7,24,1344.48,N'Rent share','Completed',NULL,14,NULL,'2026-12-15T18:39:00',58096.58,38140.57),
('TRX-INT-0117','Internal',15,26,948.45,N'Dinner','Completed',NULL,22,NULL,'2026-12-16T08:33:00',19162.87,16513.52),
('TRX-INT-0039','Internal',14,5,1221.77,N'Rent share','Completed',NULL,21,NULL,'2026-12-16T09:10:00',10205.00,60101.72),
('TRX-INT-0105','Internal',19,20,136.95,N'Course fees','Rejected','LIMIT_SINGLE_EXCEEDED',26,NULL,'2026-12-16T13:25:00',NULL,NULL),
('TRX-INT-0134','Internal',13,21,1850.94,N'Gift','Completed',NULL,20,NULL,'2026-12-16T16:00:00',9381.59,32267.09),
('TRX-INT-0140','Internal',18,30,955.71,N'Trip share','Rejected','INSUFFICIENT_FUNDS',25,NULL,'2026-12-16T17:26:00',NULL,NULL),
('TRX-INT-0066','Internal',23,22,997.89,N'Gift','Completed',NULL,30,NULL,'2026-12-16T18:54:00',20304.50,30150.44),
('TRX-INT-0029','Internal',5,24,1269.78,N'Rent share','Completed',NULL,12,NULL,'2026-12-16T20:11:00',58831.94,39410.35),
('TRX-INT-0098','Internal',18,23,1015.81,N'Trip share','Rejected','LIMIT_DAILY_EXCEEDED',25,NULL,'2026-12-17T08:10:00',NULL,NULL),
('TRX-INT-0162','Internal',16,25,1679.62,N'Rent share','Completed',NULL,23,NULL,'2026-12-17T09:26:00',18799.68,31009.48),
('TRX-INT-0170','Internal',5,9,585.69,N'Gift','Completed',NULL,12,NULL,'2026-12-17T13:27:00',58246.25,63693.36),
('TRX-INT-0082','Internal',25,18,774.22,N'Course fees','Completed',NULL,32,NULL,'2026-12-17T15:12:00',30235.26,14326.38),
('TRX-INT-0034','Internal',24,22,1233.80,N'Utilities','Completed',NULL,31,NULL,'2026-12-17T15:38:00',38176.55,31384.24),
('TRX-INT-0139','Internal',19,30,1793.60,N'Gift','Completed',NULL,26,NULL,'2026-12-17T15:46:00',12057.74,15072.00),
('TRX-INT-0112','Internal',4,6,333.02,N'Trip share','Rejected','INSUFFICIENT_FUNDS',11,NULL,'2026-12-17T17:33:00',NULL,NULL),
('TRX-INT-0074','Internal',23,28,1635.37,N'Shared groceries','Completed',NULL,30,NULL,'2026-12-17T20:30:00',18669.13,24716.85),
('TRX-REV-0001','Reversal',8,10,199.17,N'Reversal of TRX-INT-0080','Completed',NULL,1,'TRX-INT-0080','2026-12-18T11:00:00',86167.01,67019.00),
('TRX-REV-0002','Reversal',13,27,1369.01,N'Reversal of TRX-INT-0073','Completed',NULL,1,'TRX-INT-0073','2026-12-18T12:00:00',8012.58,23732.09);

-- transfers (originals first, then reversals so reversalOfId can be resolved)
INSERT dbo.transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description, status, rejectionCode, initiatedBy, reversalOfId, requestedAt, completedAt)
SELECT ref, typ, src, dst, amt, descr, status, code, byUser, NULL, atTime, IIF(status = 'Rejected', NULL, atTime) FROM @t WHERE typ <> 'Reversal' ORDER BY atTime;
INSERT dbo.transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description, status, rejectionCode, initiatedBy, reversalOfId, requestedAt, completedAt)
SELECT x.ref, x.typ, x.src, x.dst, x.amt, x.descr, x.status, NULL, x.byUser, o.transferId, x.atTime, x.atTime
FROM @t x JOIN dbo.transfers o ON o.referenceNo = x.revRef WHERE x.typ = 'Reversal';

-- ledger: one Debit + one Credit per posted transfer, with the running balance
INSERT dbo.ledger_entries(transferId, accountId, entryType, amount, balanceAfter, postedAt)
SELECT tr.transferId, x.src, 'Debit', x.amt, x.sb, x.atTime FROM @t x JOIN dbo.transfers tr ON tr.referenceNo = x.ref WHERE x.sb IS NOT NULL
UNION ALL
SELECT tr.transferId, x.dst, 'Credit', x.amt, x.db, x.atTime FROM @t x JOIN dbo.transfers tr ON tr.referenceNo = x.ref WHERE x.db IS NOT NULL;

-- stored balance = ledger balance
UPDATE a SET balance = ISNULL(l.bal, 0)
FROM dbo.accounts a
OUTER APPLY (SELECT SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END) AS bal FROM dbo.ledger_entries WHERE accountId = a.accountId) l;

-- idempotency: one record per request
INSERT dbo.idempotency_records(userId, idempotencyKey, operationType, requestHash, resultStatus, resultCode, transferId, createdAt)
SELECT tr.initiatedBy, NEWID(), tr.transferType,
       HASHBYTES('SHA2_256', CONCAT(tr.sourceAccountId, '|', tr.destinationAccountId, '|', tr.amount, '|', tr.referenceNo)),
       IIF(tr.status = 'Rejected', 'Rejected', 'Completed'), tr.rejectionCode, tr.transferId, tr.requestedAt
FROM dbo.transfers tr JOIN @t x ON x.ref = tr.referenceNo;
COMMIT;
DECLARE @nTransfers INT = (SELECT COUNT(*) FROM dbo.transfers), @nLedger INT = (SELECT COUNT(*) FROM dbo.ledger_entries);
PRINT CONCAT('Transfers: ', @nTransfers, ', ledger rows: ', @nLedger);
GO

GO

-- ===== sql/seed/04_compliance_audit.sql =====
USE Transactra;
GO
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
SET NOCOUNT ON;
BEGIN TRANSACTION;
DECLARE @lock INT;
EXEC @lock=sys.sp_getapplock @Resource='Transactra.Seed.Compliance',@LockMode='Exclusive',@LockOwner='Transaction';
IF @lock<0 THROW 51330,'Unable to lock the compliance seed.',1;
IF (SELECT COUNT(*) FROM dbo.fraud_rules WHERE ruleId BETWEEN 1 AND 5)<>5
   OR NOT EXISTS(SELECT 1 FROM dbo.accounts WHERE isInternal=0)
   OR NOT EXISTS(SELECT 1 FROM dbo.users WHERE userId=5)
    THROW 51331,'Run the reference, access and onboarding seeds first.',1;

DECLARE @anchor DATETIME2(0) = COALESCE((SELECT openedAt FROM dbo.compliance_cases WHERE caseNumber='CASE-2026-0001'),
    DATEADD(day,-12,CONVERT(datetime2(0),CONVERT(date,SYSDATETIME()))));
DECLARE @cases TABLE(slot INT PRIMARY KEY,caseNumber VARCHAR(15),title NVARCHAR(100),status VARCHAR(10),priority VARCHAR(6),assignedTo INT);
INSERT @cases VALUES
    (1,'CASE-2026-0001',N'Incoming transfers from several customers','Open','High',5),
    (2,'CASE-2026-0002',N'High value transfer review','Open','Medium',6),
    (3,'CASE-2026-0003',N'Outgoing transfer bursts','InReview','Medium',5),
    (4,'CASE-2026-0004',N'Recently opened account activity','InReview','High',6),
    (5,'CASE-2026-0005',N'Repeated round amounts','InReview','Low',5),
    (6,'CASE-2026-0006',N'Escalated burst of incoming transfers','Escalated','High',7),
    (7,'CASE-2026-0007',N'Verified shared household payments','Cleared','Medium',6),
    (8,'CASE-2026-0008',N'Confirmed synthetic pattern','Closed','High',5);
INSERT dbo.compliance_cases(caseNumber,title,status,priority,assignedTo,openedBy,openedAt,closedAt,resolution)
SELECT s.caseNumber,s.title,s.status,s.priority,s.assignedTo,5,DATEADD(hour,(s.slot-1)*8,@anchor),
       IIF(s.slot>=7,DATEADD(day,4,@anchor),NULL),
       CASE s.slot WHEN 7 THEN N'The transfer evidence showed routine fictional household payments.'
                   WHEN 8 THEN N'The linked fictional transfers supported the escalated pattern.' END
FROM @cases s WHERE NOT EXISTS(SELECT 1 FROM dbo.compliance_cases c WHERE c.caseNumber=s.caseNumber);

-- Match the official planted transfer patterns from #1 by exact referenceNo prefixes (never by assumed transferId).
-- Additional matched posted transfers fill up to 30 alert slots; falls back safely if no transfers are present yet.
DECLARE @candidates TABLE(slot INT PRIMARY KEY,ruleId TINYINT,accountId INT,transferId BIGINT,ended DATETIME2(0),started DATETIME2(0),isPlanted BIT);
;WITH planted AS (
    -- Official FAN_IN pattern: trigger on TRX-SEED-FANIN-5, target = destinationAccountId
    SELECT 3 AS ruleId, t.destinationAccountId AS accountId, t.transferId, t.completedAt AS ended,
           DATEADD(minute, -r.windowMinutes, t.completedAt) AS started, CAST(1 AS BIT) AS isPlanted, 1 AS ord
    FROM dbo.transfers t JOIN dbo.fraud_rules r ON r.code='FAN_IN'
    WHERE t.referenceNo = 'TRX-SEED-FANIN-5' AND t.status IN ('Completed','Reversed')
    UNION ALL
    -- Official VELOCITY pattern: trigger on TRX-SEED-VEL-5, target = sourceAccountId
    SELECT 2 AS ruleId, t.sourceAccountId AS accountId, t.transferId, t.completedAt AS ended,
           DATEADD(minute, -r.windowMinutes, t.completedAt) AS started, CAST(1 AS BIT) AS isPlanted, 2 AS ord
    FROM dbo.transfers t JOIN dbo.fraud_rules r ON r.code='VELOCITY'
    WHERE t.referenceNo = 'TRX-SEED-VEL-5' AND t.status IN ('Completed','Reversed')
    UNION ALL
    -- Official ROUND_AMOUNTS pattern: trigger on TRX-SEED-ROUND-3, target = sourceAccountId
    SELECT 5 AS ruleId, t.sourceAccountId AS accountId, t.transferId, t.completedAt AS ended,
           DATEADD(minute, -r.windowMinutes, t.completedAt) AS started, CAST(1 AS BIT) AS isPlanted, 3 AS ord
    FROM dbo.transfers t JOIN dbo.fraud_rules r ON r.code='ROUND_AMOUNTS'
    WHERE t.referenceNo = 'TRX-SEED-ROUND-3' AND t.status IN ('Completed','Reversed')
    UNION ALL
    -- Official LARGE_TRANSFER pattern: all TRX-SEED-LARGE-% transfers
    SELECT 1 AS ruleId, t.sourceAccountId AS accountId, t.transferId, t.completedAt AS ended,
           DATEADD(minute, -r.windowMinutes, t.completedAt) AS started, CAST(1 AS BIT) AS isPlanted, 4 AS ord
    FROM dbo.transfers t JOIN dbo.fraud_rules r ON r.code='LARGE_TRANSFER'
    WHERE t.referenceNo LIKE 'TRX-SEED-LARGE-%' AND t.status IN ('Completed','Reversed')
    UNION ALL
    -- Earlier FAN_IN / VELOCITY / ROUND_AMOUNTS planted rows for rich alert history if needed
    SELECT 3, t.destinationAccountId, t.transferId, t.completedAt, DATEADD(minute, -r.windowMinutes, t.completedAt), CAST(1 AS BIT), 5
    FROM dbo.transfers t JOIN dbo.fraud_rules r ON r.code='FAN_IN'
    WHERE t.referenceNo LIKE 'TRX-SEED-FANIN-%' AND t.referenceNo <> 'TRX-SEED-FANIN-5' AND t.status IN ('Completed','Reversed')
    UNION ALL
    SELECT 2, t.sourceAccountId, t.transferId, t.completedAt, DATEADD(minute, -r.windowMinutes, t.completedAt), CAST(1 AS BIT), 6
    FROM dbo.transfers t JOIN dbo.fraud_rules r ON r.code='VELOCITY'
    WHERE t.referenceNo LIKE 'TRX-SEED-VEL-%' AND t.referenceNo <> 'TRX-SEED-VEL-5' AND t.status IN ('Completed','Reversed')
    UNION ALL
    SELECT 5, t.sourceAccountId, t.transferId, t.completedAt, DATEADD(minute, -r.windowMinutes, t.completedAt), CAST(1 AS BIT), 7
    FROM dbo.transfers t JOIN dbo.fraud_rules r ON r.code='ROUND_AMOUNTS'
    WHERE t.referenceNo LIKE 'TRX-SEED-ROUND-%' AND t.referenceNo <> 'TRX-SEED-ROUND-3' AND t.status IN ('Completed','Reversed')
), posted AS (
    SELECT * FROM dbo.transfers WHERE transferType='Internal' AND status IN('Completed','Reversed')
), extra_matches AS (
    SELECT r.ruleId,target.accountId,t.transferId,t.completedAt AS ended,
           DATEADD(minute,-r.windowMinutes,t.completedAt) AS started, CAST(0 AS BIT) AS isPlanted, 10 AS ord
    FROM posted t CROSS JOIN dbo.fraud_rules r
    JOIN dbo.accounts source ON source.accountId=t.sourceAccountId
    CROSS APPLY (SELECT IIF(r.code='FAN_IN',t.destinationAccountId,t.sourceAccountId) AS accountId) target
    CROSS APPLY (
        SELECT COUNT(*) AS activity,COUNT(DISTINCT x.sourceAccountId) AS senders,
               COUNT(CASE WHEN x.amount%1000=0 THEN 1 END) AS roundAmounts
        FROM posted x
        WHERE x.completedAt BETWEEN DATEADD(minute,-r.windowMinutes,t.completedAt) AND t.completedAt
          AND ((r.code='FAN_IN' AND x.destinationAccountId=t.destinationAccountId)
               OR (r.code<>'FAN_IN' AND x.sourceAccountId=t.sourceAccountId))
    ) activity
    WHERE r.isActive=1 AND t.referenceNo NOT LIKE 'TRX-SEED-%' AND (
        (r.code='LARGE_TRANSFER' AND t.amount>=r.thresholdAmount)
        OR (r.code='VELOCITY' AND activity.activity>=r.thresholdCount)
        OR (r.code='FAN_IN' AND activity.senders>=r.thresholdCount)
        OR (r.code='NEW_ACCOUNT_LARGE' AND t.amount>=r.thresholdAmount
            AND t.completedAt BETWEEN source.openedAt AND DATEADD(minute,r.windowMinutes,source.openedAt))
        OR (r.code='ROUND_AMOUNTS' AND t.amount%1000=0 AND activity.roundAmounts>=r.thresholdCount)
    )
), combined AS (
    SELECT * FROM planted
    UNION ALL
    SELECT * FROM extra_matches
)
INSERT @candidates
SELECT TOP(30) ROW_NUMBER() OVER(ORDER BY ord, ruleId, ended, transferId), ruleId, accountId, transferId, ended, started, isPlanted
FROM combined ORDER BY ord, ruleId, ended, transferId;

DECLARE @slots TABLE(slot INT PRIMARY KEY, marker NVARCHAR(40), caseId INT NULL);
INSERT @slots
SELECT s.slot,CONCAT(N'P1 demo alert ',RIGHT(CONCAT('0',s.slot),2),N' | '),c.caseId
FROM (VALUES(1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12),(13),(14),(15),
    (16),(17),(18),(19),(20),(21),(22),(23),(24),(25),(26),(27),(28),(29),(30)) s(slot)
LEFT JOIN @cases sc ON sc.slot=CASE WHEN s.slot BETWEEN 16 AND 21 THEN s.slot-15
                                  WHEN s.slot BETWEEN 22 AND 27 THEN 7 WHEN s.slot>=28 THEN 8 END
LEFT JOIN dbo.compliance_cases c ON c.caseNumber=sc.caseNumber;

DECLARE @fallback TABLE(slot INT PRIMARY KEY, accountId INT);
INSERT @fallback
SELECT TOP(30) ROW_NUMBER() OVER(ORDER BY accountId),accountId
FROM dbo.accounts WHERE isInternal=0 ORDER BY accountId;
DECLARE @firstAccount INT=(SELECT MIN(accountId) FROM @fallback);

INSERT dbo.alerts(ruleId,accountId,caseId,severity,status,disposition,summary,windowStart,windowEnd,createdAt,closedAt,closedBy)
SELECT r.ruleId,COALESCE(m.accountId,f.accountId,@firstAccount),s.caseId,r.severity,
       CASE WHEN s.slot<=15 THEN 'New' WHEN s.slot<=21 THEN 'UnderReview' ELSE 'Closed' END,
       CASE WHEN s.slot BETWEEN 22 AND 27 THEN 'FalsePositive' WHEN s.slot>=28 THEN 'Suspicious' END,
       s.marker+CASE WHEN m.transferId IS NULL THEN CONCAT(N'Sample ',r.name,N'; awaiting transfer fixture.')
                     ELSE CONCAT(r.name,N' met the configured threshold in the transfer seed.') END,
       COALESCE(m.started,DATEADD(minute,-r.windowMinutes,ts.stamp)),
       COALESCE(m.ended,ts.stamp),ts.stamp,IIF(s.slot>21,DATEADD(hour,6,ts.stamp),NULL),IIF(s.slot>21,5,NULL)
FROM @slots s LEFT JOIN @candidates m ON m.slot=s.slot LEFT JOIN @fallback f ON f.slot=s.slot
JOIN dbo.fraud_rules r ON r.ruleId=COALESCE(m.ruleId,1+(s.slot-1)%5)
CROSS APPLY (SELECT CASE WHEN s.slot BETWEEN 16 AND 21 THEN DATEADD(hour,(s.slot-16)*8-1,@anchor)
    WHEN s.slot BETWEEN 22 AND 27 THEN DATEADD(hour,46,@anchor) WHEN s.slot>=28 THEN DATEADD(hour,54,@anchor)
    ELSE COALESCE(m.ended,DATEADD(hour,s.slot,@anchor)) END AS stamp) ts
WHERE NOT EXISTS(SELECT 1 FROM dbo.alerts a WHERE LEFT(a.summary,LEN(s.marker)+1)=s.marker);

-- Enrich placeholders if transfers become available on a later run.
UPDATE a SET ruleId=m.ruleId,accountId=m.accountId,severity=r.severity,windowStart=m.started,windowEnd=m.ended,
    summary=CONCAT(s.marker,r.name,N' met the configured threshold in the transfer seed.')
FROM dbo.alerts a JOIN @slots s ON LEFT(a.summary,LEN(s.marker)+1)=s.marker
JOIN @candidates m ON m.slot=s.slot JOIN dbo.fraud_rules r ON r.ruleId=m.ruleId
WHERE a.summary LIKE N'%awaiting transfer fixture.' AND NOT EXISTS(SELECT 1 FROM dbo.alert_transfers x WHERE x.alertId=a.alertId);

-- Phase 1 queue includes the triggering transfer, and supporting transfers for aggregate rules.
INSERT dbo.alert_transfers(alertId,transferId)
SELECT a.alertId,t.transferId
FROM @slots s JOIN @candidates m ON m.slot=s.slot JOIN dbo.alerts a ON LEFT(a.summary,LEN(s.marker)+1)=s.marker
JOIN dbo.fraud_rules r ON r.ruleId=a.ruleId JOIN dbo.transfers t ON
    t.transferId=m.transferId OR (
        t.transferType='Internal' AND t.status IN('Completed','Reversed') AND t.completedAt BETWEEN a.windowStart AND a.windowEnd
        AND ((r.code='FAN_IN' AND t.destinationAccountId=a.accountId)
            OR (r.code='VELOCITY' AND t.sourceAccountId=a.accountId)
            OR (r.code='ROUND_AMOUNTS' AND t.sourceAccountId=a.accountId AND t.amount%1000=0))
    )
WHERE a.ruleId=m.ruleId AND a.windowEnd=m.ended AND a.accountId=m.accountId
AND NOT EXISTS(SELECT 1 FROM dbo.alert_transfers x WHERE x.alertId=a.alertId AND x.transferId=t.transferId);

INSERT dbo.case_notes(caseId,writtenBy,actionType,noteText,createdAt)
SELECT c.caseId,s.assignedTo,n.kind,n.note,DATEADD(hour,n.hours,c.openedAt)
FROM @cases s JOIN dbo.compliance_cases c ON c.caseNumber=s.caseNumber
CROSS APPLY (VALUES
    ('AlertLinked',N'Linked the original fictional activity alert.',1),
    ('Note',N'Reviewed account history and transfer evidence.',2),
    ('Reassigned',N'Assigned the case to the analyst on duty.',3),
    (CASE s.slot WHEN 4 THEN 'AccountFrozen' WHEN 6 THEN 'Escalation' ELSE 'StatusChange' END,
     CASE s.slot WHEN 4 THEN N'Recorded a historical freeze during the review.'
                 WHEN 6 THEN N'Escalated after examining the related transfers.'
                 ELSE N'Recorded the current review status.' END,4)) n(kind,note,hours)
WHERE NOT EXISTS(SELECT 1 FROM dbo.case_notes existing
    WHERE existing.caseId=c.caseId AND existing.actionType=n.kind AND existing.noteText=n.note);

DECLARE @runs TABLE(slot INT PRIMARY KEY,started DATETIME2(0),status VARCHAR(10),actor INT);
INSERT @runs VALUES(1,DATEADD(day,3,@anchor),'Pass',1),(2,DATEADD(day,5,@anchor),'Exceptions',7),(3,DATEADD(day,8,@anchor),'Pass',1);
INSERT dbo.reconciliation_runs(runBy,startedAt,finishedAt,status,accountsChecked,transfersChecked,exceptionsFound)
SELECT p.actor,p.started,DATEADD(second,12,p.started),p.status,
       (SELECT COUNT(*) FROM dbo.accounts),(SELECT COUNT(*) FROM dbo.transfers),IIF(p.slot=2,1,0)
FROM @runs p WHERE NOT EXISTS(SELECT 1 FROM dbo.reconciliation_runs r WHERE r.startedAt=p.started AND r.runBy=p.actor);
INSERT dbo.reconciliation_exceptions(runId,exceptionType,accountId,expectedValue,actualValue)
SELECT r.runId,'BalanceMismatch',@firstAccount,4500,4490
FROM @runs p JOIN dbo.reconciliation_runs r ON r.startedAt=p.started AND r.runBy=p.actor WHERE p.slot=2
AND NOT EXISTS(SELECT 1 FROM dbo.reconciliation_exceptions e WHERE e.runId=r.runId AND e.exceptionType='BalanceMismatch');

DECLARE @events TABLE(actor INT NULL, action VARCHAR(40), entity VARCHAR(30), ref VARCHAR(30), whenAt DATETIME2(0));
INSERT @events SELECT 1,'UserCreated','User',CONVERT(VARCHAR(30),userId),@anchor FROM dbo.users WHERE userId BETWEEN 2 AND 8;
INSERT @events SELECT TOP(12) decidedBy,'ApplicationDecided','Application',CONVERT(VARCHAR(30),applicationId),decidedAt
    FROM dbo.kyc_applications WHERE decidedBy IS NOT NULL ORDER BY applicationId;
INSERT @events SELECT TOP(10) 2,'AccountOpened','Account',accountNumber,openedAt FROM dbo.accounts WHERE isInternal=0 ORDER BY accountId;
INSERT @events SELECT TOP(10) initiatedBy,IIF(status='Rejected','TransferRejected','TransferCompleted'),'Transfer',referenceNo,requestedAt
    FROM dbo.transfers ORDER BY transferId;
INSERT @events SELECT NULL,'AlertCreated','Alert',CONVERT(VARCHAR(30),a.alertId),a.createdAt
    FROM dbo.alerts a JOIN @slots s ON LEFT(a.summary,LEN(s.marker)+1)=s.marker;
INSERT @events SELECT a.closedBy,'AlertClosed','Alert',CONVERT(VARCHAR(30),a.alertId),a.closedAt
    FROM dbo.alerts a JOIN @slots s ON LEFT(a.summary,LEN(s.marker)+1)=s.marker WHERE a.status='Closed';
INSERT @events SELECT c.openedBy,'CaseOpened','Case',c.caseNumber,c.openedAt FROM dbo.compliance_cases c JOIN @cases s ON s.caseNumber=c.caseNumber;
INSERT @events SELECT c.assignedTo,'CaseClosed','Case',c.caseNumber,c.closedAt
    FROM dbo.compliance_cases c JOIN @cases s ON s.caseNumber=c.caseNumber WHERE s.slot>=7;
INSERT @events SELECT r.runBy,'ReconciliationRun','Reconciliation',CONVERT(VARCHAR(30),r.runId),r.finishedAt
    FROM dbo.reconciliation_runs r JOIN @runs p ON p.started=r.startedAt AND p.actor=r.runBy;

INSERT dbo.audit_logs(performedBy,actionType,entityType,entityId,outcome,details,occurredAt)
SELECT e.actor,e.action,e.entity,e.ref,IIF(e.action='TransferRejected','Failed','Success'),
       N'{"source":"P1 compliance seed","fictional":true}',e.whenAt
FROM @events e WHERE NOT EXISTS(
    SELECT 1 FROM dbo.audit_logs l WHERE l.actionType=e.action AND l.entityType=e.entity AND l.entityId=e.ref
    AND l.details=N'{"source":"P1 compliance seed","fictional":true}');
COMMIT;

GO
