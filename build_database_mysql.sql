-- =====================================================================
-- Transactra: single-database MySQL 8.x build (schema, routines, reference data, training dataset).
-- Used for local development and the SQL test suite. The hosted platform builds one database per
-- organization from the same scripts (src/Transactra.Web/Platform/Migrator.cs).
-- Run from the repository root as an account that can create databases and routines:
--   mysql -u root -p < build_database_mysql.sql
-- =====================================================================
SOURCE sql/mysql/00_create_database.sql
USE Transactra;
SOURCE sql/mysql/tenant/V001__schema.sql
SOURCE sql/mysql/tenant/V002__funding_account.sql
SOURCE sql/mysql/tenant/V003__organization_currency.sql
SOURCE sql/mysql/tenant/V004__auth_tokens.sql
SOURCE sql/mysql/tenant/V005__training_personas.sql
SOURCE sql/mysql/tenant/R__10_foundation.sql
SOURCE sql/mysql/tenant/R__20_views.sql
SOURCE sql/mysql/tenant/R__30_procedures.sql
SOURCE sql/mysql/tenant/R__40_compliance_reporting.sql
SOURCE sql/mysql/tenant/R__50_reference_data.sql
SOURCE sql/mysql/tenant/R__60_access_tokens.sql
SOURCE sql/mysql/training/01_staff.sql
SOURCE sql/mysql/training/02_onboarding_accounts.sql
SOURCE sql/mysql/training/03_transfers.sql
SOURCE sql/mysql/training/04_compliance_audit.sql
SOURCE sql/mysql/training/05_personas.sql
