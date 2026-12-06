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
