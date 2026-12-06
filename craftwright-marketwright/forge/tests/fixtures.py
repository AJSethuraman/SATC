"""Synthetic saved files, written the way the game writes them. No real player's data."""
import pack

MARKET = '-Horde'


def lua_str(s):
    return '"' + s.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n') + '"'


def batch(n, k, t, text, by='Me-Realm', h=None):
    enc, data = pack.pack(text, -15)
    extra = ' ["h"] = %s,' % lua_str(h) if h is not None else ''
    return '{ ["n"] = %d, ["k"] = "%s", ["t"] = %d, ["by"] = %s,%s ["enc"] = "%s", ["data"] = %s, },' % (
        n, k, t, lua_str(by), extra, enc, lua_str(data))


def raw_scan(n, t, rows, market=MARKET):
    """A `p` batch: the scan's CSV with its column names first; the header in `h`."""
    csv = 'key,count,buyout,minBid,timeLeft,owner\n' + '\n'.join(rows)
    return batch(n, 'p', t, csv, h='\t'.join([market, str(t), '4']))


def our_scan(n, t, listings, market=MARKET):
    """One of our full scans as the game records it: its prices (`s`, numbered n) and its listings (`p`, n + 1).
    listings: [(id, count, buyout, band)], band as the game has it (4 the longest)."""
    total, low = {}, {}
    for i, c, buy, _ in listings:
        total[i] = total.get(i, 0) + c
        low[i] = min(low.get(i, buy // c), buy // c)
    s = snapshot(t, [(i, low[i], total[i], low[i]) for i in sorted(total)], by='Me-Realm').replace(MARKET, market, 1)
    rows = ['%d,%d,%d,0,%d,' % l for l in listings]
    return [batch(n, 's', t, s), raw_scan(n + 1, t, rows, market)]


def all_sold(n, t, item=2589, units=60, market=MARKET):
    """Two searches of an item a minute apart where every unit went at the cheapest: sold, none taken down."""
    text = searches(t - 60, t, [(t - 60, item, 'c', [(40, units, 'Ann', 40000)]), (t, item, 'c', [])])
    return batch(n, 'q', t, text.replace(MARKET, market, 1))


SWEEP_V = '2'   # the game's sweep version (store.SWEEP_V); sweeps without it are left out


def sweep_header_only(t):
    return '\t'.join([MARKET, str(t), 'changes', '60', SWEEP_V])


def sweep(t, rows, full=False, pages=60, kind=None, v=SWEEP_V):
    head = [MARKET, str(t), kind or ('full' if full else 'changes'), str(pages)] + ([v] if v else [])
    return '\t'.join(head) + '\n' + '\n'.join('%d,%d,%d' % r for r in rows)


def searches(a, b, rows):
    """rows: [(t, id, kind, [(price, qty, owners, left)])]"""
    lines = []
    for t, i, kind, ls in rows:
        lines.append('%d,%d,%s,%s' % (t, i, kind, ';'.join('%d:%d:%s:%s' % l for l in ls)))
    return '\t'.join([MARKET, str(a), str(b)]) + '\n' + '\n'.join(lines)


def snapshot(t, items, by='Friend-Realm'):
    return '\t'.join([MARKET, str(t), '100', str(len(items)), by]) + '\n' + '\n'.join('%d,%d,%d,%d' % r for r in items)


def saved(batches, outbox_id=1796400000, items=None, scan_at=None, prev=None, buys=None):
    """buys: your own auction house buys [(id, t, n)], as Marketwright keeps them (DB.lots)."""
    out = ['MarketwrightDB = {', '["autoScan"] = true,']
    if buys:
        out.append('["lots"] = { ["%s"] = {' % MARKET)
        per = {}
        for i, t, n in buys:
            per.setdefault(i, []).append(
                '{ ["t"] = %d, ["n"] = %d, ["each"] = 100, ["how"] = "bought", ["direct"] = true }, '
                '{ ["t"] = %d, ["n"] = 999, ["each"] = 5, ["how"] = "made" },' % (t, n, t))
        for i, lots in per.items():
            out.append('[%d] = { %s },' % (i, ' '.join(lots)))
        out.append('}, },')
    out += ['["markets"] = {', '["%s"] = {' % MARKET]
    if items and scan_at:
        out.append('["items"] = %s,' % lua_str('\n'.join('%d,%d,%d,%d' % r for r in items)))
        out.append('["scanAt"] = %d,' % scan_at)
    if prev:
        enc, data = pack.pack(prev[1], -15)
        out.append('["prev"] = { ["t"] = %d, ["enc"] = "%s", ["data"] = %s, ["veryLong"] = 4, ["auctions"] = 3, },'
                   % (prev[0], enc, lua_str(data)))
    out.append('},')
    out.append('},')
    if batches is not None:
        seq = max([0] + [int(b.split('["n"] = ')[1].split(',')[0]) for b in batches])
        out.append('["outbox"] = { ["v"] = 1, ["id"] = %d, ["seq"] = %d, ["b"] = {' % (outbox_id, seq))
        out.extend(batches)
        out.append('}, },')
    out.append('}')
    return '\n'.join(out) + '\n'


def write(path, text):
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(text)
    return path
