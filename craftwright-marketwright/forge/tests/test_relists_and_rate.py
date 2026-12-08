"""Sales a day that a few searches or a night without scans can't knock over (8 Dec 2026). Mechanical Repair Kit read
45 a day and then, two searches later, 419: one pair of searches across a night's gap had made its takedown share
nine in ten, and 48 of the 55 hours behind the figure were long gaps that see few sales. The owner: "it is just
obviously making bad assumptions here", and on sellers who list short and relist, "based was listing things for 2
hours so they wouldn't be stuck on the AH when it dropped in price, which is basically a de-list re-list"."""
import pytest

import analyze
import fixtures as fx
from store import Store

DAY = 86400


# --- relists and running out, between two searches ------------------------------------------------------------------

def test_the_cheapest_relisted_lower_by_its_seller_is_a_takedown():
    before = [(50, 10, 'Ann', 40000), (55, 10, 'Bob', 40000)]
    after = [(48, 10, 'Ann', 7200), (55, 10, 'Bob', 40000)]
    assert analyze.search_units('c', before, after) == (0, 10)
    # part of it relisted: the rest sold
    assert analyze.search_units('c', before, [(48, 4, 'Ann', 7200), (55, 10, 'Bob', 40000)]) == (6, 4)


def test_someone_else_undercutting_while_the_cheapest_sells_is_still_sales():
    before = [(50, 10, 'Ann', 40000), (55, 10, 'Bob', 40000)]
    after = [(48, 10, 'Cy', 7200), (55, 10, 'Bob', 40000)]
    assert analyze.search_units('c', before, after) == (10, 0)
    # a relist dearer than what went isn't one of these
    assert analyze.search_units('c', before, [(52, 10, 'Ann', 7200), (55, 10, 'Bob', 40000)]) == (10, 0)


def test_the_cheapest_running_out_is_not_a_sale():
    # a 2-hour listing left to lapse: it was the cheapest, so it counted as sold
    before = [(50, 10, 'Ann', 300), (55, 10, 'Bob', 40000)]
    assert analyze.search_units('c', before, [(55, 10, 'Bob', 40000)]) == (0, 0)
    assert analyze.search_units('i', [(50, 1, 'Ann', 0), (55, 1, 'Bob', 3)], [(55, 1, 'Bob', 3)]) == (0, 0)
    # with time left, it sold
    assert analyze.search_units('i', [(50, 1, 'Ann', 1), (55, 1, 'Bob', 3)], [(55, 1, 'Bob', 3)]) == (1, 0)


# --- searches compared only close together ---------------------------------------------------------------------------

def test_searches_far_apart_are_not_compared():
    before = [(50, 10, 'Ann', 40000), (55, 10, 'Bob', 40000)]
    after = [(55, 10, 'Bob', 40000)]
    rows = lambda gap: [(1000, 'c', 'B'), (1000 + gap, 'c', 'A')]
    texts = {'B': before, 'A': after}
    orig = analyze.parse_listings
    analyze.parse_listings = lambda text: texts[text]
    try:
        assert analyze.search_split(rows(analyze.SEARCH_GAP)) == (10, 0)
        assert analyze.search_split(rows(analyze.SEARCH_GAP + 1)) == (0, 0)
        # your own buys come off what they saw sold
        assert analyze.search_split(rows(60), lambda a, b: 3) == (7, 0)
    finally:
        analyze.parse_listings = orig
    assert analyze.SEARCH_GAP <= 20 * 60


# --- an item's takedown share, drawn toward all items' ---------------------------------------------------------------

def test_a_handful_of_units_cant_swing_an_items_share():
    # 2 seen taken down and none sold: not "all taken down"
    assert analyze.item_share(0, 2, 0.2) == pytest.approx((2 + 10 * 0.2) / 12)
    assert analyze.item_share(0, 10, 0.2) == pytest.approx((10 + 2) / 20)
    # plenty seen: its own
    assert analyze.item_share(10, 990, 0.2) == pytest.approx(0.99, abs=0.01)
    # nothing seen: all items' (None, down_share's default)
    assert analyze.item_share(0, 0, 0.2) is None
    # no share across all items yet: its own once it has SHARE_MIN units, as before
    assert analyze.item_share(3, 5, None) is None and analyze.item_share(5, 5, None) == 0.5


# --- the hours: how each was watched ---------------------------------------------------------------------------------

def test_coverage_marks_close_long_and_unwatched_hours():
    h0 = 100 * 3600
    # close first, then a long gap over the same hour: the close mark stays
    cov = analyze.coverage([(h0 + 600, h0 + 1500), (h0 + 3 * 3600, h0 + 3 * 3600 + 900),
                            (h0 + 2 * 3600, h0 + 5 * 3600 + 60)], h0, hours=8)
    assert cov == [2, 0, 1, 2, 1, 1, 0, 0]


