-- =====================================================================
-- Transactra (MySQL 8.x): least-privilege login for the website.
-- The website only reads and calls stored procedures. Procedures run with their
-- definer's rights (SQL SECURITY DEFINER), so the login never needs INSERT,
-- UPDATE or DELETE on the protected tables (accounts, transfers, ledger, audit...).
--
-- Run as root after build_database_mysql.sql, replacing the placeholder password:
--   mysql -u root -p < sql/mysql/deploy/create_app_user.sql
-- Never commit the real password; store it in user secrets or an environment variable.
-- =====================================================================
CREATE USER IF NOT EXISTS 'transactra_app'@'localhost' IDENTIFIED BY 'CHANGE_ME_BEFORE_RUNNING';
GRANT SELECT, EXECUTE ON Transactra.* TO 'transactra_app'@'localhost';
