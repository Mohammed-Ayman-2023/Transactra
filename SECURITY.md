# Security policy

Transactra is a banking **sandbox**: it never handles real money. It still stores people's names, email addresses and password hashes, and it promises that organizations can't see each other's data, so we take security reports seriously.

## Reporting a vulnerability

Please **don't open a public issue**. Report privately through [GitHub security advisories](https://github.com/Mohammed-Ayman-2023/Transactra/security/advisories/new), with:

- what you found and its impact (for example, reading another organization's data),
- steps to reproduce, against your own local deployment (`docker compose up`),
- the version or commit.

We aim to acknowledge reports within 3 working days and to share a fix plan within 10. Please don't test against organizations you don't own on a hosted deployment.

## Supported versions

| Version | Supported |
|---|---|
| 2.x (hosted platform) | Yes |
| 1.x (course edition, `course/`) | No: kept for reference only |

## How Transactra protects data

- **Isolation:** each organization has its own MySQL database and its own MySQL login with `SELECT` and `EXECUTE` on that database only. Checked in CI by `tests/platform/isolation_check.py`.
- **Integrity:** money rules live in stored procedures, constraints and triggers; the ledger and audit log are append-only.
- **Credentials:** salted PBKDF2 password hashes (ASP.NET Core Identity); invitation and reset links stored only as SHA-256 hashes; lockout after 5 failed sign-ins; rate-limited sign-in, sign-up and reset forms.
- **Browser:** anti-forgery tokens on every form, strict Content-Security-Policy (no inline script), `X-Frame-Options: DENY`, HSTS in production, `no-store` caching for signed-in pages, cookies bound to the organization that issued them.
