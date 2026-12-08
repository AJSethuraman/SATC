"""A cheaper price that is "still there" is only proof the dearer ones were taken down if it is the same listings
(8 Dec 2026). Silk Cloth, Sunday 20:38: 800 left 2s 04c and 2s 05c between two searches and were read as taken down,
because 13 sat at 2s 00c in both. That row's time left was 28,795 seconds: an 8-hour listing posted five seconds before
the second search. A price's time left is its newest listing's, and it runs down by the seconds between two searches
(47,715 of 47,742 rows whose units hadn't changed, within 15 seconds), so one that hasn't run down had a listing join
it, and what was there before may have been bought.

Also here: a price the player is at. Its units are everyone's at that price, so it is left out of both searches, not
read as gone from one (7 Dec 2026: 6,000 Mithril Gyro-Shot counted sold when the owner listed beside them)."""
import analyze
import fixtures as fx
from store import Store

DAY = 86400


def silk(clock):
    """Two searches 100 seconds apart: 800 gone above a price that is there in both, with `clock` left on it after."""
    before = [(200, 5, 'Ann', 20000), (204, 500, 'Bob', 30000), (205, 300, 'Cal', 30000), (220, 40, 'Dee', 30000)]
    after = [(200, 13, 'Zed', clock), (220, 40, 'Dee', 29900)]
    return before, after


def test_under_a_price_that_ran_down_it_is_a_takedown():
    before, after = silk(19900)
    assert analyze.search_units('c', before, after, dt=100) == (0, 800)
    assert analyze.search_changes('c', before, after, 100) == (0, ['Bob', 'Cal'])
    assert analyze._read('c', before, after, 100)[2] == 0


def test_under_a_price_a_listing_joined_it_is_not_known():
    before, after = silk(28795)
    assert analyze.search_units('c', before, after, dt=100) == (0, 0)       # not taken down, and not sold either
    assert analyze.search_changes('c', before, after, 100) == (0, [])
    assert analyze._read('c', before, after, 100)[2] == 800


def test_without_the_seconds_between_every_price_there_held():
    before, after = silk(28795)
    assert analyze.search_units('c', before, after) == (0, 800)
    assert analyze._read('c', before, after)[2] == 0


def test_the_slack_is_fifteen_seconds():
    assert analyze.CLOCK_SLACK == 15
    before, after = silk(20000 - 100 + analyze.CLOCK_SLACK)
    assert analyze.search_units('c', before, after, dt=100) == (0, 800)
    before, after = silk(20000 - 100 + analyze.CLOCK_SLACK + 1)
    assert analyze.search_units('c', before, after, dt=100) == (0, 0)


def test_a_time_left_that_is_not_one_says_nothing():
    # the game has given 1,193,046 hours
    before, after = silk(1193046 * 3600)
    assert analyze.search_units('c', before, after, dt=100) == (0, 800)
    before = [(200, 5, 'Ann', 1193046 * 3600)] + before[1:]
    assert analyze.search_units('c', before, [(200, 13, 'Zed', 28795), (220, 40, 'Dee', 29900)], dt=100) == (0, 800)
    assert analyze._joined('c', None, 28795, 100) is False and analyze._joined('c', 20000, None, 100) is False


def test_an_item_with_bands_for_time_left_has_no_clock():
    # one at a time: time left is a band (0 to 3), not seconds, and the same band after is no listing joining
    before = [(200, 1, 'Ann', 3), (260, 1, 'Bob', 3)]
    after = [(200, 1, 'Ann', 3)]
    assert analyze.search_units('i', before, after, dt=100) == (0, 1)


def test_above_a_price_that_held_it_is_still_a_takedown():
    # 2s 00c had a listing join; 2s 10c ran down, the same listings: gone between the two isn't known, gone above is
    before = [(200, 5, 'Ann', 20000), (205, 3, 'Dee', 30000), (210, 10, 'Bob', 30000), (220, 4, 'Cal', 30000)]
    after = [(200, 13, 'Zed', 28795), (210, 10, 'Bob', 29900)]
    cheap, taken, unknown, _ = analyze._read('c', before, after, 100)
    assert (cheap, taken, unknown) == ([], {220: 4}, 3)
    assert analyze.search_units('c', before, after, dt=100) == (0, 4)
    assert analyze.search_changes('c', before, after, 100) == (0, ['Cal'])
    # some gone from the price that held itself: under one that may have been bought out, so not known either
    after = [(200, 13, 'Zed', 28795), (210, 8, 'Bob', 29900)]
    assert analyze._read('c', before, after, 100)[:3] == ([], {220: 4}, 5)


