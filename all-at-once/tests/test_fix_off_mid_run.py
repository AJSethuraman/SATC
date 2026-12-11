"""/allatonce off in the middle of a run says what was done, and its timer cannot drive the next run.

Run: cd all-at-once && python -m pytest -q
"""
import re

from test_adversarial_findings import make, linen, LINEN

COUNT_STEPS = """
STEPS = 0
local old = C_Timer.After
C_Timer.After = function(d, fn) if d == 0.05 then STEPS = STEPS + 1 end return old(d, fn) end
"""


def steps_in_half_a_second(off_then_on):
    g = make(0.3)
    linen(g, 32)
    g.at("merchant")
    g.hold("alt")
    g.lua_do(COUNT_STEPS)
    g.right_click_bag(0, 1)
    if off_then_on:
        g.lua_do('SlashCmdList.ALLATONCE("off") SlashCmdList.ALLATONCE("on")')
        g.right_click_bag(0, 1)
        g.lua_do("STEPS = 0")
    g.run(0.5)
    return g.g.STEPS


def test_off_then_on_leaves_one_timer_chain():
    one = steps_in_half_a_second(off_then_on=False)
    assert 9 <= one <= 11, one
    assert steps_in_half_a_second(off_then_on=True) <= one


def test_off_mid_run_says_what_was_done():
    g = make()
    linen(g, 32)
    g.at("merchant")
    g.hold("alt")
    g.right_click_bag(0, 1)
    g.run(0.12)
    sold = 640 - g.count("bags", LINEN)
    assert 0 < sold < 640, "control: part way through"
    g.lua_do('SlashCmdList.ALLATONCE("off")')
    g.run(5)
    assert 640 - g.count("bags", LINEN) == sold, "nothing more sold"
    # the stacks sent in the last tick had not been checked yet, so the line may count fewer than were sold
    said = [re.search(r"Stopped\. Sold (\d+) Linen Cloth from \d+ stacks\.", line) for line in g.out]
    said = [int(m.group(1)) for m in said if m]
    assert len(said) == 1 and 0 < said[0] <= sold, g.out
    assert g.out[-1].endswith("off."), g.out
