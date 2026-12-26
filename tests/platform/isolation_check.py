#!/usr/bin/env python3
"""
Database-level isolation check (uses the mysql command-line client).

For every pair of active organizations A and B, connects as A's own MySQL login and verifies that it
  * can read its own database,
  * cannot read B's database,
  * cannot read the platform database,
  * cannot write to protected tables directly (all writes go through stored procedures).

    TENANT_SECRET=... python3 tests/platform/isolation_check.py --host 127.0.0.1 --admin-user root --admin-password ...

The organization passwords are derived from TENANT_SECRET exactly as src/Transactra.Web/Platform/PlatformDb.cs does.
"""
import argparse
import base64
import hashlib
import hmac
import os
import subprocess
import sys


def run(args, user, password, sql, database=None, stdout_only=False):
    cmd = ["mysql", "-h", args.host, "-P", str(args.port), "-u", user, f"-p{password}", "-N", "-B", "-e", sql]
    if database:
        cmd.insert(1, database)
    p = subprocess.run(cmd, capture_output=True, text=True)
    return p.returncode == 0, (p.stdout if stdout_only else p.stdout + p.stderr).strip()


def tenant_password(secret, org_id, db_name):
    mac = hmac.new(secret.encode(), f"tenant:{org_id}:{db_name}".encode(), hashlib.sha256).digest()
    return base64.b64encode(mac).decode().rstrip("=").replace("+", "-").replace("/", "_") + "!a9Z"


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--host", default="127.0.0.1")
    p.add_argument("--port", type=int, default=3306)
    p.add_argument("--admin-user", default="root")
    p.add_argument("--admin-password", default=os.environ.get("MYSQL_ROOT_PASSWORD", ""))
    p.add_argument("--platform-db", default="transactra_platform")
    args = p.parse_args()
    secret = os.environ.get("TENANT_SECRET") or "development-only-tenant-secret"

    ok, out = run(args, args.admin_user, args.admin_password,
                  f"SELECT orgId, slug, dbName FROM {args.platform_db}.organizations WHERE status = 'Active' ORDER BY orgId", stdout_only=True)
    if not ok:
        print("FAIL could not list organizations:", out)
        sys.exit(1)
    orgs = [parts for parts in (line.split("\t") for line in out.splitlines()) if len(parts) == 3]
    if len(orgs) < 2:
        print("FAIL need at least two active organizations to test isolation")
        sys.exit(1)

    failures = 0

    def check(name, cond, detail=""):
        nonlocal failures
        print(("PASS " if cond else "FAIL ") + name + (f"  ({detail[:160]})" if not cond and detail else ""))
        failures += 0 if cond else 1

    for org_id, slug, db in orgs:
        user, pw = f"txu_{org_id}", tenant_password(secret, org_id, db)
        ok, out = run(args, user, pw, "SELECT COUNT(*) FROM users", db)
        check(f"{slug}: reads its own database", ok, out)
        ok, out = run(args, user, pw, "UPDATE accounts SET balance = balance WHERE accountId = 1", db)
        check(f"{slug}: cannot write accounts directly", not ok and "denied" in out.lower(), out)
        ok, out = run(args, user, pw, "DELETE FROM audit_logs WHERE 1 = 0", db)
        check(f"{slug}: cannot delete audit history", not ok and "denied" in out.lower(), out)
        ok, out = run(args, user, pw, f"SELECT COUNT(*) FROM {args.platform_db}.organizations")
        check(f"{slug}: cannot read the platform database", not ok and "denied" in out.lower(), out)
        for _, other_slug, other_db in orgs:
            if other_db == db:
                continue
            ok, out = run(args, user, pw, f"SELECT COUNT(*) FROM `{other_db}`.users")
            check(f"{slug}: cannot read {other_slug}", not ok and "denied" in out.lower(), out)

    print(f"\n{'All isolation checks passed' if failures == 0 else f'{failures} isolation check(s) failed'}")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