def test_the_cheapest_price_selling_is_still_sold_whatever_its_clock():
    # some of the cheapest went and a listing joined it: those gone at it are sold, as before
    before = [(200, 50, 'Ann', 20000), (210, 10, 'Bob', 30000)]
    after = [(200, 20, 'Zed', 28795), (210, 10, 'Bob', 29900)]
    assert analyze.search_units('c', before, after, dt=100) == (30, 0)


def test_a_price_the_player_joined_is_not_its_units_gone():
    # 7 Dec 2026, Mithril Gyro-Shot: four sellers' 6,000 at 25c, then the owner's 6,000 beside them
    before = [(25, 6000, 'Ann/Bob', 40000), (30, 100, 'Cal', 40000)]
    after = [(25, 12000, 'player/Ann', 172800), (30, 100, 'Cal', 39900)]
    assert analyze.search_units('c', before, after, dt=100) == (0, 0)
    assert analyze.search_changes('c', before, after, 100) == (0, [])
    # and the other way: the player's gone from a price others are still at
    assert analyze.search_units('c', after, before, dt=100) == (0, 0)


def test_gone_above_a_price_the_player_is_at_is_not_known():
    # the player beside others at 25c in both: how many of the 25c are whose isn't given, so 25c can't be shown to
    # have held, and it can't have run out either
    before = [(25, 12000, 'player/Ann', 40000), (30, 100, 'Cal', 40000)]
    after = [(25, 11000, 'player/Ann', 39900)]
    cheap, taken, unknown, _ = analyze._read('c', before, after, 100)
    assert (cheap, taken, unknown) == ([], {}, 100)
    # the same when the player joined it between the two
    before = [(25, 6000, 'Ann', 40000), (30, 100, 'Cal', 40000)]
    after = [(25, 12000, 'player/Ann', 172800)]
    assert analyze._read('c', before, after, 100)[:3] == ([], {}, 100)
    assert analyze.search_units('c', before, after, dt=100) == (0, 0)


def test_one_at_a_time_the_players_rows_are_just_left_out():
    # each row is one seller's there, so another's at the player's price is counted like any other
    before = [(50, 1, 'Ann', 3), (50, 1, 'player', 3), (60, 1, 'Bob', 3)]
    after = [(50, 1, 'player', 3), (60, 1, 'Bob', 3)]
    assert analyze.search_units('i', before, after, dt=100) == (1, 0)
    # and one relisted at the player's price by its seller is that seller's relist
    after = [(45, 1, 'player', 3), (45, 1, 'Ann', 3), (60, 1, 'Bob', 3)]
    assert analyze.search_units('i', [(50, 1, 'Ann', 3), (60, 1, 'Bob', 3)], after, dt=100) == (0, 1)


def rows(clock):
    return [(0, 'c', '200:5:Ann:20000;204:500:Bob:30000'), (100, 'c', '200:13:Zed:%d' % clock)]


def test_the_takedowns_in_the_brain_use_the_clock():
    assert analyze.search_stats(rows(19900))[:2] == (0, 1)
    assert analyze.search_stats(rows(28795))[:2] == (0, 0)


def test_the_share_uses_the_clock():
    assert analyze.search_split(rows(19900)) == (0, 500)
    assert analyze.search_split(rows(28795)) == (0, 0)


def test_the_share_in_the_brain_uses_the_clock(tmp_path):
    def share(clock):
        st = Store(str(tmp_path / ('a%d.sqlite' % clock)))
        t0 = 10 * DAY
        b = [fx.batch(1, 'q', t0 + 200, fx.searches(t0, t0 + 3600, [
            (t0, 2589, 'c', [(200, 5, 'Ann', 20000), (204, 500, 'Bob', 30000)]),
            (t0 + 100, 2589, 'c', [(200, 13, 'Zed', clock)])]))]
        st.ingest(str(fx.write(tmp_path / ('Marketwright-ACC-%d.lua' % clock), fx.saved(b))), 'ACC')
        return analyze.items(st)[2589].get('takedowns')
    assert share(19900) == 1
    assert share(28795) == 0
