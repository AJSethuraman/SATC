import os

import fixtures as fx
from store import Store


def test_ingest_once_and_dedupe(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    snap = fx.snapshot(1000, [(2589, 50, 20, 60)])
    b = [fx.batch(1, 'w', 100, fx.sweep(100, [(2589, 50, 20)], full=True)),
         fx.batch(2, 'w', 160, fx.sweep(160, [(2589, 50, 15)])),
         fx.batch(3, 's', 170, snap),
         fx.batch(4, 'q', 200, fx.searches(180, 200, [(190, 2589, 'c', [(50, 15, 'Bob', 40000)])]))]
    f1 = fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b, items=[(2589, 50, 20, 60)], scan_at=2000,
                                                              prev=(2000, 'key,count\n2589,20')))
    got = st.ingest(str(f1), 'ACC')
    assert got['batches'] == 4 and got['scans'] == 3   # the friend's scan, our latest prices, our raw scan
    c = st.counts()
    assert c['sweeps'] == 2 and c['sweep_rows'] == 2 and c['searches'] == 1 and c['scans'] == 3
    # the same file again: nothing
    assert st.ingest(str(f1), 'ACC') == {'batches': 0, 'scans': 0, 'file': None}
    assert st.counts() == c
    # a later file: the old batches again plus one new; the friend's scan again (held, sent later): kept once
    b2 = b[1:] + [fx.batch(5, 's', 300, snap), fx.batch(6, 'w', 220, fx.sweep(220, [(2589, 55, 10)]))]
    f2 = fx.write(tmp_path / 'Marketwright-ACC-2.lua', fx.saved(b2))
    got = st.ingest(str(f2), 'ACC')
    assert got['batches'] == 2 and got['scans'] == 0
    assert st.counts()['sweeps'] == 3
    assert st.newest_outbox('ACC') == (1796400000, 6)
    assert os.path.exists(got['file'])


def test_new_outbox_id_keeps_its_own_numbers(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua',
                           fx.saved([fx.batch(7, 'w', 100, fx.sweep(100, [(1, 2, 3)]))], outbox_id=1))), 'ACC', mtime=1)
    # a wiped saved file: a new outbox starting at 1 again; its batch 1 is new, not a repeat
    got = st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-2.lua',
                                 fx.saved([fx.batch(1, 'w', 200, fx.sweep(200, [(1, 2, 3)]))], outbox_id=2))), 'ACC', mtime=2)
    assert got['batches'] == 1
    assert st.newest_outbox('ACC') == (2, 1)


def test_no_outbox_still_keeps_the_scans(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    got = st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(None, items=[(5, 1, 1, 1)], scan_at=9))), 'ACC')
    assert got['scans'] == 1
    assert st.newest_outbox('ACC') == (None, None)


def test_raw_scan_batch_kept_as_it_came(tmp_path):
    import pack
    st = Store(str(tmp_path / 'a.sqlite'))
    b = [fx.raw_scan(1, 5000, ['2589,20,1000,0,4,Ann', '4306,5,300,0,3,'])]
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    row = st.db.execute("SELECT by, t, market, enc, data FROM scans WHERE kind = 'p'").fetchone()
    assert row[0] == 'Me-Realm' and row[1] == 5000 and row[2] == fx.MARKET
    text = pack.unpack(row[3], row[4])
    assert text.split('\n')[0] == 'key,count,buyout,minBid,timeLeft,owner' and '2589,20,1000,0,4,Ann' in text
    # the same scan again (in a later file): kept once
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-2.lua', fx.saved(b + [fx.raw_scan(2, 5000, ['1,1,1,0,4,'])]))), 'ACC')
    assert st.db.execute("SELECT COUNT(*) FROM scans WHERE kind = 'p'").fetchone()[0] == 1


def test_sweeps_without_the_version_are_left_out(tmp_path):
    """Until Marketwright 0.7.21 each sweep had about 800 of 7,073 items and called hundreds gone that the full scan
    had listed (6 Dec 2026). Those carry no version; the fixed ones end their header with it."""
    st = Store(str(tmp_path / 'a.sqlite'))
    b = [fx.batch(1, 'w', 100, fx.sweep(100, [(2589, 50, 20)], full=True, v=None)),
         fx.batch(2, 'w', 160, fx.sweep(160, [(2589, 50, 15)])),
         fx.batch(3, 'w', 220, fx.sweep(220, [(2589, 50, 12)], kind='part'))]
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    rows = st.db.execute('SELECT t, full FROM sweeps ORDER BY t').fetchall()
    assert rows == [(160, 0), (220, 2)]   # the untagged one left out; a part sweep kept as one


def test_an_archive_from_before_the_version_drops_its_sweeps(tmp_path):
    import sqlite3
    path = str(tmp_path / 'a.sqlite')
    db = sqlite3.connect(path)
    db.executescript('CREATE TABLE sweeps (market TEXT, t INTEGER, full INTEGER, pages INTEGER, PRIMARY KEY (market, t));'
                     'CREATE TABLE sweep_rows (market TEXT, t INTEGER, id INTEGER, low INTEGER, listed INTEGER, '
                     'PRIMARY KEY (market, t, id));'
                     "INSERT INTO sweeps VALUES ('-Horde', 1, 1, 60); INSERT INTO sweep_rows VALUES ('-Horde', 1, 5, 1, 1);")
    db.commit()
    db.close()
    st = Store(path)
    assert st.counts()['sweeps'] == 0 and st.counts()['sweep_rows'] == 0
    st.db.execute("INSERT INTO sweeps VALUES ('-Horde', 2, 0, 60)")
    st.db.commit()
    st.close()
    assert Store(path).counts()['sweeps'] == 1   # once only: new sweeps stay


def test_the_archive_made_again_from_the_files_kept(tmp_path):
    """Nothing received is deleted, so a rule changed later can be applied to everything ever sent. The owner, 6 Dec
    2026: "so that our data stays in place and we can change or re create sales data if we find more issues later"."""
    import forge
    data = tmp_path / 'data'
    data.mkdir()
    st = Store(str(data / 'archive.sqlite'))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-100.lua',
                           fx.saved([fx.batch(1, 'w', 100, fx.sweep(100, [(2589, 50, 20)], full=True))]))), 'ACC')
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-200.lua',
                           fx.saved([fx.batch(2, 'w', 160, fx.sweep(160, [(2589, 50, 15)])),
                                     fx.batch(3, 's', 170, fx.snapshot(170, [(2589, 50, 15, 60)]))]))), 'ACC')
    before = st.counts()
    st.db.execute('DELETE FROM sweep_rows')   # as if a rule had thrown these away
    st.db.commit()
    st.close()
    assert forge.rebuild(str(data), log=lambda m: None) == 2
    again = Store(str(data / 'archive.sqlite'))
    assert again.counts() == before
    assert os.path.exists(str(data / 'archive.sqlite.old'))
