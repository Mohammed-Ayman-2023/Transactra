---
title: "Transactra — Final Project Report"
subtitle: "CSAI 202 Introduction to Database Systems · Zewail City of Science and Technology"
author: "Mohammed Ayman Elboghdadi (202300888, team lead) · Youssef Mohamed Mahmoud (202505316) · Ammar Khaled Mostafa (202500955)"
date: "December 2026"
---

# 1. Introduction

Transactra is a database-first web application that simulates the internal account and payment system of a small bank. Customers apply for an account, hold checking, savings or wallet accounts and send simulated EGP to other Transactra accounts. Operations officers review applications and run a mock watchlist screening. Compliance analysts investigate alerts raised by explainable fraud rules. Administrators manage users, limits and rules, and review reports, reconciliation results and the audit history.

The goal of the project is to show that critical financial rules are enforced by the database itself, not by the user interface:

- A transfer is recorded completely or not at all.
- Every completed transfer posts one debit and one matching credit of the same amount.
- Retrying the same request never creates a second transfer.
- Concurrent requests never spend more money than an account is allowed to spend.
- Every important decision and financial action can be traced to an actor, a time and an outcome.

The database was designed and first built on Microsoft SQL Server (tables, constraints, triggers, stored procedures, views). The delivered website is ASP.NET Core 8 MVC in C# and runs on **MySQL 8**, using a faithful port of the same schema, procedures and sample data (`sql/mysql/`). Both database editions build from scratch and pass their test suites (Section 5). All data is synthetic.

This report combines the earlier deliverables (proposal and SRS, ERD report, schema, Phase 1 package) into the Analysis, Design and Implementation sections, followed by testing, the workload distribution and each member's role.

# 2. Analysis

## 2.1 Problem and scope

Financial systems fail in a few typical ways: partial transfers, money created or lost by inconsistent balances, duplicate payments when a request is retried, overspending under concurrency, and actions nobody can trace. Transactra models a small bank in order to demonstrate database techniques against each of these failures: transactions, constraints, locking, idempotency keys, double-entry bookkeeping, append-only audit and reconciliation.

**In scope** (30 functional requirements, FR-01–FR-30, in six areas):

| Area | Requirements | Summary |
|---|---|---|
| Access and user management | FR-01–FR-04 | Registration, login/logout with lockout, role-based access, staff administration |
| Customer onboarding (KYC) | FR-05–FR-09 | Synthetic application and document metadata, status and correction, review queue, mock watchlist screening, decisions |
| Account management | FR-10–FR-13 | Checking, savings and wallet accounts, status changes, balances, risk tiers and limits |
| Funds transfer and ledger | FR-14–FR-21 | Deposits, internal transfers, validation, atomic double-entry posting, idempotency, reversal, history and receipts |
| Fraud monitoring and compliance | FR-22–FR-25 | Configurable rules, alerts, alert review, cases |
| Audit, reporting and integrity | FR-26–FR-30 | Audit history, seven management reports, reconciliation, point-in-time balances, synthetic data generation |

**Out of scope:** real money, other banks and payment networks; real identity documents or sanctions lists; multiple currencies, fees, interest, loans and cards; business customers; mobile apps and public APIs.

## 2.2 Stakeholders and user classes

| User class | Main goals |
|---|---|
| Customer | Apply, track the application, view own accounts, send money, see history and receipts |
| Operations officer | Review applications, screen against the watchlist, decide, open accounts, record deposits, change account status |
| Compliance analyst | Review alerts, open and manage cases, freeze case-linked accounts, view case-related audit |
| Administrator | Manage users and roles, tiers, limits and fraud rules; reverse transfers; reports, reconciliation, history, demo data |

External stakeholders are the course instructor and teaching assistants (evaluators) and future maintainers. Internal stakeholders are the three team members as database developers, application developers and testers.

## 2.3 Permission matrix (SRS 2.3.1)

| Action | Customer | Operations | Compliance | Administrator |
|---|---|---|---|---|
| Submit and track own application | Yes | No | No | No |
| View accounts and transfers | Own only | Search (read) | Case-related | Yes (reporting) |
| Review queue, screening, decisions | No | Yes | Read | Read |
| Open account, record deposit | No | Yes | No | No |
| Send internal transfer | Own eligible accounts | No | No | No |
| Reverse a completed transfer | No | No | No | Yes |
| Review alerts, manage cases | No | No | Yes | Read |
| Configure tiers, limits, fraud rules; manage users | No | No | No | Yes |
| Reports | No | Operational (a, b, f) | Alerts and cases (c, d) | All |
| Edit posted ledger entries | No | No | No | No (reversal only) |

