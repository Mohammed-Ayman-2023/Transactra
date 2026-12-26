-- sql/deploy/create_web_login.sql  (Mohammed, #37 step 1)
-- Creates the least-privilege login the website uses in the demo (NFR-05, course rule:
-- all database access goes through the application's stored procedures).
-- Run once, as sysadmin, in SQLCMD mode, choosing your own password:
--   sqlcmd -S . -E -v WebPassword="<choose one>" -i sql/deploy/create_web_login.sql
-- Then set the same password in src/Transactra.Web/appsettings.Production.json (or the
-- ConnectionStrings__Transactra environment variable) and run with ASPNETCORE_ENVIRONMENT=Production.
USE master;
IF SUSER_ID('transactra_web') IS NULL
    EXEC(N'CREATE LOGIN transactra_web WITH PASSWORD = N''$(WebPassword)'', CHECK_POLICY = ON, DEFAULT_DATABASE = Transactra;');
GO
USE Transactra;
IF DATABASE_PRINCIPAL_ID('transactra_web') IS NULL CREATE USER transactra_web FOR LOGIN transactra_web;
ALTER ROLE app_web ADD MEMBER transactra_web;
GO
-- The website also reads lookup tables and views directly (read-only):
GRANT SELECT ON SCHEMA::dbo TO app_web;
-- Protected tables stay write-denied (03_security.sql): accounts, transfers, ledger_entries,
-- idempotency_records, audit_logs, case_notes. Verify with tests/sql/nfr_tests.sql (NFR-05).
PRINT 'transactra_web ready (member of app_web).';
GO
