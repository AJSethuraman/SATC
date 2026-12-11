"""The backtest's "forge sold" is worked out with the takedown share the Forge itself uses."""
import backtest
import fixtures as fx
from store import Store


def _store(tmp_path, batches):
    st = Store(str(tmp_path / 'a.sqlite'))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(batches))), 'ACC')
    return st


def test_shares_leave_out_the_dearer_ones_gone_as_the_forge_does(tmp_path):
    # 60 sold of one item; of another, 50 dearer taken down while a cheaper one stayed. The full scans' count has
    # the dearer ones out already (listing_gap's cheapest rule), so they're in no share
    t = 5000
    q = fx.searches(t, t + 60, [(t, 77, 'c', [(50, 10, 'Ann', 40000), (70, 50, 'Cal', 40000)]),
                                (t + 60, 77, 'c', [(50, 10, 'Ann', 39940)])])
    st = _store(tmp_path, [fx.all_sold(1, t, item=99), fx.batch(2, 'q', t + 60, q)]
                + fx.our_scan(3, t + 100, [(2589, 5, 305, 4)]))
    sh = backtest._shares(st.db, fx.MARKET)
    assert sh[None] == 0 and sh.get(77, 0) == 0
    st.close()


def test_with_no_share_learned_all_that_left_counts_as_sold(tmp_path):
    t = 5000
    q = fx.searches(t - 10, t + 910, [(t - 10, 2589, 'c', [(61, 20, 'Ann', 40000)]),
                                      (t + 910, 2589, 'c', [(61, 15, 'Ann', 39000)])])
    st = _store(tmp_path, fx.our_scan(1, t, [(2589, 5, 305, 4)] * 4) + fx.our_scan(3, t + 900, [(2589, 5, 305, 4)] * 3)
                + [fx.batch(5, 'q', t + 910, q)])
    rows, tot = backtest.against_searches(st, fx.MARKET)
    assert tot['forge_gone'] == 5 and tot['forge_sold'] == 5 and tot['close_forge'] == 5
    st.close()


def test_a_scan_line_that_cannot_be_read_is_passed_over(tmp_path):
    rows = ['2589,5,305,0,x,Me', '2589,5,305,0,4,Me']
    st = _store(tmp_path, [fx.raw_scan(1, 1000, rows), fx.raw_scan(2, 1900, rows[1:])])
    assert backtest.against_own(st, fx.MARKET, {'Me'}, [])['left'] == 0
    st.close()
