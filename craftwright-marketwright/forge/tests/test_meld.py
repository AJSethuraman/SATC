"""Sales from full scans: ours listing by listing, guildmates' by their totals at the share learned from ours; the
hours of the day weighed. Sweeps give prices only (see test_analyze.test_sweeps_give_prices_not_sales). The owner,
6 Dec 2026: "It should all be used together not disparately", "long gaps have to have some analysis done", and, once
the sweeps' counts were checked against the full scans, "This will work hopefully"."""
import analyze
import fixtures as fx
from store import Store

DAY = 86400
H = 3600
T = 10 * DAY + 20 * H      # 8 pm


def _ingest(tmp_path, batches, buys=None):
    st = Store(str(tmp_path / 'a.sqlite'))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(batches, buys=buys))), 'ACC')
    return st


def _searches_40_sold_10_down(t):
    # Ann's 40 at the cheapest sold; Cal's 10, also under Bob's that stayed, relisted lower by Cal: taken down. A
    # dearer one gone (taken down too) isn't counted in the share: the full scans' cheapest rule takes those out
    # (ten minutes apart: near enough to learn the share from, too far for the searches to be the item's count of
    # sales for those minutes in place of the scans', analyze.SEARCH_CLOSE)
    return fx.batch(9, 'q', t, fx.searches(t - 700, t, [
        (t - 700, 2589, 'c', [(40, 40, 'Ann', 40000), (45, 10, 'Cal', 40000), (50, 5, 'Bob', 40000),
                              (70, 30, 'Dee', 40000)]),
        (t - 100, 2589, 'c', [(35, 10, 'Cal', 40000), (50, 5, 'Bob', 39400)])]))


def _our_scans(a, b):
    # five listings of 20, three with 12 hours or more left (band 4 here), two under 12 (band 3); one left after
    rows_a = [(2589, 20, 1000, 4)] * 3 + [(2589, 20, 1000, 3)] * 2
    rows_b = [(2589, 20, 1000, 4)]
    return fx.our_scan(10, a, rows_a) + fx.our_scan(12, b, rows_b)


def test_our_scans_15_minutes_apart_read_listing_by_listing(tmp_path):
    # all four gone couldn't have run out in 15 minutes (80 units); a fifth taken down, by the searches: 64 sold
    b = _our_scans(T, T + 900) + [_searches_40_sold_10_down(T - H)]
    e = analyze.items(_ingest(tmp_path, b))[2589]
    assert e['sold'] == round(64 * DAY / 900, 1)
    assert e['hrs'] == round(900 / H, 1) and e['hrs_close'] == e['hrs'] and e['est'] == 0


def test_your_own_buys_between_our_scans_are_not_sales(tmp_path):
    # 80 units gone, 40 of them your own buy: 40 the market's, less a fifth taken down: 32 sold. The owner, 6 Dec
    # 2026: "some of the spider silk might literally be me flipping". A buy outside the pair, or another item's,
    # changes nothing.
    b = _our_scans(T, T + 900) + [_searches_40_sold_10_down(T - H)]
    buys = [(2589, T + 300, 40), (2589, T + 2000, 500), (2592, T + 300, 40)]
    e = analyze.items(_ingest(tmp_path, b, buys))[2589]
    assert e['sold'] == round(32 * DAY / 900, 1)


def test_your_own_buy_between_two_searches_is_not_a_sale(tmp_path):
    # the searches' 40 at the cheapest were your buy: none sold and 10 taken down, so all that left between our scans
    # is taken to be taken down
    b = _our_scans(T, T + 900) + [_searches_40_sold_10_down(T - H)]
    e = analyze.items(_ingest(tmp_path, b, [(2589, T - H - 150, 40)])).get(2589, {})
    assert not e.get('sold')


def test_a_listing_about_to_run_out_isnt_counted(tmp_path):
    # under 30 minutes left (band 1 here, the game's Short): gone in 15 minutes may have run out
    rows_a = [(2589, 20, 1000, 1)] * 2 + [(2589, 20, 1000, 4)]
    b = fx.our_scan(10, T, rows_a) + fx.our_scan(12, T + 900, []) + [fx.all_sold(20, T - H, item=99)]
    e = analyze.items(_ingest(tmp_path, b))[2589]
    assert e['sold'] == round(20 * DAY / 900, 1)


