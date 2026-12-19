# Transactra manual test checklist

| Workflow | Steps | Expected outcome |
|---|---|---|
| Youssef · Application | Sign in as Dev persona 49. Submit fictional details and a valid identity document. | Application reference and Submitted state appear. A minor is refused. |
| Youssef · Officer decision | Sign in as persona 2. Claim, screen and approve a clean application with Low risk and Tier 2. | Owner sees Approved. An open match blocks the decision until disposition. |
| Youssef · Accounts | Open checking, savings and wallet for the approved customer. Attempt a second checking account. | Valid accounts appear in My Accounts. A second checking account is refused. |
| Youssef · Deposit | Record 12,000 EGP as a salary deposit. Replay the request with the original idempotency key. Attempt a close. | One credit, one reference, two ledger postings, and a close refusal. |
| Youssef · Tier limits | Sign in as an administrator and edit a tier. Open a customer's accounts view. | The revised tier limits appear in the live view. |
| Youssef · Permissions | Sign in as a customer and try the officer queue, deposits and tier configuration. | Access is denied. |
| Ammar · Staff users (#31) | Sign in as Dev persona 1 (Administrator). Create a new Administrator, verify temporary password is shown once, edit roles, try self-demotion and self-deactivation, deactivate an analyst with open cases, unlock user 20. | New admin has `mustChangePassword = 1`. Self-demotion, self-deactivation, and Customer/staff role mixing are refused. Deactivating an analyst unassigns open cases. Unlock clears failure count and lockout. |
| Ammar · Fraud rules (#32) | Open `/FraudRules` as Administrator, edit a rule threshold/active flag, evaluate planted transfers directly via `usp_EvaluateFraudRules`. | Threshold edit persists with audit entry and changes next evaluation. All 5 rules fire on matching fixtures; duplicates are suppressed. |
| Ammar · Alerts & cases (#33) | Sign in as persona 5 or 7 (ComplianceAnalyst). Open an alert, create a case (`CASE-YYYY-nnnn`), add a note, try short close resolution, freeze a linked active account, close the case. | Alert links to case as `UnderReview`. Notes are append-only (UPDATE/DELETE blocked). Short resolution (<20 chars) refused. Freezing sets account `Frozen` + `AccountFrozen` note. Closing case closes linked alerts atomically. |
| Ammar · Dashboard & reports (#34) | Open `/Reports/Dashboard` and tabs `a`–`g` as Administrator. Export CSV. Verify role visibility as Operations (`a`,`b`,`f`) and Compliance (`c`,`d`), including direct `ExportCsv` URL. | All 7 reports show live SQL view data and Chart.js charts. CSV downloads cleanly with quoted cells and formula-prefix protection. Unauthorized tabs/exports return 403. |
| Ammar · Recon, history & audit (#35) | Run reconciliation on clean data (`/Reconciliation`), verify `Pass`. Check point-in-time balance and statement on `/AccountHistory`. Filter `/Audit` as Administrator vs ComplianceAnalyst. | Clean recon returns `Pass` (0 exceptions). Historical balance matches `usp_GetBalanceAsOf`. Admin sees all audit events; ComplianceAnalyst sees only `Case` events. |

Run the matching SQL checks with:
- `sqlcmd -b -I -i tests/sql/onboarding_accounts_tests.sql` (onboarding & accounts)
- `sqlcmd -b -I -i tests/sql/compliance_tests.sql` (users, fraud engine, alerts/cases, reports, reconciliation & history; 34/34 passed on `TransactraComplianceVerify`)
