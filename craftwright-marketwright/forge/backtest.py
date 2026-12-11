"""Are the Forge's sales figures right about the real auction house? Two references it didn't make itself:

  1. The searches. Craftwright searches some items over and over (flips, the watch list). A search reads every
     listing, so between two searches it knows which units left, and which of those were sold (the cheapest went)
     and which taken down (a dearer one went while a cheaper one stayed). For each pair of our full scans that an
     item's searches span most of (COVER), this sets the units the searches saw leave inside it beside the units
     the Forge saw leave between the two scans, and the sales from each.
  2. Your own sales, from the auction house's mail. Your own listings are the only ones a full scan names you on.
     Each of yours the Forge saw leave early is either one you sold (the mail says so) or one you took down.

    python backtest.py --data C:\\Users\\<you>\\Marketwright-Forge [--market -Horde] [--names The,Alt]

Reads archive.sqlite and the newest saved file in raw\\ (for your sales). No scan, search or sale is changed; what
left between each pair of our scans is kept in the archive once worked out (its gaps and gaps_banded tables), as the
Forge itself keeps it. The owner, 6 Dec 2026:
"Back testing in this case indicates knowing our calcs are reasonable in real world".
"""
import argparse
import glob
import gzip
import os
import sys
import time
from collections import defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import analyze  # noqa: E402
import luasv  # noqa: E402
import pack  # noqa: E402
from store import Store  # noqa: E402

COVER = 0.8   # a pair of our scans is compared only where the item's searches span this much of it
EDGE = 60     # ... a search this far outside the pair still counts as at its edge


def _searched(db, mk):
    """{ id: [(t, kind, listings)] } for items searched at least twice."""
    per = defaultdict(list)
    for t, i, kind, text in db.execute('SELECT t, id, kind, listings FROM searches WHERE market = ?', (mk,)):
        per[i].append((t, kind, text))
    return {i: sorted(r) for i, r in per.items() if len(r) >= 2}


def against_searches(store, mk, buys=None):
    """For each pair of our full scans and each item whose searches cover most of it (COVER): the units the searches
    saw sold and taken down inside the pair, beside the units the Forge saw leave early and its sales from them.
    buys: your own buys ({ id: [(t, n)] }, own_buys): a search sees them leave as sold, so they're counted apart
    ('own') and taken off the market's. 'banded' is the Forge's count under listing_gap's banded rule.
    Returns (rows, totals); a row per item, its pairs summed."""
    db = store.db
    looks = sorted({t for (t,) in db.execute("SELECT t FROM scans WHERE kind = 'p' AND market = ?", (mk,))})
    p_times = {t: (e, d) for t, e, d in analyze._p_scans(db, mk, 0)}
    pairs = [(looks[k - 1], looks[k]) for k in range(1, len(looks)) if looks[k] - looks[k - 1] <= analyze.LONG_MAX]
    gaps = analyze._listing_gaps(store, mk, pairs, p_times)
    banded = analyze._listing_gaps(store, mk, pairs, p_times, banded=True)
    share, old = _shares(db, mk), _shares_old(db, mk)
    buys = buys or {}
    rows = []
    for i, srch in _searched(db, mk).items():
        r = {'id': i, 'pairs': 0, 'minutes': 0, 'search_sold': 0, 'search_down': 0, 'own': 0, 'forge_gone': 0,
             'forge_sold': 0.0, 'banded': 0, 'old_sold': 0.0, 'close_search': 0, 'close_forge': 0.0}
        sh = share.get(i, share.get(None)) or 0.0    # none learned: none taken off (market_items' down_share)
        sh_old = old.get(i, old.get(None))
        for a, b in sorted(gaps):
            inside = [x for x in srch if a - EDGE <= x[0] <= b + EDGE]
            if len(inside) < 2 or (inside[-1][0] - inside[0][0]) < COVER * (b - a):
                continue
            pair_sold = 0
            for (t0, _, x0), (t1, k1, x1) in zip(inside, inside[1:]):
                s_, d_ = analyze.search_units(k1, analyze.parse_listings(x0), analyze.parse_listings(x1), dt=t1 - t0)
                r['search_sold'] += s_
                r['search_down'] += d_
                pair_sold += s_
            gone = gaps[(a, b)].get(i, 0)
            r['banded'] += banded.get((a, b), {}).get(i, 0)
            r['own'] += sum(n for t, n in buys.get(i, ()) if inside[0][0] <= t <= inside[-1][0])
            r['pairs'] += 1
            r['minutes'] += round((b - a) / 60)
            r['forge_gone'] += gone
            r['forge_sold'] += gone * (1 - sh)
            r['old_sold'] += gone * (1 - sh_old) if sh_old is not None else 0
            if b - a <= analyze.SHORT_GAP:     # the pairs sales a day now come from (analyze.RATE_CLOSE)
                r['close_search'] += pair_sold
                r['close_forge'] += gone * (1 - sh)
        if r['pairs']:
            for k in ('forge_sold', 'old_sold', 'close_forge'):
                r[k] = round(r[k], 1)
            rows.append(r)
    tot = {k: round(sum(r[k] for r in rows), 1)
           for k in ('search_sold', 'search_down', 'own', 'forge_gone', 'forge_sold', 'banded', 'old_sold',
                     'close_search', 'close_forge')}
    return rows, tot


