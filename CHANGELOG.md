# Changelog

## v2.0.0 (December 2026): hosted multi-organization platform

Transactra is now a hosted banking sandbox that any number of organizations can sign up for.

**Platform**
- One database **and** one MySQL login per organization (`tx_<slug>`, `txu_<id>`, `SELECT` + `EXECUTE` only), derived from `Platform:TenantSecret`; organizations are resolved from the host (`<slug>.<RootDomain>` or a custom domain).
- Platform database (`transactra_platform`): organizations, operators, platform events, email log.
- Self-service organization sign-up with currency choice and optional training dataset; provisioning in seconds.
- Operator console (`/platform`): organizations with usage and schema version, suspend / reactivate, apply migrations, set plan, delete; platform events; email log.
- Versioned migrations (`sql/mysql/tenant/V###__*.sql` once, `R__*.sql` on change) applied to every organization at startup; mysql-client scripts (with `DELIMITER`) run by `Platform/SqlScript.cs`.
- Public demo organization, created at startup and rebuilt every 24 hours.

**Organizations**
- Organization settings: name and brand colour (applied across the workspace); per-organization currency.
- Sandbox reset, with or without the training dataset; the administrator is kept and signed back in.
- *Practice as*: administrators sign in as training personas (audited, with a "return to my account" banner). Seeded logins get unusable passwords.
- Email invitations for staff (7-day single-use links) replace temporary passwords; forgot-password flow (60-minute single-use links). Only SHA-256 hashes of links are stored (`auth_tokens`).

**Security and operations**
- Sign-in cookies bound to the issuing organization; platform and organization routes scoped before authentication (404 across sites).
- Strict Content-Security-Policy (all inline script removed), `X-Frame-Options: DENY`, `Permissions-Policy`, HSTS; rate limiting on sign-in, sign-up, reset and operator login.
- Health checks (`/health/live`, `/health/ready`), JSON console logs, persisted data-protection keys, forwarded headers for reverse proxies.
- Reconciliation lock is now per organization (was server-wide).
- Dockerfile, `docker-compose.yml`, `.env.example`; GitHub Actions CI (build with warnings as errors, SQL suite, end-to-end smoke test, banking suite on a provisioned organization, isolation check, Docker image to GHCR); Dependabot.

**Repository**
- Course materials (SQL Server edition, SRS, ERDs, reports, deliverables, course tests) moved to `course/`.
- New README, architecture / deployment / operations docs, CONTRIBUTING, SECURITY, CODE_OF_CONDUCT, issue and pull-request templates.
- Removed the development-only persona and examples pages and the unused sample-data previews.

## v1.0.1 (23 December 2026): final verification

*Paths in the v1.0.x entries refer to the layout before `course/` existed.*

Both database editions were rebuilt from empty databases (SQL Server 2019 LocalDB, MySQL 8.4.9) and every test suite was run. Results: SQL Server transfers 11/11, compliance 34/34, NFR 19/19, onboarding all PASS; MySQL 21/21.

**Fixed**
- SQL Server transfer seed: a `PRINT` with a subquery stopped the batch, so no transfers were loaded (also in the one-file Phase 1 script and `tools/seed/gen_transfers.py`).
- `nfr_tests.sql`: the same `PRINT` error, and NFR-04/06/08 results lost on `ROLLBACK`; results now kept in table variables.
- `compliance_tests.sql`: test 17 no longer depends on another file's fixture.
- `usp_ReverseTransfer` (SQL Server): uses a savepoint when called inside a transaction instead of rolling back the caller's work.
- `usp_ReverseTransfer` (both editions): checks in the database that the actor is an administrator (`FORBIDDEN`), with a test.
- MySQL insufficient-funds test is now a real assertion.

**Added**
- `deliverables/phase1/Transactra.bak` (SQL Server backup, verified by test restore).
- ER diagrams and architecture figure generated from the built database (`docs/diagrams/`).
- Final report updated with real results, the MySQL edition and figures; Word version rebuilt (`tools/report/md2docx.js`).

## v1.0.0 (December 2026): final release

The final, integrated version of Transactra, presented and discussed as the CSAI 202 final project. Release commit: `3de522b`.

**Highlights**
- ASP.NET Core 8 MVC website with all four role workspaces: customer, operations officer, compliance analyst and administrator.
- MySQL 8 build (`build_database_mysql.sql`, `sql/mysql/`) that the website runs on. The SQL Server scripts are kept as the reference design.
- Dark emerald design system (`src/Transactra.Web/wwwroot/css/transactra.css`) with matching charts.
- Least-privilege database login (`sql/mysql/deploy/create_app_user.sql`: `SELECT` and `EXECUTE` only).
- MySqlConnector 3.0.0 (fixes advisory GHSA-473q-m89c-ghf8).
- Tests, performance evidence, SRS, ERDs, diagrams, traceability matrix, module reports, final report and demo video.

### Issues delivered

