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
# Every look at the house together (the owner, 6 Dec 2026: "It should all be used together not disparately"):
# sweeps (about once a minute), full scans (ours and guildmates', every 15 minutes each), one timeline per item.
#
#   * Two looks close together (SHORT_GAP): the sweep rules above, whoever took them.
#   * Two looks far apart (up to LONG_MAX): a listing gone may have run out, been taken down, or sold. Between two of
#     our own full scans each listing is read: one whose time left said it couldn't have run out in the gap was sold
#     or taken down, and the share taken down is what the searches saw for that item (or all items). Between other
#     looks (a guildmate's scans, item totals only), the drop counts at the share of drops that were sales between
#     our own scans. With nothing to learn those shares from, a long gap isn't counted.
#   * Sales a day are weighed by how busy each hour of the day is (from the close looks), so evening hours don't
#     speak for the whole day.
#   * Gear with versions ("of the Bear") is counted differently by sweeps and scans; an item whose sweep and scan
#     disagree a moment apart is read from sweeps only.

SHORT_GAP = 20 * 60   # scans come every 15 minutes; a little late shouldn't break the chain
LONG_MAX = 2 * DAY    # further apart than this: not counted at all
AGREE_WITHIN = 5 * 60 # a sweep and a scan this close are compared to see whether the item reads the same in both
WINDOW = 14 * DAY     # the last two weeks, as Marketwright's own count
SHARE_MIN = 10        # units of searched sales and takedowns before an item's own share is used
GLOBAL_MIN = 50       # ... and across all items before any share is
WEIGH_MIN = 50        # units sold in close looks before the hours of the day are weighed
# The least time a listing can have left in each band (warcraft.wiki.gg Enum.AuctionHouseTimeLeftBand: Short 30
# minutes, Medium 2 hours, Long 12 hours, Very long 2 days). Band 0 is Short.
BAND_LEAST = {0: 0, 1: 30 * 60, 2: 2 * 3600, 3: 12 * 3600}


def search_units(kind, before, after):
    """Two searches of one item: (units sold, units taken down)."""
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
    sold = down = 0
    for k, q in a.items():
        gone = q - b.get(k, 0)
        if gone <= 0:
            continue
        if cheapest is None or k[1] <= cheapest:
            sold += gone
        elif not _expiring(kind, left.get(k)):
            down += gone
    return sold, down


def scan_listings(text, very_long=4):
    """A full scan of ours, listing by listing ('key,count,buyout,minBid,timeLeft,owner'):
    { id: { (count, buyout): [band, ...] } }. Band 0 is Short; the game's numbers run to very_long."""
    out = defaultdict(lambda: defaultdict(list))
    shift = (very_long or 4) - 3
    for line in (text or '').split('\n')[1:]:
        p = line.split(',')
        if len(p) < 5:
            continue
        try:
            i, n, buy, tl = int(p[0]), int(p[1]), int(float(p[2])), int(p[4])
        except ValueError:
            continue
        out[i][(n, buy)].append(max(0, min(3, tl - shift)))
    return out


def listing_gap(a, b, gap):
    """Two of our full scans `gap` seconds apart (scan_listings): per item, units gone that couldn't have run out
    (sold or taken down). Of a group of the same count and price, the ones gone are taken to be the shortest-lived:
    never more counted than could be."""
    out = {}
    for i, groups in a.items():
        units = 0
        later = b.get(i, {})
        for key, bands in groups.items():
            gone = len(bands) - len(later.get(key, ()))
            if gone <= 0:
                continue
            for band in sorted(bands)[:gone]:
                if BAND_LEAST[band] >= gap:
                    units += key[0]
        if units:
            out[i] = units
    return out


def _hour(t):
    return (t % DAY) // 3600


