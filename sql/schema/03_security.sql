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
