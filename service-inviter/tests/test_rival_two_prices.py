"""A rival's ad with more than one price (the owner, 11 Dec 2026, item 31): the price after the
seller word counts, falling back to the first price; and each city named takes the nearest price
after it, falling back to that same price."""
import pytest
from test_group import world, say_trade

LOCK = {"player": ("Me", "WARLOCK", 60, "Thunder Bluff")}


def prices_after(line):
    g = world(LOCK, "summons = { price = 35, match = true, floor = 10, undercut = 1 }")
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.opts = { marks = false }')
    say_trade(g, "Other", line)
    at = lambda city: g.eval(f'ServiceInviterCore.Setting(ServiceInviterDB, "summons", "{city}").price')
    return at("Thunder Bluff"), at("Undercity")


@pytest.mark.parametrize("line, tb", [
    ("Stop paying 50s! selling summons to TB 20s", 19),      # was read at 50s, so nothing moved
    ("selling summons to TB 20s, others charge 50s", 19),
    ("selling 20s summons to TB", 19),                       # no price after TB: the seller's price
    ("TB summons 20s, we sell", 19),                         # no price after the seller word: the first
    ("dont buy cheap TB summons PST we have them for 20s+tip", 19),
])
def test_the_price_after_the_seller_word(line, tb):
    assert prices_after(line)[0] == tb


def test_each_city_takes_the_price_next_to_it():
    assert prices_after("WTS summons TB 20s, UC 30s") == (19, 29)


def test_a_pricier_city_does_not_drag_the_other_down():
    # UC at 1 gold is over your max, so UC stays where it was; until 11 Dec it was read at 20s too
    assert prices_after("WTS summons TB 20s, UC 1g") == (19, 35)


def test_one_price_for_two_cities():
    assert prices_after("WTS summons TB/UC 20s") == (19, 19)


def test_core_reads_each_city():
    g = world(LOCK, "")
    out = g.eval('''(function()
        local d, per = ServiceInviterCore.AdPrices("WTS summons TB 20s, UC 1g 50s",
            { "wts" }, { { label = "TB", words = { "tb" } }, { label = "UC", words = { "uc" } }, { label = "BB", words = { "bb" } } })
        return d .. "/" .. per.TB .. "/" .. per.UC .. "/" .. tostring(per.BB) end)()''')
    assert out == "20/20/150/nil"


def test_core_a_city_with_no_price_after_it_takes_the_ads_price():
    g = world(LOCK, "")
    out = g.eval('''(function()
        local d, per = ServiceInviterCore.AdPrices("selling 20s summons to TB, 50s elsewhere is too much",
            { "selling" }, { { label = "TB", words = { "tb" } } })
        local d2, per2 = ServiceInviterCore.AdPrices("selling 20s summons to TB",
            { "selling" }, { { label = "TB", words = { "tb" } } })
        return d .. "/" .. per.TB .. "/" .. d2 .. "/" .. per2.TB end)()''')
    assert out == "20/50/20/20"


def test_no_city_named_takes_the_price_after_the_seller_word():
    # no city named sets every city; until 11 Dec this read 50s, over your max, so nothing moved
    assert prices_after("Stop paying 50s! selling summons 20s") == (19, 19)


def test_si_prices_names_each_citys_price():
    g = world(LOCK, "summons = { price = 35, match = true, floor = 10, undercut = 1 }")
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.opts = { marks = false }')
    say_trade(g, "Other", "WTS summons TB 20s, UC 1g")
    log = g.eval('ServiceInviter_Test.Jobs.rivalLog[1].result')
    assert log == "counted: TB 20 silver, UC 1 gold"
