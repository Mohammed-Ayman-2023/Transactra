-- Builds the whole Transactra database in order (SQLCMD mode in SSMS: Query > SQLCMD Mode, or: sqlcmd -b -i build_database.sql)
:r sql/schema/01_create_database.sql
:r sql/schema/02_tables.sql
:r sql/schema/03_security.sql
:r sql/schema/04_indexes.sql
:r sql/procedures/00_foundation.sql
:r sql/procedures/10_users.sql
:r sql/procedures/20_onboarding.sql
:r sql/views/accounts_views.sql
:r sql/procedures/30_accounts.sql
:r sql/procedures/40_transfers.sql
:r sql/procedures/50_compliance.sql
:r sql/views/reporting_views.sql
:r sql/procedures/60_reporting.sql
:r sql/seed/00_reference.sql
:r sql/seed/02_onboarding_accounts.sql
:r sql/seed/03_transfers.sql
:r sql/seed/04_compliance_audit.sql
