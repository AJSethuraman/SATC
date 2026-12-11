"""backtest.cheapest_split: units gone dearer than a listing that stayed were pulled, not bought."""
import backtest
import signing

GAP = 15 * 60


def L(*rows):
    """(count, each, band) rows -> scan_listings shape, buyout the whole auction's."""
    out = {}
    for n, each, band in rows:
        out.setdefault((n, n * each), []).append(band)
    return {7: out}


def test_dearer_gone_while_a_cheaper_one_stayed_was_pulled():
    before = L((20, 100, 2), (20, 110, 2), (20, 120, 2))
    after = L((20, 100, 2))
    assert backtest.cheapest_split(before, after, GAP) == {7: (0, 40, 100)}


def test_the_cheapest_gone_could_be_sold():
    before = L((20, 100, 2), (20, 110, 2), (20, 120, 2))
    after = L((20, 110, 2), (20, 120, 2))
    assert backtest.cheapest_split(before, after, GAP) == {7: (20, 0, 110)}


def test_all_gone_could_be_sold():
    assert backtest.cheapest_split(L((20, 100, 2), (20, 110, 2)), L(), GAP) == {7: (40, 0, None)}


def test_a_partial_buy_at_the_cheapest_is_the_units_bought():
    assert backtest.cheapest_split(L((20, 100, 2), (20, 110, 2)), L((15, 100, 2), (20, 110, 2)), GAP) == {7: (5, 0, 100)}


def test_one_at_a_time_items_are_left_out():
    assert backtest.cheapest_split(L((1, 100, 2), (1, 110, 2)), L((1, 100, 2)), GAP) == {}


def test_gaps_is_a_job_the_forge_runs():
    assert 'gaps' in signing.JOBS


def test_gone_at_the_same_price_as_one_that_stayed_could_be_sold():
    # two at 1s each, one gone: the game fills a price in its own order, so that one could have been bought
    assert backtest.cheapest_split(L((20, 100, 2), (20, 100, 3)), L((20, 100, 3)), GAP) == {7: (20, 0, 100)}
