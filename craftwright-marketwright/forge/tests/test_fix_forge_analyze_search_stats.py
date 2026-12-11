"""Takedowns, re-ups and sellers: from searches close together, in the last two weeks; and a row cut off a search
of 60 isn't a takedown."""
import analyze
import fixtures as fx
from store import Store

DAY = 86400


def test_a_dearer_listing_gone_across_a_nights_gap_is_not_a_takedown():
    rows = [(0, 'c', '50:10:Ann:160000;70:5:Cal:160000'), (8 * 3600, 'c', '50:10:Ann:131200')]
    assert analyze.search_stats(rows) == (0, 0, 0, 2)
    near = [(0, 'c', '50:10:Ann:160000;70:5:Cal:160000'), (analyze.SEARCH_GAP, 'c', '50:10:Ann:158800')]
    assert analyze.search_stats(near) == (0, 1, 0, 2)


def test_a_reup_is_still_seen_by_a_search_half_an_hour_later():
    rows = [(0, 'c', '50:10:Ann:80000;70:5:Cal:40000'), (60, 'c', '50:10:Ann:79940'),
            (60 + 1800, 'c', '50:10:Ann:78140;65:5:Cal:40000')]
    assert analyze.search_stats(rows) == (0, 1, 1, 2)


def _archive(tmp_path, t_old, t_new):
    st = Store(str(tmp_path / 'a.sqlite'))
    old = fx.searches(t_old, t_old + 60, [(t_old, 77, 'c', [(50, 10, 'Ann', 40000), (70, 5, 'Cal', 40000)]),
                                           (t_old + 60, 77, 'c', [(50, 10, 'Ann', 39940)])])
    new = fx.searches(t_new, t_new + 60, [(t_new, 77, 'c', [(50, 10, 'Ann', 40000), (70, 5, 'Dee', 40000)]),
                                           (t_new + 60, 77, 'c', [(50, 10, 'Ann', 39940)])])
    b = [fx.batch(1, 'q', t_old + 60, old), fx.batch(2, 'q', t_new + 60, new)]
    b += fx.our_scan(3, t_new + 100, [(2589, 5, 305, 4)])
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    return st


def test_items_count_takedowns_over_the_last_two_weeks_only(tmp_path):
    st = _archive(tmp_path, 100 * DAY, 130 * DAY)
    e = analyze.items(st)[77]
    assert (e['takedowns'], e['sellers']) == (1, 2), 'the takedown and the seller of a month ago left out'
    st.close()


def test_items_count_both_inside_the_two_weeks(tmp_path):
    st = _archive(tmp_path, 125 * DAY, 130 * DAY)
    e = analyze.items(st)[77]
    assert (e['takedowns'], e['sellers']) == (2, 3)
    st.close()


def _ones(prices):
    return [(p, 1, 'S%d' % k, 3) for k, p in enumerate(prices)]


def test_a_row_cut_off_the_end_at_the_top_price_is_not_a_takedown():
    before = _ones(list(range(100, 155)) + [155] * 5)
    after = [(99, 1, 'New', 3)] + before[:59]       # one of the five at 155 pushed off the 60 kept
    assert len(before) == len(after) == analyze.ROWS_MAX
    assert analyze.search_units('i', before, after) == (0, 0)
    assert analyze.search_changes('i', before, after) == (0, [])


def test_a_commoditys_dearest_kept_row_is_whole_so_units_gone_from_it_were_taken_down():
    before = [(p, 10, 'S%d' % p, 40000) for p in range(100, 160)]
    after = before[:59] + [(159, 4, 'S159', 40000)]
    assert analyze.search_units('c', before, after) == (0, 6)
