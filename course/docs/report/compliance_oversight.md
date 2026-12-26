# Compliance and oversight

Run the .NET 8 demo from the repository root with `dotnet run --project src/Transactra.Web -- --environment Development`. Open `/Dev` and choose **First administrator** or **Compliance analyst**. After signing in, open `/Users` for administration, `/Alerts` for compliance, or `/Reports` for operations reporting. Each staff tool has links to the other tools available to that role. Demo changes persist within the browser session.

## Staff administration (#15)

Search staff and customers by name, email, role, or status. Create synthetic staff with one or more staff roles and a one-time demo password. Administrators can update staff roles, change account availability and clear lockouts. The final active administrator is protected.

[Users and roles](screenshots/compliance/users.png) · [Create staff](screenshots/compliance/create-staff.png) · [Edit roles](screenshots/compliance/edit-roles.png)

## Fraud rules and alerts (#16)

Administrators can configure the five reference rules. Compliance can filter the severity-sorted queue and review linked transfers and rule descriptions. Closing a false positive requires a reason.

[Fraud rules](screenshots/compliance/fraud-rules.png) · [Alert queue](screenshots/compliance/alerts.png) · [Alert detail](screenshots/compliance/alert-detail.png)

## Compliance cases (#17)

Compliance can open a case from an alert, review linked accounts, add timeline notes, and reassign a case. Closing or clearing requires a resolution and finalizes the linked open alerts. The assigned analyst can freeze an active linked account. The account change also appears in the onboarding and accounts demo.

[Cases](screenshots/compliance/cases.png) · [Case detail and actions](screenshots/compliance/case-detail.png)

## Dashboard and reports (#18)

The administrator dashboard summarizes the sample data and displays a 30-day transfer chart. Each report includes a table, an offline Chart.js chart and a CSV export. Operations can access a, b and f. Compliance can access c and d. Administrators can access all seven. The same role check applies to direct CSV requests.

[Dashboard](screenshots/compliance/dashboard.png) · [Daily volume](screenshots/compliance/report-a.png) · [Transfer status](screenshots/compliance/report-b.png) · [Alert activity](screenshots/compliance/report-c.png) · [Cases](screenshots/compliance/report-d.png) · [Balances](screenshots/compliance/report-e.png) · [Applications](screenshots/compliance/report-f.png) · [Latest reconciliation](screenshots/compliance/report-g.png)

## Oversight tools (#19)

Administrators can review reconciliation runs, inspect exceptions and run a demonstration check. Account history displays a point-in-time balance and a statement with running balances. Audit history supports date, actor, entity, action and outcome filters. Compliance can view case events.

[Reconciliation](screenshots/compliance/reconciliation.png) · [Exceptions](screenshots/compliance/reconciliation-exceptions.png) · [Account history](screenshots/compliance/account-history.png) · [Audit history](screenshots/compliance/audit-history.png)

## Reference and compliance seeds (#4 and #20)

The seed scripts use the fixed staff, role, tier and rule IDs from the team contract. The first active watchlist row matches the onboarding demo. The compliance seed selects qualifying transfers from the available rows, with unlinked sample alerts when no matching transfers exist. Replays preserve the seeded row counts.

[SQL Server row counts](screenshots/compliance/seed-counts.png)

## SQL verification

SQL Server LocalDB instance `(localdb)\TransactraP1Review` hosted the isolated `TransactraAmmarP1Verification` database. The schema, foundation routines, seeds and query scripts executed twice with the same resulting counts. The access and transfer prerequisites were supplied by temporary fixtures because `01_access.sql` and `03_transfers.sql` were absent. A separate seed pass before transfer insertion verified that the missing prerequisites did not create invalid transfer links. All write examples in the query scripts roll back.

| Query range | Sample results from sqlcmd |
|---|---|
| Q-A07–Q-A12 | Eight reference staff users and two active administrators |
| Q-F01–Q-F09 | 15 new, 6 under review and 9 closed alerts with 110 alert-transfer links |
| Q-F10–Q-F15 | Eight cases and 32 timeline notes |
| Q-R01–Q-R10 | 91 seeded audit events. Dashboard shows 57 transfers totaling 1,094,000.00 EGP, two applications waiting, 15 new alerts, six open cases and latest reconciliation Pass. |
| Q-R11–Q-R17 | The seeded exception shows 4,500.00 EGP expected and 4,490.00 EGP actual. The scratch ledger reports a 64,000.00 EGP end-of-day balance for 100000000002. |

