"""A buyer's bare "for 25" (a number over 5 with no unit) is an offer of 25 silver; under your price it
is a near miss, as "wtb tb sum 25s" is (the owner, 11 Dec 2026, item 30). Buyers only: a rival's
ad with a bare number is not read as a price."""
from test_group import world, say_trade, whisper, invited, job

LOCK = {"player": ("Me", "WARLOCK", 60, "Thunder Bluff")}


def lock(services="summons = { price = 35 }"):
    g = world(LOCK, services)
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.opts = { marks = false }')
    return g


def test_for_25_under_your_price_is_a_near_miss():
    g = lock()
    whisper(g, "Kaldrok", "wtb summon to TB for 25")
    assert invited(g) == []
    assert any("offers 25 silver, under your 35 silver" in l for l in g.plain())


def test_for_25_in_trade_is_a_near_miss_too():
    g = lock()
    say_trade(g, "Kaldrok", "wtb summon to TB for 25")
    assert invited(g) == []


def test_for_40_over_your_price_is_still_invited():
    g = lock()
    whisper(g, "Kaldrok", "wtb summon to TB for 40")
    assert invited(g) == ["Kaldrok"]


def test_a_head_count_is_not_an_offer():
    g = lock("portals = { price = 35 }")
    size = lambda t: g.eval('ServiceInviterCore.BareOffer("%s")' % t)
    assert size("wtb summon to TB for 25") == 25
    assert size("wtb summon to TB for 5") is None
    assert size("wtb summons to TB for 10 ppl") is None
    assert size("wtb summon to TB for 25s") is None
    assert size("wtb summon to TB") is None


def test_a_rivals_bare_number_does_not_move_your_price():
    g = lock("summons = { price = 35, match = true, floor = 10, undercut = 1 }")
    say_trade(g, "Other", "WTS summons to TB for 20")
    assert g.eval('ServiceInviterCore.Setting(ServiceInviterDB, "summons", "Thunder Bluff").price') == 35

def test_a_raid_size_or_a_time_is_not_an_offer():
    g = lock()
    bare = lambda t: g.eval('ServiceInviterCore.BareOffer("%s")' % t)
    assert bare("LF summons to ZG for 20 man raid") is None
    assert bare("wtb summon to TB for 10 min") is None
    assert bare("wtb summon to TB for 25 each") == 25
