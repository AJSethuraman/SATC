"""The brain's header counts each scan once, for the markets it holds; and a `paid` from old data isn't sent."""
import re

import analyze
import brain
import fixtures as fx
from store import Store


def _head(text, k):
    return int(re.search(r'\b%s = (\d+)' % k, text).group(1))


def test_each_scan_is_counted_once_and_only_the_brains_markets(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    b = (fx.our_scan(1, 1000, [(2589, 5, 305, 4)] * 4) + fx.our_scan(3, 1060, [(2589, 5, 305, 4)] * 3)
         + [fx.all_sold(5, 400, item=99),
            fx.batch(6, 's', 500, fx.snapshot(500, [(2589, 61, 20, 61)], by='Friend-Realm'))]
         + fx.our_scan(7, 3 * 86400, [(2589, 5, 305, 4)], market='-Alliance'))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    one = brain.text(st, 'ACC', now=4 * 86400, market=fx.MARKET)
    assert (_head(one, 'scans'), _head(one, 'days')) == (3, 1)
    both = brain.text(st, 'ACC', now=4 * 86400)
    assert (_head(both, 'scans'), _head(both, 'days')) == (4, 2)
    st.close()


def test_paid_from_data_over_a_day_old_is_not_sent(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    h = 500 * 3600
    b, n = [], 1
    for t, k in ((h, 40), (h + 900, 20)):
        b += fx.our_scan(n, t, [(2589, 5, 5 * 156, 4)] * k)
        n += 2
    b.append(fx.all_sold(n, h + 800, item=99))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    assert analyze.items(st)[2589]['paid'] == 156
    assert 'paid = 156' in brain.text(st, 'ACC', now=h + 1000)
    assert 'paid = 156' in brain.text(st, 'ACC', now=h + 20 * 3600)
    stale = brain.text(st, 'ACC', now=h + 10 * 86400)
    assert 'paid' not in stale and 'sold = ' in stale
    st.close()
