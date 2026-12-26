# Operations

## The operator console

Sign in at `https://<RootDomain>/platform`. The console lists every organization with its status, plan, user, account and transfer counts, schema version and owner. It also shows recent platform events (sign-ups, provisioning, resets, suspensions, operator sign-ins).

For each organization you can:

| Action | Effect |
|---|---|
| **Suspend / Reactivate** | Its users get a "temporarily unavailable" page (HTTP 503) until it is reactivated. Data is untouched. |
| **Apply migrations** | Runs any pending tenant migrations now (they also run at every startup). |
| **Set plan** | Records Sandbox / Team / Enterprise for your own billing and support processes. |
| **Delete permanently** | Drops the organization's database and MySQL login and removes it from the registry. Platform events about it are kept. Type the slug to confirm. |

The **Email log** shows every message the platform sent, or would have sent if SMTP isn't configured, including invitation and reset links. Treat it as sensitive.

## What organization administrators can do themselves

- **Settings:** name and brand colour (applied across their workspace).
- **Sandbox → Reset:** deletes everything in their organization and rebuilds it, optionally with the training dataset. Their own administrator account is kept.
- **Users and roles:** invite staff by email (7-day single-use link), change roles, deactivate, unlock.
- **Practice as:** sign in as a training persona (audited), then return to their own account.

## Upgrades

1. Pull or build the new image and restart the app.
2. At startup the app applies new `platform/V*.sql`, then for every organization new `tenant/V*.sql` and any changed `tenant/R__*.sql`. One failing organization is logged and skipped; the others continue.
3. Check the console's **Schema** column and the app log for `Migrating organization … failed`.

Write migrations so they are safe to run while the previous version is still serving traffic: add columns and tables first, remove them in a later release.

## Backups

Each organization is one database, so you can back them up one at a time or all together:

```bash
# everything (platform + all organizations)
mysqldump --single-transaction --routines --triggers --databases transactra_platform $(mysql -N -e "SELECT dbName FROM transactra_platform.organizations") > transactra-$(date +%F).sql
# one organization
mysqldump --single-transaction --routines --triggers tx_acme > tx_acme.sql
```

Restore an organization by recreating its database from the dump. If the organization row is missing, re-create it, then run **Apply migrations**, which also re-creates its login.

Also back up the `/keys` volume and keep `TENANT_SECRET` in your secret store.

## Rotating the tenant secret

Organization MySQL passwords are derived from `Platform:TenantSecret`. To rotate it:

1. Deploy the new secret.
2. For every organization, run **Apply migrations** (or restart the app). The migrator runs `ALTER USER … IDENTIFIED BY <new derived password>`.

Between those two steps, requests for organizations not yet migrated fail to connect. Do it in a maintenance window or restart once, because startup migrates every organization before serving traffic.

## Monitoring

- **Readiness:** `/health/ready` (MySQL reachable).
- **Logs:** structured JSON to stdout in Production (`Logging:Console:FormatterName=json`). Useful events: `Applying … to tx_…`, `Provisioning … failed`, `Migrating organization … failed`, `Public demo organization … was reset`.
- **Business signals:** per-organization counts in the console; inside an organization, the administrator dashboard and reconciliation runs.

## Running tests against a deployment

```bash
python3 tests/platform/smoke.py https://transactra.example --root-domain transactra.example   # creates a test organization
TENANT_SECRET=… python3 tests/platform/isolation_check.py --host <mysql> --admin-user <admin> --admin-password <…>
```

Delete the organizations the smoke test creates (`smoke-…`) from the console afterwards.
