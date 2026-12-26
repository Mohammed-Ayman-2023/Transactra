## What this changes

## Why

## How it was tested
- [ ] `dotnet build src/Transactra.Web -c Release -warnaserror`
- [ ] `tests/sql/transfers_compliance_tests.sql` ends with `Failures: 0`
- [ ] `tests/platform/smoke.py` passes against a running instance
- [ ] Schema changes are a new `sql/mysql/tenant/V###__*.sql` (never edit an applied V script)

## Screenshots (UI changes)
