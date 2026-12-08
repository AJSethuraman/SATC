"""An item's sales for the minutes it was searched closely come from its searches, not from the full scans (8 Dec
2026). Two full scans 15 minutes apart never see what was posted and bought between them: against searches a few
minutes apart, the scans' sales a day were a third of what sold for the middle item, and for Thick Spider's Silk,
searched closely for 7.2 hours, 8,700 a day against the searches' 19,600. The owner: "build it and get this buttoned
up so i can look at it in game"."""
import analyze
import brain
import fixtures as fx
from store import Store

DAY = 86400
H = 3600
T = 10 * DAY + 20 * H


def _ingest(tmp_path, batches, buys=None):
    tmp_path.mkdir(exist_ok=True)
    st = Store(str(tmp_path / 'a.sqlite'))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(batches, buys=buys))), 'ACC')
    return st


def _scans(a, b, gone=1):
    """Our two full scans: five listings of 20 with days left, `gone` of them gone at the second (20 units each)."""
    return fx.our_scan(10, a, [(2589, 20, 1000, 4)] * 5) + fx.our_scan(12, b, [(2589, 20, 1000, 4)] * (5 - gone))


def _searched(n, rows, item=2589):
    """rows: [(t, units at 50c)]: searches of the item, Ann's at the cheapest and Bob's 5 dearer that stay."""
    t0 = rows[0][0]
    return fx.batch(n, 'q', rows[-1][0], fx.searches(t0, rows[-1][0], [
        (t, item, 'c', [(50, q, 'Ann', 80000 - (t - t0)), (60, 5, 'Bob', 80000 - (t - t0))]) for t, q in rows]))


# --- the looks themselves ------------------------------------------------------------------------------------------

def test_two_searches_close_together_are_a_look():
    rows = [(0, 'c', '50:100:Ann:80000;60:5:Bob:80000'), (300, 'c', '50:70:Ann:79700;60:5:Bob:79700')]
    assert analyze.search_looks(rows) == [(0, 300, 30)]


def test_further_apart_than_seven_minutes_is_no_look():
    assert analyze.SEARCH_CLOSE == 7 * 60
    def rows(gap):
        return [(0, 'c', '50:100:Ann:80000'), (gap, 'c', '50:70:Ann:%d' % (80000 - gap))]
    assert analyze.search_looks(rows(analyze.SEARCH_CLOSE)) == [(0, analyze.SEARCH_CLOSE, 30)]
    assert analyze.search_looks(rows(analyze.SEARCH_CLOSE + 1)) == []
    # each two next to each other, never the first against the third
    three = [(0, 'c', '50:100:Ann:80000'), (400, 'c', '50:90:Ann:79600'), (800, 'c', '50:70:Ann:79200')]
    assert analyze.search_looks(three) == [(0, 400, 10), (400, 800, 20)]


def test_one_at_a_time_is_a_look_up_to_thirty_minutes():
    # the game's watch list searches gear every 20 minutes; time left is a band there (3: over 12 hours)
    assert analyze.SEARCH_CLOSE_ONE == 30 * 60
    def rows(gap, kind='i'):
        return [(0, kind, '5300000:1:Ann:3;5400000:1:Bob:3'), (gap, kind, '5400000:1:Bob:3')]
    assert analyze.search_looks(rows(1200)) == [(0, 1200, 1)]
    assert analyze.search_looks(rows(analyze.SEARCH_CLOSE_ONE)) == [(0, analyze.SEARCH_CLOSE_ONE, 1)]
    assert analyze.search_looks(rows(analyze.SEARCH_CLOSE_ONE + 1)) == []
    assert analyze.search_looks(rows(1200, 'c')) == []          # what stacks keeps its 7 minutes


def test_one_at_a_time_a_seller_relisting_lower_is_not_a_sale():
    # Lionheart Helm, 8 Dec 2026: the cheapest gone and its seller back a few gold under the next. A full scan, with
    # no names, counts one sold; the search sees it's Ann again
    rows = [(0, 'i', '5300000:1:Ann:3;5400000:1:Bob:3'), (1200, 'i', '5290000:1:Ann:3;5400000:1:Bob:3')]
    assert analyze.search_looks(rows) == [(0, 1200, 0)]
    # gone and not back: sold
    rows = [(0, 'i', '5300000:1:Ann:3;5400000:1:Bob:3'), (1200, 'i', '5400000:1:Bob:3')]
    assert analyze.search_looks(rows) == [(0, 1200, 1)]
    # another seller coming in under it while it sells is still a sale
    rows = [(0, 'i', '5300000:1:Ann:3;5400000:1:Bob:3'), (1200, 'i', '5250000:1:Cal:3;5400000:1:Bob:3')]
    assert analyze.search_looks(rows) == [(0, 1200, 1)]


