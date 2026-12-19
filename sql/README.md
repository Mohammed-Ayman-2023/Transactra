# Create the development database

Run each script with SQL Server Management Studio or `sqlcmd -b -i <file>` on the same instance, in this order.

1. `schema/01_create_database.sql`
2. `schema/02_tables.sql`
3. `schema/03_security.sql`
4. `schema/04_indexes.sql`
5. `procedures/00_foundation.sql`
6. `procedures/20_onboarding.sql`
7. `views/accounts_views.sql`
8. `procedures/30_accounts.sql`
9. `seed/00_reference.sql` (Ammar)
10. `seed/02_onboarding_accounts.sql` (includes customer users 9–51)
11. `seed/03_transfers.sql` (Mohammed, when available)
12. `seed/04_compliance_audit.sql` (Ammar)

Foundation runs preserve existing data. The onboarding and accounts screens use the installed procedures and views.
