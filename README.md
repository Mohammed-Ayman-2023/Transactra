<div align="center">

# Transactra

**The hosted banking sandbox for teams that build, test and train.**

[**Website**](https://mohammed-ayman-2023.github.io/transactra/) · [1-minute demo](https://mohammed-ayman-2023.github.io/transactra/#demo) · [Quick start](#quick-start)

Every organization gets its own working bank, with customer onboarding, accounts, transfers, fraud alerts and compliance cases, on a ledger that the database itself keeps exact.

[![CI](https://github.com/Mohammed-Ayman-2023/Transactra/actions/workflows/ci.yml/badge.svg)](https://github.com/Mohammed-Ayman-2023/Transactra/actions/workflows/ci.yml)
![.NET 8](https://img.shields.io/badge/.NET-8.0-512BD4?logo=dotnet&logoColor=white)
![MySQL 8](https://img.shields.io/badge/MySQL-8.x-4479A1?logo=mysql&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-ready-2496ED?logo=docker&logoColor=white)
![Multi-tenant](https://img.shields.io/badge/multi--tenant-database%20per%20organization-0f7a52)

<img src="docs/images/home.png" alt="Transactra platform home page" width="100%">

</div>

---

## Contents

- [What it is](#what-it-is)
- [Features](#features)
- [Screenshots](#screenshots)
- [Quick start](#quick-start)
- [How it works](#how-it-works)
- [Deploying to production](#deploying-to-production)
- [Testing](#testing)
- [Repository layout](#repository-layout)
- [Project history](#project-history)
- [Team](#team)
- [License](#license)

## What it is

> **Status:** version 2.0, a working platform you can run with one command. It simulates money only: it is a training and testing sandbox, not a bank.

Transactra is a multi-organization web platform. A bank's training academy, a fintech team or a university signs up, gets a private workspace at `their-name.<your-domain>`, and starts using a realistic small bank straight away:

- **Customers** apply, open accounts and send money.
- **Operations officers** review applications, screen them against a watchlist and service accounts.
- **Compliance analysts** work fraud alerts into cases.
- **Administrators** watch the dashboard, reconcile the books, manage staff and reset the sandbox for the next cohort.

The money is simulated. The guarantees are not:

| Guarantee | How the database enforces it |
|---|---|
| A transfer is recorded completely or not at all | One transaction per transfer inside a stored procedure |
| Money is never created or lost | Every completed transfer posts exactly one debit and one equal credit |
| Retrying a request never pays twice | Idempotency key per user plus a SHA-256 hash of the request |
| Concurrent requests never overspend | Both accounts are row-locked in a fixed order |
| History can't be rewritten | Ledger, audit log and case notes are append-only (triggers) |
| Organizations can't see each other | Separate database **and** separate MySQL login per organization |

## Features

**For organizations**

| 👤 Customer | 🏦 Operations | 🛡️ Compliance | ⚙️ Administrator |
|---|---|---|---|
| Sign up, KYC application | Review queue, watchlist screening | Fraud alert queue | Dashboard with 30-day activity |
| Checking, savings, wallet accounts | Approve or reject, set risk and tier | Cases and notes | Users, roles and email invitations |
| Send money (review → confirm → receipt) | Open accounts, change status | Freeze case-linked accounts | Fraud rules, tiers and limits |
| History and receipts | Record deposits | Case audit history | Reports with CSV, reconciliation, audit search |

- **Practice as.** Load the training dataset (40 customers, 291 transfers, 30 alerts, 8 cases) and step into any role with one click. Every switch is audited, and you can return to your own account at any time.
- **Sandbox reset.** Wipe and rebuild the workspace, with or without training data, for the next cohort.
- **Your brand.** Organization name, brand colour and currency (EGP, USD, EUR, GBP, SAR, AED and more).
- **Accounts that behave.** Email invitations and password resets (single-use, hashed links), lockout after five failed sign-ins, rate-limited forms.

**For operators**

- **Self-service sign-up.** A new organization is provisioned in seconds: database, login, schema, optional training data and owner.
- **Operator console.** Every organization with its usage, schema version and events; suspend, reactivate, migrate, change plan, delete. An email log is included.
- **A public demo organization.** Visitors try personas without an account, and the demo rebuilds itself every 24 hours.
- **Production basics built in.** Health checks, structured JSON logs, persisted data-protection keys, forwarded-header support, strict security headers and versioned migrations applied at startup.

## Screenshots

<table>
  <tr>
    <td width="50%"><img src="docs/images/dashboard.png" alt="Administrator dashboard"><br><sub><b>Administrator dashboard</b>: bank-wide activity, onboarding and compliance</sub></td>
    <td width="50%"><img src="docs/images/practice-as.png" alt="Practice as a persona"><br><sub><b>Practice as</b>: rehearse any role from the training dataset</sub></td>
  </tr>
  <tr>
    <td><img src="docs/images/my-accounts.png" alt="My accounts"><br><sub><b>My accounts</b>: balances, limits and recent activity</sub></td>
    <td><img src="docs/images/alerts.png" alt="Alert queue"><br><sub><b>Alert queue</b>: rule-based fraud alerts, highest severity first</sub></td>
  </tr>
  <tr>
    <td><img src="docs/images/signup.png" alt="Create an organization"><br><sub><b>Sign-up</b>: a new organization in seconds</sub></td>
    <td><img src="docs/images/platform-console.png" alt="Platform console"><br><sub><b>Operator console</b>: organizations, usage and events</sub></td>
  </tr>
  <tr>
    <td><img src="docs/images/send-money.png" alt="Send money"><br><sub><b>Send money</b>: every transfer is reviewed before money moves</sub></td>
    <td><img src="docs/images/review-queue.png" alt="Review queue"><br><sub><b>Review queue</b>: KYC applications awaiting screening and a decision</sub></td>
  </tr>
</table>

## Quick start

**Docker** (MySQL 8.4 and the app):

```bash
git clone https://github.com/Mohammed-Ayman-2023/Transactra.git
cd Transactra
cp .env.example .env          # set MYSQL_ROOT_PASSWORD, TENANT_SECRET, BOOTSTRAP_ADMIN_*
docker compose up -d --build
```

| Open | To |
|---|---|
| http://localhost:8080 | Create an organization |
| http://demo.localhost:8080/Training | Try the public demo as any persona |
| http://localhost:8080/platform | Run the platform (the bootstrap operator from `.env`) |

**Without Docker**, you need MySQL 8.0.19+ and the .NET 8 SDK. See [CONTRIBUTING.md](CONTRIBUTING.md#run-it-locally).

## How it works

```mermaid
flowchart LR
    B([Browser]) -->|"acme.transactra.example"| T[Tenant resolution]
    T --> S[Site scope<br/>platform vs organization]
    S --> C["Controllers<br/>[Authorize(Roles)]"]
    C --> R[Repositories<br/>parameterised SQL]
    R -->|"login txu_7: SELECT + EXECUTE on tx_acme only"| DB[(tx_acme)]
    M[Migrator] -->|admin| P[(transactra_platform)]
    M -->|admin| DB
    DB --> SP[[Stored procedures<br/>locking · posting · fraud rules · audit]]
```

- **One database per organization.** MySQL has no row-level security, so each organization gets its own schema and its own MySQL login that can only `SELECT` and `EXECUTE` there. A bug in one request can't read another organization's data, and CI proves it.
- **Rules in the database.** Constraints, triggers and stored procedures enforce the money rules. Procedures run with their definer's rights, so the website login never needs `INSERT`, `UPDATE` or `DELETE` on money tables.
- **Versioned migrations.** `sql/mysql/tenant/V###__*.sql` are applied once per organization, and `R__*.sql` (procedures, views, reference data) whenever they change. They run at startup for every organization.

Read more in [docs/architecture.md](docs/architecture.md).

## Deploying to production

You need:
- a container host;
- MySQL 8 (managed works: Azure Database for MySQL, Amazon RDS, Google Cloud SQL);
- a wildcard DNS record, `*.transactra.example`;
- a TLS certificate covering it.

[docs/deployment.md](docs/deployment.md) walks through Docker Compose with Caddy, Azure, and every configuration setting. [docs/operations.md](docs/operations.md) covers the operator console, upgrades, backups and secret rotation.

## Testing

| Suite | What it proves |
|---|---|
| [`tests/sql/transfers_compliance_tests.sql`](tests/sql/transfers_compliance_tests.sql) | 21 checks: double entry, idempotent retry, key conflicts, limits, ownership, reversals, deposits, fraud rules, cases, reconciliation, append-only ledger |
| [`tests/platform/smoke.py`](tests/platform/smoke.py) | 22 end-to-end checks on a running deployment: health, security headers, site scoping, public demo, sign-up, owner login, cross-organization cookie rejection |
| [`tests/platform/isolation_check.py`](tests/platform/isolation_check.py) | Each organization's MySQL login can read its own data, and is denied other organizations, the platform database and direct writes |

CI ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)) builds with warnings as errors, runs all three against MySQL 8.4, re-runs the banking suite on a database provisioned by the app itself, and builds the Docker image (pushed to GHCR from `main` and tags).

## Repository layout

```text
src/Transactra.Web/     ASP.NET Core 8 MVC app
  Platform/             multi-organization layer: tenant resolution, provisioning, migrations, email, operator auth
  Controllers/ Views/   the four banking workspaces, the platform site and the operator console
  Data/                 repositories (parameterised SQL and stored-procedure calls)
sql/mysql/
  tenant/               every organization's schema (V###__ once, R__ when changed)
  training/             the optional training dataset
  platform/             the platform database
tests/                  SQL suite, smoke test, isolation check
docs/                   architecture, deployment, operations, screenshots
course/                 the original CSAI 202 course edition (SQL Server), kept for reference
Dockerfile, docker-compose.yml, .env.example
```

## Project history

Transactra began as the team project for **CSAI 202 · Introduction to Database Systems** at Zewail City of Science and Technology (Fall 2026). That version is tagged [`v1.0.0`](https://github.com/Mohammed-Ayman-2023/Transactra/releases/tag/v1.0.0), and its SRS, ERDs, SQL Server edition, reports and tests live in [`course/`](course/README.md). Version 2 turns it into a hosted, multi-organization platform; see the [changelog](CHANGELOG.md).

## Team

| | Role |
|---|---|
| **Mohammed Ayman Elboghdadi** ([@Mohammed-Ayman-2023](https://github.com/Mohammed-Ayman-2023)) | Team lead; access, transfers and ledger; platform architecture |
| **Youssef Mohamed Mahmoud** ([@YOSUFMOHAMED](https://github.com/YOSUFMOHAMED)) | Database foundation; onboarding and accounts |
| **Ammar Khaled Mostafa** ([@ammar-khater](https://github.com/ammar-khater)) | Users, compliance, reporting and oversight |

Security reports: see [SECURITY.md](SECURITY.md). Contributions: see [CONTRIBUTING.md](CONTRIBUTING.md).

## License

No open-source license has been chosen yet, so the code is © 2026 the Transactra team, all rights reserved. You're welcome to read it, run it locally and open issues; please ask before reusing it elsewhere. A license will be added once the team agrees on one.
