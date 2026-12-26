# Youssef's Transactra issues

Source snapshot from `youssef/complete-issues` at `6fdcb6c`. All 14 individual issues and shared coordination issue #1 were open on GitHub when this package was prepared.

| GitHub issue | Deliverable in this package |
| --- | --- |
| [#1 Start here: how we split and build Transactra (read first)](https://github.com/Mohammed-Ayman-2023/Transactra/issues/1) | Shared coordination issue linked for context |
| [#2 [Foundation] ASP.NET Core MVC solution skeleton, layout, role navigation, dev sign-in](https://github.com/Mohammed-Ayman-2023/Transactra/issues/2) | `Transactra.sln` and `src/Transactra.Web/` |
| [#3 [Foundation] Database scripts: create database, all 24 tables, security role, shared procedures](https://github.com/Mohammed-Ayman-2023/Transactra/issues/3) | `sql/schema/` and `sql/procedures/00_foundation.sql` |
| [#10 [P2-UI] Customer Application form and Application Status screens (FR-05, FR-06)](https://github.com/Mohammed-Ayman-2023/Transactra/issues/10) | Customer application and status in `src/Transactra.Web/` |
| [#11 [P2-UI] Operations: Application Queue, Application Detail + Screening, Decision (FR-07, FR-08, FR-09)](https://github.com/Mohammed-Ayman-2023/Transactra/issues/11) | Operations queue and review screens in `src/Transactra.Web/` |
| [#12 [P2-UI] Customer accounts: My Accounts, Customer Search/Profile, Open Account, Change Status (FR-10, FR-11, FR-12)](https://github.com/Mohammed-Ayman-2023/Transactra/issues/12) | Customer profile and account screens in `src/Transactra.Web/` |
| [#13 [P2-UI] Record Deposit and Tiers & Limits screens (FR-13, FR-14)](https://github.com/Mohammed-Ayman-2023/Transactra/issues/13) | Deposit and tier screens in `src/Transactra.Web/` |
| [#14 [P1] Seed data: customers, applications, documents, screening, accounts](https://github.com/Mohammed-Ayman-2023/Transactra/issues/14) | `sql/seed/02_onboarding_accounts.sql` |
| [#27 [P2] Onboarding logic: submit, correct, screening, decision procedures + wiring (FR-05 to FR-09)](https://github.com/Mohammed-Ayman-2023/Transactra/issues/27) | `sql/procedures/20_onboarding.sql` and the MVC wiring |
| [#28 [P2] Accounts logic: open account, change status, my accounts, customer search (FR-10 to FR-12)](https://github.com/Mohammed-Ayman-2023/Transactra/issues/28) | `sql/procedures/30_accounts.sql`, `sql/views/accounts_views.sql`, and the MVC wiring |
| [#29 [P2] Deposits and tiers logic (FR-13, FR-14)](https://github.com/Mohammed-Ayman-2023/Transactra/issues/29) | `sql/procedures/30_accounts.sql` and the deposit and tier MVC wiring |
| [#30 [P2] Tests, demo video segment and final report sections (onboarding + accounts)](https://github.com/Mohammed-Ayman-2023/Transactra/issues/30) | `tests/sql/onboarding_accounts_tests.sql`, `tests/manual_test_checklist.md`, demo, and report |
| [#39 [P1] SQL queries: onboarding + accounts (Q-O01 to Q-O12, Q-C01 to Q-C10)](https://github.com/Mohammed-Ayman-2023/Transactra/issues/39) | `sql/queries/20_onboarding_queries.sql`, `sql/queries/30_accounts_queries.sql`, and query screenshots |
| [#42 [P2] Index experiment, load test, usability and accessibility (NFR-09, NFR-10)](https://github.com/Mohammed-Ayman-2023/Transactra/issues/42) | `tests/perf/`, `sql/schema/04_indexes.sql`, and `tests/usability_checklist.md` |
| [#43 [Docs] Align the ERD report with the final 24-table design and move all documents to /docs](https://github.com/Mohammed-Ayman-2023/Transactra/issues/43) | `docs/README.md`, two PDFs, and `docs/diagrams/transactra.drawio` |

Open `Transactra.sln` for the application and `docs/report/onboarding_accounts.md` for the report, demo link, and evidence. See `sql/README.md` for the database run order. The live database walkthrough also needs Ammar's reference seed (`sql/seed/00_reference.sql`), which is on the team compliance branch.

The #42 checklist records pending peer task timing and unrecorded Lighthouse, Chrome, and Firefox results. The #43 issue includes Ammar's review of the ERD changes.

