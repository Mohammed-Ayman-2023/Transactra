# Onboarding and account services

The first screen captures show the original sample-data interface. The live onboarding and accounts implementation now stores changes in SQL Server. Run `dotnet run --project src/Transactra.Web -- --environment Development` and use `/Dev` to switch personas. Switch personas in the same browser to follow a database-backed workflow.

## Customer application

A new customer enters fictional identity and document metadata on the application form. Returned applicants correct their details on the same form. The status screen shows the reference, revision, decision reason and dated history. Persona 49 starts without an application, 43 has submitted and 45 has a returned application.

[Application form](screenshots/application-form.png) · [Returned application status](screenshots/application-status.png)

## Operations review

The queue lists pending reviews oldest first and filters by status, submission date, and assignment. The detail screen shows document expiry and watchlist findings. An officer claims the review, records a disposition for an open match, and then approves, returns, or rejects the application. A confirmed match permits rejection only.

[Application queue](screenshots/queue.png) · [Application detail and screening](screenshots/detail.png) · [Decision form](screenshots/decision.png)

## Account servicing

Customers see their accounts, available balances, tier allowances, and recent transfers. Operations officers can search by name, email, telephone, or account number, then open the customer's profile. The opening form shows options for the selected account type. Status changes require confirmation and a reason.

[My accounts](screenshots/my-accounts.png) · [Customer search](screenshots/search.png) · [Customer profile](screenshots/profile.png) · [Open account](screenshots/open-account.png) · [Change status](screenshots/status.png)

## Deposits and tier configuration

Operations officers can find an active account and record a synthetic deposit. A repeated submission with the same key and request details returns the original reference. Administrators can edit transfer limits and assign a tier to an active customer. High-risk customers stay in Tier 1.

[Record deposit](screenshots/deposit.png) · [Tiers and limits](screenshots/tiers.png)

## Database verification

SQL Server LocalDB ran the schema and seed twice. Object Explorer shows the 24 application tables. The second seed run preserved 40 customers, 40 applications, 92 documents, 39 screening results and 65 accounts. The test instance was populated with temporary prerequisite rows using the fixed IDs from issues #1 and #4.

[SQL Server Object Explorer](screenshots/object-explorer.png) · [Seed row counts from sqlcmd](screenshots/seed-counts.png)
## SQL queries and runtime integration

The onboarding and account catalogs contain 12 and 10 independently selectable SQL blocks. The catalog was executed twice with SQL Server LocalDB. The revised reference and onboarding seeds create customer users 9–51 and the agreed tier groups.

[Queue Q-O04](screenshots/query-results/Q-O04.png) · [Screening Q-O08](screenshots/query-results/Q-O08.png) · [My Accounts Q-C01](screenshots/query-results/Q-C01.png)

The application and review controllers call `20_onboarding.sql` through ADO.NET. Reviews and screening are persisted and audited. The accounts and tier controllers call `30_accounts.sql` and use SQL-backed profile and activity data. A deposit locks the source and destination, writes two ledger entries, and stores the reference against the operator and idempotency key in one transaction.

The SQL integration tests passed twice for underage applicants, duplicate applications, unresolved matches, all account types, the checking limit, funded closure refusal, audit entries and a 12,000 EGP deposit replay. Browser verification covered the full application through posted deposit, account history and customer authorization. Ammar's audit screen still uses its sample implementation. The onboarding audit rows are verified in SQL and the application shows its own event timeline. Mohammed's transfer submission is still a placeholder on this local branch.

[Demo video](youssef-onboarding-demo.mp4) · [Live account balance](screenshots/youssef-live/08-balance.png) · [Live transfer history](screenshots/youssef-live/09-history.png) · [Performance measurements](../../tests/perf/benchmark.md) · [Usability checklist](../../tests/usability_checklist.md)

## Workload

| Member | Work in this section |
|---|---|
| Youssef | Database foundation and onboarding seed, MVC foundation, customer and staff onboarding, accounts, deposits, tiers, SQL query catalog, verification, performance measurements, and ERD alignment |