def test_gear_searched_through_the_scans_reads_by_its_searches(tmp_path):
    # two full scans 15 minutes apart: one helm gone and one new, a few gold cheaper (no names: 1 sold by the scans).
    # Its two searches 20 minutes apart, around the scans, saw Ann take hers down and list it again: none sold
    helm = 12640
    b = (fx.our_scan(10, T, [(helm, 1, 5300000, 4), (helm, 1, 5400000, 4)])
         + fx.our_scan(12, T + 900, [(helm, 1, 5290000, 4), (helm, 1, 5400000, 4)]))
    assert analyze.items(_ingest(tmp_path / 'scans', b + [fx.all_sold(30, T - H, item=99)]))[helm]['sold'] > 0
    srch = fx.batch(20, 'q', T + 1100, fx.searches(T - 100, T + 1100, [
        (T - 100, helm, 'i', [(5300000, 1, 'Ann', 3), (5400000, 1, 'Bob', 3)]),
        (T + 1100, helm, 'i', [(5290000, 1, 'Ann', 3), (5400000, 1, 'Bob', 3)])]))
    e = analyze.items(_ingest(tmp_path / 'both', b + [srch]))[helm]
    assert e['sold'] == 0 and e['hrs_srch'] == 0.3


def _helm(hours, kind='i', scans_gone=True):
    """`hours` of searches of a helm every 20 minutes, in which one is bought in the first 20 and nothing after;
    then two of our full scans 15 minutes apart, where one helm left and a cheaper one came (1 sold, by the scans)."""
    helm = 12640
    b = (fx.our_scan(10, T, [(helm, 1, 5300000, 4), (helm, 1, 5400000, 4)])
         + fx.our_scan(12, T + 900, [(helm, 1, 5290000, 4) if scans_gone else (helm, 1, 5300000, 4), (helm, 1, 5400000, 4)]))
    t0 = T - 8 * H
    left = (lambda t: 3) if kind == 'i' else (lambda t: 170000 - (t - t0))
    rows = [(t0, helm, kind, [(5290000, 1, 'Ann', left(t0)), (5400000, 1, 'Bob', left(t0))])]
    for k in range(1, hours * 3 + 1):
        t = t0 + k * 1200
        rows.append((t, helm, kind, [(5400000, 1, 'Bob', left(t))]))
    return helm, b + [fx.batch(20, 'q', rows[-1][0], fx.searches(t0, rows[-1][0], rows))]


def test_gear_searched_six_hours_reads_by_its_searches_alone(tmp_path):
    # 1 sold in 6 searched hours: 4 a day. The scans' quarter hour, where a seller's relist read as a sale, is out
    assert analyze.SEARCHED_ONE == 6 * H
    helm, b = _helm(6)
    e = analyze.items(_ingest(tmp_path, b))[helm]
    assert e['sold'] == round(1 * DAY / (6 * H), 1) == 4.0
    assert e['hrs'] == 6.0 and e['hrs_srch'] == 6.0 and e['est'] == 0
    h0, hourly = e['h']
    assert round(sum(hourly), 3) == 1                # the hours chart too: the searches' one, not the scans' as well


def test_gear_searched_under_six_hours_still_counts_the_scans(tmp_path):
    # 5 hours 40 minutes searched: the scans' quarter hour and its 1 are still in, with the searches' 1
    helm, b = _helm(5)
    e = analyze.items(_ingest(tmp_path, b))[helm]
    assert e['sold'] == round(2 * DAY / (5 * H + 900), 1)
    assert e['hrs'] == 5.2 and e['hrs_srch'] == 5.0