The database scripts and the browser demo are exercised independently. Q-R02 uses the existing `dbo.usp_WriteAudit`. The fraud procedure stub stays compatible with the transfer team's existing calls.

## Local file inventory

- `docs/report/compliance_oversight.md`
- `docs/report/screenshots/compliance/account-history.png`
- `docs/report/screenshots/compliance/alert-detail.png`
- `docs/report/screenshots/compliance/alerts.png`
- `docs/report/screenshots/compliance/audit-history.png`
- `docs/report/screenshots/compliance/case-detail.png`
- `docs/report/screenshots/compliance/cases.png`
- `docs/report/screenshots/compliance/create-staff.png`
- `docs/report/screenshots/compliance/dashboard.png`
- `docs/report/screenshots/compliance/edit-roles.png`
- `docs/report/screenshots/compliance/fraud-rules.png`
- `docs/report/screenshots/compliance/reconciliation-exceptions.png`
- `docs/report/screenshots/compliance/reconciliation.png`
- `docs/report/screenshots/compliance/report-a.png`
- `docs/report/screenshots/compliance/report-b.png`
- `docs/report/screenshots/compliance/report-c.png`
- `docs/report/screenshots/compliance/report-d.png`
- `docs/report/screenshots/compliance/report-e.png`
- `docs/report/screenshots/compliance/report-f.png`
- `docs/report/screenshots/compliance/report-g.png`
- `docs/report/screenshots/compliance/seed-counts.png`
- `docs/report/screenshots/compliance/users.png`
- `sql/queries/10_users_queries.sql`
- `sql/queries/50_compliance_queries.sql`
- `sql/queries/60_reporting_queries.sql`
- `sql/seed/00_reference.sql`
- `sql/seed/04_compliance_audit.sql`
- `sql/seed/README.md`
- `src/Transactra.Web/Controllers/AccountHistoryController.cs`
- `src/Transactra.Web/Controllers/AlertsController.cs`
- `src/Transactra.Web/Controllers/AuditController.cs`
- `src/Transactra.Web/Controllers/CasesController.cs`
- `src/Transactra.Web/Controllers/FraudRulesController.cs`
- `src/Transactra.Web/Controllers/ReconciliationController.cs`
- `src/Transactra.Web/Controllers/ReportsController.cs`
- `src/Transactra.Web/Controllers/UsersController.cs`
- `src/Transactra.Web/Models/Compliance/AddNoteForm.cs`
- `src/Transactra.Web/Models/Compliance/AlertDetailViewModel.cs`
- `src/Transactra.Web/Models/Compliance/AlertFilter.cs`
- `src/Transactra.Web/Models/Compliance/AlertRow.cs`
- `src/Transactra.Web/Models/Compliance/CaseDetailViewModel.cs`
- `src/Transactra.Web/Models/Compliance/CaseNoteRow.cs`
- `src/Transactra.Web/Models/Compliance/CaseRow.cs`
- `src/Transactra.Web/Models/Compliance/ChangeCaseStatusForm.cs`
- `src/Transactra.Web/Models/Compliance/CloseAlertForm.cs`
- `src/Transactra.Web/Models/Compliance/CreateCaseForm.cs`
- `src/Transactra.Web/Models/Compliance/FraudRuleEditForm.cs`
- `src/Transactra.Web/Models/Compliance/FraudRuleRow.cs`
- `src/Transactra.Web/Models/Reports/AlertsByRuleRow.cs`
- `src/Transactra.Web/Models/Reports/ApplicationSummaryRow.cs`
- `src/Transactra.Web/Models/Reports/AuditFilter.cs`
- `src/Transactra.Web/Models/Reports/AuditRow.cs`
- `src/Transactra.Web/Models/Reports/BalanceAsOfForm.cs`
- `src/Transactra.Web/Models/Reports/BalanceSummaryRow.cs`
- `src/Transactra.Web/Models/Reports/CaseSummaryRow.cs`
- `src/Transactra.Web/Models/Reports/DailyVolumeRow.cs`
- `src/Transactra.Web/Models/Reports/DashboardViewModel.cs`
- `src/Transactra.Web/Models/Reports/ReconciliationExceptionRow.cs`
- `src/Transactra.Web/Models/Reports/ReconciliationRunRow.cs`
- `src/Transactra.Web/Models/Reports/ReportFilter.cs`
- `src/Transactra.Web/Models/Reports/ReportPage.cs`
- `src/Transactra.Web/Models/Reports/StatementRow.cs`
- `src/Transactra.Web/Models/Reports/StatusSummaryRow.cs`
- `src/Transactra.Web/Models/Users/CreateStaffForm.cs`
- `src/Transactra.Web/Models/Users/EditRolesForm.cs`
- `src/Transactra.Web/Models/Users/UserFilter.cs`
- `src/Transactra.Web/Models/Users/UserRow.cs`
- `src/Transactra.Web/SampleData/ComplianceSamples.Cases.cs`
- `src/Transactra.Web/SampleData/ComplianceSamples.cs`
- `src/Transactra.Web/SampleData/ReportsSamples.cs`
- `src/Transactra.Web/SampleData/ReportsSamples.Oversight.cs`
- `src/Transactra.Web/SampleData/UsersSamples.cs`
- `src/Transactra.Web/Views/AccountHistory/Index.cshtml`
- `src/Transactra.Web/Views/Alerts/Details.cshtml`
- `src/Transactra.Web/Views/Alerts/Index.cshtml`
- `src/Transactra.Web/Views/Audit/Index.cshtml`
- `src/Transactra.Web/Views/Cases/Details.cshtml`
- `src/Transactra.Web/Views/Cases/Index.cshtml`
- `src/Transactra.Web/Views/FraudRules/Index.cshtml`
- `src/Transactra.Web/Views/Reconciliation/Details.cshtml`
- `src/Transactra.Web/Views/Reconciliation/Index.cshtml`
- `src/Transactra.Web/Views/Reports/Dashboard.cshtml`
- `src/Transactra.Web/Views/Reports/Index.cshtml`
- `src/Transactra.Web/Views/Shared/_OversightNav.cshtml`
- `src/Transactra.Web/Views/Users/_StaffRoles.cshtml`
- `src/Transactra.Web/Views/Users/Create.cshtml`
- `src/Transactra.Web/Views/Users/EditRoles.cshtml`
- `src/Transactra.Web/Views/Users/Index.cshtml`
- `src/Transactra.Web/wwwroot/js/oversight-charts.js`
- `src/Transactra.Web/wwwroot/lib/chartjs/chart.umd.min.js`
- `src/Transactra.Web/wwwroot/lib/chartjs/LICENSE.md`

