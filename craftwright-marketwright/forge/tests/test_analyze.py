import analyze
import fixtures as fx
from store import Store

DAY = 86400


# --- searches ------------------------------------------------------------------------------------------------------

def test_search_cheapest_gone_is_sold():
    before = [(50, 10, 'Ann', 40000), (55, 10, 'Bob', 40000)]
    after = [(55, 10, 'Bob', 40000)]
    assert analyze.search_changes('c', before, after) == (10, [])


def test_search_partial_sale():
    before = [(50, 10, 'Ann', 40000), (55, 10, 'Bob', 40000)]
    after = [(50, 4, 'Ann', 40000), (55, 10, 'Bob', 40000)]
    assert analyze.search_changes('c', before, after) == (6, [])


def test_search_dearer_gone_while_cheaper_stays_is_a_takedown():
    before = [(50, 10, 'Ann', 40000), (70, 5, 'Cal', 40000)]
    after = [(50, 10, 'Ann', 40000)]
    assert analyze.search_changes('c', before, after) == (0, ['Cal'])


def test_search_running_out_is_neither():
    before = [(50, 10, 'Ann', 40000), (70, 5, 'Cal', 300)]
    after = [(50, 10, 'Ann', 40000)]
    assert analyze.search_changes('c', before, after) == (0, [])
    # an item's shortest band is running out; a longer one isn't
    assert analyze.search_changes('i', [(50, 1, 'Ann', 3), (70, 1, 'Cal', 0)], [(50, 1, 'Ann', 3)]) == (0, [])
    assert analyze.search_changes('i', [(50, 1, 'Ann', 3), (70, 1, 'Cal', 1)], [(50, 1, 'Ann', 3)]) == (0, ['Cal'])


def test_search_own_left_out():
    before = [(40, 10, 'player', 40000), (50, 10, 'Ann', 40000)]
    after = [(50, 10, 'Ann', 40000)]
    assert analyze.search_changes('c', before, after) == (0, [])
    # ours staying doesn't make a dearer one's going a takedown, and it isn't a sale either: the game sells the
    # cheapest first, and how many at our price are ours isn't given, so whether that price held isn't known
    before = [(40, 10, 'player', 40000), (50, 10, 'Ann', 40000)]
    after = [(40, 10, 'player', 40000)]
    assert analyze.search_changes('c', before, after) == (0, [])
    assert analyze.search_units('c', before, after) == (0, 0)
    assert analyze._read('c', before, after)[2] == 10


def test_a_row_whose_seller_names_change_is_not_a_sale():
    # 6 Dec 2026, item 4337: a row at 7.50s named "Kawka Bloodrage/Orsi..." then "Bot Man/Groknar..." while 45 left
    before = [(740, 2, 'Butim', 40000), (750, 1567, 'Kawka/Orsi', 40000), (770, 4, '', 40000)]
    after = [(749, 21, 'Too Deadly', 40000), (750, 1522, 'Bot Man/Groknar', 40000), (770, 4, '', 40000)]
    assert analyze.search_changes('c', before, after) == (2 + 45, [])
    assert analyze.search_units('c', before, after) == (47, 0)
    # names the game hadn't loaded yet, then loaded: nothing happened
    assert analyze.search_units('c', [(748, 5, '', 40000), (760, 3, 'A', 40000)],
                                [(748, 5, 'Veiled Intent', 40000), (760, 3, 'B', 40000)]) == (0, 0)


def test_search_all_gone_is_sold():
    assert analyze.search_changes('c', [(50, 3, 'Ann', 9999), (60, 2, 'Bob', 9999)], []) == (5, [])


def test_reup_within_two_hours_only():
    rows = [
        (0, 'c', '50:10:Ann:80000;70:5:Cal:40000'),
        (60, 'c', '50:10:Ann:79940'),                      # Cal took theirs down
        (600, 'c', '50:10:Ann:79400;65:5:Cal:40000'),      # and put it back up cheaper: a re-up
        (700, 'c', '50:10:Ann:79300'),                     # down again
        (700 + analyze.REUP + 1, 'c', '50:10:Ann:72099;66:5:Cal:40000'),   # too late: a new listing
    ]
    sold, takedowns, reups, sellers = analyze.search_stats(rows)
    assert (sold, takedowns, reups, sellers) == (0, 2, 1, 2)