def test_what_stacks_searched_six_hours_still_counts_the_scans(tmp_path):
    # the rule is for what's sold one at a time: a stack's scans stay in however long it was searched
    helm, b = _helm(6, kind='c')
    e = analyze.items(_ingest(tmp_path, b))[helm]
    assert 'hrs_srch' not in e                       # 20 minutes apart is no look for a stack: its scans alone
    assert e['sold'] == round(1 * DAY / 900, 1)
    # and searched every 5 minutes for 6 hours, its scans still count beside the searches
    t0 = T - 8 * H
    rows = [(t0 + k * 300, helm, 'c', [(5290000, 100 - (1 if k else 0), 'Ann', 170000 - k * 300)]) for k in range(73)]
    b = [x for x in b if '	q	' not in str(x)][:4] + [fx.batch(21, 'q', rows[-1][0], fx.searches(t0, rows[-1][0], rows))]
    e = analyze.items(_ingest(tmp_path / 'close', b))[helm]
    assert e['hrs_srch'] == 6.0 and e['hrs'] == 6.2 and e['sold'] == round(2 * DAY / (6 * H + 900), 1)


def test_gear_by_its_searches_alone_leaves_the_hour_weights_and_other_items(tmp_path):
    # Two hours of our scans, 15 minutes apart: cloth sells in the first hour (80) and helms in the second (40), so
    # the second hour's share of the day comes from the helms. Cloth reads the same whether the helm goes by its
    # searches alone (6 searched hours) or not (5): how busy an hour is still counts the helm's sales in the scans.
    def cloth(hours):
        helm, b = _helm(hours)
        s0 = T + 30 * H
        for k in range(9):
            b += fx.our_scan(40 + 2 * k, s0 + k * 900, [(2589, 20, 1000, 4)] * max(1, 5 - k)
                             + [(helm, 1, 5300000, 4)] * (50 - 10 * max(0, k - 4)))
        got = analyze.items(_ingest(tmp_path / str(hours), b))
        return got[2589]['sold'], got[helm]['hrs']
    (six, helm_six), (five, helm_five) = cloth(6), cloth(5)
    assert helm_six == 6.0 and helm_five > 6.0       # the helm did change over
    assert six == five > 0
    # and the hours are weighed: the same 80 in two flat hours would read 80 * 12 a day
    assert six != round(80 * DAY / (2 * H), 1)


def test_a_look_with_none_sold_is_still_a_look():
    rows = [(0, 'c', '50:100:Ann:80000'), (300, 'c', '50:100:Ann:79700')]
    assert analyze.search_looks(rows) == [(0, 300, 0)]


def test_a_look_counts_what_sold_not_what_was_taken_down_or_bought_by_you():
    # Bob's dearer 5 gone while Ann's stayed: taken down, not sold
    rows = [(0, 'c', '50:100:Ann:80000;60:5:Bob:80000'), (300, 'c', '50:70:Ann:79700')]
    assert analyze.search_looks(rows) == [(0, 300, 30)]
    # 20 of the 30 were your own buy; never under none
    assert analyze.search_looks(rows, lambda a, b: 20 if (a, b) == (0, 300) else 0) == [(0, 300, 10)]
    assert analyze.search_looks(rows, lambda a, b: 99) == [(0, 300, 0)]


def test_a_look_reads_the_clock():
    # 800 gone above a price a listing joined: not known, so not taken down, and not sold either
    rows = [(0, 'c', '200:5:Ann:20000;204:800:Bob:30000'), (100, 'c', '200:13:Zed:28795')]
    assert analyze.search_looks(rows) == [(0, 100, 0)]


# --- in the item's sales a day -------------------------------------------------------------------------------------

def test_with_no_searches_the_scans_count_as_before(tmp_path):
    e = analyze.items(_ingest(tmp_path, _scans(T, T + 900) + [fx.all_sold(20, T - H, item=99)]))[2589]
    assert e['sold'] == round(20 * DAY / 900, 1) and e['hrs'] == 0.2 and 'hrs_srch' not in e


def test_searched_right_through_the_pair_the_searches_are_the_count(tmp_path):
    # the scans saw 20 leave in their 15 minutes; the searches, every 5 minutes across the same 15, saw 90 bought
    # (most posted and bought between the scans): 90, not 20, and not 110
    b = _scans(T, T + 900) + [_searched(20, [(T, 100), (T + 300, 60), (T + 600, 30), (T + 900, 10)])]
    e = analyze.items(_ingest(tmp_path, b))[2589]
    assert e['sold'] == round(90 * DAY / 900, 1)
    assert e['hrs'] == 0.2 and e['hrs_srch'] == 0.2