def _spread(a, b, w):
    """Seconds from a to b, each weighed by its hour's weight w[h]."""
    total, t = 0.0, a
    while t < b:
        nxt = min(b, (t // 3600 + 1) * 3600)
        total += (nxt - t) * w[_hour(t)]
        t = nxt
    return total


def _p_scans(db, mk, since):
    """Our full scans listing by listing, newest last: [(t, text, very_long)]."""
    import pack
    out = []
    for t, enc, data in db.execute("SELECT t, enc, data FROM scans WHERE kind = 'p' AND market = ? AND t >= ? "
                                   "ORDER BY t", (mk, since)):
        out.append((t, enc, data))
    return out


_GAPS = {}   # (archive, market, a, b) -> listing_gap: a pair of our scans never changes


def market_items(store, mk, now=None):
    import bisect
    import pack
    db = store.db
    if now is None:
        now = max([r[0] or 0 for r in db.execute(
            'SELECT MAX(t) FROM sweeps WHERE market = ? UNION SELECT MAX(t) FROM scans WHERE market = ?', (mk, mk))]
            + [0])
    since = now - WINDOW
    days = defaultdict(set)

    # --- sweeps: which reached the end of the list, and each item's changes
    sweeps = db.execute('SELECT t, full FROM sweeps WHERE market = ? AND t >= ? ORDER BY t', (mk, since)).fetchall()
    whole = [t for t, f in sweeps if f != 2]
    events = defaultdict(list)          # id -> [(t, source, low, listed)]
    for t, i, low, listed in db.execute('SELECT t, id, low, listed FROM sweep_rows WHERE market = ? AND t >= ?',
                                        (mk, since)):
        events[i].append((t, 'w', low, listed))
        days[i].add(t // DAY)

    # --- scans (ours and guildmates'), item totals; an item a scan doesn't have is listed 0 at it
    scans = db.execute("SELECT by, t FROM scans WHERE kind = 's' AND market = ? AND t >= ? ORDER BY t",
                       (mk, since)).fetchall()
    scan_times = sorted({t for _, t in scans})
    last_ids = {}
    scan_vals = defaultdict(dict)       # id -> { t: listed } (to see whether sweep and scan agree)
    for by, t in scans:
        ids = set()
        for i, low, listed in db.execute('SELECT id, low, listed FROM scan_items WHERE by = ? AND t = ?', (by, t)):
            ids.add(i)
            events[i].append((t, 's', low, listed))
            scan_vals[i][t] = listed
            days[i].add(t // DAY)
        for i in last_ids.get(by, set()) - ids:
            events[i].append((t, 's', None, 0))
            scan_vals[i][t] = 0
        last_ids[by] = ids

    # --- does an item read the same in a sweep and a scan a moment apart? (gear doesn't)
    def agrees(i):
        evs = sorted((e for e in events[i] if e[1] == 'w'), key=lambda e: e[0])
        if not evs or not scan_vals.get(i):
            return None
        times = [e[0] for e in evs]
        yes = no = 0
        for t, listed in scan_vals[i].items():
            k = bisect.bisect_right(times, t) - 1
            # the sweep's figure then: its last change at or before, if a whole sweep came within AGREE_WITHIN
            w = bisect.bisect_right(whole, t) - 1
            if k < 0 or w < 0 or t - whole[w] > AGREE_WITHIN:
                continue
            sl = evs[k][3] or 0
            if abs(sl - listed) <= max(2, 0.05 * max(sl, listed)):
                yes += 1
            else:
                no += 1
        if yes + no == 0:
            return None
        return yes >= 4 * no

    # --- the share of gone that was taken down, from the searches
    share_item, sold_all, down_all = {}, 0, 0
    per = defaultdict(list)
    for t, i, kind, text in db.execute('SELECT t, id, kind, listings FROM searches WHERE market = ? AND t >= ?',
                                       (mk, since)):
        per[i].append((t, kind, text))
    for i, rows in per.items():
        rows.sort()
        s = d = 0
        prev = None
        for t, kind, text in rows:
            ls = parse_listings(text)
            if prev is not None:
                a, b = search_units(kind, prev, ls)
                s, d = s + a, d + b
            prev = ls
        sold_all, down_all = sold_all + s, down_all + d
        if s + d >= SHARE_MIN:
            share_item[i] = d / (s + d)
    share_all = down_all / (sold_all + down_all) if sold_all + down_all >= GLOBAL_MIN else None

    def down_share(i):
        return share_item.get(i, share_all)

    # --- every look's time (whole sweeps and scans look at every item); stretches close and far
    looks = sorted(set(whole) | set(scan_times))
    close, far = [], []
    for k in range(1, len(looks)):
        a, b = looks[k - 1], looks[k]
        if b - a <= SHORT_GAP:
            close.append((a, b))
        elif b - a <= LONG_MAX:
            far.append((a, b))
    sweep_close = [(whole[k - 1], whole[k]) for k in range(1, len(whole)) if whole[k] - whole[k - 1] <= SHORT_GAP]

    # --- our own scans listing by listing, far apart: units that couldn't have run out, per item
    p_times = {}
    for t, enc, data in _p_scans(db, mk, since):
        p_times[t] = (enc, data)
    far_listing = {}                    # (a, b) -> { id: units sold or taken down }
    for a, b in far:
        if a in p_times and b in p_times:
            key = (store.path, mk, a, b)    # two scans read once: 300,000 rows each
            if key not in _GAPS:
                ta = pack.unpack(*p_times[a])
                tb = pack.unpack(*p_times[b])
                _GAPS[key] = listing_gap(scan_listings(ta), scan_listings(tb), b - a) if ta and tb else None
            if _GAPS[key] is not None:
                far_listing[(a, b)] = _GAPS[key]

    # --- the share of a far drop that was sales: from our own scans' far stretches (items' totals at both ends)
    total_at = {}
    for i, evs in events.items():
        for t, src, low, listed in evs:
            if src == 's' and t in p_times:
                total_at[(i, t)] = listed
    ratio_num, ratio_den = defaultdict(float), defaultdict(float)
    for (a, b), units in far_listing.items():
        for i in set(units) | {i for (i, t) in total_at if t == a}:
            drop = (total_at.get((i, a)) or 0) - (total_at.get((i, b)) or 0)
            sh = down_share(i)
            if drop <= 0 or sh is None:
                continue
            ratio_num[i] += units.get(i, 0) * (1 - sh)
            ratio_den[i] += drop
    rn, rd = sum(ratio_num.values()), sum(ratio_den.values())
    ratio_all = min(1.0, rn / rd) if rd >= GLOBAL_MIN else None

    def ratio(i):
        if ratio_den.get(i, 0) >= SHARE_MIN:
            return min(1.0, ratio_num[i] / ratio_den[i])
        return ratio_all

    # far stretches that can be counted at all
    usable_far = [(a, b) for a, b in far if ((a, b) in far_listing and share_all is not None)
                  or ((a, b) not in far_listing and ratio_all is not None)]
    far_set = set(usable_far)

    # --- each item along its own timeline
    fulls = [t for t, f in sweeps if f == 1]
    out = {}
    hour_sold = defaultdict(float)
    order = lambda e: (e[0], e[1])
    for i, evs in events.items():
        ws = sorted((e for e in evs if e[1] == 'w'), key=order)
        # the first sweep after loading has every item listed: one it doesn't have is gone (listed 0) at it
        if ws and fulls:
            at = {e[0] for e in ws}
            wt = [e[0] for e in ws]
            for ft in fulls:
                k = bisect.bisect_left(wt, ft) - 1
                if ft not in at and k >= 0 and (ws[k][3] or 0) > 0:
                    evs.append((ft, 'w', None, 0))
            ws = sorted((e for e in evs if e[1] == 'w'), key=order)
        if not ws or agrees(i):
            own, times = sorted(evs, key=order), looks          # scans only, or sweeps and scans read the same
        else:
            own, times = ws, whole                              # gear, or not yet seen to agree: sweeps alone
        sold_close = sold_far = 0.0
        cur = None                       # (t, low, listed)
        for t, src, low, listed in own:
            if cur is not None and cur[2] is not None and listed is not None:
                k = bisect.bisect_left(times, t) - 1
                p = max(times[k], cur[0]) if k >= 0 else cur[0]
                gap = t - p
                plow, plisted = cur[1], cur[2]
                if gap <= SHORT_GAP:
                    if 0 < listed < plisted and plow and low and low <= plow * JUMP:
                        sold_close += plisted - listed
                        hour_sold[_hour(t)] += plisted - listed
                elif (p, t) in far_set and (p, t) not in far_listing and listed < plisted:
                    r = ratio(i)
                    if r is not None:
                        sold_far += (plisted - listed) * r
            cur = (t, low if low else (cur[1] if cur else None), listed)
        # our own scans far apart: listing by listing
        if times is looks:
            for (a, b), units in far_listing.items():
                if (a, b) in far_set and i in units:
                    sh = down_share(i)
                    if sh is not None:
                        sold_far += units[i] * (1 - sh)
        e = out.setdefault(i, {})
        e['sold_close'], e['sold_far'], e['melded'] = sold_close, sold_far, times is looks
        last = own[-1] if own else None
        if last and last[2] and last[3]:
            e['low'], e['low_t'] = last[2], last[0]
        e['lows'] = [x[2] for x in own if x[2] and x[3]]

    # --- how busy each hour of the day is, from the close looks
    hour_cov = defaultdict(float)
    for a, b in close:
        t = a
        while t < b:
            nxt = min(b, (t // 3600 + 1) * 3600)
            hour_cov[_hour(t)] += nxt - t
            t = nxt
    w = defaultdict(lambda: 1.0)
    if sum(hour_sold.values()) >= WEIGH_MIN:
        rates = {h: hour_sold[h] / hour_cov[h] for h in hour_cov if hour_cov[h] >= 3600}
        if rates:
            mean = sum(rates.values()) / len(rates)
            if mean > 0:
                for h, r in rates.items():
                    w[h] = max(0.2, r / mean)

    cov = {
        True: (sum(b - a for a, b in close), sum(b - a for a, b in usable_far),
               sum(_spread(a, b, w) for a, b in close) + sum(_spread(a, b, w) for a, b in usable_far)),
        False: (sum(b - a for a, b in sweep_close), 0, sum(_spread(a, b, w) for a, b in sweep_close)),
    }
    for i, e in out.items():
        c_close, c_far, weighed = cov[e['melded']]
        e['days'] = days[i]
        if weighed > 0:
            sold = e['sold_close'] + e['sold_far']
            e['sold'] = round(sold * DAY / weighed, 1)
            e['hrs'] = round((c_close + c_far) / 3600, 1)
            e['hrs_close'] = round(c_close / 3600, 1)
            e['est'] = round(e['sold_far'] / sold, 2) if sold else 0
    return out


def items(store, market=None, now=None):
    db = store.db
    where, args = ('WHERE market = ?', (market,)) if market else ('', ())
    markets = sorted({r[0] for r in db.execute(
        'SELECT market FROM sweeps ' + where + ' UNION SELECT market FROM scans ' + where +
        ' UNION SELECT market FROM searches ' + where, args * 3) if r[0]})
    out = {}
    days = defaultdict(set)
    for mk in markets:
        for i, e in market_items(store, mk, now).items():
            o = out.setdefault(i, {})
            o.update({k: v for k, v in e.items() if k not in ('days',)})
            days[i] |= e['days']

    # searches: takedowns, re-ups, sellers, and the lowest when it's newest
    per = defaultdict(list)
    for t, i, kind, text in db.execute('SELECT t, id, kind, listings FROM searches ' + where, args):
        per[i].append((t, kind, text))
        days[i].add(t // DAY)
    for i, rows in per.items():
        sold, takedowns, reups, sellers = search_stats(rows)
        e = out.setdefault(i, {})
        e['takedowns'], e['reups'], e['sellers'] = takedowns, reups, sellers
        t_last = max(r[0] for r in rows)
        ls = [l for l in parse_listings(max(rows)[2]) if not _own(l[2])]
        if ls and t_last >= e.get('low_t', 0):
            e['low'], e['low_t'] = min(l[0] for l in ls), t_last

    # scans: the typical price, and the lowest when it's newest
    q = 'SELECT si.by, si.t, si.id, si.low, si.typical FROM scan_items si'
    if market:
        q += " JOIN scans s ON s.kind = 's' AND s.by = si.by AND s.t = si.t WHERE s.market = ?"
    for by, t, i, low, typical in db.execute(q, args):
        e = out.setdefault(i, {})
        days[i].add(t // DAY)
        if typical and t >= e.get('typ_t', 0):
            e['typ'], e['typ_t'] = typical, t
        if low and t >= e.get('low_t', 0):
            e['low'], e['low_t'] = low, t

    final = {}
    for i, e in out.items():
        r = {}
        for k in ('sold', 'hrs', 'hrs_close', 'est', 'takedowns', 'reups', 'sellers', 'low'):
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
