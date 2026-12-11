"""--rebuild reads every file kept, the ones a past rule could not read too, and never swaps in an archive made from
nothing."""
import os

import fixtures as fx
import forge
import luasv
from store import Store


def _saved(n=1, t=170):
    return fx.saved([fx.batch(n, 's', t, fx.snapshot(t, [(2589, 50, 15, 60)]))])


def test_a_file_that_could_not_be_read_is_read_by_a_later_rebuild(tmp_path, monkeypatch):
    inbox, data = tmp_path / 'in', tmp_path / 'data'
    inbox.mkdir()
    p = fx.write(inbox / 'Marketwright-ACC-100.lua', _saved())
    os.utime(str(p), (1, 1))
    real = luasv.loads

    def broken(text):
        raise luasv.ParseError('a rule that is fixed later')
    monkeypatch.setattr(luasv, 'loads', broken)
    logs = []
    forge.once(str(inbox), str(data), None, log=logs.append)
    assert any('could not read' in m for m in logs)
    assert not os.path.exists(str(data / 'raw' / 'Marketwright-ACC-100.lua.gz'))
    monkeypatch.setattr(luasv, 'loads', real)
    assert forge.rebuild(str(data), log=lambda m: None) == 1
    st = Store(str(data / 'archive.sqlite'))
    try:
        assert st.counts()['batches'] == 1 and st.counts()['scans'] == 1
        assert st.db.execute('SELECT account FROM files').fetchall() == [('ACC',)]
    finally:
        st.close()
    assert os.path.exists(str(data / 'raw' / 'Marketwright-ACC-100.lua.gz'))      # and kept as the rest are
    assert os.path.exists(str(data / 'inbox-done' / 'Marketwright-ACC-100.lua'))  # nothing received is deleted


def test_a_file_kept_both_ways_is_read_once(tmp_path):
    inbox, data = tmp_path / 'in', tmp_path / 'data'
    inbox.mkdir()
    for t in (100, 200):
        p = fx.write(inbox / ('Marketwright-ACC-%d.lua' % t), _saved(t // 100, t))
        os.utime(str(p), (1, 1))
    forge.once(str(inbox), str(data), None, log=lambda m: None)
    logs = []
    assert forge.rebuild(str(data), log=logs.append) == 2
    assert len([m for m in logs if 'batches' in m]) == 2


def test_a_rebuild_that_read_nothing_leaves_the_archive_alone(tmp_path):
    data = tmp_path / 'data'
    data.mkdir()
    st = Store(str(data / 'archive.sqlite'))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-100.lua', _saved())), 'ACC')
    before = st.counts()
    st.close()
    for f in os.listdir(str(data / 'raw')):
        os.remove(str(data / 'raw' / f))          # as if --data named the wrong folder, or the drive was not there
    logs = []
    for _ in range(2):
        assert forge.rebuild(str(data), log=logs.append) == 0
    st = Store(str(data / 'archive.sqlite'))
    try:
        assert st.counts() == before
    finally:
        st.close()
    assert not os.path.exists(str(data / 'archive.sqlite.old'))
    assert any('left as it was' in m for m in logs)
