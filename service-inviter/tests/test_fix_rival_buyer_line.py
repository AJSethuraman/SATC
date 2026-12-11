"""A buyer's line is not a rival's ad, whatever seller word it also holds: it never moves your price."""
import pytest
from test_group import world, say_trade

LOCK = {"player": ("Me", "WARLOCK", 60, "Thunder Bluff")}


def price_after(line):
    g = world(LOCK, "summons = { price = 35, match = true, floor = 10, undercut = 1 }")
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.opts = { marks = false }')
    say_trade(g, "Other", line)
    return g.eval('ServiceInviterCore.Setting(ServiceInviterDB, "summons", "Thunder Bluff").price')


@pytest.mark.parametrize("line", [
    "WTB summoning service to TB 15s",
    "wtb summon to TB 15s, is anyone selling?",
    "LF summon TB, paying 12s, any locks offering?",
    "looking for a summon to TB 15s, who is selling",
])
def test_a_buyers_lowball_does_not_move_the_price(line):
    assert price_after(line) == 35


@pytest.mark.parametrize("line", [
    "WTS summons to TB 20s",
    "selling summons to TB 20s, lf more customers",
    "dont buy cheap TB summons PST we have them for 20s+tip",
])
def test_a_rivals_ad_still_does(line):
    assert price_after(line) == 19