def test_overnight_between_our_scans_read_listing_by_listing(tmp_path):
    # 10 hours: of the four listings gone, the two that had 12 hours or more couldn't have run out (40 units); the
    # two that had less might have. Of what's gone, a fifth is taken down (the searches): 32 sold.
    b = _our_scans(T, T + 10 * H) + [_searches_40_sold_10_down(T - H)]
    e = analyze.items(_ingest(tmp_path, b))[2589]
    assert e['sold'] == round(32 * DAY / (10 * H), 1)
    assert e['hrs'] == 10 and e['hrs_close'] == 0 and e['est'] == 1


def test_a_guildmates_scans_count_at_the_share_learned_from_ours(tmp_path):
    # ours, 10 hours apart: 32 sold of 80 gone in all (40%). A guildmate's two scans 3 hours apart after: 20 gone, 8.
    b = _our_scans(T, T + 10 * H) + [_searches_40_sold_10_down(T - H),
         fx.batch(20, 's', T + 12 * H, fx.snapshot(T + 12 * H, [(2589, 50, 50, 50)])),
         fx.batch(21, 's', T + 15 * H, fx.snapshot(T + 15 * H, [(2589, 50, 30, 50)]))]
    e = analyze.items(_ingest(tmp_path, b))[2589]
    assert e['sold'] == round((32 + 8) * DAY / (15 * H), 1)
    assert e['hrs'] == 15


def test_your_own_buys_come_off_guildmates_scans_and_the_share_learned_from_ours(tmp_path):
    # as above, with your buy of 10 between our scans and of 5 between the guildmate's. Ours: 40 gone that couldn't
    # have run out, less your 10, less a fifth taken down: 24 sold, of a drop of 70 that wasn't yours (24/70).
    # The guildmate's: a drop of 20, 5 of it yours: 15 at 24/70.
    b = _our_scans(T, T + 10 * H) + [_searches_40_sold_10_down(T - H),
         fx.batch(20, 's', T + 12 * H, fx.snapshot(T + 12 * H, [(2589, 50, 50, 50)])),
         fx.batch(21, 's', T + 15 * H, fx.snapshot(T + 15 * H, [(2589, 50, 30, 50)]))]
    e = analyze.items(_ingest(tmp_path, b, [(2589, T + H, 10), (2589, T + 13 * H, 5)]))[2589]
    assert e['sold'] == round((24 + 15 * 24 / 70) * DAY / (15 * H), 1)


def test_with_no_searches_our_scans_still_count(tmp_path):
    # no share learned: none taken off. Until 8 Dec 2026 nothing was counted without 50 searched units: the share
    # then had to take out every listing taken down, which the cheapest rule now does from the scans themselves
    got = analyze.items(_ingest(tmp_path, _our_scans(T, T + 900)))
    assert got[2589]['sold'] == round(80 * DAY / 900, 1)


def test_a_pair_of_scans_is_read_once(tmp_path):
    st = _ingest(tmp_path, _our_scans(T, T + 900) + [_searches_40_sold_10_down(T - H)])
    first = analyze.items(st)[2589]['sold']
    st.db.execute('UPDATE gaps SET units = 0')     # what was kept is what's used: the scans aren't read again
    assert analyze.items(st)[2589]['sold'] == 0 and first > 0
    st.db.execute('UPDATE gaps_done SET v = 0')    # under other rules, read again
    assert analyze.items(st)[2589]['sold'] == first


def test_hours_of_the_day_weighed(tmp_path):
    # our scans every 15 minutes, 8 to 9 pm twice and 3 to 4 am once, each more than 2 days from the next (so
    # nothing is counted between them); 40 sold each evening, none at night
    b, n = [fx.all_sold(1, T - H, item=99)], 2
    night = T + 3 * DAY - 17 * H
    for start in (T, night, T + 6 * DAY):
        evening = start != night
        for k in range(5):
            gone = 5 if evening and k else 0           # 10 units a quarter hour, listings of 2
            rows = [(2589, 2, 100, 4)] * (100 - gone * k)
            b += fx.our_scan(n, start + k * 900, rows)
            n += 2
    e = analyze.items(_ingest(tmp_path, b))[2589]
    # evenings sell 40 an hour, the night hour none (weighed at the floor, 0.2): 2 evening hours weigh 2 each
    assert e['sold'] == round(80 * DAY / (2 * H * 2 + H * 0.2), 1)
    assert e['hrs'] == 3


def test_one_listing_gone_with_no_searches_still_counts(tmp_path):
    # too little gone for any ratio to be learned, and no searches: our own pair still counts what it saw
    b = fx.our_scan(10, T, [(2589, 20, 1000, 4)] * 2) + fx.our_scan(12, T + 900, [(2589, 20, 1000, 4)])
    got = analyze.items(_ingest(tmp_path, b))
    assert got[2589]['sold'] == round(20 * DAY / 900, 1)
