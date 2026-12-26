# Non-functional test checklist (issue #41 · NFR-04 to NFR-08)

**How to run:** build the database (`build_database.sql`), run `tests/sql/nfr_tests.sql` in SSMS (prints PASS/FAIL per row), then do the browser rows.
**Evidence folder:** `docs/report/screenshots/nfr/` (take the screenshot named in the last column).
"Done 2026-12-19" rows were run on the merged build and their output is in `tests/evidence/web_smoke_and_authorization.md`. Write the actual result in every row that says *to run*.

## NFR-04 Reliability and idempotency
| # | Test | How | Expected | Actual | Evidence |
|---|---|---|---|---|---|
| 4.1 | Same key 100 times | `nfr_tests.sql` NFR-04 row 1 | 1 transfer, 2 ledger rows | *to run* | `nfr-04-replay.png` |
| 4.2 | Same key, different amount | `nfr_tests.sql` NFR-04 row 2 | `IDEMPOTENCY_CONFLICT`, nothing changes | *to run* | `nfr-04-conflict.png` |
| 4.3 | Double-click Confirm; refresh the result; Back + resubmit | Browser as Mona (user 9) | One transfer; second submit shows "Already processed: transfer … was completed earlier" | *to run* | `nfr-04-already-processed.png` |
| 4.4 | Basic replay and two-window concurrency | `tests/sql/transfers_tests.sql` #2, #3; manual checklist "Concurrency" | Linked from #23, not repeated | *to run* | `transfers-tests.png` |

## NFR-05 Security
| # | Test | How | Expected | Actual | Evidence |
|---|---|---|---|---|---|
| 5.1 | No plain passwords | `nfr_tests.sql` NFR-05 row 1 | Every hash is ASP.NET Identity v3 (`AQAAAA…`) | *to run* | `nfr-05-hashes.png` |
| 5.2 | SQL injection | Type `' OR 1=1 --` in login email, customer search, audit search, alert filter, history dates | No error page, no extra rows (all SQL is parameterised: `SqlParameter` everywhere, no string-built SQL) | *to run* | `nfr-05-injection.png` |
| 5.3 | Least-privilege web role | `nfr_tests.sql` NFR-05 row 2 (`EXECUTE AS` a member of `app_web`) | 10 of 10 direct writes on transfers, ledger, audit, accounts denied (error 229) | *to run* | `nfr-05-app-web.png` |
| 5.4 | Missing anti-forgery token | POST `/Account/Login` without the hidden token | 400 | **400 – Done 2026-12-19** | `tests/evidence/web_smoke_and_authorization.md` |
| 5.5 | Friendly errors | `ASPNETCORE_ENVIRONMENT=Production`, open a page with the database stopped | `/Home/Error` page, no stack trace | *to run* (handler configured in `Program.cs`) | `nfr-05-error-page.png` |
| 5.6 | Login lockout | Linked from #22 (`transfers_tests.sql` #10) | Locked at the 5th failure for 15 min | *to run* | `transfers-tests.png` |

## NFR-06 Authorization
| # | Test | How | Expected | Actual | Evidence |
|---|---|---|---|---|---|
| 6.1 | Role × screen matrix | `python3 tests/evidence/authorization_matrix.py http://localhost:5000` (Development) | Every prohibited combination → Access denied / Login | **100% denied – Done 2026-12-19** (20 screens × 5 user classes) | `tests/evidence/web_smoke_and_authorization.md` |
| 6.2 | Change ids in URLs | As Mona open `/Transfers/Receipt/<another customer's ref>`, `/Application` of another id, `/Cases/Details/<id>` as customer | Not found / Access denied, nothing changes | *to run* | `nfr-06-idor.png` |
| 6.3 | Wrong actor in a procedure | `nfr_tests.sql` NFR-06 rows | `NOT_ACCOUNT_OWNER`, no transfer, audit row with outcome `Denied` | *to run* | `nfr-06-wrong-actor.png` |

## NFR-07 Privacy
| # | Test | How | Expected | Actual | Evidence |
|---|---|---|---|---|---|
| 7.1 | No stored files | `nfr_tests.sql` NFR-07 row 1 | No `varbinary`/`image` columns; no upload controls in any view | *to run* | `nfr-07-columns.png` |
| 7.2 | Masked counterparties | Confirm, History and Receipt screens | Names like `Omar K*** F***` (first name kept), account numbers shown as `•••• 0012` | *to run* | `nfr-07-masked.png` |
| 7.3 | Synthetic data notice | Sign-up page and README | Notice shown | **Done 2026-12-19** (sign-up page text; README "Data" note) | `tests/evidence/web_smoke_and_authorization.md` |

## NFR-08 Auditability
| # | Test | How | Expected | Actual | Evidence |
|---|---|---|---|---|---|
| 8.1 | One complete audit row per action | `nfr_tests.sql` NFR-08 rows 1–2; then in the browser do each FR-26 action once and filter `/Audit` | Exactly one row with actor, time, action, entity, outcome | *to run* | `nfr-08-audit.png` |
| 8.2 | Audit log cannot be edited | `nfr_tests.sql` NFR-08 row 3 (as `db_owner`) and row 5.3 (as `app_web`) | Both fail | *to run* | `nfr-08-immutable.png` |

## Bugs found while preparing these tests (fixed in this build)
| Bug | Fix |
|---|---|
| Rejected transfers and reversals wrote plain text into `audit_logs.details`, which must be JSON (`CK_audit_logs_Json`) – every rejection and reversal would have failed | `usp_TransferFunds` / `usp_ReverseTransfer` now write JSON details |
| Rejections for an unknown recipient, the same account, someone else's account or an amount over 1,000,000 broke `transfers` table rules | Those attempts are recorded in idempotency and audit only; ownership denials are audited as `Denied` |
| A reversal could itself be reversed | Refused with `NOT_REVERSIBLE` |
| `seed/03_transfers.sql` used the reserved word `BY` as a column name | Renamed (`byUser`, `atTime`) in the generator and the seed |
| Change password updated `users` directly (blocked under `transactra_web`) | New `usp_ChangePassword` |
| Onboarding queue and alert queue were hidden from roles that the SRS gives read access | Read opened to staff / administrators; every change still limited to operations / compliance |
| Three transfer views did not compile (missing `@using`) | Fixed; build has 0 errors, 0 warnings |
