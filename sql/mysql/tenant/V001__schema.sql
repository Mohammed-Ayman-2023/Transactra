-- Applied to every organization database by the migration runner (src/Transactra.Web/Platform/Migrator.cs)
-- and by build_database_mysql.sql for the single-database build. No USE statement: runs in the current database.
-- =====================================================================
-- Transactra (MySQL 8.0.19+ / 8.4): tables, keys, constraints, indexes, triggers.
-- Port of sql/schema/02_tables.sql + 04_indexes.sql. Safe to re-run (preserves data).
--
-- Translation notes (SQL Server -> MySQL):
--   * ROWVERSION            -> TIMESTAMP(6) that changes on every update (optimistic-concurrency stamp)
--   * NVARCHAR / NVARCHAR(MAX) -> VARCHAR / LONGTEXT in utf8mb4
--   * filtered UNIQUE indexes -> STORED generated column that is NULL outside the filter + UNIQUE index
--     (MySQL allows many NULLs in a UNIQUE index, so only rows inside the filter compete)
--   * LIKE '[0-9]' patterns -> REGEXP
--   * kyc_applications.referenceNo is filled by the procedures/seed: MySQL does not allow a generated
--     column to depend on an AUTO_INCREMENT column.
--   * kyc_tiers.tierId is not AUTO_INCREMENT: MySQL CHECK constraints cannot use AUTO_INCREMENT columns,
--     and the tiers are fixed (1..3) anyway.
--   * INSTEAD OF UPDATE/DELETE triggers -> BEFORE UPDATE/DELETE triggers that SIGNAL.
-- =====================================================================
SET NAMES utf8mb4;

