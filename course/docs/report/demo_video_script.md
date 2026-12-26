# Demo video script (≤ 5 minutes · #26, #30, #36, #37)

Record at 1080p on a fresh database built only from `build_database.sql`. Run the website as `transactra_web` in Production mode and sign in through `/Account/Login`. All seeded users share the demo password (ask Ammar; it is not stored in the repository).
Each member records their part separately; Mohammed joins the three parts and checks the total is under 5:00.

| Time | Who | Scene | What to show and say |
|---|---|---|---|
| 0:00–0:20 | Mohammed | Title | "Transactra: a database-first banking simulation. Every financial rule is enforced inside SQL Server." Show the 24-table diagram for 3 seconds. |
| 0:20–1:50 | Youssef | Onboarding | The new applicant (user 49) submits an application. The operations officer claims it, runs screening (no match), approves it as Low risk / Tier 2, opens a checking account and records the EGP 12,000 salary deposit. |
| 1:50–3:20 | Mohammed | Transfers | Mona (user 9) → Send Money: EGP 500 to `100000000012` → Confirm (masked name) → receipt. Press Back and Confirm again: **"Already processed"**, still one transfer. Try EGP 120,000: limit rejection. Open History (running balance) and the receipt. Admin → Reverse with a reason → the original shows *Reversed*. In SSMS show `transfers_tests.sql` printing PASS. |
| 3:20–4:40 | Ammar | Compliance | The fan-in alert from the planted transfers → open a case → add a note → close it. Admin dashboard and one report with CSV export → reconciliation run → balance of an account on a past date → audit history filtered to today. |
| 4:40–5:00 | Mohammed | Close | Show the `docs/TRACEABILITY.md` table for 5 seconds: "Every requirement maps to a procedure, a screen and a test." |

**Join:** `ffmpeg -f concat -safe 0 -i parts.txt -c copy Transactra_Demo.mp4` (all parts recorded with the same settings), then save it as `deliverables/phase2/Transactra_Demo.mp4`.
