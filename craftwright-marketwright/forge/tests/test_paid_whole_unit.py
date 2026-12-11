"""`paid` needs at least one whole unit counted sold in the last day (owner's pick, OPEN-QUESTIONS 11 Dec 2026, #15).

A fifth of one estimated unit leaving in a watched hour at 9s used to set the 'sold up to' price for an item that had
sold at 1s 56c for days. Under one unit counted is no price: no `paid`, and a relist keeps only the other caps."""
import analyze


def test_a_fraction_of_one_sale_is_no_paid():
    assert analyze.paid([(0.2, 900)]) is None
    assert analyze.paid([(0.2, 900), (0.5, 156)]) is None     # 0.7 counted in all: still under one unit


def test_one_whole_unit_is_enough():
    assert analyze.paid([(1, 156)]) == 156
    assert analyze.paid([(0.5, 900), (0.5, 156)]) == 900      # one unit from two hours' fractions
    assert analyze.paid([(0.3, 160), (0.3, 160), (0.4, 156)]) == 160   # summed fractions that land on 1


def test_units_with_no_price_seen_do_not_count_toward_the_unit():
    # an hour's sales with no lowest seen say nothing about a price, so they can't make up the whole unit
    assert analyze.paid([(5, None), (0.5, 900)]) is None

def test_fractions_that_make_one_unit_still_count_after_rounding():
    # the hourly estimates are floats: 0.01 + 0.29 + 0.70 adds to 0.9999999999999999, and that is one whole unit
    assert analyze.paid([(0.01, 160), (0.29, 160), (0.70, 156)]) == 160
