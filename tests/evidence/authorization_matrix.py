import re, http.cookiejar, urllib.request, urllib.parse, sys
B = sys.argv[1]
class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **k): return None
def opener():
    j = http.cookiejar.CookieJar()
    return urllib.request.build_opener(urllib.request.ProxyHandler({}), urllib.request.HTTPCookieProcessor(j), NoRedirect())
def get(o, u, data=None):
    try:
        r = o.open(B + u, data=data); return r.status, "", r.read().decode()
    except urllib.error.HTTPError as e:
        return e.code, e.headers.get("Location", ""), e.read().decode(errors="ignore")
users = {"anon": None, "cust9": 9, "officer2": 2, "analyst5": 5, "admin1": 1}
ops = {}
for name, pid in users.items():
    o = opener(); ops[name] = o
    if pid:
        _, _, html = get(o, "/Dev")
        tok = re.search(r'name="__RequestVerificationToken" type="hidden" value="([^"]+)', html).group(1)
        get(o, f"/Dev/Select/{pid}", urllib.parse.urlencode({"__RequestVerificationToken": tok}).encode())
urls = "/Application /MyAccounts /Transfers/Send /Transfers/History /Onboarding/Queue /Customers/Search /Customers/Deposit /Tiers /Alerts /Cases /FraudRules /Users /Reversals /DemoData /Reports /Reports/Dashboard /Reconciliation /AccountHistory /Audit /Account/ChangePassword".split()
print("| URL | " + " | ".join(users) + " |"); print("|---" * (len(users) + 1) + "|")
for u in urls:
    row = []
    for n, o in ops.items():
        c, loc, _ = get(o, u)
        row.append("Login" if c == 302 and "Login" in loc else "Denied" if c in (302, 403) and "Denied" in loc or c == 403 else "Allowed" if c in (200, 500) else str(c))
    print(f"| `{u}` | " + " | ".join(row) + " |")
