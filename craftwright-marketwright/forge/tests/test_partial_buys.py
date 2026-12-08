"""A commodity auction partly bought: the rest stays listed at the same price as a smaller auction, and only the
units bought are sold. Gold Power Core (10558), 8 Dec 2026: a 508 became a 507 and a 59 a 57, three sold, and the
Forge counted 567 gone, which made 395 of that hour's sales."""
import analyze

GAP = 15 * 60
P = 25700     # 25s 70c each; a scan's buyout is the whole auction's


def gap(before, after, banded=False):
    return analyze.listing_gap({10558: before}, {10558: after}, GAP, banded)


def test_the_gold_power_core_pairs():
    before = {(508, 508 * P): [2], (59, 59 * 25600): [2]}
    after = {(507, 507 * P): [2], (57, 57 * 25600): [2]}
    for banded in (False, True):
        assert gap(before, after, banded) == {10558: 3}


def test_the_scans_own_rows():
    # 11:13:56 and 11:30:34, 8 Dec 2026, as the scans wrote them: buyout is the whole auction's, 25s 70c each
    for banded in (False, True):
        assert gap({(508, 1305560): [2]}, {(507, 1302990): [2]}, banded) == {10558: 1}


def test_bought_down_counts_even_when_the_listing_could_have_run_out():
    # the rest is still there, so none of it ran out: 2 bought, even with under 30 minutes left
    for banded in (False, True):
        assert gap({(10, 10 * P): [0]}, {(8, 8 * P): [0]}, banded) == {10558: 2}


def test_a_smaller_auction_with_more_time_left_is_a_new_one():
    # 12 hours left before, 2 days after: time only falls, so the 8 isn't what's left of the 10
    for banded in (False, True):
        assert gap({(10, 10 * P): [2]}, {(8, 8 * P): [3]}, banded) == {10558: 10}


def test_a_smaller_auction_at_another_price_is_not_what_is_left():
    for banded in (False, True):
        assert gap({(10, 10 * P): [2]}, {(8, 8 * (P + 1)): [2]}, banded) == {10558: 10}


def test_a_bigger_auction_is_not_what_is_left():
    for banded in (False, True):
        assert gap({(10, 10 * P): [2]}, {(12, 12 * P): [2]}, banded) == {10558: 10}


def test_one_remainder_is_what_is_left_of_one_auction_only():
    # two 10s gone, one 8 posted since: one 10 was bought down by 2, the other went whole
    for banded in (False, True):
        assert gap({(10, 10 * P): [2, 2]}, {(8, 8 * P): [2]}, banded) == {10558: 12}


def test_the_fewest_units_are_counted():
    # a 10 (30 minutes to 2 hours left) and a 6 (under 30 minutes) gone, a 5 there after with under 30 minutes: the
    # 5 is left of the 6 (1 bought, and the 10 sold whole: 11) or of the 10 (5 bought, and the 6 may have run out:
    # 5). Counted as few as could be
    for banded in (False, True):
        assert gap({(10, 10 * P): [1], (6, 6 * P): [0]}, {(5, 5 * P): [0]}, banded) == {10558: 5}


def test_a_remainder_already_matched_at_its_own_count_is_not_used_again():
    # an 8 before and after is the same 8; a 10 gone is gone whole
    for banded in (False, True):
        assert gap({(10, 10 * P): [2], (8, 8 * P): [2]}, {(8, 8 * P): [2]}, banded) == {10558: 10}


def test_nothing_changed_counts_nothing():
    for banded in (False, True):
        assert gap({(10, 10 * P): [2]}, {(10, 10 * P): [2]}, banded) == {}


def test_the_rules_version_moved_so_stored_pairs_are_worked_out_again():
    assert analyze.GAP_RULES >= 3   # 2 compared whole-auction buyouts and changed nothing


def test_a_remainder_longer_lived_than_one_still_there_at_its_count():
    # a 10 and an 8 (30 minutes to 2 hours) before; two 8s after, one with 2 days left and the other the same 8 as
    # before: the 2-day 8 is what's left of the 10, also with 2 days left
    for banded in (False, True):
        assert gap({(10, 10 * P): [3], (8, 8 * P): [1]}, {(8, 8 * P): [3, 1]}, banded) == {10558: 2}
