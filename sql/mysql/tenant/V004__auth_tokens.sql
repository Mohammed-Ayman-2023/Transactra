-- Single-use links for staff invitations and password resets. Only a SHA-256 hash of the token is stored,
-- so a database leak does not reveal usable links. Written only through usp_CreateAuthToken / usp_ConsumeAuthToken.
CREATE TABLE IF NOT EXISTS auth_tokens (
    tokenId BIGINT NOT NULL AUTO_INCREMENT,
    userId INT NOT NULL,
    purpose VARCHAR(13) NOT NULL,
    tokenHash BINARY(32) NOT NULL,
    createdAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    expiresAt DATETIME NOT NULL,
    usedAt DATETIME NULL,
    PRIMARY KEY (tokenId),
    CONSTRAINT UQ_auth_tokens_hash UNIQUE (tokenHash),
    INDEX IX_auth_tokens_user (userId, purpose),
    CONSTRAINT FK_auth_tokens_user FOREIGN KEY (userId) REFERENCES users(userId),
    CONSTRAINT CK_auth_tokens_purpose CHECK (purpose IN ('Invite', 'PasswordReset')),
    CONSTRAINT CK_auth_tokens_expiry CHECK (expiresAt > createdAt)
) ENGINE=InnoDB;
