"""What the archive says about each item: how many sell a day, how often sellers take listings down and put them back
up, how many sell it, and its price lately.

    items(store, market=None) -> { id: { sold, days, hrs, takedowns, reups, sellers, low, typ } }

The rules, kept simple on purpose:

Sweeps (the auction house's whole list, about once a minute): each item's lowest price and how many are listed.
  * Only time the sweeps actually covered counts: two sweeps more than GAP_MAX apart end a stretch, and nothing is
    counted across the hole. Sold a day is units sold over the hours covered, scaled to 24.
  * Fewer listed than the sweep before counts as that many sold, when the lowest didn't jump: the new lowest is at
    most JUMP times the old. (A big jump means the cheapest went in one go, which a seller taking theirs down does
    as easily as a buyer: not counted.)
  * More listed is new listings: not sales.
  * Listed going to 0 isn't counted as sold either (sold out, expired and taken down look the same); coming back
    from 0 is a relist.

Searches (one item, listing by listing, with the sellers' names): what changed between two searches of an item.
  * Listings are grouped by seller and price; your own ("player") are left out.
  * Units gone from a group at or under the cheapest that stayed are sold: buyers take the cheapest first.
  * Units gone from a group above a cheaper one that stayed were taken down by the seller, unless they were about
    to run out anyway (a commodity with under EXPIRY seconds left, an item in the game's shortest band, 0): then
    neither.
  * A seller who took one down and lists the same item again within REUP seconds has re-upped it (cancelled and
    posted again, usually at a new price).
  * Where no listing stayed at all, everything gone counts as sold.
"""
from collections import defaultdict
import statistics

GAP_MAX = 15 * 60     # seconds: sweeps further apart than this aren't one stretch of watching
JUMP = 1.25           # the lowest rising past this many times the old one: the drop isn't counted as sold
EXPIRY = 600          # seconds left on a commodity listing: running out, not taken down
REUP = 2 * 3600       # seconds after a takedown in which the same seller listing it again is a re-up
DAY = 86400


# ---------------------------------------------------------------------------------------------------------------
# Sweeps

def sweep_sales(times, obs):
    """times: every sweep's time (sorted). obs: { t: (low, listed) } for one item, at the sweeps where it changed
    (and at full sweeps). Returns (units sold, seconds covered)."""
    covered = 0
    seg = {}
    s = 0
    for i, t in enumerate(times):
        if i and t - times[i - 1] > GAP_MAX:
            s += 1
        elif i:
            covered += t - times[i - 1]
        seg[t] = s
    sold = 0
    prev = None
    for t in sorted(obs):
        low, listed = obs[t]
        if prev is not None and seg.get(prev[0]) == seg.get(t):
            plow, plisted = prev[1], prev[2]
            if listed is not None and plisted and listed < plisted and listed > 0:
                if plow and low and low <= plow * JUMP:
                    sold += plisted - listed
        prev = (t, low, listed)
    return sold, covered


# ---------------------------------------------------------------------------------------------------------------
# Searches

def parse_listings(text):
    """'price:qty:owners:left;...' -> [(price, qty, owners, left)]"""
    out = []
    for part in (text or '').split(';'):
        p = part.split(':')
        if len(p) < 2:
            continue
        try:
            price, qty = int(float(p[0])), int(float(p[1]))
        except ValueError:
            continue
        owners = p[2] if len(p) > 2 else ''
        try:
            left = int(float(p[3])) if len(p) > 3 and p[3] != '' else None
        except ValueError:
            left = None
        out.append((price, qty, owners, left))
    return out


def _own(owners):
    return 'player' in (owners or '').split('/')


def _expiring(kind, left):
    if left is None:
        return False
    return left < EXPIRY if kind == 'c' else left == 0


def search_changes(kind, before, after):
    """Two searches of one item. Returns (sold units, [sellers who took one down])."""
    a, b, left = defaultdict(int), defaultdict(int), {}
    for price, qty, owners, l in before:
        if not _own(owners):
            a[(owners, price)] += qty
            left[(owners, price)] = l
    for price, qty, owners, _ in after:
        if not _own(owners):
            b[(owners, price)] += qty
    stayed = [k[1] for k in a if b.get(k, 0) > 0]
    cheapest = min(stayed) if stayed else None
    sold, down = 0, []
    for k, q in a.items():
        gone = q - b.get(k, 0)
        if gone <= 0:
            continue
        if cheapest is None or k[1] <= cheapest:
            sold += gone
        elif not _expiring(kind, left.get(k)):
            down.append(k[0])
    return sold, down


