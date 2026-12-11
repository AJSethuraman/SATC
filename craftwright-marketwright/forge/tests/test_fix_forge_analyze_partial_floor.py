"""A cheapest listing partly bought is still there: dearer ones gone above it were taken down, not sold."""
from fractions import Fraction

import analyze
import backtest

GAP = 15 * 60


def L(*rows):
    """(count, each, band) rows -> scan_listings shape, buyout the whole auction's."""
    out = {}
    for n, each, band in rows:
        out.setdefault((n, n * each), []).append(band)
    return {1: out}


def test_dearer_gone_above_a_partly_bought_cheapest_were_taken_down():
    before = L((508, 10, 3), (100, 12, 3), (50, 15, 3))
    after = L((507, 10, 3), (50, 15, 3))
    assert analyze.listing_gap(before, after, GAP) == {1: 1}
    assert analyze.listing_gap(before, after, GAP, banded=True) == {1: 1}
    # and with no other listing whole in both scans
    assert analyze.listing_gap(L((508, 10, 3), (100, 12, 3)), L((507, 10, 3)), GAP) == {1: 1}


def test_the_backtests_split_reads_it_the_same():
    before = L((508, 10, 3), (100, 12, 3), (50, 15, 3))
    after = L((507, 10, 3), (50, 15, 3))
    assert backtest.cheapest_split(before, after, GAP) == {1: (1, 100, Fraction(10))}


def test_a_smaller_one_posted_since_at_the_price_is_not_what_is_left_of_it():
    # the 15 has more time left than the 20 had: a new listing, so nothing is known to have stayed
    before, after = L((20, 100, 1), (20, 110, 2)), L((15, 100, 3))
    assert analyze.listing_gap(before, after, GAP, banded=True) == {1: 40}


def test_pairs_worked_out_under_the_old_rule_are_worked_out_again():
    assert analyze.GAP_RULES >= 5


def test_bought_of_one_partly_bought_above_another_still_counts():
    # Gold Power Core's shape, with a whole listing gone dearer than both: 1 + 2 sold, the 30 taken down
    before = L((508, 257, 2), (59, 256, 2), (30, 300, 2))
    after = L((507, 257, 2), (57, 256, 2))
    assert analyze.listing_gap(before, after, GAP) == {1: 3}
    assert backtest.cheapest_split(before, after, GAP) == {1: (3, 30, Fraction(256))}