| Issue | Delivered in |
|---|---|
| #1 Project plan and coordination | Whole release; `README.md`, `docs/TRACEABILITY.md` |
| #2 MVC skeleton, layout, navigation, dev sign-in | `Transactra.sln`, `src/Transactra.Web/` (`Program.cs`, `Views/Shared/_Layout.cshtml`, `_Nav.cshtml`, `/Dev`) |
| #3 Database scripts, 24 tables, security role | `sql/schema/01–04`, `sql/procedures/00_foundation.sql`; MySQL `sql/mysql/00–02` |
| #4 Reference seed and seed contract | `sql/seed/00_reference.sql`, `sql/seed/README.md`; MySQL `sql/mysql/seed/00_reference.sql` |
| #5 Sign up, log in, change password screens | `AccountController`, `Views/Account/` |
| #6 Send money flow | `TransfersController`, `Views/Transfers/Send`, `Confirm`, `Receipt` |
| #7 Transfer history and receipt | `Views/Transfers/History`, `Receipt` |
| #8 Reverse transfer and demo data screens | `ReversalsController`, `DemoDataController` and views |
| #9 Users, transfers and ledger seed | `sql/seed/03_transfers.sql` from `tools/seed/gen_transfers.py` (291 transfers, 532 ledger rows) |
| #10 Customer application and status | `ApplicationController`, `Views/Application/` |
| #11 Review queue, screening, decision | `OnboardingController`, `Views/Onboarding/` |
| #12 My accounts, customer search and profile, open account, change status | `MyAccountsController`, `CustomersController`, `Views/Shared/_AccountCards.cshtml` |
| #13 Record deposit, tiers and limits | `CustomersController.Deposit`, `TiersController` |
| #14 Customers, applications, documents, accounts seed | `sql/seed/02_onboarding_accounts.sql`; MySQL port |
| #15 Users and roles screens | `UsersController`, `Views/Users/` |
| #16 Fraud rules, alert queue and detail | `FraudRulesController`, `AlertsController` |
| #17 Cases list and case page | `CasesController`, `Views/Cases/` |
| #18 Dashboard and reports | `ReportsController`, `Views/Reports/`, `wwwroot/js/oversight-charts.js` |
| #19 Reconciliation, account history, audit history | `ReconciliationController`, `AccountHistoryController`, `AuditController` |
| #20 Alerts, cases, audit, reconciliation seed | `sql/seed/04_compliance_audit.sql`; MySQL port |
| #21 Phase 1 package | `deliverables/phase1/Transactra_Create_and_Seed.sql`, `Transactra_Queries.sql` |
| #22 Sign up, log in with lockout, change password logic | `usp_RegisterCustomer`, `usp_RecordLoginResult`, `usp_ChangePassword` |
| #23 `usp_TransferFunds` | `sql/procedures/40_transfers.sql`; MySQL `sql/mysql/04_procedures.sql` |
| #24 Send money, history, receipt wired to the database | `Data/TransfersRepository.cs`, `TransfersController` |
| #25 Reversal and demo data logic | `usp_ReverseTransfer`, `usp_GenerateDemoData` |
| #26 Access and transfers tests and report | `tests/sql/transfers_tests.sql`, `nfr_tests.sql`, `docs/report/access_transfers.md` |
| #27 Onboarding logic | `sql/procedures/20_onboarding.sql`, `Data/OnboardingRepository.cs` |
| #28 Accounts logic | `sql/procedures/30_accounts.sql`, `sql/views/accounts_views.sql`, `Data/AccountsRepository.cs` |
| #29 Deposits and tiers logic | `sql/procedures/30_accounts.sql` |
| #30 Onboarding and accounts tests, demo and report | `tests/sql/onboarding_accounts_tests.sql`, `docs/report/onboarding_accounts.md`, `docs/report/youssef-onboarding-demo.mp4` |
| #31 Users administration logic | `sql/procedures/10_users.sql` (`usp_ManageUser`), `Data/UsersRepository.cs` |
| #32 Fraud rules engine | `usp_EvaluateFraudRules` in `sql/procedures/50_compliance.sql` |
| #33 Alerts and cases logic | `sql/procedures/50_compliance.sql`, `Data/ComplianceRepository.cs` |
| #34 Report views, dashboard charts, CSV export | `sql/views/reporting_views.sql`, `sql/procedures/60_reporting.sql`, `Data/ReportsRepository.cs` |
| #35 Reconciliation, point-in-time history, audit search | `sql/procedures/60_reporting.sql` |
| #36 Users, compliance and oversight tests and report | `tests/sql/compliance_tests.sql` (34/34), `docs/report/compliance_oversight.md` |
| #37 Final integration, demo video, Phase 2 submission | This release; `docs/report/FINAL_REPORT.md`, `deliverables/phase2/Transactra_Final_Report.docx` |
| #38 Access and transfers queries | `sql/queries/10_access_queries.sql`, `40_transfers_queries.sql` |
| #39 Onboarding and accounts queries | `sql/queries/20_onboarding_queries.sql`, `30_accounts_queries.sql` |
| #40 Users, compliance and reporting queries | `sql/queries/10_users_queries.sql`, `50_compliance_queries.sql`, `60_reporting_queries.sql` |
| #41 Non-functional tests | `tests/sql/nfr_tests.sql`, `tests/nfr_checklist.md`, `tests/evidence/`, `docs/report/nfr.md` |
| #42 Index experiment, load test, usability | `tests/perf/`, `sql/schema/04_indexes.sql`, `tests/usability_checklist.md` |
| #43 ERD alignment and documents in `/docs` | `docs/02_ERDs_and_Schema.pdf` (Revision 2), `docs/diagrams/transactra.drawio`, `docs/README.md` |
