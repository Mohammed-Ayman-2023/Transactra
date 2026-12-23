"""Generates sql/seed/03_transfers.sql (Mohammed, issue #9).
Deterministic (seed 2026). Keeps running balances so balanceAfter, accounts.balance
and the ledger always agree, plants the 19 contract transfers from issue #1 exactly,
and checks that ordinary transfers never trip a fraud rule by accident."""
import random, datetime as dt, sys
rng = random.Random(2026)
D = dt.datetime
tier = {c: (3 if c <= 10 else 2 if c <= 25 else 1) for c in range(1, 35)}
limits = {1: (5000, 10000), 2: (20000, 50000), 3: (100000, 250000)}
SKIP = {54, 55, 64}                                    # frozen / closed accounts stay untouched
owner = {a: a - 1 for a in range(2, 36)}               # checking: account k+1 belongs to customer k
owner.update({a: a - 35 for a in range(36, 56)})       # savings
owner.update({a: a - 55 for a in range(56, 66)})       # wallets
bal = {a: 0.0 for a in range(1, 66)}
rows = []   # (ref, type, src, dst, amount, desc, status, code, initiatedBy, reversalOf, time)

def user_of(acc): return owner[acc] + 8

def post(ref, typ, src, dst, amt, desc, when, by, rev=None):
    rows.append(dict(ref=ref, typ=typ, src=src, dst=dst, amt=amt, desc=desc, status='Completed',
                     code=None, by=by, rev=rev, when=when, sb=None, db=None))

def reject(ref, src, dst, amt, desc, when, code):
    rows.append(dict(ref=ref, typ='Internal', src=src, dst=dst, amt=amt, desc=desc, status='Rejected',
                     code=code, by=user_of(src), rev=None, when=when, sb=None, db=None))

start = D(2026, 11, 18, 9, 0)
# 1) ~110 funding deposits from Bank Funding (account 1), early in the period
n = 0
targets = [a for a in range(2, 66) if a not in SKIP]
for i, a in enumerate(targets):
    for k in range(2 if a <= 35 else 1):
        n += 1
        amt = rng.choice([25000, 30000, 40000]) if a <= 11 else rng.choice([6000, 8000, 12000]) if a <= 35 else rng.choice([3000, 4500, 7000])
        if a >= 56: amt = min(amt, 9000)                       # wallets stay far below their 50,000 cap
        post(f'TRX-DEP-{n:04d}', 'Deposit', 1, a, float(amt) + 0.0, 'Synthetic salary deposit',
             start + dt.timedelta(minutes=50 * n), 2)
# 2) the 19 planted transfers, exactly as in the seed contract (#1)
def planted(prefix, pairs, amts, times):
    for i, ((s, d), a, t) in enumerate(zip(pairs, amts, times), 1):
        post(f'TRX-SEED-{prefix}-{i}', 'Internal', s, d, float(a), f'Planted {prefix.lower()} pattern', t, user_of(s))
planted('FANIN', [(s, 12) for s in (3, 4, 5, 6, 7)], [1500] * 5, [D(2026, 12, 5, 21, m) for m in (0, 8, 16, 24, 32)])
planted('VEL', [(14, d) for d in (15, 16, 17, 18, 19)], [600] * 5, [D(2026, 12, 8, 10, m) for m in (0, 5, 10, 15, 20)])
planted('LARGE', [(2, 20), (3, 21), (4, 22), (5, 23), (6, 24), (7, 25)], [5500, 6000, 7250, 8000, 9000, 9500],
        [D(2026, 12, 10, 12 + h) for h in range(6)])
