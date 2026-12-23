-- =====================================================================
-- Transactra: full MySQL 8.x build (schema, routines, views, seed data).
-- Run from this folder with the mysql client as an account that can create databases and routines:
--   mysql -u root -p < build_database_mysql.sql
-- The SQL Server build (build_database.sql) is unchanged.
-- =====================================================================
SOURCE sql/mysql/00_create_database.sql
SOURCE sql/mysql/01_schema.sql
SOURCE sql/mysql/02_foundation.sql
SOURCE sql/mysql/03_views.sql
SOURCE sql/mysql/04_procedures.sql
SOURCE sql/mysql/05_compliance_reporting.sql
SOURCE sql/mysql/seed/00_reference.sql
SOURCE sql/mysql/seed/02_onboarding_accounts.sql
SOURCE sql/mysql/seed/03_transfers.sql
SOURCE sql/mysql/seed/04_compliance_audit.sql
