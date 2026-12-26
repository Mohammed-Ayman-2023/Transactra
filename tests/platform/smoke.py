#!/usr/bin/env python3
"""
End-to-end smoke test for a running Transactra deployment (standard library only).

    python3 tests/platform/smoke.py http://127.0.0.1:8080 --root-domain localhost

Checks health, the platform site, the public demo organization, security headers, site isolation
(platform pages are not reachable on organization hosts and vice versa), cookie isolation between
organizations, and a full organization sign-up followed by the owner's first login.
Requests are sent to the given address with the Host header of each site, so no DNS setup is needed.
Exits with status 1 if any check fails.
"""
import argparse
import http.client
import re
import sys
import time
import urllib.parse

failures = 0


def check(name, ok, detail=""):
    global failures
    print(("PASS " if ok else "FAIL ") + name + (f"  ({detail})" if detail and not ok else ""))
    if not ok:
        failures += 1


class Site:
    """A tiny browser for one host: keeps its own cookies, sends the right Host header."""

    def __init__(self, base, host):
        u = urllib.parse.urlparse(base)
        self.addr, self.port, self.host = u.hostname, u.port or 80, host
        self.cookies = {}

    def request(self, method, path, form=None):
        conn = http.client.HTTPConnection(self.addr, self.port, timeout=60)
        headers = {"Host": f"{self.host}:{self.port}" if self.port not in (80, 443) else self.host}
        if self.cookies:
            headers["Cookie"] = "; ".join(f"{k}={v}" for k, v in self.cookies.items())
        body = None
        if form is not None:
            body = urllib.parse.urlencode(form)
            headers["Content-Type"] = "application/x-www-form-urlencoded"
        conn.request(method, path, body=body, headers=headers)
        r = conn.getresponse()
        text = r.read().decode("utf-8", "replace")
        for k, v in r.getheaders():
            if k.lower() == "set-cookie":
                name, _, rest = v.partition("=")
                value = rest.split(";", 1)[0]
                if value:
                    self.cookies[name] = value
                else:
                    self.cookies.pop(name, None)
        return r.status, dict((k.lower(), v) for k, v in r.getheaders()), text

    def get(self, path):
        return self.request("GET", path)

    def post_form(self, page, action, fields):
        """GET a page, take its anti-forgery token, POST the form."""
        _, _, html = self.get(page)
        m = re.search(r'name="__RequestVerificationToken" type="hidden" value="([^"]+)"', html)
        fields = dict(fields)
        if m:
            fields["__RequestVerificationToken"] = m.group(1)
        return self.request("POST", action, fields)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("base", help="Address the app listens on, e.g. http://127.0.0.1:8080")
    p.add_argument("--root-domain", default="localhost")
    p.add_argument("--demo", default="demo")
    a = p.parse_args()
    root, demo_host = a.root_domain, f"{a.demo}.{a.root_domain}"

    platform = Site(a.base, root)
    status, _, _ = platform.get("/health/live")
    check("liveness endpoint", status == 200, status)
    status, _, _ = platform.get("/health/ready")
    check("readiness endpoint (MySQL reachable)", status == 200, status)

    status, headers, html = platform.get("/")
    check("platform home page", status == 200 and "banking sandbox" in html.lower(), status)
    check("Content-Security-Policy header", "script-src 'self'" in headers.get("content-security-policy", ""))
    check("X-Frame-Options DENY", headers.get("x-frame-options") == "DENY")
    check("X-Content-Type-Options nosniff", headers.get("x-content-type-options") == "nosniff")
    check("no inline <script> blocks on the home page", re.search(r"<script>(?!\s*</script>)", html) is None)
    status, _, html = platform.get("/signup")
    check("sign-up page", status == 200 and "Create your organization" in html, status)
    status, headers, _ = platform.get("/platform")
    check("platform console requires sign-in", status == 302 and "/platform/login" in headers.get("location", ""), status)
    status, _, _ = platform.get("/Alerts")
    check("organization screens are not served on the platform host", status == 404, status)

    demo = Site(a.base, demo_host)
    status, _, html = demo.get("/")
    check("public demo organization front page", status == 200 and "Demo Bank" in html, status)
    status, _, html = demo.get("/Training")
    check("public demo personas", status == 200 and "Practice as a persona" in html and "Nadia Samir" in html, status)
    status, headers, _ = demo.get("/Alerts")
    check("organization screens require sign-in", status == 302 and "/Account/Login" in headers.get("location", ""), status)
    status, _, _ = demo.get("/platform/login")
    check("platform console is not served on organization hosts", status == 404, status)
    status, _, _ = demo.request("POST", "/Account/Login", {"Email": "x@example.com", "Password": "x"})
    check("POST without anti-forgery token is rejected", status == 400, status)

    status, _, _ = Site(a.base, f"no-such-org-{int(time.time())}.{root}").get("/")
    check("unknown organization returns 404", status == 404, status)

    # Sign up a new organization and log in as its owner.
    slug = f"smoke-{int(time.time()) % 1000000}"
    signup = Site(a.base, root)
    status, headers, html = signup.post_form("/signup", "/signup", {
        "OrganizationName": "Smoke Test Bank", "Slug": slug, "Currency": "USD", "TrainingData": "true",
        "Name": "Smoke Owner", "Email": f"owner@{slug}.example", "Password": "Smoke1234", "AcceptTerms": "true"})
    check("organization sign-up", status == 302 and "/signup/done" in headers.get("location", ""), f"{status} {re.findall(r'text-danger[^>]*>([^<]+)<', html)[:3]}")

    org = Site(a.base, f"{slug}.{root}")
    status, _, html = org.get("/")
    check("new organization is live", status == 200 and "Smoke Test Bank" in html, status)
    status, headers, _ = org.post_form("/Account/Login", "/Account/Login", {"Email": f"owner@{slug}.example", "Password": "Smoke1234"})
    check("owner login", status == 302 and "/Reports/Dashboard" in headers.get("location", ""), status)
    status, _, html = org.get("/Reports/Dashboard")
    check("owner dashboard in the organization currency", status == 200 and "USD" in html, status)
    status, _, html = org.get("/Training")
    check("training personas loaded for the new organization", status == 200 and "Mona Hassan Shaker" in html, status)

    # The owner's cookie must not work on another organization.
    stolen = Site(a.base, demo_host)
    stolen.cookies = dict(org.cookies)
    status, headers, _ = stolen.get("/Reports/Dashboard")
    check("sign-in cookie is rejected on another organization", status == 302 and "/Account/Login" in headers.get("location", ""), status)

    print(f"\n{'All checks passed' if failures == 0 else f'{failures} check(s) failed'}")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
