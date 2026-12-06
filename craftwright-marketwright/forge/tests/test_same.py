"""A search whose listings hadn't changed comes as "=" (the game's Record.lua, 6 Dec 2026), at most once a minute an
item, so the Forge knows the item was watched with nothing sold. It's stored as the listings it was the same as."""
import fixtures as fx
from store import Store

T = 10 * 86400
ANN = '40:20:Ann:7200'


def _q(n, a, b, lines):
    return fx.batch(n, 'q', b, '\t'.join([fx.MARKET, str(a), str(b)]) + '\n' + '\n'.join(lines))


def _rows(tmp_path, batches):
    st = Store(str(tmp_path / 'a.sqlite'))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(batches))), 'ACC')
    return st.db.execute('SELECT t, id, listings FROM searches ORDER BY t').fetchall()


def test_same_in_one_batch_is_the_listings_before(tmp_path):
    rows = _rows(tmp_path, [_q(1, T, T + 120, ['%d,2589,c,%s' % (T, ANN), '%d,2589,c,=' % (T + 60),
                                                '%d,2589,c,=' % (T + 120)])])
    assert rows == [(T, 2589, ANN), (T + 60, 2589, ANN), (T + 120, 2589, ANN)]


def test_same_in_a_later_batch_is_the_last_stored(tmp_path):
    rows = _rows(tmp_path, [_q(1, T, T, ['%d,2589,c,%s' % (T, ANN)]),
                            _q(2, T + 60, T + 60, ['%d,2589,c,=' % (T + 60)])])
    assert rows == [(T, 2589, ANN), (T + 60, 2589, ANN)]


def test_same_with_nothing_before_is_left_out(tmp_path):
    rows = _rows(tmp_path, [_q(1, T, T + 60, ['%d,2589,c,=' % T, '%d,4306,c,%s' % (T + 60, ANN)])])
    assert rows == [(T + 60, 4306, ANN)]


def test_same_is_per_item(tmp_path):
    other = '90:5:Bob:7200'
    rows = _rows(tmp_path, [_q(1, T, T + 60, ['%d,2589,c,%s' % (T, ANN), '%d,4306,c,%s' % (T, other),
                                               '%d,4306,c,=' % (T + 60), '%d,2589,c,=' % (T + 60)])])
    assert sorted(rows) == [(T, 2589, ANN), (T, 4306, other), (T + 60, 2589, ANN), (T + 60, 4306, other)]
