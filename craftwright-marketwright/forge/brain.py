"""Writes the Forge's answer as a small add-on the game loads: MarketwrightBrain.toc and Brain.lua.

    write(folder, store, account, now)  -> the Brain.lua path

What it holds is in docs/forge-link.md. `outbox` and `acked` tell the game which of its outbox batches the Forge has
(only the outbox with that id: a wiped saved file starts a new one).
"""
import os
import time

import analyze
import export

TOC = """## Interface: 16001
## Title: MarketwrightBrain
## Notes: The Forge's answer for Marketwright. Written by the Forge; don't edit.

Brain.lua
"""


def _lua_value(v):
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, int):
        return str(v)
    if isinstance(v, float):
        return ('%.1f' % v).rstrip('0').rstrip('.') if v == v and abs(v) < 1e15 else '0'
    s = str(v).replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n').replace('\r', '\\r')
    return '"' + s + '"'


def _num(v):
    """A count to 1 decimal, a trailing .0 dropped: 3.0 -> '3', 0.04 -> '0', 2.36 -> '2.4'."""
    s = '%.1f' % v
    return s[:-2] if s.endswith('.0') else s


def _num2(v):
    """A weight to 2 decimals, trailing zeros dropped: 1.0 -> '1', 0.2 -> '0.2', 1.333 -> '1.33'."""
    s = ('%.2f' % v).rstrip('0').rstrip('.')
    return s or '0'


def hours_text(t0, counts):
    """An item's sales each hour, as the game reads it (MW.ForgeHours): "t0:n1,n2,...", oldest first."""
    return '%d:%s' % (t0, ','.join(_num(c) for c in counts))


def cover_text(t0, marks):
    """How each hour was watched, as the game reads it (MW.ForgeCover): "t0:2210...", a digit an hour, oldest first:
    2 scans close together, 1 only a long gap between scans, 0 none (analyze.coverage)."""
    return '%d:%s' % (t0, ''.join(str(int(m)) for m in marks))


DAYS_TEXT = 8   # days of `d` in the brain: today and the week before


def days_text(daily):
    """An item's day-by-day middle typical price and listed count, as the game reads it (MW.ForgeDays):
    "day:typical:listed,...", oldest first, the last DAYS_TEXT days; a missing figure left empty."""
    return ','.join('%d:%s:%s' % (d, '' if p is None else int(p), '' if n is None else int(n))
                    for d, p, n in daily[-DAYS_TEXT:])


