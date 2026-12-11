# Create the development database

Run each script with SQL Server Management Studio or `sqlcmd -b -i <file>` on the same instance, in this order.

1. `schema/01_create_database.sql`
2. `schema/02_tables.sql`
3. `schema/03_security.sql`
4. `procedures/00_foundation.sql`
5. `seed/00_reference.sql` (Ammar)
6. `seed/01_access.sql` (Mohammed)
7. `seed/02_onboarding_accounts.sql`
8. `seed/03_transfers.sql` (Mohammed)
9. `seed/04_compliance_audit.sql` (Ammar)

Foundation runs preserve existing data. The Phase 1 GUI uses C# samples independently of SQL Server.