## 2.4 Target scenario

The demonstration follows one story (SRS 1.2.3):

1. Mona registers and applies. Karim (operations) screens and approves her as Low risk / Tier 2, opens a checking account and records a synthetic EGP 12,000 salary deposit.
2. Mona sends EGP 500 to Omar. Her browser re-sends the same request and Transactra returns the original result instead of a second transfer.
3. Five accounts send money to one beneficiary within an hour. The fan-in rule raises an alert, and Laila (compliance) opens a case and records the outcome.
4. An administrator reviews the dashboard, runs reconciliation and checks the audit history.

## 2.5 Non-functional requirements

| NFR | Target |
|---|---|
| NFR-01 Transactional integrity | 0 partial transfers in fault-injection tests |
| NFR-02 Ledger consistency | 0 reconciliation exceptions on clean data; every planted error detected |
| NFR-03 Concurrency safety | No overspending or inconsistent ledger under concurrent requests |
| NFR-04 Reliability and idempotency | Exactly one transfer per idempotency key under replays |
| NFR-05 Security | No plaintext credentials; no successful SQL injection or CSRF |
| NFR-06 Authorization | 100% of prohibited role and record-access attempts denied |
| NFR-07 Privacy | Only fictional data; counterparty data masked |
| NFR-08 Auditability | One complete event per audited action; audit rows immutable |
| NFR-09 Performance | P95 ≤ 1 s for core pages on the benchmark dataset |
| NFR-10 Usability and accessibility | ≥ 90% unaided task completion; Lighthouse accessibility ≥ 85 |
| NFR-11 Maintainability | Clean build from the README in ≤ 60 minutes; scripts rerunnable |

The full requirement text, the 26 use-case descriptions (UC-01–UC-26) and the conceptual class model are in `docs/01_SRS.pdf`.

# 3. Design

## 3.1 Architecture

Transactra follows the MVC pattern:

- **Model.** The database holds the data *and* the business rules: constraints, triggers, stored procedures and views. C# repositories (`Data/*Repository.cs`) call procedures through ADO.NET (`MySqlConnector` 3.0 for MySQL) using parameterised commands only.
- **Controller.** One ASP.NET Core controller per screen group. Each is protected by `[Authorize(Roles = …)]` and passes the signed-in user's id to every procedure as `@ActorUserId`.
- **View.** Razor views with Bootstrap and offline Chart.js. All forms carry an anti-forgery token.

Every procedure returns a `@ResultCode` (`OK` or a rule code such as `INSUFFICIENT_FUNDS`), which the website turns into a friendly message. The website connects as a least-privilege account: `transactra_app` on MySQL (`sql/mysql/deploy/create_app_user.sql`, `SELECT` + `EXECUTE` only) or `transactra_web` (role `app_web`) on SQL Server. It can execute procedures and read, but it cannot `INSERT`, `UPDATE` or `DELETE` directly; every change goes through a procedure. This was verified by running every screen under such an account.

![Figure 1. Layered architecture: every change passes through a stored procedure.](../diagrams/architecture.png)

## 3.2 Conceptual and logical model

The SRS conceptual model has 22 classes. The final physical schema has **24 tables**, documented in `docs/02_ERDs_and_Schema.pdf` (Revision 2) and drawn in `docs/diagrams/transactra.drawio`. Figures 2 and 3 are generated from the 40 foreign keys of the built database (sources: `docs/diagrams/*.mmd`).

| Group | Tables |
|---|---|
| Identity and access | `users`, `roles`, `user_roles` |
| Onboarding | `customers`, `kyc_tiers`, `kyc_applications`, `kyc_documents`, `watchlist_entries`, `screening_results` |
| Accounts | `accounts` (supertype), `checking_accounts`, `savings_accounts`, `wallet_accounts` (subtypes) |
| Money movement | `transfers`, `ledger_entries`, `idempotency_records` |
| Compliance | `fraud_rules`, `alerts`, `alert_transfers`, `compliance_cases`, `case_notes` |
| Oversight | `audit_logs`, `reconciliation_runs`, `reconciliation_exceptions` |

**Key relationships:**

