# Transactra manual test checklist

| Workflow | Steps | Expected outcome |
|---|---|---|
| Youssef · Application | Sign in as Dev persona 49. Submit fictional details and a valid identity document. | Application reference and Submitted state appear. A minor is refused. |
| Youssef · Officer decision | Sign in as persona 2. Claim, screen and approve a clean application with Low risk and Tier 2. | Owner sees Approved. An open match blocks the decision until disposition. |
| Youssef · Accounts | Open checking, savings and wallet for the approved customer. Attempt a second checking account. | Valid accounts appear in My Accounts. A second checking account is refused. |
| Youssef · Deposit | Record 12,000 EGP as a salary deposit. Replay the request with the original idempotency key. Attempt a close. | One credit, one reference, two ledger postings, and a close refusal. |
| Youssef · Tier limits | Sign in as an administrator and edit a tier. Open a customer's accounts view. | The revised tier limits appear in the live view. |
| Youssef · Permissions | Sign in as a customer and try the officer queue, deposits and tier configuration. | Access is denied. |

Run the matching SQL checks with `sqlcmd -b -I -i tests/sql/onboarding_accounts_tests.sql` after deploying the schema, routines and seed on a test database.