def test_searched_through_part_of_the_pair_the_scans_keep_the_rest(tmp_path):
    # searched for the first 5 of the 15 minutes, 40 bought: the scans' 20 count for the other 10 minutes' worth
    b = _scans(T, T + 900) + [_searched(20, [(T, 100), (T + 300, 60)])]
    e = analyze.items(_ingest(tmp_path, b))[2589]
    assert e['sold'] == round((40 + 20 * 600 / 900) * DAY / 900, 1)
    assert e['hrs'] == 0.2 and e['hrs_srch'] == 0.1


def test_searched_outside_any_pair_adds_its_minutes_and_its_sales(tmp_path):
    # an hour before the scans: 5 minutes more watched, 40 more sold
    b = _scans(T, T + 900) + [_searched(20, [(T - H, 100), (T - H + 300, 60)])]
    e = analyze.items(_ingest(tmp_path, b))[2589]
    assert e['sold'] == round((20 + 40) * DAY / 1200, 1)
    assert e['hrs'] == 0.3 and e['hrs_srch'] == 0.1


def test_searched_across_the_end_of_the_pair(tmp_path):
    # the last 200 seconds of the pair and 200 after it, 40 bought: the scans keep 700 of their 900 seconds' worth
    b = _scans(T, T + 900) + [_searched(20, [(T + 700, 100), (T + 1100, 60)])]
    e = analyze.items(_ingest(tmp_path, b))[2589]
    assert e['sold'] == round((40 + 20 * 700 / 900) * DAY / 1100, 1)
    assert e['hrs'] == 0.3 and e['hrs_srch'] == 0.1


def test_another_items_searches_leave_this_one_alone(tmp_path):
    b = _scans(T, T + 900) + [_searched(20, [(T, 100), (T + 300, 60)], item=2592)]
    got = analyze.items(_ingest(tmp_path, b))
    assert got[2589]['sold'] == round(20 * DAY / 900, 1) and 'hrs_srch' not in got[2589]
    assert got[2592]['sold'] == round(40 * DAY / 900, 1)     # no scan holds it: its 5 searched minutes and the pair


def test_your_own_buys_come_off_the_searches_count(tmp_path):
    b = _scans(T, T + 900) + [_searched(20, [(T, 100), (T + 300, 60), (T + 600, 30), (T + 900, 10)])]
    e = analyze.items(_ingest(tmp_path, b, [(2589, T + 100, 25)]))[2589]
    assert e['sold'] == round(65 * DAY / 900, 1)


def test_searches_too_far_apart_change_nothing(tmp_path):
    b = _scans(T, T + 900) + [_searched(20, [(T, 100), (T + 800, 60)])]
    e = analyze.items(_ingest(tmp_path, b))[2589]
    assert e['sold'] == round(20 * DAY / 900, 1) and 'hrs_srch' not in e


