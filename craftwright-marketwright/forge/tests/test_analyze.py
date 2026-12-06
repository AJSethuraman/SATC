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
    # ours staying doesn't make a dearer one's going a takedown either
    before = [(40, 10, 'player', 40000), (50, 10, 'Ann', 40000)]
    after = [(40, 10, 'player', 40000)]
    assert analyze.search_changes('c', before, after) == (10, [])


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
        (0, 'c', '50:10:Ann:40000;70:5:Cal:40000'),
        (60, 'c', '50:10:Ann:40000'),                      # Cal took theirs down
        (600, 'c', '50:10:Ann:40000;65:5:Cal:40000'),      # and put it back up cheaper: a re-up
        (700, 'c', '50:10:Ann:40000'),                     # down again
        (700 + analyze.REUP + 1, 'c', '50:10:Ann:40000;66:5:Cal:40000'),   # too late: a new listing
    ]
    sold, takedowns, reups, sellers = analyze.search_stats(rows)
    assert (sold, takedowns, reups, sellers) == (0, 2, 1, 2)


def test_reprice_between_two_searches_is_a_takedown_and_reup():
    rows = [(0, 'c', '50:10:Ann:40000;70:5:Cal:40000'), (60, 'c', '50:10:Ann:40000;64:5:Cal:40000')]
    assert analyze.search_stats(rows) == (0, 1, 1, 2)


# --- over the archive ----------------------------------------------------------------------------------------------

def test_items_from_the_archive(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    t0 = 10 * DAY
    b = [fx.batch(1, 'w', t0, fx.sweep(t0, [(2589, 50, 20), (4306, 30, 100)], full=True)),
         fx.batch(2, 'w', t0 + 60, fx.sweep(t0 + 60, [(2589, 50, 14)])),
         fx.batch(4, 'q', t0 + 200, fx.searches(t0, t0 + 3600, [
             (t0 + 10, 2589, 'c', [(50, 10, 'Ann', 40000), (70, 5, 'Cal', 40000), (45, 2, 'player', 40000)]),
             (t0 + 70, 2589, 'c', [(50, 6, 'Ann', 40000)]),
             (t0 + 900, 2589, 'c', [(50, 6, 'Ann', 40000), (68, 5, 'Cal', 40000)])])),
         fx.batch(5, 's', t0, fx.snapshot(t0, [(2589, 50, 20, 61)]))]
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    got = analyze.items(st)
    e = got[2589]
    assert 'sold' not in e   # sweeps and one scan: no two full scans, no sales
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
