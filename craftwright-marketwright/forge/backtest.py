"""Are the Forge's sales figures right about the real auction house? Two references it didn't make itself:

  1. The searches. Craftwright searches some items over and over (flips, the watch list). A search reads every
     listing, so between two searches it knows which units left, and which of those were sold (the cheapest went)
     and which taken down (a dearer one went while a cheaper one stayed). For each pair of our full scans that an
     item's searches span most of (COVER), this sets the units the searches saw leave inside it beside the units
     the Forge saw leave between the two scans, and the sales from each.
  2. Your own sales, from the auction house's mail. Your own listings are the only ones a full scan names you on.
     Each of yours the Forge saw leave early is either one you sold (the mail says so) or one you took down.

    python backtest.py --data C:\\Users\\<you>\\Marketwright-Forge [--market -Horde] [--names The,Alt]

Reads archive.sqlite and the newest saved file in raw\\ (for your sales); changes nothing. The owner, 6 Dec 2026:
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
    share = _shares(db, mk)
    buys = buys or {}
    rows = []
    for i, srch in _searched(db, mk).items():
        r = {'id': i, 'pairs': 0, 'minutes': 0, 'search_sold': 0, 'search_down': 0, 'own': 0, 'forge_gone': 0,
             'forge_sold': 0.0, 'banded': 0}
        sh = share.get(i, share.get(None))
        for a, b in sorted(gaps):
            inside = [x for x in srch if a - EDGE <= x[0] <= b + EDGE]
            if len(inside) < 2 or (inside[-1][0] - inside[0][0]) < COVER * (b - a):
                continue
            for (_, _, x0), (_, k1, x1) in zip(inside, inside[1:]):
                s_, d_ = analyze.search_units(k1, analyze.parse_listings(x0), analyze.parse_listings(x1))
                r['search_sold'] += s_
                r['search_down'] += d_
            gone = gaps[(a, b)].get(i, 0)
            r['banded'] += banded.get((a, b), {}).get(i, 0)
            r['own'] += sum(n for t, n in buys.get(i, ()) if inside[0][0] <= t <= inside[-1][0])
            r['pairs'] += 1
            r['minutes'] += round((b - a) / 60)
            r['forge_gone'] += gone
            r['forge_sold'] += gone * (1 - sh) if sh is not None else 0
        if r['pairs']:
            r['forge_sold'] = round(r['forge_sold'], 1)
            rows.append(r)
    tot = {k: round(sum(r[k] for r in rows), 1)
           for k in ('search_sold', 'search_down', 'own', 'forge_gone', 'forge_sold', 'banded')}
    return rows, tot


def _shares(db, mk):
    """The takedown share the Forge uses: per item (None: across all)."""
    per = defaultdict(list)
    for t, i, kind, text in db.execute('SELECT t, id, kind, listings FROM searches WHERE market = ?', (mk,)):
        per[i].append((t, kind, text))
    out, S, D = {}, 0, 0
    for i, r in per.items():
        r.sort()
        s = d = 0
        for (_, _, x0), (_, k1, x1) in zip(r, r[1:]):
            a, b = analyze.search_units(k1, analyze.parse_listings(x0), analyze.parse_listings(x1))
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
                except ValueError:
                    continue
                mine[key] += 1
                bands[key] = int(p[4])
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
        print('   %7s %8s %6s | %11s %9s %11s | %10s %10s %10s' % (
            'item', 'minutes', 'pairs', 'search sold', 'your buys', 'search down', 'forge gone', 'forge sold', 'banded'))
        for r in sorted(rows, key=lambda r: -(r['search_sold'] + r['search_down'] + r['forge_gone'])):
            print('   %7d %8d %6d | %11d %9d %11d | %10d %10s %10d' % (
                r['id'], r['minutes'], r['pairs'], r['search_sold'], r['own'], r['search_down'], r['forge_gone'],
                r['forge_sold'], r['banded']))
        print('   all: searches saw %d leave (%d sold, %d of them your own buys); the Forge saw %d leave (%.0f sold), '
              '%d under the banded rule' % (tot['search_sold'] + tot['search_down'], tot['search_sold'], tot['own'],
                                           tot['forge_gone'], tot['forge_sold'], tot['banded']))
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
