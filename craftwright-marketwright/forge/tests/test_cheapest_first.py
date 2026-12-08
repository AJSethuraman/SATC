"""listing_gap's cheapest rule: a stackable sells cheapest first, so units gone dearer than a listing there in both
scans were taken down, not sold. And the share learned from searches then covers only what that rule can't see: a
seller among the cheapest gone reposting lower."""
import analyze

GAP = 15 * 60


def L(*rows):
    """(count, each, band) rows -> scan_listings shape for item 7, buyout the whole auction's."""
    out = {}
    for n, each, band in rows:
        out.setdefault((n, n * each), []).append(band)
    return {7: out}


def test_dearer_gone_while_a_cheaper_one_stayed_isnt_counted():
    before, after = L((20, 100, 2), (20, 110, 2)), L((20, 100, 2))
    assert analyze.listing_gap(before, after, GAP) == {}
    assert analyze.listing_gap(before, after, GAP, banded=True) == {}
    assert analyze.listing_gap(before, after, GAP, cheapest=False) == {7: 20}


def test_the_cheapest_gone_is_counted():
    assert analyze.listing_gap(L((20, 100, 2), (20, 110, 2)), L((20, 110, 2)), GAP) == {7: 20}


def test_gone_at_the_price_of_one_that_stayed_is_counted():
    assert analyze.listing_gap(L((20, 100, 2), (20, 100, 3)), L((20, 100, 3)), GAP) == {7: 20}


def test_all_gone_is_counted():
    assert analyze.listing_gap(L((20, 100, 2), (20, 110, 2)), L(), GAP) == {7: 40}


def test_one_at_a_time_a_buyer_picks():
    # gear: a dearer one can be bought with a cheaper one still there
    assert analyze.listing_gap(L((1, 100, 2), (1, 110, 2)), L((1, 100, 2)), GAP) == {7: 1}


def test_small_egg():
    # 8 Dec 2026, 16 minutes: 782 at 6s 24c became 123 while 18 at 6s 00c stayed; 1,209 at 6s 00c and 218 at
    # 5s 90c posted since. Counted 659 sold before; none could have been
    before = L((18, 600, 2), (782, 624, 2))
    after = L((18, 600, 2), (1209, 600, 3), (218, 590, 3), (123, 624, 2))
    assert analyze.listing_gap(before, after, 16 * 60, cheapest=False) == {7: 659}
    assert analyze.listing_gap(before, after, 16 * 60) == {}


def test_a_partial_buy_at_the_cheapest_still_counts():
    assert analyze.listing_gap(L((508, 2570, 2), (20, 2600, 2)), L((507, 2570, 2), (20, 2600, 2)), GAP) == {7: 1}


def test_the_search_share_counts_only_relists_at_the_cheapest():
    before = [(40, 40, 'Ann', 40000), (45, 10, 'Cal', 40000), (50, 5, 'Bob', 40000), (70, 30, 'Dee', 40000)]
    after = [(35, 10, 'Cal', 40000), (50, 5, 'Bob', 40000)]
    assert analyze.search_units('c', before, after) == (40, 40)          # Cal's relist and Dee's 30 above Bob's
    assert analyze.search_units('c', before, after, cheap_only=True) == (40, 10)   # Cal's relist alone


def test_the_rules_version_moved():
    assert analyze.GAP_RULES >= 4
