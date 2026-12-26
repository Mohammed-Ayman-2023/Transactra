# Architecture

Transactra is one ASP.NET Core 8 MVC application in front of one MySQL 8 server. The server hosts a **platform database** and **one database per organization**.

```mermaid
flowchart LR
    subgraph Browser
      P[transactra.example<br/>platform site & console]
      O1[acme.transactra.example]
      O2[nile.transactra.example]
    end
    P & O1 & O2 --> APP

    subgraph APP[Transactra.Web]
      TR[Tenant resolution<br/>host → organization]
      SC[Site scope<br/>platform vs organization routes]
      C[Controllers + Razor views]
      R[Repositories<br/>parameterised SQL only]
      M[Migrator / provisioner]
      TR --> SC --> C --> R
    end

    subgraph MySQL
      PDB[(transactra_platform<br/>organizations, operators,<br/>events, email log)]
      T1[(tx_acme)]
      T2[(tx_nile)]
    end

    R -- "login txu_1 (SELECT, EXECUTE on tx_acme only)" --> T1
    R -- "login txu_2 (SELECT, EXECUTE on tx_nile only)" --> T2
    M -- "admin connection" --> PDB & T1 & T2
```

## Requests

1. **Tenant resolution** (`Platform/TenantResolutionMiddleware.cs`). The host decides the site:
   - `RootDomain` (or `www.`) is the platform site;
   - `{slug}.{RootDomain}` is an organization;
   - any other host is looked up as an organization's custom domain.

   Unknown organizations get a 404 page and suspended ones a 503 page. The resolved organization is stored for the request in `TenantContext`.
2. **Site scope** (`Platform/PlatformArea.cs`). Controllers marked `[PlatformArea]` run only on the platform host; all other controllers run only on organization hosts. Anything else is a 404, *before* authentication, so an organization URL can never reach the operator console.
3. **Authentication.** There are two cookie schemes:
   - `transactra.session` for organization users. It carries the organization's slug and is rejected on any other organization (`PlatformAuth.ValidateOrganization`).
   - `transactra.platform` for operators.
4. **Data access** (`Data/Db.cs`). Every banking query opens a connection *as the current organization's own MySQL login*, to its own database. The login's password is derived from `Platform:TenantSecret` with HMAC-SHA256, so it is never stored.

## Why a database per organization

MySQL has no row-level security. With a shared schema, isolation would rest only on every query remembering a `WHERE orgId = …`. With a database and login per organization:

- isolation is enforced by MySQL's privilege system. `tests/platform/isolation_check.py` proves that each login is denied every other organization's database and the platform database;
- the banking schema, procedures and their tests are unchanged from the single-bank design, so the guarantees carry over;
- an organization can be reset, exported, backed up or deleted as one unit;
- each organization's sandbox can run in its own currency (column defaults set at provisioning).

The cost is one schema per organization. MySQL handles thousands of schemas, and migrations run per organization at startup (see below).

## The banking core (unchanged guarantees)

Each organization database holds the 24-table banking model: users and roles, KYC applications and screening, accounts with subtypes, transfers, the double-entry ledger, idempotency records, fraud rules, alerts, cases, the audit log and reconciliation. The rules live in the database:

| Guarantee | Mechanism |
|---|---|
| Atomic transfers | One transaction per transfer inside `usp_TransferFunds` |
| Balanced books | Exactly one debit and one equal credit per completed transfer |
| Exactly-once | `idempotency_records` key per user plus a SHA-256 request hash |
| No overspending | Both accounts locked `FOR UPDATE` in account-id order |
| Immutable history | Triggers block `UPDATE`/`DELETE` on the ledger, audit log and case notes |
| Provable balances | Reconciliation compares stored balances, ledger totals and transfer pairs |
| Least privilege | Organization logins have `SELECT` + `EXECUTE` only; procedures run as their definer |

## Migrations and provisioning

`Platform/Migrator.cs` applies the scripts in `sql/mysql`:

| Folder | Applied | Recorded in |
|---|---|---|
| `platform/V*.sql` | once each, to the platform database | `transactra_platform.schema_migrations` |
| `tenant/V*.sql` | once each, in order, to every organization | `tx_<slug>.schema_migrations` |
| `tenant/R__*.sql` | again whenever the file's SHA-256 changes | same |
| `training/*.sql` | only when an organization asks for training data, into an empty database | (not recorded) |

The scripts are mysql-client scripts, `DELIMITER` included. `Platform/SqlScript.cs` splits them the way the client does. The same files build the single-database development copy through `build_database_mysql.sql`.

**Provisioning an organization** (sign-up, or an operator creating one):

1. Insert the organization (`Provisioning`).
2. `CREATE DATABASE tx_<slug>`, then `CREATE USER txu_<id>` and `GRANT SELECT, EXECUTE ON tx_<slug>.*`.
3. Apply the tenant migrations and set the currency defaults.
4. Optionally load the training dataset. Every seeded password is then replaced with an unusable hash; trainers reach the personas through the audited **Practice as** screen.
5. Create the owner as Administrator, then mark the organization `Active`.

At startup the app waits for MySQL, migrates the platform database, creates the first operator (`BootstrapAdmin*`), migrates every organization and creates the public demo organization if configured.

## Background work

- `DemoResetService` rebuilds the public demo organization every `Platform:DemoResetHours` (24 by default).

## Security headers and limits

- **Response headers:** strict CSP (`script-src 'self'`, no inline script anywhere), `X-Frame-Options: DENY`, `nosniff`, a restrictive `Permissions-Policy`, HSTS outside Development, and `Cache-Control: no-store` for signed-in pages.
- **Rate limiting:** sign-in, sign-up, password reset and the platform login are limited to 10 per minute per client address.
- **Data protection keys** persist to `DataProtection:KeysPath` (a volume in Docker), so restarts and multiple instances keep sessions valid.
