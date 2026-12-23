# Non-functional requirements: evidence summary (#41)

| NFR | Target (SRS 3.4) | How Transactra meets it | Evidence |
|---|---|---|---|
| NFR-01 Transactional integrity | 0 partial transfers | Every transfer, reversal and deposit is one transaction with `XACT_ABORT ON`. A failure injected after posting leaves no rows. | `nfr_tests.sql` NFR-01 |
| NFR-02 Ledger consistency | 0 exceptions on clean data | Stored balance = ledger sum; balances sum to zero; the latest `balanceAfter` = balance. Reconciliation (Ammar) finds the planted exception. | `nfr_tests.sql` NFR-02, `compliance_tests.sql` |
| NFR-03 Concurrency | No overspending | Both accounts locked `UPDLOCK, ROWLOCK` in id order | Two-window test (manual checklist), load test `tests/perf/load.js` (Youssef) |
| NFR-04 Idempotency | Exactly one transfer per key | `idempotency_records` primary key (user, key) and SHA-256 request hash. 100 replays → 1 transfer. A changed request → conflict. | `nfr_tests.sql` NFR-04, `transfers_tests.sql` #2–#3 |
| NFR-05 Security | No plaintext credentials, no SQL injection or CSRF | ASP.NET Identity v3 hashes; only parameterised SQL; anti-forgery on every POST (400 without the token); least-privilege `app_web` denied direct writes; lockout after 5 failures | `nfr_tests.sql` NFR-05, `tests/evidence/web_smoke_and_authorization.md` |
| NFR-06 Authorization | 100% of prohibited attempts denied | Role attributes on every controller; ownership checked inside procedures and queries | Matrix of 20 screens × 5 user classes, all prohibited cells denied; `nfr_tests.sql` NFR-06 |
| NFR-07 Privacy | Fictional data only, masking | Synthetic seed; no binary columns or uploads; `fn_MaskName` and masked account numbers | `nfr_tests.sql` NFR-07 |
| NFR-08 Auditability | One complete event per action; immutable | `usp_WriteAudit` from every procedure; JSON details enforced by `CK_audit_logs_Json`; UPDATE and DELETE blocked by trigger, even for `db_owner` | `nfr_tests.sql` NFR-08 |
| NFR-09 / NFR-10 | P95 ≤ 1 s; ≥ 90% task completion | Index experiment and load test; usability checklist (Youssef, #42) | `tests/perf/benchmark.md`, `tests/usability_checklist.md` |
| NFR-11 Maintainability | Clean build from the README in ≤ 60 min; scripts rerunnable | `build_database.sql` runs every script in order. Every procedure uses `CREATE OR ALTER`, and every seed checks before inserting. | Fresh install by a teammate (#37) |

Preparing these tests found seven bugs, listed with their fixes in `tests/nfr_checklist.md`. All seven are fixed in the submitted build.
