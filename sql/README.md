# Create the development database

Run each script with SQL Server Management Studio or `sqlcmd -b -i <file>` on the same instance, in this order.

1. `schema/01_create_database.sql`
2. `schema/02_tables.sql`
3. `schema/03_security.sql`
4. `schema/04_indexes.sql`
5. `procedures/00_foundation.sql`
6. `procedures/10_users.sql` (Ammar)
7. `procedures/20_onboarding.sql`
8. `views/accounts_views.sql`
9. `procedures/30_accounts.sql`
10. `procedures/50_compliance.sql` (Ammar)
11. `views/reporting_views.sql` (Ammar)
12. `procedures/60_reporting.sql` (Ammar)
13. `seed/00_reference.sql` (Ammar)
14. `seed/02_onboarding_accounts.sql` (includes customer users 9–51)
15. `seed/03_transfers.sql` (Mohammed, when available)
16. `seed/04_compliance_audit.sql` (Ammar)

Foundation runs preserve existing data. The onboarding, accounts, users, compliance, reporting and oversight screens use the installed procedures and views. For isolated compliance testing without `seed/03_transfers.sql`, run `tests/sql/scratch_planted_transfers.sql` instead (never run both transfer seeds against the same database).