def test_reprice_between_two_searches_is_a_takedown_and_reup():
    rows = [(0, 'c', '50:10:Ann:40000;70:5:Cal:40000'), (60, 'c', '50:10:Ann:39940;64:5:Cal:40000')]
    assert analyze.search_stats(rows) == (0, 1, 1, 2)


# --- over the archive ----------------------------------------------------------------------------------------------

def test_items_from_the_archive(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    t0 = 10 * DAY
    b = [fx.batch(1, 'w', t0, fx.sweep(t0, [(2589, 50, 20), (4306, 30, 100)], full=True)),
         fx.batch(2, 'w', t0 + 60, fx.sweep(t0 + 60, [(2589, 50, 14)])),
         fx.batch(4, 'q', t0 + 200, fx.searches(t0, t0 + 3600, [
             (t0 + 10, 2589, 'c', [(50, 10, 'Ann', 40000), (70, 5, 'Cal', 40000), (45, 2, 'player', 40000)]),
             (t0 + 70, 2589, 'c', [(50, 6, 'Ann', 39940)]),
             (t0 + 900, 2589, 'c', [(50, 6, 'Ann', 39110), (68, 5, 'Cal', 40000)])])),
         fx.batch(5, 's', t0, fx.snapshot(t0, [(2589, 50, 20, 61)]))]
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    got = analyze.items(st)
    e = got[2589]
    # sweeps and one scan: no two full scans. The minute between its first two searches is all that was watched: 4 of
    # Ann's bought in it (the third search is too long after to count, analyze.SEARCH_CLOSE). The game shows no
    # figure from under MW.FORGE_HRS hours
    assert e['sold'] == round(4 * DAY / 60, 1) and e['hrs'] == 0 and 'hrs_srch' not in e and e['est'] == 0
    assert e['takedowns'] == 1 and e['reups'] == 1 and e['sellers'] == 2
    assert e['typ'] == 61 and e['low'] == 50 and e['days'] == 1


def test_sweeps_give_prices_not_sales(tmp_path):
    # Runecloth, 6 Dec 2026: the sweep's count wobbled by hundreds a minute while, by the full scans either side, no
    # listing left. Between our two scans nothing went: none sold, however the sweeps between read.
    st = Store(str(tmp_path / 'a.sqlite'))
    t0 = 10 * DAY
    same = [(14047, 20, 9600, 4)] * 5
    b = fx.our_scan(1, t0, same) + fx.our_scan(3, t0 + 900, same) + [fx.all_sold(5, t0 - 3600, item=99)]
    n = 6
    for k, listed in enumerate([100, 60, 110, 40, 100, 70, 100]):
        t = t0 + 60 + k * 150   # the last after the second scan
        b.append(fx.batch(n, 'w', t, fx.sweep(t, [(14047, 470 + k, listed)], full=(k == 0))))
        n += 1
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    e = analyze.items(st)[14047]
    assert e['sold'] == 0 and e['hrs'] == round(900 / 3600, 1)
    assert e['low'] == 476   # the newest sweep's lowest: sweeps still give prices


# --- sales each hour, for the item page's charts (h) ----------------------------------------------------------------

def _hours_archive(tmp_path, scans, item=2589):
    """scans: [(t, listings of 5)], our own full scans; and searches where every unit sold, so none is taken down."""
    st = Store(str(tmp_path / 'a.sqlite'))
    b, n = [], 1
    for t, k in scans:
        b += fx.our_scan(n, t, [(item, 5, 305, 4)] * k)
        n += 2
    b.append(fx.all_sold(n, scans[-1][0] - 100, item=99))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    return st


def test_hourly_spread_evenly_over_the_hours_a_pair_spans(tmp_path):
    h = 500 * 3600
    # ten to one hour to ten past the next: 5 gone, 2.5 in each
    st = _hours_archive(tmp_path, [(h + 3000, 4), (h + 4200, 3)])
    e = analyze.items(st)[2589]
    t0, counts = e['h']
    assert len(counts) == analyze.HOURS == 168
    assert t0 == (h + 3600) - 167 * 3600 and t0 % 3600 == 0   # ends with the hour holding the newest look
    assert counts[-2:] == [2.5, 2.5] and sum(counts) == 5
    assert e['sold'] == round(5 * DAY / 1200, 1)               # the figures already sent: unchanged


def test_hourly_leaves_out_a_long_gap_between_scans(tmp_path):
    # The hours' counts are what was read as it went. An hour between two scans sees few of its sales, and the item
    # page works a day out from the seconds watched closely: those 5 with no seconds beside them would read as a
    # busy day. They still count in the sales a day.
    h = 500 * 3600
    st = _hours_archive(tmp_path, [(h, 5), (h + 3600, 4), (h + 3600 + 900, 2)])
    info = {}
    e = analyze.items(st, info=info)[2589]
    t0, counts = e['h']
    assert counts[-2:] == [0, 10] and sum(counts) == 10
    assert e['sold'] == round(15 * DAY / 4500, 1)
    # the seconds watched closely each hour, the same hours as the counts; the marks as before
    assert info['watched'] == (t0, [0] * 166 + [0, 900])
    assert info['cover'][1][-2:] == [1, 2]
    assert info['busy'] == [1.0] * 24                           # too few sold to weigh the hours: all the usual


def test_watched_is_the_seconds_of_each_hour_scans_close_together_cover():
    h0 = 100 * 3600
    pairs = [(h0 + 3000, h0 + 4200),            # 10 minutes in the first hour, 10 in the second
             (h0 + 4200, h0 + 5400),            # 20 more in the second
             (h0 + 5400, h0 + 5400 + 1201),     # a second past 20 minutes apart: not close
             (h0 - 600, h0 + 300),              # across the start: its 5 minutes inside
             (h0 + 3 * 3600 - 300, h0 + 3 * 3600 + 300)]   # across the end
    assert analyze.watched(pairs, h0, hours=3) == [900, 1800, 300]
    assert analyze.SHORT_GAP == 1200


def test_hourly_the_last_168_hours_only(tmp_path):
    n = 600 * 3600 + 1800          # the newest look, half past an hour
    h0 = (n // 3600 - 167) * 3600  # the first of the last 168 hours
    st = _hours_archive(tmp_path, [
        (n - 10 * DAY, 4), (n - 10 * DAY + 600, 3),   # 10 days ago: in the day's figure, not the hours
        (h0 - 600, 4), (h0 + 600, 2),                 # across the window's start: half of 10 in it
        (n - 600, 4), (n, 3)])                        # the newest hour
    e = analyze.items(st)[2589]
    t0, counts = e['h']
    assert t0 == h0
    assert counts[0] == 5 and counts[-1] == 5 and sum(counts) == 10
    assert e['sold'] == round(20 * DAY / (600 + 1200 + 600), 1)   # all 20 in the sales a day


def test_hourly_only_for_an_item_selling_one_a_day_or_more(tmp_path, monkeypatch):
    t = 700 * 3600
    st = Store(str(tmp_path / 'a.sqlite'))
    b = (fx.our_scan(1, t, [(2589, 5, 305, 4)] * 4 + [(2592, 1, 99, 4)] * 2 + [(4306, 3, 50, 4)])
         + fx.our_scan(3, t + 600, [(2589, 5, 305, 4)] * 3 + [(2592, 1, 99, 4)] + [(4306, 3, 50, 4)])
         + [fx.all_sold(5, t + 500, item=99)])
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    got = analyze.items(st)
    assert got[2589]['sold'] == 720 and got[2592]['sold'] == 144 and got[4306]['sold'] == 0
    assert 'h' in got[2589] and 'h' in got[2592] and 'h' not in got[4306]   # none sold: none
    monkeypatch.setattr(analyze, 'HOURS_MIN', 720)
    got = analyze.items(st)
    assert 'h' in got[2589], 'at the cut: kept'
    assert 'h' not in got[2592], 'under it: left out'
    assert got[2592]['sold'] == 144, 'the rest of the item as before'


# --- the usual price, the same for every copy (usual, udays) -------------------------------------------------------

def test_usual_a_step_a_day_from_each_days_middle_typical():
    a = analyze.USUAL_ALPHA
    # day 1: 100; day 2: 120, 200, 130 (the middle, 130); day 4: 90 (a day not seen is no step)
    u, d = analyze.usual({4: [90], 1: [100], 2: [120, 200, 130]})
    want = 100 + (130 - 100) * a
    want = want + (90 - want) * a
    assert u == round(want) and d == 3


def test_usual_follows_two_days_the_same_way():
    # Heavy Kodo Stew, 8 Dec 2026: 65s, 50s, 33s, 25s a day; the average alone said 54s 51c
    u, d = analyze.usual({20793: [6499], 20794: [5000], 20795: [3295], 20796: [2543]})
    assert (u, d) == (2919, 4), u
    # and back up again
    u, _ = analyze.usual({1: [5000], 2: [5000], 3: [3000], 4: [3000], 5: [5000], 6: [5200]})
    assert u == 5100, u
    # one day off is no move: the average stands, either way round
    a = analyze.USUAL_ALPHA
    for days in ({1: [5000], 2: [5000], 3: [5000], 4: [2000]}, {1: [5000], 2: [5000], 3: [2000], 4: [5000]}):
        want = 5000.0
        for v in (days[3][0], days[4][0]):
            want = want + (v - want) * a
        assert analyze.usual(days)[0] == round(want), days
    # two days level with what it was before: no move
    assert analyze.usual({1: [5000], 2: [5000], 3: [5000], 4: [4000]})[0] != 4500
    # two days alone: nothing before them to move from
    assert analyze.usual({1: [6500], 2: [5000]})[0] == round(6500 + (5000 - 6500) * a)


def test_usual_from_the_last_60_days_only():
    u, d = analyze.usual({0: [10000], 70: [100], 71: [100]}, today=72)
    assert u == 100 and d == 2, 'a price 72 days old is left out'
    assert analyze.usual({0: [10000]}, today=72) == (None, 0)
    u, d = analyze.usual({k: [50] for k in range(150)})
    assert d == 60 and u == 50, 'at most 60 days'


def test_items_carry_the_usual_from_every_copys_scans(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    t0 = 10 * DAY + 3600
    b, n = [], 1
    for day, each in enumerate([60, 80, 70]):
        t = t0 + day * DAY
        b += fx.our_scan(n, t, [(2589, 5, each * 5, 4)] * 4) + fx.our_scan(n + 2, t + 600, [(2589, 5, each * 5, 4)] * 3)
        n += 4
    b.append(fx.batch(n, 's', t0 + 2 * DAY + 900, fx.snapshot(t0 + 2 * DAY + 900, [(2589, 70, 15, 400)])))   # a guildmate's
    b.append(fx.all_sold(n + 1, t0 + 500, item=99))
    b.append(fx.all_sold(n + 2, t0 + 700, item=2589))   # searched too: sent however old its scans, for its sellers
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    e = analyze.items(st)[2589]
    want, days = analyze.usual({10: [60, 60], 11: [80, 80], 12: [70, 70, 400]})
    assert days == 3 and want == 75, '80 and 70 both over the 60 before them: their middle'
    assert e['usual'] == want and e['udays'] == 3
    old = analyze.items(st, now=t0 + 80 * DAY)[2589]
    assert 'sellers' in old and 'usual' not in old and 'udays' not in old, 'all of it over 60 days old: none sent'


# --- the highest price that really sold lately (paid) ---------------------------------------------------------------

def test_paid_is_the_highest_price_a_tenth_of_sales_went_at_or_over():
    # the owner's example, 9 Dec 2026: of 1,500 sold, 10 at 2s and 90 at 1s 75c say nothing; 400 at 1s 65c or more do
    sales = [(600, 156), (500, 160), (300, 165), (90, 175), (10, 200)]
    assert analyze.paid(sales) == 165
    # held at 2s with buyers paying it: 800 of 1,500 at 2s
    assert analyze.paid([(200, 190), (500, 199), (800, 200)]) == 200
    # exactly a tenth is enough
    assert analyze.paid([(90, 100), (10, 300)]) == 300
    # an hour with sales and no price seen, or none sold, is no evidence
    assert analyze.paid([(50, None), (0, 500), (5, 120)]) == 120
    assert analyze.paid([]) is None and analyze.paid([(0, 100)]) is None


def _priced_archive(tmp_path, scans, item=2589):
    """scans: [(t, listings of 5, price each)], our own full scans."""
    st = Store(str(tmp_path / 'a.sqlite'))
    b, n = [], 1
    for t, k, each in scans:
        b += fx.our_scan(n, t, [(item, 5, 5 * each, 4)] * k)
        n += 2
    b.append(fx.all_sold(n, scans[-1][0] - 100, item=99))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    return st


def test_items_carry_what_sold_at_each_hours_lowest(tmp_path):
    h = 500 * 3600
    # an hour at 2s: 5 sold; the next at 1s 56c: 100 sold. 5 of 105 at 2s is under a tenth
    st = _priced_archive(tmp_path, [(h, 10, 200), (h + 900, 9, 200), (h + 3600, 40, 156), (h + 4500, 20, 156)])
    assert analyze.items(st)[2589]['paid'] == 156


def test_items_paid_follows_a_price_that_held(tmp_path):
    h = 500 * 3600
    # 20 of 120 sold at 2s: a sixth, so 2s really sold
    st = _priced_archive(tmp_path, [(h, 10, 200), (h + 900, 6, 200), (h + 3600, 40, 156), (h + 4500, 20, 156)])
    assert analyze.items(st)[2589]['paid'] == 200


def test_items_paid_takes_the_lowest_seen_in_the_hour(tmp_path):
    h = 500 * 3600
    # 20 of 120 went in an hour that was 2s at its scans but 1s 50c at a sweep between them: they went at 1s 50c or
    # near it, not 2s
    st = _priced_archive(tmp_path, [(h, 10, 200), (h + 900, 6, 200), (h + 3600, 40, 156), (h + 4500, 20, 156)])
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-2.lua', fx.saved(
        [fx.batch(50, 'w', h + 400, fx.sweep(h + 400, [(2589, 150, 30)]))], outbox_id=1796400100))), 'ACC')
    assert analyze.items(st)[2589]['paid'] == 156


def test_items_paid_counts_what_searches_saw_sell(tmp_path):
    h = 500 * 3600
    # 5 sold at 2s between scans; 60 bought out at 40c between two searches a minute apart
    st = _priced_archive(tmp_path, [(h, 10, 200), (h + 900, 9, 200), (h + 3600, 40, 156), (h + 4500, 40, 156)])
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-2.lua', fx.saved(
        [fx.all_sold(60, h + 4200, item=2589)], outbox_id=1796400100))), 'ACC')
    assert analyze.items(st)[2589]['paid'] == 40


def test_items_paid_is_from_the_last_day_only(tmp_path):
    h = 500 * 3600
    # 2s two days ago, 1s 56c now: what sold two days ago isn't what sells today
    st = _priced_archive(tmp_path, [(h, 30, 200), (h + 900, 10, 200),
                                    (h + 2 * DAY, 40, 156), (h + 2 * DAY + 900, 38, 156)])
    assert analyze.items(st)[2589]['paid'] == 156