def _shares(db, mk):
    """The takedown share the Forge uses: per item (None: across all, when there is one), worked out by the same
    analyze.search_shares as analyze.market_items: from the searches of the last analyze.WINDOW before the newest
    scan or sweep, your own buys (the archive's) taken off, and only the relists a full scan can't tell from a
    sale, since listing_gap's cheapest rule has the dearer ones gone out of `gone` already."""
    since = max([r[0] or 0 for r in db.execute(
        'SELECT MAX(t) FROM sweeps WHERE market = ? UNION SELECT MAX(t) FROM scans WHERE market = ?', (mk, mk))]
        + [0]) - analyze.WINDOW
    per = defaultdict(list)
    for t, i, kind, text in db.execute('SELECT t, id, kind, listings FROM searches WHERE market = ? AND t >= ?',
                                       (mk, since)):
        per[i].append((t, kind, text))
    buys = analyze.own_buys(db, mk)
    out, share_all, _ = analyze.search_shares(per, lambda i, a, b: sum(n for t, n in buys.get(i, ()) if a < t <= b))
    if share_all is not None:
        out[None] = share_all
    return out


def _shares_old(db, mk):
    """The takedown share the Forge used until 8 Dec 2026, to set beside the new: every pair of searches however far
    apart, and an item's own share alone from SHARE_MIN units. (Its search_units is today's: relists and running out
    read the new way in both, as is a price a listing joined.)"""
    per = defaultdict(list)
    for t, i, kind, text in db.execute('SELECT t, id, kind, listings FROM searches WHERE market = ?', (mk,)):
        per[i].append((t, kind, text))
    out, S, D = {}, 0, 0
    for i, r in per.items():
        r.sort()
        s = d = 0
        for (t0, _, x0), (t1, k1, x1) in zip(r, r[1:]):
            a, b = analyze.search_units(k1, analyze.parse_listings(x0), analyze.parse_listings(x1), dt=t1 - t0)
            s, d = s + a, d + b
        S, D = S + s, D + d
        if s + d >= analyze.SHARE_MIN:
            out[i] = d / (s + d)
    if S + D >= analyze.GLOBAL_MIN:
        out[None] = D / (S + D)
    return out


def _newest(raw_dir):
    files = sorted(glob.glob(os.path.join(raw_dir, 'Marketwright-*.lua.gz')), key=os.path.getmtime)
    if not files:
        return {}
    with gzip.open(files[-1], 'rb') as f:
        return luasv.loads(f.read().decode('latin-1')).get('MarketwrightDB') or {}


def own_buys(raw_dir, mk):
    """Your own auction house buys in this market from the newest saved file (Marketwright keeps them 30 days, for
    what things cost you): { id: [(t, n)] }."""
    lots = ((_newest(raw_dir).get('lots') or {}).get(mk)) or {}
    out = defaultdict(list)
    for i, rows in lots.items():
        for r in (rows.values() if isinstance(rows, dict) else rows):
            if isinstance(r, dict) and r.get('how') == 'bought' and r.get('t') and r.get('n'):
                out[int(i)].append((int(r['t']), int(r['n'])))
    return dict(out)


def own_sales(raw_dir):
    """Your auction sales from the newest saved file: [(t, id or None, name, n)]."""
    files = sorted(glob.glob(os.path.join(raw_dir, 'Marketwright-*.lua.gz')), key=os.path.getmtime)
    if not files:
        return []
    with gzip.open(files[-1], 'rb') as f:
        sv = luasv.loads(f.read().decode('latin-1'))
    out = []
    for r in ((sv.get('MarketwrightDB') or {}).get('chars') or {}).values():
        sales = (r or {}).get('sales') or {}
        for s in (sales.values() if isinstance(sales, dict) else sales):
            if isinstance(s, dict) and not s.get('vendor') and s.get('t'):
                out.append((int(s['t']), s.get('id'), s.get('name'), int(s.get('n') or 1)))
    return sorted(out)