def test_the_hours_chart_carries_the_searches_count(tmp_path):
    b = _scans(T, T + 900) + [_searched(20, [(T, 100), (T + 300, 60), (T + 600, 30), (T + 900, 10)])]
    h0, hourly = analyze.items(_ingest(tmp_path, b))[2589]['h']
    assert round(sum(hourly), 3) == 90 and round(hourly[(T - h0) // H], 3) == 90


def test_the_hour_weights_stay_the_scans_for_every_item(tmp_path):
    # how busy each hour of the day is comes from the scans alone, searched item or not: an item's searches change
    # its own count, never how another item's hours are weighed. 8 to 9 pm twice (50 an hour) and 3 to 4 am (none)
    def archive(searched):
        b, n = [fx.all_sold(1, T - 2 * H, item=99)], 2
        night = T + 3 * DAY - 17 * H
        for start in (T, night, T + 6 * DAY):
            for k in range(5):
                gone = 5 if start != night and k else 0
                b += fx.our_scan(n, start + k * 900, [(2589, 2, 100, 4)] * (100 - gone * k) + [(2592, 2, 100, 4)] * (100 - gone * k))
                n += 2
        if searched:
            b.append(_searched(90, [(T + 60, 500), (T + 360, 100)], item=2592))
        return b
    (tmp_path / 'a').mkdir()
    (tmp_path / 'b').mkdir()
    plain = analyze.items(_ingest(tmp_path / 'a', archive(False)))
    with_s = analyze.items(_ingest(tmp_path / 'b', archive(True)))
    assert plain[2589]['sold'] == with_s[2589]['sold'] and plain[2589]['sold'] > 0
    assert with_s[2592]['sold'] > plain[2592]['sold']


def test_the_brain_carries_the_searched_hours(tmp_path):
    b = _scans(T, T + 900) + [_searched(20, [(T + k * 300, 1000 - 10 * k) for k in range(4)])]
    st = _ingest(tmp_path, b)
    text = brain.text(st, 'ACC', now=T + 1000)
    assert 'hrs_srch = 0.2' in text


# --- the seconds of each hour an item was read as it went (hw), for the item page's whole days ---------------------

def test_an_item_never_searched_has_no_seconds_of_its_own(tmp_path):
    info = {}
    e = analyze.items(_ingest(tmp_path, _scans(T, T + 900) + [fx.all_sold(20, T - H, item=99)]), info=info)[2589]
    assert 'hw' not in e and sum(info['watched'][1]) == 900       # the market's seconds are its seconds


def test_searched_inside_the_scans_the_seconds_are_counted_once(tmp_path):
    # searched every 5 minutes right through the scans' 15: still 15 minutes watched, the market's own, so none sent
    b = _scans(T, T + 900) + [_searched(20, [(T, 100), (T + 300, 60), (T + 600, 30), (T + 900, 10)])]
    assert 'hw' not in analyze.items(_ingest(tmp_path, b))[2589]


def test_searched_outside_the_scans_adds_its_seconds_to_the_items_own(tmp_path):
    # the scans' 15 minutes, and searches for 10 minutes two hours before: the item's hours hold both, and the 30 the
    # searches saw sold sit in the hour they were watched
    info = {}
    b = _scans(T, T + 900) + [_searched(20, [(T - 2 * H, 100), (T - 2 * H + 300, 80), (T - 2 * H + 600, 70)])]
    e = analyze.items(_ingest(tmp_path, b), info=info)[2589]
    t0, secs = e['hw']
    assert t0 == info['watched'][0] == e['h'][0]
    assert secs[-3:] == [600, 0, 900] and sum(secs) == 1500
    assert info['watched'][1][-3:] == [0, 0, 900]
    assert e['h'][1][-3:] == [30, 0, 20]


def test_gear_by_its_searches_alone_has_only_its_searched_seconds(tmp_path):
    helm, b = _helm(6)
    e = analyze.items(_ingest(tmp_path, b))[helm]
    t0, secs = e['hw']
    assert sum(secs) == 6 * H                                       # the scans' quarter hour is not in them
    assert round(sum(e['h'][1]), 3) == 1
    # searched on through the scans' quarter hour: those seconds are its searches', so they stay in
    helm, b = _helm(9)
    assert sum(analyze.items(_ingest(tmp_path / 'nine', b))[helm]['hw'][1]) == 9 * H


def test_a_busy_hour_is_written_to_two_places():
    assert [brain._num2(x) for x in (1.0, 0.2, 1.333, 1.47, 0, 2.0)] == ['1', '0.2', '1.33', '1.47', '0', '2']


def test_the_busy_hours_are_sent_once_enough_sold_to_weigh_them(tmp_path):
    # two hours of scans: 80 cloth in the first hour, none in the second
    b = []
    s0 = T + 30 * H
    for k in range(9):
        b += fx.our_scan(40 + 2 * k, s0 + k * 900, [(2589, 20, 1000, 4)] * max(1, 5 - k))
    b.append(fx.all_sold(80, s0 - H, item=99))
    info = {}
    analyze.items(_ingest(tmp_path, b), info=info)
    first = (s0 % DAY) // H
    assert info['busy'][first] == 2.0 and info['busy'][first + 1] == 0.2    # twice the usual, and the least it goes
    assert [x for k, x in enumerate(info['busy']) if k not in (first, first + 1)] == [1.0] * 22


def test_the_brain_holds_the_seconds_watched_and_the_busy_hours(tmp_path):
    b = _scans(T, T + 900) + [_searched(20, [(T - 2 * H, 100), (T - 2 * H + 300, 80), (T - 2 * H + 600, 70)])]
    text = brain.text(_ingest(tmp_path, b), 'ACC', now=T + 3 * H)
    h0 = (T // H - 167) * H
    assert 'watched = { ["%s"] = "%d:%s0,0,900" },' % (fx.MARKET, h0, '0,' * 165) in text
    assert 'busy = { ["%s"] = "%s" },' % (fx.MARKET, ','.join(['1'] * 24)) in text
    assert 'hw = "%d:%s600,0,900"' % (h0, '0,' * 165) in text
