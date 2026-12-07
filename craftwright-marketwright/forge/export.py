"""The Forge's market figures, every item, for looking at off the game: what it sells a day (takedowns taken off),
its usual price, and how many are listed, now and each day. The job `market` (remote.py ask market) sends this back.

    market(store, now=None) -> { t, counts, items: { id: { ...analyze.items fields..., listed, listed_t,
                                                          daily: [[day, typical, listed], ...] } } }
    text(store, now=None)   -> the same, as JSON squeezed with zlib and written in base64 on one line
    supply(store, market)   -> { id: (listed, listed_t, daily) }: what market() adds, and the brain carries (brain.py)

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


def supply(store, market=None):
    """Each item's listed count from the newest full scan that had it, and each day's middle typical and listed:
    { id: (listed, listed_t, [[day, typical, listed], ...]) }. One auction house's scans with `market`."""
    sql = 'SELECT si.t, si.id, si.typical, si.listed FROM scan_items si'
    args = ()
    if market:
        # each scan once: ours are in `scans` twice, its prices (s) and its listings (p), with the same by and t
        sql += " JOIN scans s ON s.by = si.by AND s.t = si.t AND s.kind = 's' WHERE s.market = ?"
        args = (market,)
    newest = {}
    per_day = defaultdict(lambda: defaultdict(lambda: ([], [])))
    for t, i, typical, listed in store.db.execute(sql, args):
        if listed is not None and t >= newest.get(i, (0, 0))[0]:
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
    return {'t': now, 'market': market, 'counts': store.counts(), 'items': {str(i): e for i, e in out.items()}}


def text(store, now=None):
    raw = json.dumps(market(store, now), separators=(',', ':'), default=list).encode('utf-8')
    return base64.b64encode(zlib.compress(raw, 9)).decode('ascii')


def read(text_):
    """The dict back from text()."""
    return json.loads(zlib.decompress(base64.b64decode(text_.strip())).decode('utf-8'))
