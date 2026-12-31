"""Builds MATRIX.md from ROUTES.md and the saved checks. Run from the report folder: python3 tools/make-matrix.py
Phase 3 results (evidence/phase3/checks) make the first part; FAIL below names the failures found by eye or by hand."""
import json, glob, os, re
W = [360, 390, 768, 1024, 1440]
def load(d):
    o = {}
    for f in glob.glob(d + '/*.json'):
        m = re.match(r'(qamenu|menu|web|admin|landing|login)-?(.*?)-?(ar|en)-(\d+)$', os.path.basename(f)[:-5])
        if m: o[(m[1], m[2], m[3], int(m[4]))] = json.load(open(f))
    return o
B, A = load('evidence/before/checks'), {}
def cell(j):
    if not j: return 'not run'
    p, u = [], j['numbers'].get('unisolatedCount', 0)
    if j['pageScroll']['scrolls']: p.append('SCROLLS')
    if j['clipped']: p.append('%d cut' % len(j['clipped']))
    if j['numbers']['reversed']: p.append('%d reversed' % len(j['numbers']['reversed']))
    if j['direction']['wrong']: p.append('DIR')
    return (', '.join(p) or 'ok') + '; %d small' % j['small']['count'] + ('; %d unprotected' % u if u else '')
def rows(surf, items):
    o = ['| Screen | Lang | ' + ' | '.join(map(str, W)) + ' |', '|---|---|' + '---|' * 5]
    for key, label in items:
        for l in ('ar', 'en'):
            aft = ['%d: %s' % (w, cell(A[(surf, key, l, w)])) for w in W if (surf, key, l, w) in A]
            o.append('| %s | %s | %s |' % (label, l, ' | '.join(cell(B.get((surf, key, l, w))) for w in W)))
    return '\n'.join(o)
text = open('ROUTES.md').read()
web = [l for l in text.split('## Restaurant:')[1].split('## Super Admin')[0].split('\n') if l.startswith('| ')][1:]
adm = [l for l in text.split('## Super Admin:')[1].split('\n') if l.startswith('| ')][1:]
first = lambda l: l.split(' | ')[0][2:].replace('|', '\\|')
KW = {'(index)': 'home', '`team/users`': 'staff', '`team/roles`': 'roles', '`settings/branches`': 'branches', '`settings/devices`': 'devices', '`settings/taxes`': 'taxes', '`settings`': 'settings', '`orders`, `?order=ID`': 'orders'}
for k in ('insights', 'pos-orders', 'tables', 'items', 'categories', 'customers', 'reviews'): KW['`%s`' % k] = k
KA = {'`/`': 'home', '`insights`': 'insights', '`restaurants`': 'restaurants', '`restaurants/create`, `restaurants/:id/edit`': 'restaurant-new', '`restaurants/:id`': 'restaurant-1', '`users`, `users/create`, `users/:id/edit`': 'users', '`plans`, `plans/create`, `plans/:id/edit`': 'plans', '`pos/licences`': 'licences', '`leads`': 'leads', '`audit-logs`': 'audit'}
wi = [(KW.get(first(l), '?'), first(l)) for l in web]
ai = [(KA.get(first(l), 'settings-hero' if 'seo,hero' in l else '?'), first(l)) for l in adm]
missing = set(KW.values()) - {k for k, _ in wi} | set(KA.values()) - {k for k, _ in ai}
assert not missing, missing
roles = ['| Role | Routes | Before | After |', '|---|---|---|---|'] + ['| %s | %s | not run in the browser | |' % r for r in [
    ('`qa-manager`', 'all dashboard routes above'), ('`qa-staff`', 'all dashboard routes above'), ('`qa-empty` owner', 'all dashboard routes, and the empty guest menu'), ('`qa-expired` owner', 'all dashboard routes (read-only), and the guest menu')]]
