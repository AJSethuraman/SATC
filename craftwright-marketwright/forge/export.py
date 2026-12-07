"""The Forge's market figures, every item, for looking at off the game: what it sells a day (takedowns taken off),
its usual price, and how many are listed, now and each day. The job `market` (remote.py ask market) sends this back.

    market(store, now=None) -> { t, counts, items: { id: { ...analyze.items fields..., listed, listed_t,
                                                          daily: [[day, typical, listed], ...] } } }
    text(store, now=None)   -> the same, as JSON squeezed with zlib and written in base64 on one line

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


def market(store, now=None):
    now = int(now or time.time())
    out = analyze.items(store, now=now)
    newest = {}
    per_day = defaultdict(lambda: defaultdict(lambda: ([], [])))
    for t, i, typical, listed in store.db.execute('SELECT t, id, typical, listed FROM scan_items'):
        if listed is not None and t >= newest.get(i, (0, 0))[0]:
            newest[i] = (t, listed)
        typs, lis = per_day[i][t // DAY]
        if typical and typical > 0:
            typs.append(typical)
        if listed is not None:
            lis.append(listed)
    for i, (t, listed) in newest.items():
        e = out.setdefault(i, {})
        e['listed'], e['listed_t'] = listed, t
    for i, days in per_day.items():
        e = out.setdefault(i, {})
        e['daily'] = [[d, int(statistics.median(typs)) if typs else None, int(statistics.median(lis)) if lis else None]
                      for d, (typs, lis) in sorted(days.items())]
    return {'t': now, 'counts': store.counts(), 'items': {str(i): e for i, e in out.items()}}


def text(store, now=None):
    raw = json.dumps(market(store, now), separators=(',', ':'), default=list).encode('utf-8')
    return base64.b64encode(zlib.compress(raw, 9)).decode('ascii')


def read(text_):
    """The dict back from text()."""
    return json.loads(zlib.decompress(base64.b64decode(text_.strip())).decode('utf-8'))
