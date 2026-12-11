"""A rival's ad that opens with a question or a hook ("LF a summon? selling 20s") is still a rival's
ad and still moves your price; a buyer who ends on a question about sellers is still a buyer."""
import pytest
from test_group import world, say_trade

LOCK = {"player": ("Me", "WARLOCK", 60, "Thunder Bluff")}


def price_after(line):
    g = world(LOCK, "summons = { price = 35, match = true, floor = 10, undercut = 1 }")
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.opts = { marks = false }')
    say_trade(g, "Other", line)
    return g.eval('ServiceInviterCore.Setting(ServiceInviterDB, "summons", "Thunder Bluff").price')


@pytest.mark.parametrize("line", [
    "LF a summon to TB? selling for 20s pst",
    "Stop paying so much! selling summons to TB 20s",
    "LF customers, selling summons to TB 20s",
    "lf more customers: wts summons to TB 20s",
    "Looking for a summon? we have them to TB 20s",
    "Paying too much for a summon to TB?? We sell them for 20s",
])
def test_a_rivals_ad_that_opens_with_a_hook_still_moves_the_price(line):
    assert price_after(line) == 19


@pytest.mark.parametrize("line", [
    "WTB summoning service to TB 15s",
    "wtb summon to TB? selling one for 15s anyone",
    "LF summon to TB? anyone selling? paying 15s",
    "LF summon TB! 15s, who is selling",
    "looking for a summon to TB, paying 15s! any locks offering?",
    "paying 15s for a summon to TB? pst if selling",
])
def test_a_buyer_who_asks_a_question_is_still_a_buyer(line):
    assert price_after(line) == 35


def test_an_ad_naming_the_price_it_beats_is_counted_as_an_ad():
    # counted, at the first price in the line (50s): which of two prices an ad means is not decided here
    g = world(LOCK, "summons = { price = 35, match = true, floor = 10, undercut = 1 }")
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.opts = { marks = false }')
    say_trade(g, "Other", "Stop paying 50s! selling summons to TB 20s")
    assert g.eval("ServiceInviter_Test.Jobs.rivalLog[1].result").startswith("counted")