- A user holds 1..* roles (M:N through `user_roles`) and has at most one customer profile (1:0..1, `UQ_customers_userId`).
- A customer submits applications. Each application includes 1..* documents (weak entity, composite key `(applicationId, documentType)`) and 0..* screening results.
- A customer owns 0..* accounts. An account is exactly one subtype; the subtype tables reference `(accountId, accountType)`, so a savings row can only point to a savings account.
- A transfer has one source and one destination account, and has exactly two ledger entries when posted (composite key `(transferId, entryType)`). A reversal references the transfer it reverses (`reversalOfId`, self-reference).
- An alert is raised by one rule and linked to 0..* transfers (M:N through `alert_transfers`). A case groups alerts and has 0..* notes.

![Figure 2. ER diagram: identity, onboarding and accounts.](../diagrams/erd_identity_onboarding_accounts.png)

![Figure 3. ER diagram: money movement, compliance and oversight. Links from users to the actor columns of alerts, cases, notes, audit and reconciliation are omitted for readability.](../diagrams/erd_money_compliance_oversight.png)

## 3.3 Integrity design

| Rule | Mechanism |
|---|---|
| Valid values | 56 `CHECK` constraints (statuses, account-number prefixes 10/20/30, amount ranges, phone and identity formats, lowercase email, JSON audit details) |
| References | 40 foreign keys; composite subtype keys |
| A rejected transfer has a code and no completion time; a completed one the opposite | `CK_transfers_Completion` |
| Closed accounts have zero balance; overdraft never below −5,000 | `CK_accounts_Closed`, `CK_accounts_Owner` |
| High-risk customers stay in Tier 1 | `CK_customers_Risk` |
| Ledger, audit log and case notes are append-only | `INSTEAD OF UPDATE, DELETE` triggers, effective even for `db_owner` |
| One transfer per retried request | Primary key `(userId, idempotencyKey)` plus a SHA-256 request hash |
| No lost updates under concurrency | `UPDLOCK, ROWLOCK` on both accounts in id order inside one transaction |

**Normalization.** The tables are in third normal form:

- Every non-key attribute depends on the whole key and nothing else.
- Account-type-specific attributes (overdraft limit, monthly withdrawal limit, wallet cap) live in subtype tables instead of nullable columns.
- Tier limits are stored once in `kyc_tiers` and referenced, not copied.
- The only derived values kept are `accounts.balance` and `ledger_entries.balanceAfter`. They are deliberate controlled redundancy: they make balance reads and statements fast, and reconciliation proves they match the ledger.

# 4. Implementation

## 4.1 Database scripts

`build_database.sql` runs everything in order: schema (`01`–`04`), procedures and views (`00`–`60`), then seeds (`00` → `02` → `03` → `04`). Every procedure uses `CREATE OR ALTER`, and every seed checks before inserting, so the whole build can run twice without errors (NFR-11).

| Object | SQL Server | MySQL 8 |
|---|---|---|
| Tables | 24 | 24 |
| Stored procedures | 52 | 53 |
| Functions | 2 | 5 |
| Views | 9 | 10 |
| Triggers | 3 (`INSTEAD OF`) | 6 (`BEFORE UPDATE` / `BEFORE DELETE`) |
| Application queries (Phase 1 catalog) | 78 | 78 |

The MySQL edition (`build_database_mysql.sql`, sources in `sql/mysql/`) is a direct port. MySQL has no `INSTEAD OF` triggers, so each append-only table gets one `BEFORE UPDATE` and one `BEFORE DELETE` trigger that raise an error, and small helper functions replace T-SQL built-ins.

**Sample data.** Every table is populated: 8 staff and 43 customer users, 40 customers and applications, 92 documents, 65 accounts, 291 transfers with 532 ledger rows, 30 alerts, 8 cases with 32 notes, audit events, and reconciliation runs including a planted exception. The 19 planted fraud patterns (fan-in, velocity, large and round amounts) are defined in a shared seed contract, so the compliance seed links alerts to real transfers.

## 4.2 Access, transfers and ledger (Mohammed)

The access procedures are `usp_RegisterCustomer`, `usp_RecordLoginResult` (lockout after 5 failures for 15 minutes) and `usp_ChangePassword`. The transfer procedures are:

- **`usp_TransferFunds`:** idempotency check, ordered locking, eight validation rules, rejected-or-posted outcome, one debit and one credit with running balance, audit, and the fraud rules in the same transaction.
- **`usp_ReverseTransfer`:** a new opposite transfer; the ledger is never edited.
- **`usp_GenerateDemoData`:** goes through `usp_TransferFunds`, so all rules apply.

The screens are Sign up, Log in, Change password, Send money (form → confirmation → receipt), History, Receipt, Reverse transfer and Generate demo data. Details: `docs/report/access_transfers.md`.

## 4.3 Onboarding and accounts (Youssef)