def against_own(store, mk, names, sales, mail_late=3 * 3600):
    """Your own listings the Forge saw leave early between two of our scans: how many the mail says sold. Returns
    { 'left': n, 'sold': n, 'no_id': sales without an item id (can't be matched) }."""
    db = store.db
    own = []
    prev = None
    for t, enc, data in analyze._p_scans(db, mk, 0):
        text = pack.unpack(enc, data) or ''
        mine = defaultdict(int)
        bands = {}
        for line in text.split('\n')[1:]:
            p = line.split(',')
            if len(p) >= 6 and p[5] in names:
                try:
                    key = (int(p[0]), int(p[1]), int(float(p[2])))
                    band = int(p[4])
                except (ValueError, OverflowError):
                    continue
                mine[key] += 1
                bands[key] = band
        if prev is not None and t - prev[0] <= analyze.LONG_MAX:
            for key, n in prev[1].items():
                gone = n - mine.get(key, 0)
                least = analyze.BAND_LEAST.get(max(0, min(3, prev[2][key] - 1)), 0)
                if gone > 0 and least >= t - prev[0]:
                    own.append((prev[0], t, key, gone))
        prev = (t, mine, bands)
    by_id = defaultdict(list)
    for s in sales:
        if s[1]:
            by_id[int(s[1])].append(s)
    left = sold = 0
    for a, b, (i, count, _), gone in own:
        left += gone
        hits = [s for s in by_id.get(i, []) if a <= s[0] <= b + mail_late and s[3] == count]
        sold += min(gone, len(hits))
    return {'left': left, 'sold': sold, 'no_id': sum(1 for s in sales if not s[1]), 'sales': len(sales)}


def cheapest_split(a, b, gap):
    """Two of our full scans (analyze.scan_listings) `gap` seconds apart: per stackable item, (units that could be
    sold, units pulled, the cheapest price each of a listing there in both). The game sells a stackable cheapest
    first, so units gone dearer than a listing that stayed weren't bought: pulled. Those gone at or under it could be
    sales. Counted as analyze.listing_gap(banded=True) counts gone, partial buys included. An item listed only one
    at a time is left out: a buyer picks which one."""
    from fractions import Fraction
    out = {}
    for i, groups in a.items():
        if not any(n > 1 for n, _ in groups):
            continue
        later = b.get(i, {})
        gone, new, stayed = defaultdict(list), defaultdict(list), []
        for key in set(groups) | set(later):
            bands, after = groups.get(key, ()), later.get(key, ())
            g, f = analyze._match(bands, after)
            each = Fraction(key[1], key[0]) if key[0] else key[1]
            if len(bands) > len(g):
                stayed.append(each)
            gone[each] += [(key[0], band) for band in g]
            new[each] += [(key[0], band) for band in f]
        floor = min(stayed) if stayed else None
        # a price whose listing was partly bought is still there too: a listing gone whole above it was pulled, and
        # what was bought of another partly bought above it could be sold (as analyze.listing_gap)
        part = [p for p, g in gone.items() if g and new.get(p) and analyze._remnant(g, new[p])]
        low = min(part) if part else None
        sale = pulled = 0
        for p, g in gone.items():
            if g:
                u = analyze._bought_down(g, new[p], gap)
                if floor is not None and p > floor:
                    pulled += u
                elif low is not None and p > low:
                    bought = analyze._bought_down(g, new[p], gap, False)
                    sale, pulled = sale + bought, pulled + u - bought
                else:
                    sale += u
        if sale or pulled:
            out[i] = (sale, pulled, min(stayed + part) if stayed or part else None)
    return out


def _ladder(ls, i, k=8):
    from fractions import Fraction
    by = defaultdict(int)
    for (n, buy), bands in ls.get(i, {}).items():
        by[Fraction(buy, n)] += n * len(bands)
    return ' '.join('%s:%d' % (round(float(p)), u) for p, u in sorted(by.items())[:k])


