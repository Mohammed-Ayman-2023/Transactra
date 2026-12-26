# Deployment

Transactra needs:
- the app: a container, or any host with the .NET 8 runtime;
- **MySQL 8.0.19+** (8.4 LTS recommended);
- a **wildcard DNS record** for organization addresses.

## 1. Quick start on one server (Docker Compose)

```bash
git clone https://github.com/Mohammed-Ayman-2023/Transactra.git && cd Transactra
cp .env.example .env     # set MYSQL_ROOT_PASSWORD, TENANT_SECRET, BOOTSTRAP_ADMIN_*
docker compose up -d --build
```

| URL | What |
|---|---|
| http://localhost:8080 | Platform site: product page, sign-up, "find your organization" |
| http://demo.localhost:8080 | Public demo organization (training personas) |
| http://localhost:8080/platform | Operator console (`BOOTSTRAP_ADMIN_EMAIL` / `BOOTSTRAP_ADMIN_PASSWORD`) |

Browsers resolve `*.localhost` to your machine, so organization subdomains work locally without DNS changes.

## 2. Production on your own domain

Say the platform runs at `transactra.example`.

1. **DNS:** an `A`/`AAAA` (or `CNAME`) record for `transactra.example` **and** a wildcard `*.transactra.example` pointing at your server or load balancer.
2. **TLS:** a certificate covering both names. Wildcard certificates need a DNS-01 challenge. With Caddy:

   ```caddyfile
   transactra.example, *.transactra.example {
       tls { dns cloudflare {env.CF_API_TOKEN} }   # any Caddy DNS provider module
       reverse_proxy app:8080
   }
   ```

   The app trusts `X-Forwarded-For/Proto/Host` from the proxy, so links in emails and redirects use `https://` and the public host.
3. **Environment** (`.env` or your platform's settings):

   ```
   ROOT_DOMAIN=transactra.example
   TENANT_SECRET=<64+ random characters, generated once, kept forever>
   BOOTSTRAP_ADMIN_EMAIL=you@yourcompany.com
   BOOTSTRAP_ADMIN_PASSWORD=<strong password, change after first sign-in>
   SMTP_HOST=smtp.yourprovider.com  SMTP_USERNAME=…  SMTP_PASSWORD=…  SMTP_FROM="Transactra <no-reply@transactra.example>"
   ```

4. **Persist two volumes:** MySQL data, and `/keys` (data-protection keys; without it every restart signs everyone out).

## 3. Managed cloud (example: Azure)

| Piece | Service |
|---|---|
| App | Azure App Service for Containers (Linux) or Azure Container Apps, image `ghcr.io/mohammed-ayman-2023/transactra` |
| Database | Azure Database for MySQL – Flexible Server, 8.0 |
| Keys | An Azure Files share mounted at `/keys` |
| Domain | App Service custom domain for `transactra.example` and `*.transactra.example` with a wildcard certificate |

Settings for a managed MySQL server:

- The admin account in `ConnectionStrings__MySqlAdmin` must be able to `CREATE DATABASE`, `CREATE USER`, `GRANT` and create routines.
- Set the server parameter **`log_bin_trust_function_creators = ON`**. Managed servers don't grant `SUPER`, and the schema creates stored functions while binary logging is on.
- Keep `require_secure_transport = ON` and use `SslMode=Required` in the connection string.
- Set `Platform__TenantUserHost` to `%` (the app connects from changing addresses) and restrict access with the server's firewall or a private endpoint.

Any other cloud works the same way: a container host, managed MySQL 8, a file share for `/keys` and wildcard DNS.

## 4. Configuration reference

All settings can be environment variables (`Section__Key`).

| Setting | Default | Meaning |
|---|---|---|
| `ConnectionStrings__MySqlAdmin` | (required) | Admin account: creates organization databases and logins, runs migrations, reads the platform database. Never used for banking screens. |
| `Platform__RootDomain` | `localhost` | Platform host. Organizations are `{slug}.{RootDomain}`. |
| `Platform__TenantSecret` | (required in Production) | Derives every organization's MySQL password. **Never change it** once organizations exist (see [operations](operations.md#rotating-the-tenant-secret)). |
| `Platform__Database` | `transactra_platform` | Platform database name. |
| `Platform__TenantUserHost` | `%` | Host part of organization logins, e.g. `10.0.%` to allow only your app network. |
| `Platform__AllowPublicSignup` | `true` | Anyone can create an organization from the platform site. Set `false` for invite-only deployments (operators then share sign-up access manually). |
| `Platform__PublicDemoOrganization` | `demo` | Slug of the public demo; empty to disable. |
| `Platform__SeedDemoOrganization` | `true` | Create the public demo (with training data) at startup if missing. |
| `Platform__DemoResetHours` | `24` | Rebuild the public demo on this schedule; `0` to disable. |
| `Platform__BootstrapAdminEmail` / `…Password` | (empty) | First operator, created once when there is none. |
| `Smtp__Host`, `Port`, `EnableSsl`, `UserName`, `Password`, `From` | (empty) | Email delivery. Without a host, emails are only written to the platform email log. |
| `DataProtection__KeysPath` | `/keys` in Docker | Where cookie-protection keys are kept. |

## 5. Health checks

- `GET /health/live`: the process is up.
- `GET /health/ready`: MySQL answers. Use this for load balancer and orchestrator readiness probes.