The onboarding procedures (`20_onboarding.sql`) cover submitting and correcting applications, claiming a review, screening against the watchlist, dispositions and decisions. A confirmed match permits rejection only. The account procedures (`30_accounts.sql`) cover opening accounts of each type, status changes with a reason, deposits (idempotent, double-entry), and tier configuration and assignment.

The screens are Application and Status, Review queue, Detail and screening, Decision, My accounts, Customer search and profile, Open account, Change status, Record deposit, and Tiers and limits. Youssef also built the database and MVC foundation, the performance benchmark and the usability checklist. Details: `docs/report/onboarding_accounts.md`.

## 4.4 Users, compliance, reporting and oversight (Ammar)

- **Users:** `usp_ManageUser` (create staff, set roles, activate, deactivate, unlock; the last administrator is protected).
- **Fraud and compliance:** `usp_EvaluateFraudRules` with five rules (LARGE, VELOCITY, FAN_IN, NEW_ACCOUNT_LARGE, ROUND_AMOUNTS), rule editing, alert dismissal, cases, notes and freezing a case-linked account.
- **Reporting:** seven reporting views with charts and CSV export, a dashboard, reconciliation (snapshot isolation, single-run lock), point-in-time balances, statements and audit search.

Details: `docs/report/compliance_oversight.md`.

## 4.5 User interface

The website uses one dark design system (`wwwroot/css/transactra.css`): black and deep-emerald backgrounds, mint accents, pill buttons and card-style accounts. Every form is validated twice: in the browser and on the server with data annotations and `ModelState` (63 validation rules across 18 forms), and again in the database by the procedure, whose result code the screen shows in plain words.

![Figure 4. Customer view: My accounts.](../images/my-accounts.png)

![Figure 5. Send money, with validation.](../images/send-money.png)

![Figure 6. Administrator dashboard.](../images/dashboard.png)

## 4.6 Integration

The three branches were merged into one tree. Ammar's branch already contained Youssef's work, so it was the base, and the access and transfer module was added on top. Integration points checked:

- The fraud procedure signature called by `usp_TransferFunds` (`@TransferId`, `@AlertsCreated`, `@ResultCode`).
- The shared `usp_WriteAudit` and its JSON rule.
- The seed contract (customer *k* = user *k*+8, checking account *k*+1).
- Role names, and the shared `Db`, `ScreenController` and `ResultMessages` helpers.

`docs/TRACEABILITY.md` maps every requirement to its GitHub issue, SQL objects, queries, screen and tests.

# 5. Testing and evaluation

| Suite (in `tests/sql/`) | Scope | Result |
|---|---|---|
| `onboarding_accounts_tests.sql` | Underage and duplicate applications, unresolved matches, all account types, limits, funded closure, deposit replay | All PASS |
| `compliance_tests.sql` | Seeds, users, fraud rules, alerts, cases, reports, reconciliation, history | 34 / 34 PASS |
| `transfers_tests.sql` | Double entry, retry, key conflict, limits, ownership, reversal, non-admin reversal, double reversal, reconciliation, audit JSON, lockout | 11 / 11 PASS |
| `nfr_tests.sql` | NFR-01, 02, 04, 05, 06, 07, 08 | 19 / 19 PASS |
| `mysql/transfers_compliance_tests.sql` | The same rules on MySQL: double entry, retry, insufficient funds, reversal and its permission, fraud alerts, reconciliation, append-only triggers | 21 / 21 PASS |
| Least-privilege run | Every screen signed in as `transactra_app` (`SELECT` + `EXECUTE` only) | All pages work |
| Input validation | Sign-up and Send money with invalid input | Each field error shown; nothing written |
| Website build | `dotnet build` | 0 errors, 0 warnings |
| Authorization matrix | 20 screens × 5 user classes | 100% of prohibited attempts denied |
| Anti-forgery, `/Dev` in Production | POST without token; persona page | 400; 404 |
| Performance and usability (Youssef) | Index experiment, load test, usability checklist | `tests/perf/benchmark.md`, `tests/usability_checklist.md` |
| Manual checklist | Every screen and rule, expected vs actual | `tests/manual_test_checklist.md`, `tests/nfr_checklist.md` |

Preparing the final tests found seven integration defects: audit details that were not JSON, rejection cases that broke table rules, reversal of a reversal, a reserved word in the transfer seed, a direct table update, two role mismatches with the SRS, and missing view imports. All seven were fixed before submission (`tests/nfr_checklist.md`).

