# Web smoke and authorization evidence (Mohammed, #41 / NFR-05, NFR-06)

**Run:** 2026-12-19, merged build. The website was compiled with `dotnet build` (0 errors, 0 warnings) and started locally.
The sandbox used for this run had no SQL Server, so pages that read data stop at the database call. The checks below do not need data: routing, sign-in, role checks, anti-forgery and error handling.
Repeat on a machine with the database for the screenshots (`python3 tests/evidence/authorization_matrix.py http://localhost:5000` in Development).

## Production mode (`ASPNETCORE_ENVIRONMENT=Production`)
| Check | Result |
|---|---|
| `/`, `/Account/Login`, `/Account/Register` open without signing in | 200 |
| Every staff and customer page without signing in | 302 → `/Account/Login?ReturnUrl=…` |
| `/Dev` persona page | 404 (hidden outside Development, #37 step 2) |
| POST `/Account/Login` without the anti-forgery token | 400 (rejected) |
| Sign-up page states the data is synthetic | "…synthetic. Do not use a real password or real personal details." |
| Unhandled errors | `UseExceptionHandler("/Home/Error")` – friendly page, no stack trace |

## Authorization matrix (Development, signed in through `/Dev` personas)
"Allowed" = the role check let the request through; "Denied" = redirected to Access denied; "Login" = redirected to sign in.

| URL | anon | cust9 | officer2 | analyst5 | admin1 |
|---|---|---|---|---|---|
| `/Application` | Login | Allowed | Denied | Denied | Denied |
| `/MyAccounts` | Login | Allowed | Denied | Denied | Denied |
| `/Transfers/Send` | Login | Allowed | Denied | Denied | Denied |
| `/Transfers/History` | Login | Allowed | Denied | Denied | Denied |
| `/Onboarding/Queue` | Login | Denied | Allowed | Allowed | Allowed |
| `/Customers/Search` | Login | Denied | Allowed | Denied | Denied |
| `/Customers/Deposit` | Login | Denied | Allowed | Denied | Denied |
| `/Tiers` | Login | Denied | Denied | Denied | Allowed |
| `/Alerts` | Login | Denied | Denied | Allowed | Allowed |
| `/Cases` | Login | Denied | Denied | Allowed | Denied |
| `/FraudRules` | Login | Denied | Denied | Denied | Allowed |
| `/Users` | Login | Denied | Denied | Denied | Allowed |
| `/Reversals` | Login | Denied | Denied | Denied | Allowed |
| `/DemoData` | Login | Denied | Denied | Denied | Allowed |
| `/Reports` | Login | Denied | Allowed | Allowed | Allowed |
| `/Reports/Dashboard` | Login | Denied | Denied | Denied | Allowed |
| `/Reconciliation` | Login | Denied | Denied | Denied | Allowed |
| `/AccountHistory` | Login | Denied | Denied | Denied | Allowed |
| `/Audit` | Login | Denied | Denied | Allowed | Allowed |
| `/Account/ChangePassword` | Login | Allowed | Allowed | Allowed | Allowed |

Personas: cust9 = Mona Hassan Shaker (Customer), officer2 = Operations officer, analyst5 = Compliance analyst, admin1 = First administrator.

Result (after aligning the onboarding queue and alert queue with the SRS: compliance and administrators read, only operations/compliance act): every prohibited combination was denied (NFR-06 target: 100%). This matches the SRS permission matrix (SRS 2.3.1) and the report access rule in Ammar's section (operations a, b, f; compliance c, d; admin all).