# ---- phase 3 ----
N = load('evidence/phase3/checks')
W2 = [390, 768, 1440]
# (surface, key): {width: defect}; '*' = every width
FAIL = {('admin','audit-logs'): {'ar':'H-14 (H-24 fixed, checked at 1440)'}}
NOTE = {('admin','users_3_edit'): 'not run (may not edit this user; error shown correctly). Edit form passed in phase 4 with user 8, Arabic 390'}
def c2(s, k, l, w):
    j = N.get((s, k, l, w))
    if not j: return 'not run'
    if (s, k) in NOTE: return NOTE[(s, k)]
    f = FAIL.get((s, k), {}); d = f.get('*') or f.get(w) or f.get(l) or f.get('%d%s' % (w, l))
    if (s, k, l) == ('admin', 'audit-logs', 'en'): return 'passed (phase 4)' if w == 1440 else 'not run since the H-24 fix'
    if d: return '**failed** ' + d
    if j['pageScroll']['scrolls'] or j['numbers']['reversed'] or j['direction']['wrong'] or j.get('failed') or j.get('console'): return '**failed** (script)'
    return 'passed'
def t2(s):
    ks = sorted({k for (a, k, _, _) in N if a == s}); o = ['| Screen | Lang | 390 | 768 | 1440 |', '|---|---|---|---|---|']
    for k in ks:
        for l in ('ar', 'en'): o.append('| `%s` | %s | %s |' % (k.replace('_', '/') or '/', l, ' | '.join(c2(s, k, l, w) for w in W2)))
    return '\n'.join(o)
def g(head, body): return '| ' + ' | '.join(head) + ' |\n|' + '---|' * len(head) + '\n' + '\n'.join('| ' + ' | '.join(r) + ' |' for r in body)
phase2 = open('tools/matrix-phase3.md').read()
for k in ('web', 'admin', 'qamenu', 'landing', 'login'): phase2 = phase2.replace('{{%s}}' % k, t2(k))
open('MATRIX.md', 'w').write(phase2 + '''

---

# Phase 1 matrix ("before", kept as it was)

Made by `tools/make-matrix.py` from `ROUTES.md` and the saved checks. "Before" was measured on 29 Dec 2026; each JSON holds its own time (UTC).

How to read a cell: **ok** = no sideways page scroll, no cut control, right language and direction, no reversed number. **small** = visible controls under 44px (dashboard row actions may be 36px on desktop by A's contract). **unprotected** = a code, date or phone that reads right today but has no isolation. "ok" is the script's verdict, not a visual approval; it does not see columns hidden inside a table that scrolls.

Theme: I found no dark theme switch in the dashboard, landing or guest menu code, so each cell is the one light theme. Light and dark apply to the desktop POS (agent E).

**Only the guest menu on port 8080 is the true old code.** The rest is the live tree, already being edited by A and B.

## Guest menu, old code (port 8080), guest
''' + rows('menu', [('list', 'menu list'), ('popup', 'menu popup'), ('item', 'item dialog'), ('cart-empty', 'empty cart')]) + '''

## Guest menu, working tree (port 5275), guest
''' + rows('qamenu', [('list', 'menu list'), ('item', 'item dialog, short'), ('item-options', 'item dialog with options'), ('?', 'checkout, order success, tracking'), ('?', 'table page, bill request, pager')]) + '''

## Sign-in (admin host)
''' + rows('login', [('', '`/login`')]) + '''

## Landing
''' + rows('landing', [('', '`/`')]) + '''

## Restaurant dashboard, role qa-owner
Where a row names several routes, only the first was opened.

''' + rows('web', wi) + '''

## Restaurant dashboard, other roles
The browser shares one sign-in between all agents, so changing user would sign the others out. API access was checked instead (see H.md).

''' + '\n'.join(roles) + '''

## Super Admin
`restaurants` shows a wrong empty state because its API returns 500 (H-01, H-02). `restaurants/:id` was opened, the edit form was not. For the settings row only `hero` was opened.

''' + rows('admin', ai) + '''

## Not reached in phase 1
- Every dialog, drawer, confirm, toast and skeleton except the guest popup, item dialog and empty cart.
- Widths 560/561, 760/761, 900/901 and 1023; keyboard only; screen reader order; zoom; text scaling; connection loss.
- Desktop POS, waiter app, kitchen and printed receipts: not reachable with my tools (agents E and F).
''')