def gaps_text(store, mk, pairs=8, top=10, show=4):
    """The newest `pairs` pairs of our full scans SHORT_GAP or less apart, each split by cheapest_split: totals, the
    items with the most pulled, and the cheapest price tiers (copper each:units) before and after for the first few.
    Ids only: no names, the scans' owners included."""
    db = store.db
    rows = [(t, enc, data) for t, enc, data in analyze._p_scans(db, mk, 0)]
    chain = [k for k in range(1, len(rows)) if rows[k][0] - rows[k - 1][0] <= analyze.SHORT_GAP][-pairs:]
    lines = ['cheapest-first split of our full scans, %s: %d pairs' % (mk, len(chain))]
    tot_s = tot_p = 0
    for k in chain:
        (a, ea, da), (b, eb, db_) = rows[k - 1], rows[k]
        la = analyze.scan_listings(pack.unpack(ea, da))
        lb = analyze.scan_listings(pack.unpack(eb, db_))
        res = cheapest_split(la, lb, b - a)
        s = sum(v[0] for v in res.values())
        p = sum(v[1] for v in res.values())
        tot_s, tot_p = tot_s + s, tot_p + p
        lines.append('\npair %d %d (%d min): could be sold %d, pulled %d (%.0f%% of what left)' % (
            a, b, (b - a) // 60, s, p, 100.0 * p / max(1, s + p)))
        ranked = sorted(res.items(), key=lambda kv: -kv[1][1])[:top]
        for i, (sv, pv, floor) in ranked:
            lines.append('  item %d: left %d, could be sold %d, pulled %d, cheapest that stayed %s' % (
                i, sv + pv, sv, pv, round(float(floor)) if floor is not None else '-'))
        for i, _ in ranked[:show]:
            lines.append('    %d before %s' % (i, _ladder(la, i)))
            lines.append('    %d after  %s' % (i, _ladder(lb, i)))
    lines.append('\nall pairs: could be sold %d, pulled %d (%.0f%%)' % (tot_s, tot_p, 100.0 * tot_p / max(1, tot_s + tot_p)))
    return '\n'.join(lines) + '\n'


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--data', required=True)
    ap.add_argument('--market', default='-Horde')
    ap.add_argument('--names', default='', help="your characters' names, comma-separated, as a scan writes them")
    a = ap.parse_args(argv)
    st = Store(os.path.join(a.data, 'archive.sqlite'))
    try:
        rows, tot = against_searches(st, a.market, own_buys(os.path.join(a.data, 'raw'), a.market))
        print('1. Against the searches: %d items searched through most of a pair of our scans' % len(rows))
        print('   "your buys" are in "search sold"; "banded" is the Forge\'s gone under the banded rule')
        print('   "old sold" is the Forge\'s sales under the share it used until 8 Dec 2026; "close" the pairs 20 minutes')
        print('   or less apart, which sales a day now come from')
        print('   %7s %8s %6s | %11s %9s %11s | %10s %10s %10s %10s | %12s %11s' % (
            'item', 'minutes', 'pairs', 'search sold', 'your buys', 'search down', 'forge gone', 'old sold',
            'forge sold', 'banded', 'close search', 'close forge'))
        for r in sorted(rows, key=lambda r: -(r['search_sold'] + r['search_down'] + r['forge_gone'])):
            print('   %7d %8d %6d | %11d %9d %11d | %10d %10s %10s %10d | %12d %11s' % (
                r['id'], r['minutes'], r['pairs'], r['search_sold'], r['own'], r['search_down'], r['forge_gone'],
                r['old_sold'], r['forge_sold'], r['banded'], r['close_search'], r['close_forge']))
        print('   all: searches saw %d leave (%d sold, %d of them your own buys); the Forge saw %d leave (%.0f sold '
              'under the old share, %.0f now), %d under the banded rule' % (
                  tot['search_sold'] + tot['search_down'], tot['search_sold'], tot['own'], tot['forge_gone'],
                  tot['old_sold'], tot['forge_sold'], tot['banded']))
        print('   close pairs: searches saw %d sold, the Forge %.0f' % (tot['close_search'], tot['close_forge']))
        names = {n for n in a.names.split(',') if n}
        sales = own_sales(os.path.join(a.data, 'raw'))
        print()
        print('2. Against your own sales (%d in the newest saved file, %d without an item id)' % (
            len(sales), sum(1 for s in sales if not s[1])))
        if not names:
            print('   give --names to match your own listings')
        else:
            o = against_own(st, a.market, names, sales)
            print('   your listings the Forge saw leave early: %d; the mail says %d of them sold' % (o['left'], o['sold']))
    finally:
        st.close()
    return 0


if __name__ == '__main__':
    sys.exit(main())