# --- sales a day from the close scans alone, once there are enough -----------------------------------------------------

def _archive(tmp_path):
    """Our own scans of linen: 40 listings of 5, then 10 hours later 30 (a night: 50 seen leave, of what really went),
    then every 15 minutes for 6.25 hours one listing gone. Every unit searched sold (item 99), so none is taken down."""
    st = Store(str(tmp_path / 'a.sqlite'))
    t0 = 300 * 3600
    looks = [(t0, 40), (t0 + 10 * 3600, 30)] + [(t0 + 10 * 3600 + 900 * k, 30 - k) for k in range(1, 26)]
    b, n = [], 1
    for t, k in looks:
        b += fx.our_scan(n, t, [(2589, 5, 305, 4)] * k)
        n += 2
    b.append(fx.all_sold(n, looks[-1][0] - 100, item=99))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    return st


def test_sales_a_day_come_from_the_close_hours(tmp_path):
    e = analyze.items(_archive(tmp_path))[2589]
    # 125 sold in 6.25 hours watched closely: 480 a day; the night's 10 hours and its 50 don't water it down
    assert e['sold'] == pytest.approx(480, rel=0.02)
    assert e['hrs'] == 6.2 and e['hrs_close'] == 6.2


def test_too_few_close_hours_all_the_hours_still_count(tmp_path, monkeypatch):
    monkeypatch.setattr(analyze, 'RATE_CLOSE', 7 * 3600)
    e = analyze.items(_archive(tmp_path))[2589]
    assert e['sold'] == pytest.approx(175 * DAY / (16.25 * 3600), rel=0.02)
    assert e['hrs'] == 16.2 and e['hrs_close'] == 6.2


def test_the_hours_coverage_comes_back(tmp_path):
    info = {}
    analyze.items(_archive(tmp_path), fx.MARKET, info=info)
    h0, cov = info['cover']
    assert len(cov) == analyze.HOURS and h0 % 3600 == 0
    assert cov.count(2) >= 6 and 1 in cov and cov[0] == 0


# --- the backtest sets the old share's sales beside the new, and the close pairs apart -------------------------------

def backtest_out(tmp_path, capsys, cy_left):
    """A close pair: 25 sold; then a 2-hour pair: Bob's 5 gone while Cy's cheaper 2 stayed, with cy_left on them."""
    import backtest
    st = Store(str(tmp_path / 'archive.sqlite'))
    a = 400 * 3600
    b = fx.our_scan(1, a, [(2589, 5, 305, 4)] * 6) + fx.our_scan(3, a + 900, [(2589, 5, 305, 4)])
    b += fx.our_scan(7, a + 900 + 7200, [(2592, 1, 99, 4)])
    srch = fx.searches(a - 30, a + 930, [(a - 30, 2589, 'c', [(61, 25, 'Ann', 40000), (70, 5, 'Bob', 40000)]),
                                         (a + 930, 2589, 'c', [(60, 2, 'Cy', 40000), (70, 5, 'Bob', 39040)])])
    later = fx.searches(a + 930, a + 8130, [(a + 8130, 2589, 'c', [(60, 2, 'Cy', cy_left)])])
    b += [fx.batch(5, 'q', a + 930, srch), fx.batch(9, 'q', a + 8130, later), fx.all_sold(10, a + 9000, item=99)]
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    st.close()
    assert backtest.main(['--data', str(tmp_path)]) == 0
    out = capsys.readouterr().out
    return out, next(l for l in out.splitlines() if l.strip().startswith('2589 ')).replace('|', ' ').split()


def test_backtest_shows_old_and_new_and_the_close_pairs(tmp_path, capsys):
    # Bob's 5 taken down while Cy's cheaper 2 stayed, the same listings 2 hours on. The old share counted that pair
    # of searches (5 of 30 taken down); the new one doesn't (too far apart)
    out, row = backtest_out(tmp_path, capsys, 40000 - 7200)
    # the Forge saw 30 leave: 25 sold under the old share, all 30 under the new
    assert row[6:9] == ['30', '25.0', '30.0'], row
    assert (row[3], row[5]) == ('25', '5'), row             # the searches inside the gaps: 25 sold, 5 taken down
    assert row[-2:] == ['25', '25.0'], row                  # close pairs only: searches 25 sold, the Forge 25
    assert 'old sold' in out and 'close pairs: searches saw 25 sold, the Forge 25' in out


def test_backtest_reads_a_price_a_listing_joined_as_today_does(tmp_path, capsys):
    # the same, but a listing joined Cy's price in those 2 hours: Bob's 5 aren't known taken down, in the old share too
    out, row = backtest_out(tmp_path, capsys, 40000)
    assert row[6:9] == ['30', '30.0', '30.0'], row
    assert (row[3], row[5]) == ('25', '0'), row
