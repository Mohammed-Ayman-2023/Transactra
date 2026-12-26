# Contributing to Transactra

Thanks for helping. Transactra is a hosted banking sandbox: ASP.NET Core 8 MVC on top of MySQL 8, with the money rules in the database.

## Run it locally

**With Docker (recommended)**

```bash
cp .env.example .env        # change the secrets
docker compose up -d --build
```

Open http://localhost:8080 (platform), http://demo.localhost:8080 (public demo) and http://localhost:8080/platform (operator console).

**Without Docker**: MySQL 8.0.19+ and the .NET 8 SDK.

```bash
# an account that can create databases, users and routines
mysql -u root -p -e "CREATE USER 'txadmin'@'%' IDENTIFIED BY 'AdminPass1!'; GRANT ALL ON *.* TO 'txadmin'@'%' WITH GRANT OPTION;"
export ConnectionStrings__MySqlAdmin="Server=127.0.0.1;User ID=txadmin;Password=AdminPass1!;SslMode=Disabled;AllowPublicKeyRetrieval=True"
dotnet run --project src/Transactra.Web     # Development: operator@transactra.local / Operator123!
```

## Where things live

| Path | What |
|---|---|
| `src/Transactra.Web/Platform/` | Multi-organization layer: tenant resolution, provisioning, migrations, email, platform auth |
| `src/Transactra.Web/Controllers`, `Views`, `Data` | The banking workspaces (one repository per area, parameterised SQL only) |
| `sql/mysql/tenant/` | Every organization's schema: `V###__*.sql` run once, `R__*.sql` re-run when changed |
| `sql/mysql/training/` | The optional training dataset |
| `sql/mysql/platform/` | The platform database |
| `tests/sql/`, `tests/platform/` | SQL suite, end-to-end smoke test, isolation check |
| `course/` | The original CSAI 202 course edition (SQL Server), kept for reference |

## Rules of the road

- **Schema changes:** add a new `sql/mysql/tenant/V###__description.sql`. Never edit a `V` script that has shipped; the migrator applies each one once per organization.
- **Routines, views, reference data:** edit the `R__*.sql` file. It is re-applied to every organization when its checksum changes, so keep it re-runnable (`DROP … IF EXISTS` / `ON DUPLICATE KEY`).
- **Writes go through procedures.** Organization logins can only `SELECT` and `EXECUTE`. New write paths need a stored procedure that checks the actor (`fn_HasActiveRole`) and writes an audit row (`usp_WriteAudit`).
- **No inline script.** The Content-Security-Policy forbids it; add behaviour to `wwwroot/js/site.js` behind a `data-` attribute.
- **Tests:** before opening a pull request run the build with `-warnaserror`, the SQL suite and `tests/platform/smoke.py`. CI runs all of them plus the isolation check.

## Commit messages

Short imperative subject (`Add invitation expiry to the users screen`), body explaining why when it isn't obvious.