planted('ROUND', [(9, 10)] * 3, [1000, 2000, 3000], [D(2026, 12, 12, h) for h in (9, 15, 20)])
# 3) ~150 ordinary internal transfers (+ ~15% rejected) between checking accounts
used_day = set(); n = 0; attempts = 0
codes = ['INSUFFICIENT_FUNDS', 'LIMIT_SINGLE_EXCEEDED', 'LIMIT_DAILY_EXCEEDED', 'RECIPIENT_NOT_ACTIVE']
while n < 175 and attempts < 5000:
    attempts += 1
    s, d = rng.sample(range(2, 36), 2)
    day = D(2026, 11, 23) + dt.timedelta(days=rng.randrange(25))
    if (s, day.date()) in used_day or day.date() in (dt.date(2026, 12, 5), dt.date(2026, 12, 8), dt.date(2026, 12, 10), dt.date(2026, 12, 12)):
        continue
    when = day + dt.timedelta(hours=rng.randrange(8, 22), minutes=rng.randrange(60))
    # avoid accidental FAN_IN: at most 2 senders into one account within 2 hours
    near = [r for r in rows if r['dst'] == d and r['status'] == 'Completed' and abs((r['when'] - when).total_seconds()) < 7200]
    if len(near) >= 2: continue
    used_day.add((s, day.date())); n += 1
    amt = round(rng.uniform(120, 1900), 2)
    if amt % 1000 == 0: amt += 7.25
    desc = rng.choice(['Rent share', 'Dinner', 'Gift', 'Shared groceries', 'Course fees', 'Utilities', 'Trip share'])
    if n % 7 == 0:                                   # ~15% rejected, no ledger rows
        reject(f'TRX-INT-{n:04d}', s, d, amt, desc, when, codes[n % 4]); continue
    post(f'TRX-INT-{n:04d}', 'Internal', s, d, amt, desc, when, user_of(s))
# time-ordered pass: running balances; a transfer that would overdraw becomes Rejected
rows.sort(key=lambda r: r['when'])
for r in rows:
    if r['status'] != 'Completed': continue
    if r['src'] != 1 and bal[r['src']] - r['amt'] < 0:
        assert not r['ref'].startswith('TRX-SEED-'), ('planted transfer lacks funds', r['ref'])
        r.update(status='Rejected', code='INSUFFICIENT_FUNDS'); continue
    bal[r['src']] -= r['amt']; bal[r['dst']] += r['amt']; r['sb'] = bal[r['src']]; r['db'] = bal[r['dst']]
# 4) two reversals of ordinary completed transfers (dated after everything else)
done = [r for r in rows if r['typ'] == 'Internal' and r['status'] == 'Completed' and r['ref'].startswith('TRX-INT')]
for i, orig in enumerate(done[3:5], 1):
    if bal[orig['dst']] < orig['amt']: continue
    orig['status'] = 'Reversed'
    post(f'TRX-REV-{i:04d}', 'Reversal', orig['dst'], orig['src'], orig['amt'], f"Reversal of {orig['ref']}",
         D(2026, 12, 18, 10 + i), 1, rev=orig['ref'])
    r = rows[-1]; bal[r['src']] -= r['amt']; bal[r['dst']] += r['amt']; r['sb'] = bal[r['src']]; r['db'] = bal[r['dst']]

# ---- checks (fail loudly instead of writing a bad seed)
assert all(b >= 0 for a, b in bal.items() if a != 1), 'a customer balance went negative'
assert abs(sum(bal.values())) < 0.005, 'balances do not sum to zero'
assert sum(1 for r in rows if r['ref'].startswith('TRX-SEED-')) == 19
for r in rows:
    if r['typ'] == 'Internal' and r['status'] != 'Rejected':
        c = owner[r['src']]
        assert r['amt'] <= limits[tier[c]][0], ('single limit', r['ref'])
rows.sort(key=lambda r: r['when'])

def q(s): return "N'" + s.replace("'", "''") + "'"
def ts(t): return "'" + t.strftime('%Y-%m-%dT%H:%M:%S') + "'"
out = ["""-- =====================================================================
-- sql/seed/03_transfers.sql  (Mohammed, issue #9)  - GENERATED by tools/seed/gen_transfers.py
-- Funding deposits, the 19 planted transfers of the seed contract (#1),
-- ordinary transfers (some Rejected), 2 reversals, idempotency records.
-- Rules kept: each posted transfer has exactly one Debit + one Credit,
-- balanceAfter is the running balance, accounts.balance = ledger,
-- all balances sum to 0, tier limits and wallet caps respected.
-- Run after 00_reference.sql and 02_onboarding_accounts.sql. Re-runnable.
-- =====================================================================
USE Transactra;
GO
SET NOCOUNT ON; SET XACT_ABORT ON;
IF EXISTS (SELECT 1 FROM dbo.transfers WHERE referenceNo = 'TRX-DEP-0001')
BEGIN PRINT '03_transfers.sql already applied - skipped.'; RETURN; END;
IF EXISTS (SELECT 1 FROM dbo.transfers WHERE referenceNo LIKE 'TRX-SEED-%')
    THROW 51300, 'Planted transfers already exist (scratch fixture?). Use a fresh database: never run both transfer seeds.', 1;
BEGIN TRAN;
DECLARE @t TABLE(ref VARCHAR(20) PRIMARY KEY, typ VARCHAR(8), src INT, dst INT, amt DECIMAL(18,2), descr NVARCHAR(140),
                 status VARCHAR(9), code VARCHAR(30), byUser INT, revRef VARCHAR(20), atTime DATETIME2(3), sb DECIMAL(18,2), db DECIMAL(18,2));
"""]
for i in range(0, len(rows), 50):
    vals = []
    for r in rows[i:i + 50]:
        vals.append("('%s','%s',%d,%d,%.2f,%s,'%s',%s,%d,%s,%s,%s,%s)" % (
            r['ref'], r['typ'], r['src'], r['dst'], r['amt'], q(r['desc']), r['status'],
            "'" + r['code'] + "'" if r['code'] else 'NULL', r['by'], "'" + r['rev'] + "'" if r['rev'] else 'NULL',
            ts(r['when']), '%.2f' % r['sb'] if r['sb'] is not None else 'NULL', '%.2f' % r['db'] if r['db'] is not None else 'NULL'))
    out.append('INSERT @t VALUES\n' + ',\n'.join(vals) + ';\n')
