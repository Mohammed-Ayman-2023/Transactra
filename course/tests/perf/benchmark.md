# Transactra performance verification

## SQL Server benchmark

The benchmark ran on SQL Server 17 LocalDB on an Intel Core i7-10850H with 12 logical processors. The isolated `Transactra_Bench` database held 100,002 transfers, 200,004 ledger entries, and 30 alerts. [The benchmark seed](bulk_seed.sql) creates two funding transfers followed by 100,000 balanced transfers. The balance, transfer posting, rejected posting, and global balance checks returned zero exceptions in 609 ms.

The table reports logical reads for the principal table or tables and elapsed time from one actual execution plan before and after the candidate indexes. [Queries](queries.sql)

| Query | Logical reads before → after | Plan elapsed before → after | Result |
|---|---|---|---|
| Q-R03 daily transfer volume | transfers 1,458 → 151 | 387 ms → 12 ms | Transfer access changed from a clustered scan to an index seek. Keep `IX_transfers_completedAt_reporting`. |
| Q-R05 alert breakdown | alerts 3 → 3 | <1 ms → <1 ms | Existing plan was retained for this alert volume. |
| Q-R17 account statement | ledger 938 → 938, transfers 550 → 550 | 42 ms → 44 ms | The candidate date index was not selected for this plan and was excluded from the deployment script. |

Actual executable plans captured from SQL Server are available for [Q-R03 before](plans/before-1.sqlplan) and [after](plans/after-1.sqlplan), [Q-R05 before](plans/before-2.sqlplan) and [after](plans/after-2.sqlplan), and [Q-R17 before](plans/before-3.sqlplan) and [after](plans/after-3.sqlplan).

[Q-R03 plan comparison](plans/compare-1.png) · [Q-R05 plan comparison](plans/compare-2.png) · [Q-R17 plan comparison](plans/compare-3.png)

## Website load

Grafana k6 1.4.2 ran ten virtual users for 20 seconds on the local ASP.NET Core development site. Personas exercised application status, My Accounts, onboarding queue, customer search, alerts, cases, dashboard and tiers. This is a loopback development measurement. Dashboard, alerts and cases still use Ammar's existing sample screens.

| Metric | Measured | Target |
|---|---|---|
| My Accounts p95 | 5.26 ms | < 1,000 ms |
| Dashboard p95 | 5.60 ms | < 3,000 ms |
| HTTP requests | 1,960 with zero failures | 0 failures |
| Checks | 1,470 passed | 100% pass |

Reproduce with `k6 run tests/perf/load.js` while the local development server is listening on port 5194. Set `TRANSACTRA_URL` to target a different local port. [Load script](load.js)