def search_stats(rows):
    """rows: [(t, kind, listings text)] for one item, any order. Returns (sold, takedowns, reups, sellers)."""
    rows = sorted(rows)
    sold = takedowns = reups = 0
    sellers = set()
    pending = {}    # seller -> when they last took one down
    prev = None
    for t, kind, text in rows:
        ls = parse_listings(text)
        for _, _, owners, _ in ls:
            if not _own(owners):
                for o in owners.split('/'):
                    if o:
                        sellers.add(o)
        if prev is not None:
            s, down = search_changes(kind, prev[1], ls)
            sold += s
            for o in down:
                takedowns += 1
                pending[o] = t
            # new listings from a seller who took one down lately (or just now, between these two): a re-up
            before = {(o, p) for p, _, o, _ in prev[1]}
            new = {o for p, _, o, _ in ls if (o, p) not in before and not _own(o)}
            for o in new:
                at = pending.pop(o, None)
                if at is not None and t - at <= REUP:
                    reups += 1
        prev = (t, ls)
    return sold, takedowns, reups, len(sellers)


# ---------------------------------------------------------------------------------------------------------------

def items(store, market=None):
    db = store.db
    where, args = ('WHERE market = ?', (market,)) if market else ('', ())
    out = {}
    days = defaultdict(set)

    # sweeps, market by market
    for (mk,) in db.execute('SELECT DISTINCT market FROM sweeps ' + where, args).fetchall():
        times = [r[0] for r in db.execute('SELECT t FROM sweeps WHERE market = ? ORDER BY t', (mk,))]
        fulls = {r[0] for r in db.execute('SELECT t FROM sweeps WHERE market = ? AND full = 1', (mk,))}
        per = defaultdict(dict)
        for t, i, low, listed in db.execute('SELECT t, id, low, listed FROM sweep_rows WHERE market = ?', (mk,)):
            per[i][t] = (low, listed)
            days[i].add(t // DAY)
        # a full sweep that didn't have an item that was listed: it's gone (0) at that sweep
        for i, obs in per.items():
            last = None
            for t in times:
                if t in obs:
                    last = obs[t]
                elif t in fulls and last and last[1]:
                    obs[t] = (None, 0)
                    last = obs[t]
        for i, obs in per.items():
            sold, covered = sweep_sales(times, obs)
            e = out.setdefault(i, {})
            e['sold_sweep'], e['cov_sweep'] = e.get('sold_sweep', 0) + sold, e.get('cov_sweep', 0) + covered
            t_last = max(obs)
            if obs[t_last][0]:
                e['low'], e['low_t'] = obs[t_last][0], t_last
            e.setdefault('lows', []).extend(v[0] for v in obs.values() if v[0])

    # searches
    spans = db.execute('SELECT market, a, b FROM search_spans ' + where, args).fetchall()
    search_cov = sum(max(0, b - a) for _, a, b in spans)
    per = defaultdict(list)
    for t, i, kind, text in db.execute('SELECT t, id, kind, listings FROM searches ' + where, args):
        per[i].append((t, kind, text))
        days[i].add(t // DAY)
    for i, rows in per.items():
        sold, takedowns, reups, sellers = search_stats(rows)
        e = out.setdefault(i, {})
        e['sold_search'], e['takedowns'], e['reups'], e['sellers'] = sold, takedowns, reups, sellers
        t_last = max(r[0] for r in rows)
        ls = [l for l in parse_listings(max(rows)[2]) if not _own(l[2])]
        if ls and t_last >= e.get('low_t', 0):
            e['low'], e['low_t'] = min(l[0] for l in ls), t_last

    # scans: the typical price, and days seen
    # a scan's prices are its own market's (Horde, Alliance and a neutral house each have their own)
    q = 'SELECT si.by, si.t, si.id, si.low, si.typical FROM scan_items si'
    if market:
        q += " JOIN scans s ON s.kind = 's' AND s.by = si.by AND s.t = si.t WHERE s.market = ?"
    for by, t, i, low, typical in db.execute(q, args):
        e = out.get(i)
        days[i].add(t // DAY)
        if e is None:
            e = out.setdefault(i, {})
        if typical and t >= e.get('typ_t', 0):
            e['typ'], e['typ_t'] = typical, t
        if low and t >= e.get('low_t', 0):
            e['low'], e['low_t'] = low, t

    final = {}
    for i, e in out.items():
        r = {}
        if e.get('cov_sweep'):
            r['sold'] = round(e['sold_sweep'] * DAY / e['cov_sweep'], 1)
            r['hrs'] = round(e['cov_sweep'] / 3600, 1)
        elif e.get('sold_search') is not None and search_cov:
            r['sold'] = round(e['sold_search'] * DAY / search_cov, 1)
            r['hrs'] = round(search_cov / 3600, 1)
        for k in ('takedowns', 'reups', 'sellers', 'low'):
            if e.get(k) is not None:
                r[k] = e[k]
        if e.get('typ'):
            r['typ'] = e['typ']
        elif e.get('lows'):
            r['typ'] = int(statistics.median(e['lows']))
        r['days'] = len(days[i])
        # only what the game can't work out itself: sales, takedowns, re-ups or sellers (a scan's prices it has)
        if any(k in r for k in ('sold', 'takedowns', 'reups', 'sellers')):
            final[i] = r
    return final