out.append("""
-- transfers (originals first, then reversals so reversalOfId can be resolved)
INSERT dbo.transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description, status, rejectionCode, initiatedBy, reversalOfId, requestedAt, completedAt)
SELECT ref, typ, src, dst, amt, descr, status, code, byUser, NULL, atTime, IIF(status = 'Rejected', NULL, atTime) FROM @t WHERE typ <> 'Reversal' ORDER BY atTime;
INSERT dbo.transfers(referenceNo, transferType, sourceAccountId, destinationAccountId, amount, description, status, rejectionCode, initiatedBy, reversalOfId, requestedAt, completedAt)
SELECT x.ref, x.typ, x.src, x.dst, x.amt, x.descr, x.status, NULL, x.byUser, o.transferId, x.atTime, x.atTime
FROM @t x JOIN dbo.transfers o ON o.referenceNo = x.revRef WHERE x.typ = 'Reversal';

-- ledger: one Debit + one Credit per posted transfer, with the running balance
INSERT dbo.ledger_entries(transferId, accountId, entryType, amount, balanceAfter, postedAt)
SELECT tr.transferId, x.src, 'Debit', x.amt, x.sb, x.atTime FROM @t x JOIN dbo.transfers tr ON tr.referenceNo = x.ref WHERE x.sb IS NOT NULL
UNION ALL
SELECT tr.transferId, x.dst, 'Credit', x.amt, x.db, x.atTime FROM @t x JOIN dbo.transfers tr ON tr.referenceNo = x.ref WHERE x.db IS NOT NULL;

-- stored balance = ledger balance
UPDATE a SET balance = ISNULL(l.bal, 0)
FROM dbo.accounts a
OUTER APPLY (SELECT SUM(CASE entryType WHEN 'Credit' THEN amount ELSE -amount END) AS bal FROM dbo.ledger_entries WHERE accountId = a.accountId) l;

-- idempotency: one record per request
INSERT dbo.idempotency_records(userId, idempotencyKey, operationType, requestHash, resultStatus, resultCode, transferId, createdAt)
SELECT tr.initiatedBy, NEWID(), tr.transferType,
       HASHBYTES('SHA2_256', CONCAT(tr.sourceAccountId, '|', tr.destinationAccountId, '|', tr.amount, '|', tr.referenceNo)),
       IIF(tr.status = 'Rejected', 'Rejected', 'Completed'), tr.rejectionCode, tr.transferId, tr.requestedAt
FROM dbo.transfers tr JOIN @t x ON x.ref = tr.referenceNo;
COMMIT;
DECLARE @nTransfers INT = (SELECT COUNT(*) FROM dbo.transfers), @nLedger INT = (SELECT COUNT(*) FROM dbo.ledger_entries);
PRINT CONCAT('Transfers: ', @nTransfers, ', ledger rows: ', @nLedger);
GO
""")
open(sys.argv[1], 'w').write(''.join(out))
st = {}
for r in rows: st[r['status']] = st.get(r['status'], 0) + 1
print(len(rows), 'transfers', st, 'ledger rows', 2 * sum(1 for r in rows if r['sb'] is not None))
