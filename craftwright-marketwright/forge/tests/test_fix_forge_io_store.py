"""A search marked "=" is the same as that collector's last search of the item, not anyone's; and two like buys in one
second are two buys."""
import sqlite3

import analyze
import fixtures as fx
from store import Store

T = 10 * 86400
L1, L2 = '40:20:Ann:7200', '35:5:Bob:7200'


def _q(n, t, line, by):
    return fx.batch(n, 'q', t, '\t'.join([fx.MARKET, str(t), str(t)]) + '\n' + '%d,2589,c,%s' % (t, line), by=by)


def _rows(st):
    return st.db.execute('SELECT t, listings FROM searches ORDER BY t').fetchall()


def test_same_is_the_same_collectors_last_search(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC~one-1.lua', fx.saved([_q(1, T, L1, 'Aa-Realm')]))), 'ACC')
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC~two-2.lua',
                           fx.saved([_q(1, T + 50, L2, 'Bb-Realm')], outbox_id=5))), 'ACC')
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC~one-3.lua',
                           fx.saved([_q(1, T, L1, 'Aa-Realm'), _q(2, T + 100, '=', 'Aa-Realm')]))), 'ACC')
    assert _rows(st) == [(T, L1), (T + 50, L2), (T + 100, L1)]
    st.close()


def test_same_with_only_another_collectors_search_before_is_left_out(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC~two-2.lua', fx.saved([_q(1, T + 50, L2, 'Bb-Realm')]))), 'ACC')
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC~one-3.lua',
                           fx.saved([_q(2, T + 100, '=', 'Aa-Realm')], outbox_id=5))), 'ACC')
    assert _rows(st) == [(T + 50, L2)]
    st.close()


OLD = """
CREATE TABLE searches (market TEXT, t INTEGER, id INTEGER, kind TEXT, listings TEXT, PRIMARY KEY (market, t, id));
CREATE TABLE buys (market TEXT, id INTEGER, t INTEGER, n INTEGER, PRIMARY KEY (market, id, t, n));
INSERT INTO searches VALUES ('-Horde', %d, 2589, 'c', '%s');
INSERT INTO buys VALUES ('-Horde', 2589, 500, 20);
PRAGMA user_version = 3;
""" % (T, L1)


def test_an_archive_from_before_keeps_what_it_has_and_its_searches_still_answer(tmp_path):
    path = str(tmp_path / 'a.sqlite')
    db = sqlite3.connect(path)
    db.executescript(OLD)
    db.close()
    st = Store(path)
    assert st.db.execute('SELECT market, id, t, n FROM buys').fetchall() == [('-Horde', 2589, 500, 20)]
    # a search stored before whose it was was kept: taken as it always was
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-3.lua', fx.saved([_q(2, T + 100, '=', 'Aa-Realm')]))), 'ACC')
    assert _rows(st) == [(T, L1), (T + 100, L1)]
    st.close()
    st = Store(path)     # and opening it again changes nothing
    assert _rows(st) == [(T, L1), (T + 100, L1)]
    assert st.db.execute('SELECT COUNT(*) FROM buys').fetchone()[0] == 1
    st.close()


def test_two_like_buys_in_one_second_are_two(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    buys = [(2589, 500, 20), (2589, 500, 20), (2589, 500, 5), (2589, 600, 20)]
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved([], buys=buys))), 'ACC')
    assert sorted(analyze.own_buys(st.db, fx.MARKET)[2589]) == [(500, 5), (500, 20), (500, 20), (600, 20)]
    # the same lots are in every later saved file: still two, and a third like them is a third
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-2.lua', fx.saved([], buys=buys + [(2589, 500, 20)]))), 'ACC')
    assert sorted(analyze.own_buys(st.db, fx.MARKET)[2589]) == [(500, 5), (500, 20), (500, 20), (500, 20), (600, 20)]
    st.close()