CREATE TABLE IF NOT EXISTS users (
    userId INT NOT NULL AUTO_INCREMENT,
    email VARCHAR(256) NOT NULL,
    displayName VARCHAR(100) NOT NULL,
    passwordHash VARCHAR(512) NOT NULL,
    status VARCHAR(8) NOT NULL DEFAULT 'Active',
    failedLoginCount TINYINT UNSIGNED NOT NULL DEFAULT 0,
    lockoutEndAt DATETIME NULL,
    mustChangePassword BOOLEAN NOT NULL DEFAULT FALSE,
    createdAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (userId),
    CONSTRAINT UQ_users_email UNIQUE (email),
    CONSTRAINT CK_users_status CHECK (status IN ('Active', 'Inactive')),
    CONSTRAINT CK_users_UserFields CHECK (CHAR_LENGTH(displayName) BETWEEN 2 AND 100 AND failedLoginCount <= 5
        AND email = LOWER(email) COLLATE utf8mb4_bin)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS roles (
    roleId TINYINT UNSIGNED NOT NULL AUTO_INCREMENT,
    name VARCHAR(20) NOT NULL,
    description VARCHAR(200) NULL,
    PRIMARY KEY (roleId),
    CONSTRAINT UQ_roles_name UNIQUE (name),
    CONSTRAINT CK_roles_name CHECK (name IN ('Customer', 'OperationsOfficer', 'ComplianceAnalyst', 'Administrator'))
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS user_roles (
    userId INT NOT NULL,
    roleId TINYINT UNSIGNED NOT NULL,
    assignedAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    assignedBy INT NULL,
    PRIMARY KEY (userId, roleId),
    CONSTRAINT FK_user_roles_userId FOREIGN KEY (userId) REFERENCES users(userId),
    CONSTRAINT FK_user_roles_roleId FOREIGN KEY (roleId) REFERENCES roles(roleId),
    CONSTRAINT FK_user_roles_assignedBy FOREIGN KEY (assignedBy) REFERENCES users(userId)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS kyc_tiers (
    tierId TINYINT UNSIGNED NOT NULL,
    name VARCHAR(10) NOT NULL,
    maxSingleTransfer DECIMAL(18,2) NOT NULL,
    dailyTransferLimit DECIMAL(18,2) NOT NULL,
    rowVer TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
    PRIMARY KEY (tierId),
    CONSTRAINT UQ_kyc_tiers_name UNIQUE (name),
    CONSTRAINT CK_kyc_tiers_Limits CHECK (tierId BETWEEN 1 AND 3 AND name = CONCAT('Tier ', tierId)
        AND maxSingleTransfer > 0 AND dailyTransferLimit BETWEEN maxSingleTransfer AND 1000000)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS customers (
    customerId INT NOT NULL AUTO_INCREMENT,
    userId INT NOT NULL,
    fullName VARCHAR(100) NOT NULL,
    dateOfBirth DATE NOT NULL,
    phone CHAR(11) NOT NULL,
    city VARCHAR(50) NOT NULL,
    identityRef CHAR(14) NOT NULL,
    riskLevel VARCHAR(6) NULL,
    tierId TINYINT UNSIGNED NULL,
    status VARCHAR(8) NOT NULL,
    rowVer TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
    PRIMARY KEY (customerId),
    CONSTRAINT UQ_customers_userId UNIQUE (userId),
    CONSTRAINT FK_customers_userId FOREIGN KEY (userId) REFERENCES users(userId),
    CONSTRAINT UQ_customers_identityRef UNIQUE (identityRef),
    CONSTRAINT CK_customers_riskLevel CHECK (riskLevel IN ('Low', 'Medium', 'High')),
    CONSTRAINT FK_customers_tierId FOREIGN KEY (tierId) REFERENCES kyc_tiers(tierId),
    CONSTRAINT CK_customers_status CHECK (status IN ('Pending', 'Active', 'Rejected')),
    CONSTRAINT CK_customers_Identity CHECK (identityRef REGEXP '^[0-9]{14}$' AND phone REGEXP '^01[0125][0-9]{8}$'),
    CONSTRAINT CK_customers_Risk CHECK ((status <> 'Active' OR (riskLevel IS NOT NULL AND tierId IS NOT NULL))
        AND (riskLevel <> 'High' OR tierId = 1))
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS watchlist_entries (
    entryId INT NOT NULL AUTO_INCREMENT,
    fullName VARCHAR(100) NOT NULL,
    normalizedName VARCHAR(100) NOT NULL,
    sourceLabel VARCHAR(50) NOT NULL,
    isActive BOOLEAN NOT NULL DEFAULT TRUE,
    PRIMARY KEY (entryId),
    INDEX IX_Watchlist_Name (normalizedName)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS kyc_applications (
    applicationId INT NOT NULL AUTO_INCREMENT,
    referenceNo VARCHAR(10) NULL,
    customerId INT NOT NULL,
    status VARCHAR(11) NOT NULL,
    revisionNo SMALLINT NOT NULL DEFAULT 1,
    submittedAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    reviewedBy INT NULL,
    decidedBy INT NULL,
    decidedAt DATETIME NULL,
    decisionReason VARCHAR(500) NULL,
    rowVer TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
    -- UQ_KYCApplication_OneInProgress (filtered on Submitted/UnderReview/Returned)
    inProgressCustomerId INT GENERATED ALWAYS AS
        (CASE WHEN status IN ('Submitted', 'UnderReview', 'Returned') THEN customerId END) STORED,
    PRIMARY KEY (applicationId),
    CONSTRAINT UQ_kyc_applications_referenceNo UNIQUE (referenceNo),
    UNIQUE INDEX UQ_KYCApplication_OneInProgress (inProgressCustomerId),
    CONSTRAINT FK_kyc_applications_customerId FOREIGN KEY (customerId) REFERENCES customers(customerId),
    CONSTRAINT CK_kyc_applications_status CHECK (status IN ('Submitted', 'UnderReview', 'Returned', 'Approved', 'Rejected')),
    CONSTRAINT FK_kyc_applications_reviewedBy FOREIGN KEY (reviewedBy) REFERENCES users(userId),
    CONSTRAINT FK_kyc_applications_decidedBy FOREIGN KEY (decidedBy) REFERENCES users(userId),
    CONSTRAINT CK_kyc_applications_Revision CHECK (revisionNo >= 1),
    CONSTRAINT CK_kyc_applications_Decision CHECK (status NOT IN ('Approved', 'Returned', 'Rejected')
        OR (decidedBy IS NOT NULL AND decidedAt IS NOT NULL)),
    CONSTRAINT CK_kyc_applications_Reason CHECK (status NOT IN ('Rejected', 'Returned')
        OR (decisionReason IS NOT NULL AND CHAR_LENGTH(TRIM(decisionReason)) >= 10))
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS kyc_documents (
    applicationId INT NOT NULL,
    documentType VARCHAR(14) NOT NULL,
    referenceNumber VARCHAR(30) NOT NULL,
    issueDate DATE NOT NULL,
    expiryDate DATE NOT NULL,
    PRIMARY KEY (applicationId, documentType),
    CONSTRAINT FK_kyc_documents_applicationId FOREIGN KEY (applicationId) REFERENCES kyc_applications(applicationId),
    CONSTRAINT CK_kyc_documents_documentType CHECK (documentType IN ('NationalID', 'Passport', 'ProofOfAddress')),
    CONSTRAINT CK_kyc_documents_Dates CHECK (expiryDate > issueDate)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS screening_results (
    screeningId INT NOT NULL AUTO_INCREMENT,
    applicationId INT NOT NULL,
    revisionNo SMALLINT NOT NULL,
    runAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    runBy INT NOT NULL,
    outcome VARCHAR(13) NOT NULL,
    entryId INT NULL,
    matchReason VARCHAR(100) NULL,
    disposition VARCHAR(13) NULL,
    dispositionReason VARCHAR(500) NULL,
    dispositionedBy INT NULL,
    PRIMARY KEY (screeningId),
    CONSTRAINT FK_screening_results_applicationId FOREIGN KEY (applicationId) REFERENCES kyc_applications(applicationId),
    CONSTRAINT FK_screening_results_runBy FOREIGN KEY (runBy) REFERENCES users(userId),
    CONSTRAINT CK_screening_results_outcome CHECK (outcome IN ('Clear', 'PossibleMatch')),
    CONSTRAINT FK_screening_results_entryId FOREIGN KEY (entryId) REFERENCES watchlist_entries(entryId),
    CONSTRAINT CK_screening_results_disposition CHECK (disposition IN ('FalsePositive', 'TrueMatch')),
    CONSTRAINT FK_screening_results_dispositionedBy FOREIGN KEY (dispositionedBy) REFERENCES users(userId),
    CONSTRAINT CK_screening_results_Match CHECK (
        (outcome = 'Clear' AND entryId IS NULL AND matchReason IS NULL AND disposition IS NULL)
        OR (outcome = 'PossibleMatch' AND entryId IS NOT NULL AND matchReason IS NOT NULL)),
    CONSTRAINT CK_screening_results_DispositionFields CHECK (
        (disposition IS NULL AND dispositionReason IS NULL AND dispositionedBy IS NULL)
        OR (disposition IS NOT NULL AND dispositionReason IS NOT NULL
            AND CHAR_LENGTH(TRIM(dispositionReason)) >= 10 AND dispositionedBy IS NOT NULL))
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS accounts (
    accountId INT NOT NULL AUTO_INCREMENT,
    accountNumber CHAR(12) NOT NULL,
    customerId INT NULL,
    accountType VARCHAR(8) NOT NULL,
    status VARCHAR(6) NOT NULL DEFAULT 'Active',
    currency CHAR(3) NOT NULL DEFAULT 'EGP',
    balance DECIMAL(18,2) NOT NULL DEFAULT 0,
    isInternal BOOLEAN NOT NULL DEFAULT FALSE,
    openedAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    closedAt DATETIME NULL,
    rowVer TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
    -- UQ_Account_OpenChecking / UQ_Account_OpenWallet (one open checking + one open wallet per customer)
    openCheckingCustomerId INT GENERATED ALWAYS AS
        (CASE WHEN accountType = 'Checking' AND status IN ('Active', 'Frozen') THEN customerId END) STORED,
    openWalletCustomerId INT GENERATED ALWAYS AS
        (CASE WHEN accountType = 'Wallet' AND status IN ('Active', 'Frozen') THEN customerId END) STORED,
    PRIMARY KEY (accountId),
    CONSTRAINT UQ_accounts_accountNumber UNIQUE (accountNumber),
    CONSTRAINT UQ_accounts_accountId_accountType UNIQUE (accountId, accountType),
    UNIQUE INDEX UQ_Account_OpenChecking (openCheckingCustomerId),
    UNIQUE INDEX UQ_Account_OpenWallet (openWalletCustomerId),
    CONSTRAINT FK_accounts_customerId FOREIGN KEY (customerId) REFERENCES customers(customerId),
    CONSTRAINT CK_accounts_accountType CHECK (accountType IN ('Checking', 'Savings', 'Wallet')),
    CONSTRAINT CK_accounts_status CHECK (status IN ('Active', 'Frozen', 'Closed')),
    CONSTRAINT CK_accounts_currency CHECK (currency IN ('EGP')),
    CONSTRAINT CK_accounts_Number CHECK (accountNumber REGEXP '^[0-9]{12}$'
        AND LEFT(accountNumber, 2) = CASE accountType WHEN 'Checking' THEN '10' WHEN 'Savings' THEN '20' ELSE '30' END),
    CONSTRAINT CK_accounts_Owner CHECK ((isInternal = TRUE AND customerId IS NULL AND accountType = 'Checking')
        OR (isInternal = FALSE AND customerId IS NOT NULL AND balance >= -5000)),
    CONSTRAINT CK_accounts_Closed CHECK ((status = 'Closed' AND closedAt IS NOT NULL AND balance = 0)
        OR (status <> 'Closed' AND closedAt IS NULL))
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS checking_accounts (
    accountId INT NOT NULL,
    accountType VARCHAR(8) NOT NULL DEFAULT 'Checking',
    overdraftLimit DECIMAL(18,2) NOT NULL DEFAULT 0,
    PRIMARY KEY (accountId),
    CONSTRAINT CK_checking_accounts_accountType CHECK (accountType IN ('Checking')),
    CONSTRAINT CK_checking_accounts_Limit CHECK (overdraftLimit BETWEEN 0 AND 5000),
    CONSTRAINT FK_checking_accounts_accounts FOREIGN KEY (accountId, accountType) REFERENCES accounts(accountId, accountType)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS savings_accounts (
    accountId INT NOT NULL,
    accountType VARCHAR(8) NOT NULL DEFAULT 'Savings',
    interestRateLabel VARCHAR(20) NOT NULL,
    monthlyWithdrawalLimit TINYINT NOT NULL DEFAULT 6,
    PRIMARY KEY (accountId),
    CONSTRAINT CK_savings_accounts_accountType CHECK (accountType IN ('Savings')),
    CONSTRAINT CK_savings_accounts_Limit CHECK (monthlyWithdrawalLimit BETWEEN 1 AND 31),
    CONSTRAINT FK_savings_accounts_accounts FOREIGN KEY (accountId, accountType) REFERENCES accounts(accountId, accountType)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS wallet_accounts (
    accountId INT NOT NULL,
    accountType VARCHAR(8) NOT NULL DEFAULT 'Wallet',
    maxBalance DECIMAL(18,2) NOT NULL DEFAULT 50000,
    PRIMARY KEY (accountId),
    CONSTRAINT CK_wallet_accounts_accountType CHECK (accountType IN ('Wallet')),
    CONSTRAINT CK_wallet_accounts_Limit CHECK (maxBalance > 0 AND maxBalance <= 1000000),
    CONSTRAINT FK_wallet_accounts_accounts FOREIGN KEY (accountId, accountType) REFERENCES accounts(accountId, accountType)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS transfers (
    transferId BIGINT NOT NULL AUTO_INCREMENT,
    referenceNo VARCHAR(20) NOT NULL,
    transferType VARCHAR(8) NOT NULL,
    sourceAccountId INT NOT NULL,
    destinationAccountId INT NOT NULL,
    amount DECIMAL(18,2) NOT NULL,
    currency CHAR(3) NOT NULL DEFAULT 'EGP',
    description VARCHAR(140) NULL,
    status VARCHAR(9) NOT NULL,
    rejectionCode VARCHAR(30) NULL,
    initiatedBy INT NOT NULL,
    reversalOfId BIGINT NULL,
    requestedAt DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    completedAt DATETIME(3) NULL,
    -- UQ_Transfer_ReversalOf (a transfer can be reversed by at most one non-rejected reversal)
    activeReversalOfId BIGINT GENERATED ALWAYS AS
        (CASE WHEN reversalOfId IS NOT NULL AND status <> 'Rejected' THEN reversalOfId END) STORED,
    PRIMARY KEY (transferId),
    CONSTRAINT UQ_transfers_referenceNo UNIQUE (referenceNo),
    UNIQUE INDEX UQ_Transfer_ReversalOf (activeReversalOfId),
    INDEX IX_Transfer_source (sourceAccountId, requestedAt),
    INDEX IX_Transfer_destination (destinationAccountId, requestedAt),
    INDEX IX_transfers_completedAt_reporting (completedAt, amount, status),
    CONSTRAINT CK_transfers_transferType CHECK (transferType IN ('Internal', 'Deposit', 'Reversal')),
    CONSTRAINT FK_transfers_sourceAccountId FOREIGN KEY (sourceAccountId) REFERENCES accounts(accountId),
    CONSTRAINT FK_transfers_destinationAccountId FOREIGN KEY (destinationAccountId) REFERENCES accounts(accountId),
    CONSTRAINT CK_transfers_currency CHECK (currency IN ('EGP')),
    CONSTRAINT CK_transfers_status CHECK (status IN ('Completed', 'Rejected', 'Reversed')),
    CONSTRAINT FK_transfers_initiatedBy FOREIGN KEY (initiatedBy) REFERENCES users(userId),
    CONSTRAINT FK_transfers_reversalOfId FOREIGN KEY (reversalOfId) REFERENCES transfers(transferId),
    CONSTRAINT CK_transfers_AmountAndAccounts CHECK (amount > 0 AND amount <= 1000000
        AND sourceAccountId <> destinationAccountId),
    CONSTRAINT CK_transfers_Completion CHECK ((status = 'Rejected' AND rejectionCode IS NOT NULL AND completedAt IS NULL)
        OR (status <> 'Rejected' AND rejectionCode IS NULL AND completedAt IS NOT NULL)),
    CONSTRAINT CK_transfers_Reversal CHECK ((transferType = 'Reversal' AND reversalOfId IS NOT NULL)
        OR (transferType <> 'Reversal' AND reversalOfId IS NULL))
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS ledger_entries (
    entryId BIGINT NOT NULL AUTO_INCREMENT,
    transferId BIGINT NOT NULL,
    accountId INT NOT NULL,
    entryType VARCHAR(6) NOT NULL,
    amount DECIMAL(18,2) NOT NULL,
    balanceAfter DECIMAL(18,2) NOT NULL,
    postedAt DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    PRIMARY KEY (transferId, entryType),
    CONSTRAINT UQ_ledger_entries_entryId UNIQUE (entryId),
    INDEX IX_Ledger_Account (accountId, postedAt, entryId),
    CONSTRAINT FK_ledger_entries_transferId FOREIGN KEY (transferId) REFERENCES transfers(transferId),
    CONSTRAINT FK_ledger_entries_accountId FOREIGN KEY (accountId) REFERENCES accounts(accountId),
    CONSTRAINT CK_ledger_entries_entryType CHECK (entryType IN ('Debit', 'Credit')),
    CONSTRAINT CK_ledger_entries_Amount CHECK (amount > 0 AND amount <= 1000000)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS idempotency_records (
    userId INT NOT NULL,
    idempotencyKey CHAR(36) CHARACTER SET ascii NOT NULL,
    operationType VARCHAR(8) NOT NULL,
    requestHash BINARY(32) NOT NULL,
    resultStatus VARCHAR(10) NOT NULL,
    resultCode VARCHAR(30) NULL,
    transferId BIGINT NULL,
    createdAt DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    expiresAt DATETIME(3) GENERATED ALWAYS AS (createdAt + INTERVAL 24 HOUR) STORED,
    PRIMARY KEY (userId, idempotencyKey),
    INDEX IX_Idempotency_Expires (expiresAt),
    CONSTRAINT FK_idempotency_records_userId FOREIGN KEY (userId) REFERENCES users(userId),
    CONSTRAINT CK_idempotency_records_operationType CHECK (operationType IN ('Internal', 'Deposit', 'Reversal')),
    CONSTRAINT CK_idempotency_records_resultStatus CHECK (resultStatus IN ('InProgress', 'Completed', 'Rejected')),
    CONSTRAINT FK_idempotency_records_transferId FOREIGN KEY (transferId) REFERENCES transfers(transferId)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS fraud_rules (
    ruleId TINYINT UNSIGNED NOT NULL AUTO_INCREMENT,
    code VARCHAR(20) NOT NULL,
    name VARCHAR(60) NOT NULL,
    description VARCHAR(300) NOT NULL,
    severity VARCHAR(6) NOT NULL,
    thresholdCount INT NULL,
    thresholdAmount DECIMAL(18,2) NULL,
    windowMinutes INT NOT NULL,
    isActive BOOLEAN NOT NULL DEFAULT TRUE,
    rowVer TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
    PRIMARY KEY (ruleId),
    CONSTRAINT UQ_fraud_rules_code UNIQUE (code),
    CONSTRAINT CK_fraud_rules_severity CHECK (severity IN ('Low', 'Medium', 'High')),
    CONSTRAINT CK_fraud_rules_Thresholds CHECK (thresholdCount BETWEEN 1 AND 100
        AND thresholdAmount BETWEEN 1 AND 1000000 AND windowMinutes BETWEEN 1 AND 10080)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS compliance_cases (
    caseId INT NOT NULL AUTO_INCREMENT,
    caseNumber VARCHAR(15) NOT NULL,
    title VARCHAR(100) NOT NULL,
    status VARCHAR(10) NOT NULL,
    priority VARCHAR(6) NOT NULL,
    assignedTo INT NULL,
    openedBy INT NOT NULL,
    openedAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    closedAt DATETIME NULL,
    resolution VARCHAR(1000) NULL,
    rowVer TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
    PRIMARY KEY (caseId),
    CONSTRAINT UQ_compliance_cases_caseNumber UNIQUE (caseNumber),
    CONSTRAINT CK_compliance_cases_status CHECK (status IN ('Open', 'InReview', 'Escalated', 'Cleared', 'Closed')),
    CONSTRAINT CK_compliance_cases_priority CHECK (priority IN ('Low', 'Medium', 'High')),
    CONSTRAINT FK_compliance_cases_assignedTo FOREIGN KEY (assignedTo) REFERENCES users(userId),
    CONSTRAINT FK_compliance_cases_openedBy FOREIGN KEY (openedBy) REFERENCES users(userId),
    CONSTRAINT CK_compliance_cases_Resolution CHECK (
        (status IN ('Cleared', 'Closed') AND closedAt IS NOT NULL AND resolution IS NOT NULL
            AND CHAR_LENGTH(TRIM(resolution)) >= 20)
        OR (status NOT IN ('Cleared', 'Closed') AND closedAt IS NULL))
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS alerts (
    alertId INT NOT NULL AUTO_INCREMENT,
    ruleId TINYINT UNSIGNED NOT NULL,
    accountId INT NOT NULL,
    caseId INT NULL,
    severity VARCHAR(6) NOT NULL,
    status VARCHAR(11) NOT NULL,
    disposition VARCHAR(13) NULL,
    summary VARCHAR(300) NOT NULL,
    windowStart DATETIME NOT NULL,
    windowEnd DATETIME NOT NULL,
    createdAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    closedAt DATETIME NULL,
    closedBy INT NULL,
    PRIMARY KEY (alertId),
    INDEX IX_Alert_Queue (status, severity, createdAt),
    CONSTRAINT FK_alerts_ruleId FOREIGN KEY (ruleId) REFERENCES fraud_rules(ruleId),
    CONSTRAINT FK_alerts_accountId FOREIGN KEY (accountId) REFERENCES accounts(accountId),
    CONSTRAINT FK_alerts_caseId FOREIGN KEY (caseId) REFERENCES compliance_cases(caseId),
    CONSTRAINT CK_alerts_severity CHECK (severity IN ('Low', 'Medium', 'High')),
    CONSTRAINT CK_alerts_status CHECK (status IN ('New', 'UnderReview', 'Closed')),
    CONSTRAINT CK_alerts_disposition CHECK (disposition IN ('FalsePositive', 'Suspicious')),
    CONSTRAINT FK_alerts_closedBy FOREIGN KEY (closedBy) REFERENCES users(userId),
    CONSTRAINT CK_alerts_Closure CHECK (
        (status = 'Closed' AND disposition IS NOT NULL AND closedAt IS NOT NULL AND closedBy IS NOT NULL)
        OR (status <> 'Closed' AND disposition IS NULL AND closedAt IS NULL AND closedBy IS NULL))
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS alert_transfers (
    alertId INT NOT NULL,
    transferId BIGINT NOT NULL,
    PRIMARY KEY (alertId, transferId),
    CONSTRAINT FK_alert_transfers_alertId FOREIGN KEY (alertId) REFERENCES alerts(alertId),
    CONSTRAINT FK_alert_transfers_transferId FOREIGN KEY (transferId) REFERENCES transfers(transferId)
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS case_notes (
    noteId INT NOT NULL AUTO_INCREMENT,
    caseId INT NOT NULL,
    writtenBy INT NULL,
    actionType VARCHAR(14) NOT NULL,
    noteText VARCHAR(1000) NOT NULL,
    createdAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (noteId),
    CONSTRAINT FK_case_notes_caseId FOREIGN KEY (caseId) REFERENCES compliance_cases(caseId),
    CONSTRAINT FK_case_notes_writtenBy FOREIGN KEY (writtenBy) REFERENCES users(userId),
    CONSTRAINT CK_case_notes_actionType CHECK (actionType IN
        ('Note', 'StatusChange', 'AlertLinked', 'Reassigned', 'AccountFrozen', 'Escalation'))
) ENGINE=InnoDB;

-- details is LONGTEXT + JSON_VALID (not the JSON type) so the text is stored exactly as written,
-- like NVARCHAR(MAX) + ISJSON in the SQL Server design.
CREATE TABLE IF NOT EXISTS audit_logs (
    auditId BIGINT NOT NULL AUTO_INCREMENT,
    performedBy INT NULL,
    actionType VARCHAR(40) NOT NULL,
    entityType VARCHAR(30) NOT NULL,
    entityId VARCHAR(30) NULL,
    outcome VARCHAR(7) NOT NULL,
    details LONGTEXT NULL,
    occurredAt DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    PRIMARY KEY (auditId),
    INDEX IX_Audit_Entity (entityType, entityId),
    INDEX IX_Audit_Time (occurredAt),
    CONSTRAINT FK_audit_logs_performedBy FOREIGN KEY (performedBy) REFERENCES users(userId),
    CONSTRAINT CK_audit_logs_outcome CHECK (outcome IN ('Success', 'Denied', 'Failed')),
    CONSTRAINT CK_audit_logs_Json CHECK (details IS NULL OR JSON_VALID(details))
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS reconciliation_runs (
    runId INT NOT NULL AUTO_INCREMENT,
    runBy INT NOT NULL,
    startedAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    finishedAt DATETIME NULL,
    status VARCHAR(10) NOT NULL,
    accountsChecked INT NOT NULL DEFAULT 0,
    transfersChecked INT NOT NULL DEFAULT 0,
    exceptionsFound INT NOT NULL DEFAULT 0,
    -- UQ_ReconciliationRun_OneRunning
    runningFlag TINYINT GENERATED ALWAYS AS (CASE WHEN status = 'Running' THEN 1 END) STORED,
    PRIMARY KEY (runId),
    UNIQUE INDEX UQ_ReconciliationRun_OneRunning (runningFlag),
    CONSTRAINT FK_reconciliation_runs_runBy FOREIGN KEY (runBy) REFERENCES users(userId),
    CONSTRAINT CK_reconciliation_runs_status CHECK (status IN ('Running', 'Pass', 'Exceptions', 'Failed')),
    CONSTRAINT CK_reconciliation_runs_Counts CHECK (accountsChecked >= 0 AND transfersChecked >= 0 AND exceptionsFound >= 0),
    CONSTRAINT CK_reconciliation_runs_Finished CHECK ((status = 'Running' AND finishedAt IS NULL)
        OR (status <> 'Running' AND finishedAt IS NOT NULL))
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS reconciliation_exceptions (
    exceptionId INT NOT NULL AUTO_INCREMENT,
    runId INT NOT NULL,
    exceptionType VARCHAR(20) NOT NULL,
    accountId INT NULL,
    transferId BIGINT NULL,
    expectedValue DECIMAL(18,2) NULL,
    actualValue DECIMAL(18,2) NULL,
    PRIMARY KEY (exceptionId),
    CONSTRAINT FK_reconciliation_exceptions_runId FOREIGN KEY (runId) REFERENCES reconciliation_runs(runId),
    CONSTRAINT CK_reconciliation_exceptions_exceptionType CHECK (exceptionType IN
        ('BalanceMismatch', 'UnbalancedTransfer', 'EntriesOnRejected', 'MissingReversal', 'GlobalImbalance', 'BalanceChainBreak')),
    CONSTRAINT FK_reconciliation_exceptions_accountId FOREIGN KEY (accountId) REFERENCES accounts(accountId),
    CONSTRAINT FK_reconciliation_exceptions_transferId FOREIGN KEY (transferId) REFERENCES transfers(transferId)
) ENGINE=InnoDB;

-- Append-only tables (trg_*_Immutable in the SQL Server design)
DROP TRIGGER IF EXISTS trg_LedgerEntry_NoUpdate;
CREATE TRIGGER trg_LedgerEntry_NoUpdate BEFORE UPDATE ON ledger_entries FOR EACH ROW
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'ledger_entries is append-only.';
DROP TRIGGER IF EXISTS trg_LedgerEntry_NoDelete;
CREATE TRIGGER trg_LedgerEntry_NoDelete BEFORE DELETE ON ledger_entries FOR EACH ROW
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'ledger_entries is append-only.';
DROP TRIGGER IF EXISTS trg_AuditLog_NoUpdate;
CREATE TRIGGER trg_AuditLog_NoUpdate BEFORE UPDATE ON audit_logs FOR EACH ROW
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'audit_logs is append-only.';
DROP TRIGGER IF EXISTS trg_AuditLog_NoDelete;
CREATE TRIGGER trg_AuditLog_NoDelete BEFORE DELETE ON audit_logs FOR EACH ROW
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'audit_logs is append-only.';
DROP TRIGGER IF EXISTS trg_CaseNote_NoUpdate;
CREATE TRIGGER trg_CaseNote_NoUpdate BEFORE UPDATE ON case_notes FOR EACH ROW
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'case_notes is append-only.';
DROP TRIGGER IF EXISTS trg_CaseNote_NoDelete;
CREATE TRIGGER trg_CaseNote_NoDelete BEFORE DELETE ON case_notes FOR EACH ROW
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'case_notes is append-only.';
