"""The Forge's archive: every saved Marketwright file it was sent, and what was in it, in one SQLite file.

    st = Store(path)
    st.ingest(saved_file_path, account)   -> what was new: { "batches": n, "scans": n, "file": stored or None }

Ingesting the same file twice changes nothing. A batch is new by (account, outbox id, seq); a scan by (kind, whose
scan, scan time), so a guildmate's scan that came in twice (live, and later held) is kept once. What a batch holds
is read into rows only when the batch is new. The formats are in docs/forge-link.md.
"""
import gzip
import hashlib
import os
import re
import sqlite3

import luasv
import pack

SCHEMA = """
CREATE TABLE IF NOT EXISTS files (name TEXT PRIMARY KEY, account TEXT, mtime INTEGER, size INTEGER, sha TEXT,
  outbox INTEGER, top INTEGER);
CREATE TABLE IF NOT EXISTS batches (account TEXT, outbox INTEGER, seq INTEGER, kind TEXT, t INTEGER, by TEXT,
  PRIMARY KEY (account, outbox, seq));
CREATE TABLE IF NOT EXISTS scans (kind TEXT, by TEXT, t INTEGER, market TEXT, items INTEGER, auctions INTEGER,
  enc TEXT, data TEXT, PRIMARY KEY (kind, by, t));
CREATE TABLE IF NOT EXISTS scan_items (by TEXT, t INTEGER, id INTEGER, low INTEGER, listed INTEGER, typical INTEGER,
  PRIMARY KEY (by, t, id));
CREATE TABLE IF NOT EXISTS sweeps (market TEXT, t INTEGER, full INTEGER, pages INTEGER, PRIMARY KEY (market, t));
CREATE TABLE IF NOT EXISTS sweep_rows (market TEXT, t INTEGER, id INTEGER, low INTEGER, listed INTEGER,
  PRIMARY KEY (market, t, id));
CREATE TABLE IF NOT EXISTS search_spans (market TEXT, a INTEGER, b INTEGER, PRIMARY KEY (market, a, b));
CREATE TABLE IF NOT EXISTS searches (market TEXT, t INTEGER, id INTEGER, kind TEXT, listings TEXT, by TEXT,
  PRIMARY KEY (market, t, id));
CREATE TABLE IF NOT EXISTS buys (market TEXT, id INTEGER, t INTEGER, n INTEGER, k INTEGER DEFAULT 0,
  PRIMARY KEY (market, id, t, n, k));
CREATE TABLE IF NOT EXISTS vendor (id INTEGER, since INTEGER, last INTEGER, sell INTEGER, PRIMARY KEY (id, since));
"""


# Sweeps the game recorded before Marketwright 0.7.22 carry no version and are left out: until 0.7.21 each sweep had
# about 800 of 7,073 items, a different 800 each time, and called hundreds gone that the full scan had listed (6 Dec
# 2026). The game's sweep header ends with this field.
SWEEP_V = '2'
SAME = '='   # a search line whose listings hadn't changed since that item's last search (the game's Record.lua)
# sweeps.full: 1 the first after loading (every item), 0 what changed, 2 a sweep that stopped part way
FULL, CHANGES, PART = 1, 0, 2


def _int(x):
    try:
        return int(float(x))
    except (TypeError, ValueError, OverflowError):   # "inf" reads as a float and not an int
        return None


