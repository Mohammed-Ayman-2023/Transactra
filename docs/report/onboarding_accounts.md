# Onboarding and account services

The Phase 1 screens use fictional records stored in the current browser session. Run `dotnet run --project src/Transactra.Web -- --environment Development` and use `/Dev` to switch personas. Switching roles in the same browser preserves sample changes. Database seeds run independently.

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
