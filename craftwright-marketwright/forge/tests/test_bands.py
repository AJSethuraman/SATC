"""The banded listing match (analyze.listing_gap(banded=True)) and your own buys in the back test."""
import gzip
import os

import analyze
import backtest

KEY = (20, 20000)      # a stack of 20 for 2g
GAP = 15 * 60


def scan(*bands):
    return {7: {KEY: list(bands)}}


def test_a_sale_replaced_by_a_new_listing_of_the_same_stack_and_price():
    # 12 hours left before, 2 days after: not the same listing, so the one before went
    before, after = scan(2), scan(3)
    assert analyze.listing_gap(before, after, GAP) == {}
    assert analyze.listing_gap(before, after, GAP, banded=True) == {7: 20}


def test_a_listing_whose_time_fell_is_the_same_one():
    assert analyze.listing_gap(scan(2), scan(1), GAP, banded=True) == {}
    assert analyze.listing_gap(scan(3, 3), scan(3, 3), GAP, banded=True) == {}


def test_the_ones_gone_are_the_shortest_lived():
    # three before (2 days, 12 hours, 30 minutes); one after with 2 days: of the two gone, the 30-minute one could
    # have run out in 15 minutes and isn't counted, the 12-hour one is
    assert analyze.listing_gap(scan(3, 2, 0), scan(3), GAP, banded=True) == {7: 20}
    assert analyze.listing_gap(scan(3, 2, 0), scan(3), GAP) == {7: 20}


def test_banded_never_counts_fewer_than_the_old_rule():
    import itertools
    for before in itertools.product(range(4), repeat=3):
        for n in range(4):
            for after in itertools.product(range(4), repeat=n):
                old = analyze.listing_gap(scan(*before), scan(*after), GAP).get(7, 0)
                new = analyze.listing_gap(scan(*before), scan(*after), GAP, banded=True).get(7, 0)
                assert new >= old, (before, after)


def test_your_own_buys_are_read_from_the_newest_saved_file(tmp_path):
    raw = tmp_path / 'raw'
    raw.mkdir()
    text = ('MarketwrightDB = { ["lots"] = { ["-Horde"] = { [7972] = { { ["t"] = 1000, ["n"] = 98, ["each"] = 4, '
            '["how"] = "bought" }, { ["t"] = 1100, ["n"] = 5, ["each"] = 9, ["how"] = "made" } } }, '
            '["Other"] = { [7972] = { { ["t"] = 1000, ["n"] = 7, ["each"] = 4, ["how"] = "bought" } } } } }\n')
    with gzip.open(os.path.join(raw, 'Marketwright-ACCT-1.lua.gz'), 'wb') as f:
        f.write(text.encode('latin-1'))
    assert backtest.own_buys(str(raw), '-Horde') == {7972: [(1000, 98)]}
    assert backtest.own_buys(str(tmp_path / 'none'), '-Horde') == {}