class Store:
    def __init__(self, path):
        self.path = path
        self.raw_dir = os.path.join(os.path.dirname(os.path.abspath(path)), 'raw')
        self.db = sqlite3.connect(path)
        self.db.executescript(SCHEMA)
        # an archive from before the sweeps were versioned: what sweeps it has are the broken ones
        if self.db.execute('PRAGMA user_version').fetchone()[0] < 2:
            with self.db:
                self.db.execute('DELETE FROM sweeps')
                self.db.execute('DELETE FROM sweep_rows')
                self.db.execute('PRAGMA user_version = 2')
        # an archive from before our own scans were kept once: each was also filed under the account name (from the
        # saved file's latest scan) beside the outbox's copy under the character. The account's copy goes.
        if self.db.execute('PRAGMA user_version').fetchone()[0] < 3:
            with self.db:
                self._drop_account_copies()
                self.db.execute('PRAGMA user_version = 3')
        # an archive from before a search said whose it was (by), and before two like buys in one second were kept
        # as two (k: which of them). What it has stays: its searches with no name, its buys each the first.
        if self.db.execute('PRAGMA user_version').fetchone()[0] < 4:
            with self.db:
                if 'by' not in [r[1] for r in self.db.execute('PRAGMA table_info(searches)')]:
                    self.db.execute('ALTER TABLE searches ADD COLUMN by TEXT')
                if 'k' not in [r[1] for r in self.db.execute('PRAGMA table_info(buys)')]:
                    self.db.execute('ALTER TABLE buys RENAME TO buys_before_k')
                    self.db.execute('CREATE TABLE buys (market TEXT, id INTEGER, t INTEGER, n INTEGER, '
                                    'k INTEGER DEFAULT 0, PRIMARY KEY (market, id, t, n, k))')
                    self.db.execute('INSERT INTO buys SELECT market, id, t, n, 0 FROM buys_before_k')
                    self.db.execute('DROP TABLE buys_before_k')
                self.db.execute('PRAGMA user_version = 4')

    def close(self):
        self.db.close()

    def _drop_account_copies(self, account=None, market=None, t=None):
        """Scans filed under an account name (the saved file's own copy of our latest scan) that the outbox also has,
        under the character: the account's copy is dropped, with its lines. One account and scan with the arguments,
        else every one."""
        accounts = [account] if account else [r[0] for r in self.db.execute('SELECT DISTINCT account FROM files')]
        for acc in accounts:
            q = ('SELECT a.kind, a.t, a.market FROM scans a WHERE a.by = ? AND EXISTS (SELECT 1 FROM scans b WHERE '
                 'b.kind = a.kind AND b.t = a.t AND b.market = a.market AND b.by <> a.by)')
            args = [acc]
            if t is not None:
                q += ' AND a.t = ? AND a.market = ?'
                args += [t, market]
            for kind, t_, mk in self.db.execute(q, args).fetchall():
                self.db.execute('DELETE FROM scans WHERE kind = ? AND by = ? AND t = ? AND market = ?', (kind, acc, t_, mk))
                if kind == 's':
                    self.db.execute('DELETE FROM scan_items WHERE by = ? AND t = ?', (acc, t_))

    def _have_scan(self, kind, market, t):
        return self.db.execute('SELECT 1 FROM scans WHERE kind = ? AND market = ? AND t = ?', (kind, market, t)).fetchone()

    # ---------------------------------------------------------------------------------------------------------
    def ingest(self, path, account='default', mtime=None):
        with open(path, 'rb') as f:
            blob = f.read()
        sha = hashlib.sha256(blob).hexdigest()
        name = os.path.basename(path)
        out = {'batches': 0, 'scans': 0, 'file': None}
        if self.db.execute('SELECT 1 FROM files WHERE sha = ?', (sha,)).fetchone():
            return out
        sv = luasv.loads(blob.decode('latin-1'))
        db = sv.get('MarketwrightDB') or {}
        ob = db.get('outbox') if isinstance(db.get('outbox'), dict) else None
        obid = _int(ob.get('id')) if ob else None
        top = None
        with self.db:
            # the outbox: the collector's batches
            for b in luasv.array(ob.get('b')) if ob else []:
                if not isinstance(b, dict):
                    continue
                seq = _int(b.get('n'))
                if seq is None:
                    continue
                top = seq if top is None else max(top, seq)
                cur = self.db.execute('INSERT OR IGNORE INTO batches VALUES (?,?,?,?,?,?)',
                                      (account, obid, seq, b.get('k'), _int(b.get('t')), b.get('by')))
                if cur.rowcount:
                    out['batches'] += 1
                    out['scans'] += self._batch(b)
            # a scan of ours an earlier file filed under the account (its latest scan) and this outbox has: once
            self._drop_account_copies(account)
            # what any saved file has anyway: the latest scan's prices, and our own last scan listing by listing
            for market, m in (db.get('markets') or {}).items():
                if not isinstance(m, dict):
                    continue
                # our own scan is in the outbox too, under the character: kept once (an outbox copy already
                # stored wins; one stored here gives way when the outbox's comes, _drop_account_copies)
                if m.get('items') and m.get('scanAt') and not (
                        not m.get('from') and self._have_scan('s', market, _int(m['scanAt']))):
                    head = '\t'.join(str(x) for x in (market, m['scanAt'], m.get('auctions') or 0,
                                                       m.get('itemCount') or 0, m.get('from') or account))
                    out['scans'] += self._snapshot(head + '\n' + m['items'], 'csv', None)
                p = m.get('prev')
                if isinstance(p, dict) and p.get('t') and p.get('data') and not self._have_scan('p', market, _int(p['t'])):
                    out['scans'] += self._raw_scan(market, _int(p['t']), account, p.get('enc'), p.get('data'),
                                                   _int(p.get('auctions')))
            # your own auction house buys (Marketwright keeps 30 days of them, for what things cost you): a buy
            # leaves the house as a sale does, and isn't the market's demand (analyze.own_buys). Two stacks of one
            # size bought in one second are two buys: k is which of them it is in this file (0, 1, ...). The same
            # lots are in every later file, so a file adds only the ones it has more of.
            for market, items in (db.get('lots') or {}).items():
                for i, lots in (items.items() if isinstance(items, dict) else ()):
                    seen = {}
                    for r in (lots.values() if isinstance(lots, dict) else lots or ()):
                        if isinstance(r, dict) and r.get('how') == 'bought' and _int(r.get('t')) and _int(r.get('n')):
                            lot = (_int(r['t']), _int(r['n']))
                            k = seen[lot] = seen.get(lot, -1) + 1
                            self.db.execute('INSERT OR IGNORE INTO buys (market, id, t, n, k) VALUES (?,?,?,?,?)',
                                            (market, _int(i), lot[0], lot[1], k))
            os.makedirs(self.raw_dir, exist_ok=True)
            gz = os.path.join(self.raw_dir, name + '.gz')
            with gzip.open(gz, 'wb') as f:
                f.write(blob)
            self.db.execute('INSERT OR REPLACE INTO files VALUES (?,?,?,?,?,?,?)',
                            (name, account, int(mtime or os.path.getmtime(path)), len(blob), sha, obid, top))
            out['file'] = gz
        return out

    # ---------------------------------------------------------------------------------------------------------
    def _batch(self, b):
        k = b.get('k')
        if k == 'p':
            # one of our full scans as the game already had it packed (re-packing 6 MB in game is too slow): its
            # header is the batch's own `h`, its text the scan's CSV, column names first. Kept packed as it came:
            # 300,000 rows a scan is the archive's job, not the database's.
            f = str(b.get('h') or '').split('\t')
            return self._raw_scan(f[0], _int(f[1] if len(f) > 1 else b.get('t')), b.get('by') or '?',
                                  b.get('enc'), b.get('data'), None)
        text = pack.unpack(b.get('enc'), b.get('data'))
        if text is None:
            return 0
        if k == 's':
            return self._snapshot(text, None, None)
        head, _, rest = text.partition('\n')
        f = head.split('\t')
        if k == 'w':
            market, t = f[0], _int(f[1] if len(f) > 1 else b.get('t'))
            kind = f[2] if len(f) > 2 else ''
            full = FULL if kind == 'full' else PART if kind == 'part' else CHANGES
            pages = _int(f[3]) if len(f) > 3 else None
            if t is None or len(f) < 5 or f[4] != SWEEP_V:
                return 0
            self.db.execute('INSERT OR IGNORE INTO sweeps VALUES (?,?,?,?)', (market, t, full, pages))
            rows = []
            for line in rest.split('\n'):
                p = line.split(',')
                if len(p) >= 3 and _int(p[0]) is not None:
                    rows.append((market, t, _int(p[0]), _int(p[1]), _int(p[2])))
            self.db.executemany('INSERT OR REPLACE INTO sweep_rows VALUES (?,?,?,?,?)', rows)
            return 0
        if k == 'v':
            # the game's vendor prices, read at a scan (Flips.lua F.ScanVendor): one row a price, from the first scan
            # that read it to the last. Forever changes them: on 7 Dec 2026 Bottled Screams went from 2g 50s to 50s.
            t = _int(f[1] if len(f) > 1 else b.get('t'))
            if t is None:
                return 0
            for line in rest.split('\n'):
                p = line.split(',')
                if len(p) >= 2 and _int(p[0]) is not None and _int(p[1]) is not None:
                    self._vendor(_int(p[0]), t, _int(p[1]))
            return 0
        if k == 'q':
            market, a, z = f[0], _int(f[1] if len(f) > 1 else None), _int(f[2] if len(f) > 2 else None)
            if a is not None and z is not None:
                self.db.execute('INSERT OR IGNORE INTO search_spans VALUES (?,?,?)', (market, a, z))
            rows, last, by = [], {}, b.get('by')
            for line in rest.split('\n'):
                p = line.split(',', 3)
                if len(p) == 4 and _int(p[0]) is not None and _int(p[1]) is not None:
                    t, i, listings = _int(p[0]), _int(p[1]), p[3]
                    if listings == SAME:
                        # the same as this batch's last search of it, even one that found nothing (""); else as
                        # the last stored from the same character: the game means its own last search this session,
                        # and another PC's search of the item in between is not that
                        listings = last[i] if i in last else self._listings_before(market, i, t, by)
                        if listings is None:
                            continue   # what it was the same as never came: nothing to go on
                    last[i] = listings
                    rows.append((market, t, i, p[2], listings, by))
            self.db.executemany('INSERT OR REPLACE INTO searches (market, t, id, kind, listings, by) '
                                'VALUES (?,?,?,?,?,?)', rows)
            return 0
        return 0

    def _vendor(self, i, t, sell):
        db = self.db
        at = db.execute('SELECT since, last, sell FROM vendor WHERE id = ? AND since <= ? ORDER BY since DESC LIMIT 1',
                        (i, t)).fetchone()
        if at and at[2] == sell:
            if t > at[1]:
                db.execute('UPDATE vendor SET last = ? WHERE id = ? AND since = ?', (t, i, at[0]))
            return
        db.execute('INSERT OR IGNORE INTO vendor VALUES (?,?,?,?)', (i, t, t, sell))

    def _listings_before(self, market, i, t, by=None):
        """The newest search of the item before t that `by` made, or one stored before searches said whose they
        were (by NULL: an archive not made again since)."""
        r = self.db.execute('SELECT listings FROM searches WHERE market = ? AND id = ? AND t < ? AND '
                            '(by IS NULL OR by = ?) ORDER BY t DESC LIMIT 1', (market, i, t, by)).fetchone()
        return r[0] if r else None

    def _snapshot(self, text, enc, data):
        head, _, items = text.partition('\n')
        f = head.split('\t')
        if len(f) < 2 or _int(f[1]) is None:
            return 0
        market, t = f[0], _int(f[1])
        auctions = _int(f[2]) if len(f) > 2 else None
        count = _int(f[3]) if len(f) > 3 else None
        by = f[4] if len(f) > 4 and f[4] else '?'
        enc, data = pack.pack(text, -15)
        cur = self.db.execute('INSERT OR IGNORE INTO scans VALUES (?,?,?,?,?,?,?,?)',
                              ('s', by, t, market, count, auctions, enc, data))
        if not cur.rowcount:
            return 0
        rows = []
        for line in items.split('\n'):
            p = line.split(',')
            if len(p) >= 3 and _int(p[0]) is not None:
                rows.append((by, t, _int(p[0]), _int(p[1]), _int(p[2]), _int(p[3]) if len(p) > 3 else None))
        self.db.executemany('INSERT OR IGNORE INTO scan_items VALUES (?,?,?,?,?,?)', rows)
        return 1

    def _raw_scan(self, market, t, by, enc, data, auctions):
        if t is None:
            return 0
        cur = self.db.execute('INSERT OR IGNORE INTO scans VALUES (?,?,?,?,?,?,?,?)',
                              ('p', by, t, market, None, auctions, enc, data))
        return 1 if cur.rowcount else 0

    # ---------------------------------------------------------------------------------------------------------
    def newest_outbox(self, account, pc=None):
        """The outbox id in the newest saved file from this account, and the highest batch number stored for it:
        everything the game numbered up to it that it still had is here (what it dropped for room never comes).
        With pc, the newest from that gaming PC (Marketwright-<account>~<pc>-<time>.lua): one account played on two
        PCs has two saved files, each its own outbox, and each PC is told only about its own."""
        rows = self.db.execute('SELECT outbox, name FROM files WHERE account = ? AND outbox IS NOT NULL '
                               'ORDER BY mtime DESC', (account,)).fetchall()
        if pc:
            # the PC's own files only: a PC named "den" isn't "den-2" (names may hold "-")
            own = re.compile(r'Marketwright-%s~%s-\d+\.lua$' % (re.escape(account), re.escape(pc)))
            rows = [r for r in rows if own.match(r[1])]
        else:   # a PC that doesn't name itself: only the files that don't name one
            rows = [r for r in rows if '~' not in r[1]]
        row = rows[0] if rows else None
        if not row:
            return None, None
        top = self.db.execute('SELECT MAX(seq) FROM batches WHERE account = ? AND outbox = ?',
                              (account, row[0])).fetchone()[0]
        return row[0], top

    def counts(self):
        q = lambda sql: self.db.execute(sql).fetchone()[0]
        return {'files': q('SELECT COUNT(*) FROM files'), 'batches': q('SELECT COUNT(*) FROM batches'),
                'scans': q('SELECT COUNT(*) FROM scans'), 'sweeps': q('SELECT COUNT(*) FROM sweeps'),
                'sweep_rows': q('SELECT COUNT(*) FROM sweep_rows'), 'searches': q('SELECT COUNT(*) FROM searches')}
