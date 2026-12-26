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


