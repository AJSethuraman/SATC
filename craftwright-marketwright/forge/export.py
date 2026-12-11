"""The Forge's market figures, every item, for looking at off the game: what it sells a day (takedowns taken off),
its usual price, and how many are listed, now and each day. The job `market` (remote.py ask market) sends this back.

    market(store, now=None) -> { t, counts, items: { id: { ...analyze.items fields..., listed, listed_t,
                                                          daily: [[day, typical, listed], ...] } } }
    text(store, now=None)   -> the same, as JSON squeezed with zlib and written in base64 on one line
    supply(store, market)   -> { id: (listed, listed_t, daily) }: what market() adds, and the brain carries (brain.py)
    scans(store, market)    -> { id: [(t, typical), ...] }: each full scan's price of it, the last SCAN_DAYS days
    scan_listed(store, market) -> { id: [(t, listed), ...] }: how many each of those scans had up, the same scans

`listed` is from the newest full scan that had the item; sweeps are left out of it, since a sweep's count wobbles by
hundreds a minute (analyze.py, Runecloth, 6 Dec 2026). A day's typical and listed are the middle of that day's scans.
"""
import base64
import json
import statistics
import time
import zlib
from collections import defaultdict

import analyze

DAY = 86400


def supply(store, market=None, since=None):
    """Each item's listed count from the newest full scan that had it, and each day's middle typical and listed:
    { id: (listed, listed_t, [[day, typical, listed], ...]) }. One auction house's scans with `market`. With `since`
    (a time), only the days from that time's day on, and only those days' rows are read: the archive keeps every scan
    ever sent, and whoever wants the last few days shouldn't walk all of it. The listed count is the newest whenever
    it was."""
    sql = 'SELECT si.t, si.id, si.typical, si.listed FROM scan_items si'
    where, args = [], []
    if market:
        # each scan once: ours are in `scans` twice, its prices (s) and its listings (p), with the same by and t
        sql += " JOIN scans s ON s.by = si.by AND s.t = si.t AND s.kind = 's'"
        where, args = ['s.market = ?'], [market]
    newest = {}
    per_day = defaultdict(lambda: defaultdict(lambda: ([], [])))
    days_where, days_args = list(where), list(args)
    if since is not None:
        days_where.append('si.t >= ?')
        days_args.append(int(since) // DAY * DAY)
        # the newest listed, asked for on its own: one row an item
        q = 'SELECT si.id, MAX(si.t), si.listed FROM scan_items si' + sql.partition('scan_items si')[2]
        q += ' WHERE ' + ' AND '.join(where + ['si.listed IS NOT NULL']) + ' GROUP BY si.id'
        for i, t, listed in store.db.execute(q, args):
            newest[i] = (t, listed)
            per_day[i]      # an item with no scan in those days still has its listed count
    if days_where:
        sql += ' WHERE ' + ' AND '.join(days_where)
    for t, i, typical, listed in store.db.execute(sql, days_args):
        if since is None and listed is not None and t >= newest.get(i, (0, 0))[0]:
            newest[i] = (t, listed)
        typs, lis = per_day[i][t // DAY]
        if typical and typical > 0:
            typs.append(typical)
        if listed is not None:
            lis.append(listed)
    out = {}
    for i, days in per_day.items():
        daily = [[d, int(statistics.median(typs)) if typs else None, int(statistics.median(lis)) if lis else None]
                 for d, (typs, lis) in sorted(days.items())]
        t, listed = newest.get(i, (None, None))
        out[i] = (listed, t, daily)
    return out


SCAN_DAYS = 2      # today and yesterday, each scan: the day's range, how long a price has held, a scan that stands alone
SCAN_CAP = 96      # the newest this many scans of an item at most, so a day of reloads can't swell the brain


def vendor(store):
    """Each item's vendor price as the latest scan read it: {id: (sell, since, before)}, since the first scan that
    read that price, before the price until then (None: no other seen)."""
    out = {}
    for i, since, sell in store.db.execute('SELECT id, since, sell FROM vendor ORDER BY id, since'):
        prev = out.get(i)
        out[i] = (sell, since, prev[0] if prev else None)
    return out


def scans(store, market=None, now_day=None):
    """Each item's price at every full scan of the last SCAN_DAYS UTC days (today: the newest scan's day, or now_day):
    { id: [(t, typical), ...] }, oldest first, the newest SCAN_CAP. A day's middle hides its path: on 7 Dec 2026 Vulture
    Gizzard's middle was 3g 50s and its last scan 2g 19s, and nothing said which was the odd one (the owner: "if the
    price truly seemed to be 3.5g at one point, spikes, smoothing, etc is the kind of data is potentially useful")."""
    return {i: [(t, typ) for t, typ, _n in pts] for i, pts in _scan_rows(store, market, now_day).items()}


def scan_listed(store, market=None, now_day=None):
    """How many of each item every scan scans() keeps had listed: { id: [(t, listed), ...] }, the same scans in the same
    order (listed None where the scan didn't say). The supply beside the price, every few hours (the owner, 8 Dec 2026:
    "it wouldn't be a bad idea to just show graphs like we would every few hours where we can with the supply side
    too"); a day's middle (supply) hides a pile posted and bought in an afternoon."""
    return {i: [(t, n) for t, _typ, n in pts] for i, pts in _scan_rows(store, market, now_day).items()}


def _scan_rows(store, market=None, now_day=None):
    """{ id: [(t, typical, listed), ...] }, the scans that scans() and scan_listed() are of."""
    src = ' FROM scan_items si'
    where, args = ['si.typical > 0'], []
    if market:
        src += " JOIN scans s ON s.by = si.by AND s.t = si.t AND s.kind = 's'"
        where, args = where + ['s.market = ?'], [market]
    # only those days' rows are read: the archive keeps every scan ever sent, and this is asked at every brain
    last = now_day
    if last is None:
        newest = store.db.execute('SELECT MAX(si.t)' + src + ' WHERE ' + ' AND '.join(where), args)
        newest = next(iter(newest))[0]
        if newest is None:
            return {}
        last = newest // DAY
    since = (last - SCAN_DAYS + 1) * DAY
    where, args = where + ['si.t >= ?', 'si.t < ?'], args + [since, (last + 1) * DAY]
    out = defaultdict(dict)
    for t, i, typical, listed in store.db.execute('SELECT si.t, si.id, si.typical, si.listed' + src + ' WHERE '
                                                  + ' AND '.join(where), args):
        if since <= t < (last + 1) * DAY:
            out[i][t] = (typical, listed)      # two copies of one scan (a guildmate's passed on twice) count once
    return {i: [(t, typ, n) for t, (typ, n) in sorted(pts.items())[-SCAN_CAP:]] for i, pts in out.items()}


def busiest(store):
    """The auction house with the most full scans: the one the `market` job answers for."""
    r = store.db.execute("SELECT market, COUNT(*) n FROM scans WHERE kind = 's' GROUP BY market ORDER BY n DESC, "
                         "market LIMIT 1").fetchone()
    return r[0] if r else None


def market(store, now=None, market=None):
    """One auction house's figures (the busiest, without `market`): two houses' are never blended."""
    now = int(now or time.time())
    market = market or busiest(store)
    out = analyze.items(store, market, now=now) if market else {}
    for i, (listed, t, daily) in (supply(store, market).items() if market else ()):
        e = out.setdefault(i, {})
        if listed is not None:
            e['listed'], e['listed_t'] = listed, t
        e['daily'] = daily
    for i, pts in (scans(store, market).items() if market else ()):
        out.setdefault(i, {})['scans'] = pts
    return {'t': now, 'market': market, 'counts': store.counts(), 'items': {str(i): e for i, e in out.items()}}


def text(store, now=None):
    raw = json.dumps(market(store, now), separators=(',', ':'), default=list).encode('utf-8')
    return base64.b64encode(zlib.compress(raw, 9)).decode('ascii')


def read(text_):
    """The dict back from text()."""
    return json.loads(zlib.decompress(base64.b64decode(text_.strip())).decode('utf-8'))