## Phase 2 implementation and verification summary (#31–#36, #40, #20)

All SQL procedures, reporting views, C# repositories, and MVC controller wirings are implemented and verified against an isolated LocalDB database (`TransactraComplianceVerify` on `(localdb)\TransactraP1Review`).

### Added / updated deliverables
- **Phase 1 fixes**:
  - `tests/sql/scratch_planted_transfers.sql`: Test-only fixture containing all 19 official `TRX-SEED-%` planted transfers from #1, 18 funding deposits, 20 ordinary internal transfers, 3 rejected transfers, and 1 eligible `NEW_ACCOUNT_LARGE` fixture (`TRX-SCRATCH-NEW-1`). Kept out of the default seed order.
  - `sql/seed/04_compliance_audit.sql`: Matches planted transfers by exact `referenceNo` prefixes (`TRX-SEED-FANIN-%`, `TRX-SEED-VEL-%`, `TRX-SEED-LARGE-%`, `TRX-SEED-ROUND-%`), joins discovered transfer IDs into `alert_transfers`, and preserves the replay-safe no-transfer fallback.
  - `sql/queries/10_users_queries.sql` (Q-A07–Q-A12), `sql/queries/50_compliance_queries.sql` (Q-F01–Q-F15), `sql/queries/60_reporting_queries.sql` (Q-R01–Q-R17): Every block is now independently runnable (`GO`-separated) with its own `DECLARE`s, header metadata, rolled-back write examples, masked customer names (`dbo.fn_MaskName` in Q-F07), duplicate open alert suppression (Q-F06), top 5 rejection codes (Q-R04), alerts per 100 completed internal transfers (Q-R05), and opening/entries/closing statement balances (Q-R17).
- **Phase 2 SQL & views**:
  - `sql/procedures/10_users.sql`: `dbo.usp_ManageUser` (`Create`, `SetRoles`, `Activate`, `Deactivate`, `Unlock`)
  - `sql/procedures/50_compliance.sql`: `dbo.usp_EvaluateFraudRules` (preserves stub signature & caller-owned transaction), `dbo.usp_UpdateFraudRule`, `dbo.usp_DismissAlert`, `dbo.usp_CreateCase`, `dbo.usp_UpdateCase`, `dbo.usp_AddCaseNote`, `dbo.usp_FreezeCaseAccount`
  - `sql/views/reporting_views.sql`: All 7 reporting views granted `SELECT` to `app_web`
  - `sql/procedures/60_reporting.sql`: `dbo.vw_AuditSearch`, `dbo.usp_RunReconciliation` (SNAPSHOT isolation, single-run applock), `dbo.usp_GetBalanceAsOf`, `dbo.usp_GetStatement`