def scans_text(pts):
    """An item's price at each full scan, as the game reads it (MW.ForgeScans): "t0:p,m:p,m:,...", oldest first, t0 the
    first scan's time in seconds, m each later one's minutes after t0, p its typical price, left empty when it's the
    same as the scan before (most are: it keeps the brain small)."""
    if not pts:
        return ''
    t0, out, prev = pts[0][0], [], None
    for t, p in pts:
        p = int(p)
        out.append('%d:%s' % (t0 if not out else (t - t0) // 60, '' if p == prev else p))
        prev = p
    return ','.join(out)


def listed_text(ns):
    """How many each of an item's scans had listed, beside `s` (MW.ForgeScans): "n1,n2,,n4", one for each of `s`'s
    scans in the same order, left empty when it's the same as the scan before or not known."""
    out, prev = [], None
    for n in ns:
        n = None if n is None else int(n)
        out.append('' if n is None or n == prev else str(n))
        if n is not None:
            prev = n
    return ','.join(out)


def _field(k, v):
    if k == 'sn':
        return _lua_value(listed_text(v))
    if k == 's':
        return _lua_value(scans_text(v))
    if k in ('h', 'hw'):
        return _lua_value(hours_text(*v))
    if k == 'd':
        return _lua_value(days_text(v))
    return _lua_value(v)


def text(store, account, now=None, market=None, pc=None):
    now = int(now or time.time())
    obid, acked = store.newest_outbox(account, pc)
    markets = [market] if market else sorted(
        {r[0] for r in store.db.execute('SELECT market FROM sweeps UNION SELECT market FROM searches '
                                        'UNION SELECT market FROM scans') if r[0]})
    # each scan once (ours is kept twice, its prices 's' and its listings 'p'), and only this brain's markets
    marks = ','.join('?' * len(markets))
    scans = store.db.execute('SELECT COUNT(*) FROM (SELECT DISTINCT by, t, market FROM scans WHERE market IN (%s))'
                             % marks, markets).fetchone()[0]
    days = store.db.execute('SELECT COUNT(DISTINCT t / 86400) FROM scans WHERE market IN (%s)' % marks,
                            markets).fetchone()[0]
    head = ['v = 1', 'at = %d' % now, 'collector = true', 'scans = %d' % scans, 'days = %d' % days]
    if obid is not None and acked is not None:
        head += ['outbox = %d' % obid, 'acked = %d' % acked]
    # markets kept apart: the game reads its own (Marketwright.MarketKey(), as each batch's header has it)
    lines = ['MarketwrightBrain = {', '  ' + ', '.join(head) + ',', '  markets = {']
    vendor = export.vendor(store)
    covers, watched, busy = {}, {}, {}
    for mk in markets:
        info = {}
        stats = analyze.items(store, mk, info=info)
        if info.get('cover'):
            covers[mk] = cover_text(*info['cover'])
            watched[mk] = hours_text(*info['watched'])
            busy[mk] = ','.join(_num2(x) for x in info['busy'])
        if not stats:
            continue
        # `paid` is the last PAID_HOURS of the scans, which end with the newest scan's hour: written long after
        # that, it isn't the last day's and isn't sent (the game says "last day" of it)
        if info.get('cover') and info['cover'][0] + (analyze.HOURS + analyze.PAID_HOURS) * 3600 < now:
            for e in stats.values():
                e.pop('paid', None)
        # supply: how many are listed now, and each day's price and listed (the market window's figures)
        for i, (listed, _t, daily) in export.supply(store, mk).items():
            e = stats.get(i)
            if e is None:
                continue
            if listed is not None:
                e['listed'] = listed
            if daily:
                e['d'] = daily
        for i, pts in export.scans(store, mk).items():
            if i in stats and pts:
                stats[i]['s'] = pts
        for i, pts in export.scan_listed(store, mk).items():
            if i in stats and pts and any(n is not None for _t, n in pts):
                stats[i]['sn'] = [n for _t, n in pts]
        # what a vendor pays, as the latest scan read it, since when, and before: vendor flips buy on no higher price
        for i, (sell, since, before) in vendor.items():
            if i in stats:
                stats[i]['vp'], stats[i]['vps'] = sell, since
                if before is not None:
                    stats[i]['vpo'] = before
        lines.append('    [%s] = {' % _lua_value(mk))
        for i in sorted(stats):
            e = stats[i]
            lines.append('      [%d] = { %s },' % (i, ', '.join('%s = %s' % (k, _field(k, e[k])) for k in sorted(e))))
        lines.append('    },')
    lines.append('  },')
    # each market's hours, how they were watched: the item page's charts leave unwatched hours blank and mark long
    # gaps "?", rather than reading both as none sold (8 Dec 2026)
    lines.append('  covers = { %s },' % ', '.join('[%s] = %s' % (_lua_value(mk), _lua_value(c))
                                                  for mk, c in sorted(covers.items())))
    # the seconds of each of those hours read as they went, and how busy each UTC hour of the day is (1 the usual):
    # the item page works a whole day or 3 hours out from the part of it that was watched (8 Dec 2026)
    for name, d in (('watched', watched), ('busy', busy)):
        lines.append('  %s = { %s },' % (name, ', '.join('[%s] = %s' % (_lua_value(mk), _lua_value(c))
                                                          for mk, c in sorted(d.items()))))
    lines += ['}', '']
    return '\n'.join(lines)


def write(folder, store, account, now=None, market=None, pc=None):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, 'MarketwrightBrain.toc'), 'w', newline='\n') as f:
        f.write(TOC)
    path = os.path.join(folder, 'Brain.lua')
    tmp = path + '.tmp'
    with open(tmp, 'w', newline='\n', encoding='utf-8') as f:
        f.write(text(store, account, now, market, pc))
    os.replace(tmp, path)
    return path
