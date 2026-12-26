# Seed contract

Run `00_reference.sql`, `02_onboarding_accounts.sql`, `03_transfers.sql`, then `04_compliance_audit.sql` after the database schema and shared routines.
For isolated testing when `03_transfers.sql` is unavailable, run `tests/sql/scratch_planted_transfers.sql` instead (never run both transfer seeds against the same database).

| Table | Fixed IDs |
|---|---|
| users | 1 first admin (`admin@transactra.local`, password change required), 2–4 operations, 5–6 compliance, 7 administrator and compliance, 8 inactive former officer, 9–48 customers, 49–51 registered users without applications |
| roles | 1 Customer, 2 OperationsOfficer, 3 ComplianceAnalyst, 4 Administrator |
| customers | Customer k links to user k+8 (1–40). IDs 1–34 Active (1–10 Tier 3, 11–25 Tier 2, 26–34 Tier 1), 35–37 Pending, 38–40 Rejected. |
| kyc_applications | Application k links to customer k. IDs 35–37 are Submitted, UnderReview and Returned respectively. |
| accounts | 1 Bank Funding, 2–35 customer checking (customer ID + 1), 36+ savings and wallet |
| kyc_tiers | 1 = 5,000 / 10,000, 2 = 20,000 / 50,000, 3 = 100,000 / 250,000 EGP single / daily |
| fraud_rules | 1 LARGE_TRANSFER, 2 VELOCITY, 3 FAN_IN, 4 NEW_ACCOUNT_LARGE, 5 ROUND_AMOUNTS |

Seeded demo users share the course demo password. SQL stores its ASP.NET Core Identity hash. ID 1 is the first active watchlist entry used by the onboarding seed, and matches the demo name Hani Adel Mansour.
