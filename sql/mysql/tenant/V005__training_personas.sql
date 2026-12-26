-- Users created by the training dataset. Their passwords are replaced with unusable ones when the dataset
-- is loaded; administrators reach them only through usp_StartPracticeSession (audited).
CREATE TABLE IF NOT EXISTS training_personas (
    userId INT NOT NULL,
    label VARCHAR(60) NOT NULL,
    PRIMARY KEY (userId),
    CONSTRAINT FK_training_personas_user FOREIGN KEY (userId) REFERENCES users(userId)
) ENGINE=InnoDB;
