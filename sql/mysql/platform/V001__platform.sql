-- =====================================================================
-- Transactra platform database: the organizations hosted on this deployment and the people who run it.
-- Each organization's banking data lives in its own database (tx_<slug>) with its own MySQL login.
-- =====================================================================
CREATE TABLE IF NOT EXISTS organizations (
    orgId INT NOT NULL AUTO_INCREMENT,
    slug VARCHAR(40) NOT NULL,
    name VARCHAR(100) NOT NULL,
    dbName VARCHAR(64) NOT NULL,
    status VARCHAR(12) NOT NULL DEFAULT 'Provisioning',
    plan VARCHAR(20) NOT NULL DEFAULT 'Sandbox',
    currency CHAR(3) NOT NULL DEFAULT 'EGP',
    accentColor CHAR(7) NOT NULL DEFAULT '#34E39A',
    ownerEmail VARCHAR(256) NOT NULL,
    customDomain VARCHAR(253) NULL,
    hasTrainingData BOOLEAN NOT NULL DEFAULT FALSE,
    schemaVersion VARCHAR(20) NULL,
    createdAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updatedAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (orgId),
    CONSTRAINT UQ_organizations_slug UNIQUE (slug),
    CONSTRAINT UQ_organizations_db UNIQUE (dbName),
    CONSTRAINT UQ_organizations_domain UNIQUE (customDomain),
    CONSTRAINT CK_organizations_slug CHECK (slug REGEXP '^[a-z0-9]([a-z0-9-]{1,38}[a-z0-9])$'),
    CONSTRAINT CK_organizations_status CHECK (status IN ('Provisioning', 'Active', 'Suspended', 'Failed')),
    CONSTRAINT CK_organizations_plan CHECK (plan IN ('Sandbox', 'Team', 'Enterprise')),
    CONSTRAINT CK_organizations_currency CHECK (currency REGEXP '^[A-Z]{3}$'),
    CONSTRAINT CK_organizations_accent CHECK (accentColor REGEXP '^#[0-9A-Fa-f]{6}$')
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS platform_admins (
    adminId INT NOT NULL AUTO_INCREMENT,
    email VARCHAR(256) NOT NULL,
    displayName VARCHAR(100) NOT NULL,
    passwordHash VARCHAR(512) NOT NULL,
    failedLoginCount TINYINT UNSIGNED NOT NULL DEFAULT 0,
    lockoutEndAt DATETIME NULL,
    lastLoginAt DATETIME NULL,
    createdAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (adminId),
    CONSTRAINT UQ_platform_admins_email UNIQUE (email)
) ENGINE=InnoDB;

-- Platform-level audit: sign-ups, provisioning, suspensions, resets, platform sign-ins.
CREATE TABLE IF NOT EXISTS platform_events (
    eventId BIGINT NOT NULL AUTO_INCREMENT,
    orgId INT NULL,
    actor VARCHAR(256) NULL,
    action VARCHAR(40) NOT NULL,
    outcome VARCHAR(7) NOT NULL DEFAULT 'Success',
    details JSON NULL,
    occurredAt DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    PRIMARY KEY (eventId),
    INDEX IX_platform_events_org (orgId, occurredAt),
    CONSTRAINT FK_platform_events_org FOREIGN KEY (orgId) REFERENCES organizations(orgId) ON DELETE SET NULL,
    CONSTRAINT CK_platform_events_outcome CHECK (outcome IN ('Success', 'Denied', 'Failed'))
) ENGINE=InnoDB;

-- Every email the platform sends (or would send, when no SMTP server is configured).
CREATE TABLE IF NOT EXISTS email_log (
    emailId BIGINT NOT NULL AUTO_INCREMENT,
    orgId INT NULL,
    recipient VARCHAR(256) NOT NULL,
    subject VARCHAR(200) NOT NULL,
    body TEXT NOT NULL,
    status VARCHAR(8) NOT NULL,
    createdAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (emailId),
    INDEX IX_email_log_time (createdAt),
    CONSTRAINT CK_email_log_status CHECK (status IN ('Sent', 'Logged', 'Failed'))
) ENGINE=InnoDB;