- **Phase 2 C# repositories & wired controllers**:
  - `Data/UsersRepository.cs` -> `UsersController` (live `IPasswordHasher<object>` temp password shown once)
  - `Data/ComplianceRepository.cs` -> `FraudRulesController`, `AlertsController`, `CasesController`
  - `Data/ReportsRepository.cs` -> `ReportsController`, `ReconciliationController`, `AccountHistoryController`, `AuditController`
  - `Infrastructure/ResultMessages.cs`: Added user-friendly messages for new SQL result codes (shared file, additive only).

### Verified test results
- `dotnet build Transactra.sln`: **Succeeded (0 warnings, 0 errors)**.
- Identity password hash check (`PasswordHasher<object>.VerifyHashedPassword`): **Success** (plain credential omitted from repo/report).
- Seed install + replay (`00_reference.sql`, `02_onboarding_accounts.sql`, `tests/sql/scratch_planted_transfers.sql`, `04_compliance_audit.sql`, replayed `00` and `04`): **Passed** with exact counts:
  - `roles`: 4, `kyc_tiers`: 3, `fraud_rules`: 5, `watchlist_entries`: 12 (11 active, 1 inactive), staff users 1–8: 8, customer users 9–51: 43
  - `transfers`: 61 (19 official `TRX-SEED-%`), `ledger_entries`: 116
  - `alerts`: 30 (15 New, 6 UnderReview with case, 9 Closed), `alert_transfers`: 44 (**42 linked to planted `TRX-SEED-%` transfers, covering all 19 reference numbers**)
  - `compliance_cases`: 8 (2 Open, 3 InReview, 1 Escalated, 1 Cleared, 1 Closed), `case_notes`: 32, `audit_logs`: 91 (valid JSON), `reconciliation_runs`: 3 (2 Pass, 1 Exceptions), `reconciliation_exceptions`: 1
- Query catalog files (`10_users_queries.sql`, `50_compliance_queries.sql`, `60_reporting_queries.sql`): **Ran twice end-to-end with 0 errors**.
- Automated SQL test suite (`tests/sql/compliance_tests.sql`): **34 / 34 PASS, 0 FAIL**.
- ERD alignment review (#43): All 24 table names in `docs/README.md` match `sql/schema/02_tables.sql` 1-for-1. Ammar must approve #43 directly on GitHub.

### Queue order note
- `sql/queries/50_compliance_queries.sql` Q-F07 orders `a.createdAt DESC, severity, alertId DESC` (newest & most severe first, as requested in #40).
- `Data/ComplianceRepository.cs` `GetAlertsAsync` orders `severity, a.createdAt DESC, a.alertId DESC` to match the existing Alert Queue triage UI contract (#16).

### Pending human / external verification items
- **Demo video (#36)**: ~90-second screen recording of the running app (fan-in alert -> case -> note & close -> admin dashboard & reports -> reconciliation -> past-date balance) still needs to be recorded by Ammar.
- **Query screenshots (#40)**: Fresh SSMS result screenshots for `Q-A07`, `Q-F07`, `Q-R03`, and `Q-R11` can be captured by Ammar in SSMS for Phase 1 submission (#21).
- **Excel check (#34)**: Microsoft Excel desktop was not invoked directly; CSV format uses UTF-8, quoted cells, and formula-prefix neutralization (`=`, `+`, `-`, `@`).
- **Real transfer integration (#23–#24)**: Mohammed's `usp_TransferFunds` and `03_transfers.sql` are not yet on this branch; `usp_EvaluateFraudRules` preserves the exact stub signature so it integrates cleanly when merged.

### Ammar's workload row
| Member | Area | Phase 1 | Phase 2 | Status |
|---|---|---|---|---|
| Ammar Khaled Mostafa (`ammar-khater`) | Users admin, Fraud & compliance, Reporting, Reconciliation, History & Audit | #4, #20, #40 | #15–#19, #31–#35, #36 | Code & SQL verified locally (34/34 SQL tests, 0 build errors); demo video & SSMS query screenshots pending |