**Final verification (23 December 2026).** Both editions were rebuilt from empty databases (SQL Server 2019 LocalDB with `sqlcmd -I`, MySQL 8.4.9) and every suite was run. This found and fixed six more problems:

1. A `PRINT` with a subquery at the end of the SQL Server transfer seed is a compile error, so the whole batch failed and no transfers were loaded. It now prints from variables (also fixed in the one-file Phase 1 script and its generator).
2. The same `PRINT` error in `nfr_tests.sql`, and three NFR batches whose results were lost when their `ROLLBACK` cleared a temporary table. Results are now kept in table variables.
3. Compliance test 17 depended on a fixture made by another test file; it now falls back to a seeded transfer.
4. `usp_ReverseTransfer` used a plain `ROLLBACK`, which undid a caller's open transaction. It now uses a savepoint when called inside a transaction.
5. `usp_ReverseTransfer` relied on the website to check that the actor is an administrator; the check is now also in the procedure (`FORBIDDEN`) on both editions, with a test.
6. The MySQL insufficient-funds test was informational only; it is now a real assertion (rejected, balance unchanged, no ledger rows).

# 6. Phase 1 deliverables

`deliverables/phase1/` contains:

- `Transactra_Create_and_Seed.sql`: the whole database and sample data in one script.
- `Transactra_Queries.sql`: all 78 application queries, each with sample parameters; writes are rolled back.
- `Transactra.bak`: SQL Server backup of a fresh build with all sample data (checked with `RESTORE VERIFYONLY` and a test restore).

The one-shot MySQL build is `build_database_mysql.sql` in the project root.

# 7. Workload distribution and roles

| Member | Role | Phase 1 | Phase 2 | Main deliverables |
|---|---|---|---|---|
| **Mohammed Ayman Elboghdadi** (`Mohammed-Ayman-2023`) | Team lead; access and transfers; integration | #9, #21, #38 | #5–#8, #22–#26, #37, #41 | SRS, database design and ERD reports, GitHub plan (#1–#43), access and transfer procedures, transfer seed generator, Q-A01–Q-A06 and Q-T01–Q-T12, sign-up/login/send/history/receipt/reversal/demo-data screens, transfer and NFR tests, merge, traceability matrix, final report, video editing |
| **Youssef Mohamed Mahmoud** (`YOSUFMOHAMED`) | Foundation; onboarding and accounts | #3, #14, #39 | #2, #10–#13, #27–#30, #42, #43 | Database scripts (24 tables, security, indexes), MVC skeleton and navigation, onboarding seed, onboarding and account procedures and screens, Q-O01–Q-O12 and Q-C01–Q-C10, performance and usability tests, ERD alignment |
| **Ammar Khaled Mostafa** (`ammar-khater`) | Users, compliance, reporting and oversight | #4, #20, #40 | #15–#19, #31–#36 | Reference seed and seed contract, compliance and audit seed, user administration, fraud engine, alerts and cases, seven reports with CSV, dashboard, reconciliation, point-in-time history, audit search, Q-A07–Q-A12, Q-F01–Q-F15 and Q-R01–Q-R17, compliance tests |

All three members took part in the final run-through, each recorded their own part of the demo video, and each wrote the report section for their own area.

# 8. How to run

**MySQL (the delivered website):**

1. MySQL 8: `mysql -u root -p < build_database_mysql.sql` (from the project root).
2. Optional least-privilege account: edit the password in `sql/mysql/deploy/create_app_user.sql` and run it.
3. Store the connection string as a user secret: `dotnet user-secrets set ConnectionStrings:TransactraMySql "Server=localhost;Database=Transactra;User ID=…;Password=…;AllowPublicKeyRetrieval=True" --project src/Transactra.Web`.
4. .NET 8 SDK: `dotnet run --project src/Transactra.Web`. In Development, `/Dev` switches between personas; in Production, sign in at `/Account/Login`.
5. Tests: `tests/sql/mysql/transfers_compliance_tests.sql` should end with `Failures: 0`.

**SQL Server (reference design):** run `build_database.sql` with `sqlcmd -I -i build_database.sql` (or SSMS in SQLCMD mode), or restore `deliverables/phase1/Transactra.bak`. Then run the four files in `tests/sql/`; every line should print PASS.

# 9. Limitations and future work

- Fraud rules are explainable thresholds, not machine-learning models.
- One currency (EGP), no fees or interest.
- Business customers (KYB), notifications and public APIs are possible extensions.
- Idempotency records expire after 24 hours (`expiresAt`); a cleanup job is not scheduled.
