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


def raw_scan(n, t, rows):
    """A `p` batch: the scan's CSV with its column names first; the header in `h`."""
    csv = 'key,count,buyout,minBid,timeLeft,owner\n' + '\n'.join(rows)
    return batch(n, 'p', t, csv, h='\t'.join([MARKET, str(t), '4']))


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


def saved(batches, outbox_id=1796400000, items=None, scan_at=None, prev=None):
    out = ['MarketwrightDB = {', '["autoScan"] = true,', '["markets"] = {', '["%s"] = {' % MARKET]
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
