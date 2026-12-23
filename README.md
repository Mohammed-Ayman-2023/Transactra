<div align="center">

# Transactra

**A simulated digital bank where the database guarantees that every balance is exact.**

Atomic transfers · Double-entry ledger · Idempotent requests · Rule-based fraud alerts · Append-only audit trail

![.NET 8](https://img.shields.io/badge/.NET-8.0-512BD4?logo=dotnet&logoColor=white)
![ASP.NET Core MVC](https://img.shields.io/badge/ASP.NET%20Core-MVC-0f7a52)
![MySQL 8](https://img.shields.io/badge/MySQL-8.x-4479A1?logo=mysql&logoColor=white)
![SQL Server](https://img.shields.io/badge/SQL%20Server-reference%20design-CC2927?logo=microsoftsqlserver&logoColor=white)
![Bootstrap 5](https://img.shields.io/badge/Bootstrap-5.3-7952B3?logo=bootstrap&logoColor=white)
![Status](https://img.shields.io/badge/status-complete-34e39a)

<img src="docs/images/home.png" alt="Transactra landing page" width="100%">

*Final project for **CSAI 202 · Introduction to Database Systems** at **Zewail City of Science and Technology** (Fall 2026).*

</div>

---

## Contents

- [Why Transactra](#why-transactra)
- [Features](#features)
- [Screenshots](#screenshots)
- [How it works](#how-it-works)
- [Database at a glance](#database-at-a-glance)
- [Getting started](#getting-started)
- [Testing](#testing)
- [Repository layout](#repository-layout)
- [Documentation](#documentation)
- [Team](#team)

---

## Why Transactra

Financial systems usually fail in a few familiar ways: a transfer is half recorded, a balance drifts away from its history, a retried request pays twice, two concurrent requests overspend an account, or nobody can say who did what.

Transactra models a small bank in order to show that **the database itself, not the user interface, prevents each of these failures**:

| Guarantee | How the database enforces it |
|---|---|
| A transfer is recorded completely or not at all | One transaction per transfer inside a stored procedure |
| Money is never created or lost | Every completed transfer posts exactly one debit and one matching credit |
| Retrying a request never pays twice | Idempotency key per user plus a SHA-256 hash of the request |
| Concurrent requests never overspend | Both accounts are row-locked in a fixed id order |
| History can't be rewritten | Ledger, audit log and case notes are append-only (enforced by triggers) |
| Every action is traceable | Each decision writes a JSON audit event with its actor, time and outcome |
| Stored balances can be proven correct | Reconciliation compares balances, ledger totals and transfer pairs |

All people, documents and balances are **synthetic**. No real money, identities or files are ever used.

---

## Features

Four roles, each with its own workspace:

| 👤 Customer | 🏦 Operations officer | 🛡️ Compliance analyst | ⚙️ Administrator |
|---|---|---|---|
| Sign up and apply (KYC) | Application review queue | Fraud alert queue | Bank-wide dashboard |
| Track and correct the application | Mock watchlist screening | Alert review and dismissal | Users and roles |
| Checking, savings and wallet accounts | Approve or reject, set risk and tier | Compliance cases and notes | Fraud rules, tiers and limits |
| Send money (review → confirm → receipt) | Open accounts, change status | Freeze case-linked accounts | Transfer reversal |
| Transfer history and receipts | Record synthetic deposits | Case-related audit history | Reconciliation, point-in-time balances |
| | Operational reports | Alert and case reports | Seven reports with charts and CSV export, audit search |

**Fraud engine:** five explainable rules (large transfer, velocity, fan-in, large amount into a new account, round amounts) run in the same transaction as the transfer and raise alerts immediately.

**Security:** salted password hashes, lockout after 5 failed logins for 15 minutes, role-based authorization on every screen, anti-forgery tokens on every form, and a least-privilege database login that can only `SELECT` and `EXECUTE`.

---

## Screenshots

<table>
  <tr>
    <td width="50%"><img src="docs/images/my-accounts.png" alt="My accounts"><br><sub><b>My accounts</b>: balances, limits and recent activity per account</sub></td>
    <td width="50%"><img src="docs/images/dashboard.png" alt="Administrator dashboard"><br><sub><b>Dashboard</b>: bank-wide activity, onboarding and compliance at a glance</sub></td>
  </tr>
  <tr>
    <td><img src="docs/images/send-money.png" alt="Send money"><br><sub><b>Send money</b>: every transfer is reviewed before money moves</sub></td>
    <td><img src="docs/images/alerts.png" alt="Alert queue"><br><sub><b>Alert queue</b>: rule-based fraud alerts, highest severity first</sub></td>
  </tr>
  <tr>
    <td><img src="docs/images/reports.png" alt="Reports"><br><sub><b>Reports</b>: seven management reports with charts and CSV export</sub></td>
    <td><img src="docs/images/review-queue.png" alt="Application review queue"><br><sub><b>Review queue</b>: KYC applications awaiting screening and a decision</sub></td>
  </tr>
  <tr>
    <td><img src="docs/images/login.png" alt="Log in"><br><sub><b>Log in</b>: lockout after five failed attempts</sub></td>
    <td><img src="docs/images/transfer-history.png" alt="Transfer history"><br><sub><b>Transfer history</b>: filter by account and date</sub></td>
  </tr>
</table>

---

## How it works

Transactra follows the **MVC** pattern, with the business rules living in the database:

```mermaid
flowchart LR
    B([Browser]) -->|request + anti-forgery token| C["Controllers<br/>[Authorize(Roles = …)]"]
    C --> R["Repositories<br/>(parameterised calls only)"]
    R -->|MySqlConnector| P[["Stored procedures<br/>validation · locking · posting · audit"]]
    P --> T[(Tables, constraints<br/>and triggers)]
    P --> F{{Fraud rules}}
    F --> T
    V[[Reporting views]] --> T
    R --> V
```

- **Model:** MySQL holds the data *and* the rules: `CHECK` constraints, foreign keys, triggers, stored procedures and views.
- **Controller:** one ASP.NET Core controller per screen group, protected by role, passing the signed-in user's id to every procedure.
- **View:** Razor views with Bootstrap 5 and Chart.js, served offline (no CDN).

Every procedure returns a result code (`OK`, `INSUFFICIENT_FUNDS`, `LIMIT_DAILY_EXCEEDED`, …), which the website turns into a friendly message.

### Anatomy of a transfer

1. Look up the idempotency key. A replay returns the original result.
2. Lock both accounts in id order (`SELECT … FOR UPDATE`).
3. Check ownership, status, funds, overdraft, single and daily limits, the wallet cap and the savings withdrawal limit.
4. Post one debit and one credit with running balances.
5. Run the fraud rules and raise any alerts.
6. Write the audit event and commit, all in **one transaction**.

---

## Database at a glance

| Object | Count |
|---|---|
| Tables (3NF, with a supertype and subtypes for accounts) | **24** |
| Stored procedures | **53** |
| Views (reporting and accounts) | **10** |
| Triggers (append-only ledger, audit and notes) | **6** |
| Functions | **5** |
| Application queries (Phase 1 catalog) | **78** |
| Functional / non-functional requirements | **30 / 11** |

**Seed data:** 51 users, 40 customers and applications, 92 KYC documents, 65 accounts, 291 transfers with 532 ledger rows, 30 alerts, 8 cases, and reconciliation history, including 19 planted fraud patterns the engine is expected to catch.

The entity-relationship diagrams are in [`docs/02_ERDs_and_Schema.pdf`](docs/02_ERDs_and_Schema.pdf) and, as an editable file, in [`docs/diagrams/transactra.drawio`](docs/diagrams/transactra.drawio).

---

## Getting started

### Prerequisites

- [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0)
- [MySQL 8.x](https://dev.mysql.com/downloads/mysql/) (tested on 8.4) and the `mysql` command-line client

### 1. Build the database

From the repository root (to start fresh, drop an existing `Transactra` database first):

```bash
mysql -u root -p < build_database_mysql.sql
```

This creates the schema, functions, triggers, views and procedures, then loads the synthetic seed data.

### 2. Create the website's database login

Edit the placeholder password in [`sql/mysql/deploy/create_app_user.sql`](sql/mysql/deploy/create_app_user.sql), then run:

```bash
mysql -u root -p < sql/mysql/deploy/create_app_user.sql
```

The login gets only `SELECT` and `EXECUTE`. All writes go through stored procedures.

### 3. Store the connection string outside the repository

```bash
dotnet user-secrets set "ConnectionStrings:TransactraMySql" \
  "Server=127.0.0.1;Port=3306;Database=Transactra;User ID=transactra_app;Password=<your password>;SslMode=Disabled;AllowPublicKeyRetrieval=True" \
  --project src/Transactra.Web
```

> `AllowPublicKeyRetrieval=True` is needed for MySQL 8's default `caching_sha2_password` authentication when SSL is off. Use it on your own machine only; in production enable SSL instead.

### 4. Run

```bash
dotnet run --project src/Transactra.Web -- --environment Development
```

Open the URL the app prints and go to **`/Dev`** to sign in instantly as a seeded persona: a customer, an operations officer, a compliance analyst or an administrator. The persona picker exists only in Development. In Production, users sign in at `/Account/Login`.

<details>
<summary><b>Original SQL Server build (course reference design)</b></summary>

The project was first designed for Microsoft SQL Server. Those scripts are kept unchanged as the reference design and the Phase 1 submission:

1. Open `build_database.sql` in SSMS with **Query → SQLCMD Mode** on, and run it (or `sqlcmd -S . -E -b -i build_database.sql`).
2. Run `tests/sql/transfers_tests.sql`, `compliance_tests.sql`, `onboarding_accounts_tests.sql` and `nfr_tests.sql`. Every line should print `PASS`.
3. Optional least-privilege login: `sql/deploy/create_web_login.sql`.

`deliverables/phase1/` contains the whole SQL Server database in one script plus all 78 queries.

</details>

---

## Testing

| Suite | What it covers |
|---|---|
| [`tests/sql/mysql/transfers_compliance_tests.sql`](tests/sql/mysql/transfers_compliance_tests.sql) | Double entry, idempotent retry, key conflicts, limits, ownership, reversal, deposits, fraud rules, cases, reconciliation, statements |
| [`tests/sql/*.sql`](tests/sql) | SQL Server suites: transfers, onboarding and accounts, compliance (34/34), NFR checks |
| [`tests/evidence/`](tests/evidence) | Authorization matrix: 20 screens × 5 user classes, 100% of prohibited attempts denied |
| [`tests/perf/`](tests/perf) | Index experiment with before/after query plans and a load test |
| [`tests/manual_test_checklist.md`](tests/manual_test_checklist.md), [`nfr_checklist.md`](tests/nfr_checklist.md), [`usability_checklist.md`](tests/usability_checklist.md) | Every screen and rule: expected vs actual |

```bash
# Writes test rows: run on a scratch build, then rebuild with build_database_mysql.sql
mysql -u root -p < tests/sql/mysql/transfers_compliance_tests.sql
```

---

## Repository layout

```
├── build_database_mysql.sql      # One-shot MySQL build (the website runs on this)
├── build_database.sql            # One-shot SQL Server build (reference design)
├── Transactra.sln
├── src/Transactra.Web/           # ASP.NET Core 8 MVC website
│   ├── Controllers/              #   one controller per screen group, role-protected
│   ├── Data/                     #   repositories that call stored procedures
│   ├── Models/  Views/           #   view models and Razor views
│   └── wwwroot/                  #   design system (css/transactra.css), charts, Bootstrap
├── sql/
│   ├── mysql/                    # MySQL port: schema, routines, views, seed, deploy
│   └── schema/ procedures/ views/ queries/ seed/ deploy/   # SQL Server reference scripts
├── tests/                        # SQL test suites, evidence, performance, checklists
├── tools/seed/                   # Synthetic transfer generator (Python)
├── docs/                         # SRS, ERDs, diagrams, reports, traceability, screenshots
└── deliverables/                 # Phase 1 package and Phase 2 final report (.docx)
```

---

## Documentation

| Document | Description |
|---|---|
| [Software Requirements Specification](docs/01_SRS.pdf) | Scope, 30 functional and 11 non-functional requirements, 26 use cases |
| [ERDs and schema](docs/02_ERDs_and_Schema.pdf) | Conceptual, logical and physical design (Revision 2, 24 tables) |
| [Final report](docs/report/FINAL_REPORT.md) | Analysis, design, implementation, testing and workload ([Word copy](deliverables/phase2/Transactra_Final_Report.docx)) |
| [Traceability matrix](docs/TRACEABILITY.md) | Every requirement → issue → SQL object → query → screen → test |
| [Module reports](docs/report) | Access and transfers, onboarding and accounts, compliance and oversight, NFR evidence |
| [Demo video](docs/report/youssef-onboarding-demo.mp4) | Onboarding walkthrough on the live database |
| [Changelog](CHANGELOG.md) | v1.0.0 release notes and where each of the 43 planned issues was delivered |
| [All documents](docs/README.md) | Full index, including design changes since the SRS |

---

## Team

| Member | Role | Main contributions |
|---|---|---|
| **Mohammed Ayman Elboghdadi** · [@Mohammed-Ayman-2023](https://github.com/Mohammed-Ayman-2023) | Team lead · access, transfers and integration | SRS, database design and ERD reports, project plan, access and transfer procedures, ledger and idempotency, transfer seed generator, NFR tests, integration, MySQL port, UI design, final report |
| **Youssef Mohamed Mahmoud** · [@YOSUFMOHAMED](https://github.com/YOSUFMOHAMED) | Foundation · onboarding and accounts | Database scripts (24 tables, security, indexes), MVC skeleton and navigation, KYC onboarding and screening, account servicing, deposits and tiers, performance and usability testing, ERD alignment |
| **Ammar Khaled Mostafa** · [@ammar-khater](https://github.com/ammar-khater) | Users, compliance, reporting and oversight | Reference seed and seed contract, user administration, fraud engine, alerts and cases, seven reports with CSV, dashboard, reconciliation, point-in-time history, audit search, compliance tests |

Developed for **CSAI 202 · Introduction to Database Systems**, Zewail City of Science and Technology, December 2026.

---

<div align="center">
<sub>Transactra is an educational simulation. All people, accounts, documents and balances are fictional, and no real money moves.</sub>
</div>
