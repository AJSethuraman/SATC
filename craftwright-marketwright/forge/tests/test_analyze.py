import analyze
import fixtures as fx
from store import Store

DAY = 86400


# --- sweeps -------------------------------------------------------------------------------------------------------

def test_sweep_drop_is_sold_rise_is_listings():
    times = [0, 60, 120, 180]
    obs = {0: (50, 20), 60: (50, 15), 120: (50, 25), 180: (52, 22)}
    sold, covered = analyze.sweep_sales(times, obs)
    assert sold == 5 + 3            # 20->15 and 25->22 (lowest 50->52, no jump); 15->25 is new listings
    assert covered == 180


def test_sweep_jump_not_counted():
    # the cheapest went in one go and the lowest doubled: could be a takedown as easily as a buy
    sold, _ = analyze.sweep_sales([0, 60], {0: (50, 20), 60: (100, 5)})
    assert sold == 0


def test_sweep_zero_is_not_sold_and_back_is_a_relist():
    sold, _ = analyze.sweep_sales([0, 60, 120], {0: (50, 20), 60: (None, 0), 120: (50, 20)})
    assert sold == 0


def test_sweep_hole_is_not_counted():
    # an hour with no sweeps between: neither the drop across it nor the hour counts
    sold, covered = analyze.sweep_sales([0, 60, 3660, 3720], {0: (50, 20), 3660: (50, 10), 3720: (50, 8)})
    assert sold == 2 and covered == 120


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
         # 4306 isn't in this full sweep: gone (0), not sold
         fx.batch(3, 'w', t0 + 120, fx.sweep(t0 + 120, [(2589, 50, 12)], full=True)),
         fx.batch(4, 'q', t0 + 200, fx.searches(t0, t0 + 3600, [
             (t0 + 10, 2589, 'c', [(50, 10, 'Ann', 40000), (70, 5, 'Cal', 40000), (45, 2, 'player', 40000)]),
             (t0 + 70, 2589, 'c', [(50, 6, 'Ann', 40000)]),
             (t0 + 900, 2589, 'c', [(50, 6, 'Ann', 40000), (68, 5, 'Cal', 40000)])])),
         fx.batch(5, 's', t0, fx.snapshot(t0, [(2589, 50, 20, 61)]))]
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    got = analyze.items(st)
    e = got[2589]
    assert e['sold'] == round(8 * DAY / 120, 1)   # 6 then 2 over two minutes of sweeps
    assert e['hrs'] == round(120 / 3600, 1)
    assert e['takedowns'] == 1 and e['reups'] == 1 and e['sellers'] == 2
    assert e['typ'] == 61 and e['low'] == 50 and e['days'] == 1
    assert got[4306]['sold'] == 0


def test_sweep_with_nothing_changed_still_counts_as_watched(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    b = [fx.batch(1, 'w', 0 + DAY, fx.sweep(DAY, [(2589, 50, 20)], full=True)),
         fx.batch(2, 'w', DAY + 600, fx.sweep_header_only(DAY + 600)),
         fx.batch(3, 'w', DAY + 1200, fx.sweep(DAY + 1200, [(2589, 50, 10)]))]
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    e = analyze.items(st)[2589]
    # without the empty sweep, 20 minutes between the two would be a hole and nothing counted
    assert e['sold'] == round(10 * DAY / 1200, 1)


def test_sweep_zero_with_a_price_still_not_sold():
    # the game may write the old lowest beside a listed of 0: still not counted as sold
    sold, _ = analyze.sweep_sales([0, 60], {0: (50, 20), 60: (50, 0)})
    assert sold == 0


def test_full_sweep_without_an_item_means_gone(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    b = [fx.batch(1, 'w', DAY, fx.sweep(DAY, [(2589, 50, 20), (1, 1, 1)], full=True)),
         fx.batch(2, 'w', DAY + 60, fx.sweep(DAY + 60, [(1, 1, 1)], full=True)),      # 2589 not there: gone
         fx.batch(3, 'w', DAY + 120, fx.sweep(DAY + 120, [(2589, 50, 15)]))]         # back with 15: new, not 5 sold
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    assert analyze.items(st)[2589]['sold'] == 0
