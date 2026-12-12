"""Guild bank withdrawals: full bags stop the run at once, and the clicked stack is sent first.

Run: cd all-at-once && python -m pytest -q
"""
from test_adversarial_findings import make, fill, LINEN, BOAR

COUNT_CALLS = """
CALLS = 0
local old = AutoStoreGuildBankItem
AutoStoreGuildBankItem = function(...) CALLS = CALLS + 1 return old(...) end
"""


def withdraw_30_stacks(free_slots, part_stack=False):
    g = make(0.3)
    for bag in range(5):
        fill(g, bag, BOAR, 5, range(1, 17))               # every bag slot taken
    for i in range(free_slots):
        g.lua_do(f"BAGS[{4 - i // 16}][{i % 16 + 1}] = nil")
    if part_stack:
        g.put(4, 16, LINEN, 7)                            # one stack of the item, 7 of 20
    for slot in range(1, 31):
        g.guild_put(slot, LINEN, 20)
    g.lua_do(COUNT_CALLS)
    g.at("guild")
    g.hold("alt")
    g.right_click_guild(1)
    return g


def test_full_bags_stop_a_guild_withdraw_at_once():
    """30 stacks on the tab, no room in the bags. It used to send every stack 5 times: 150 calls, 150 s."""
    g = withdraw_30_stacks(free_slots=0)
    g.run(1)
    assert g.g.CALLS == 0, g.g.CALLS
    assert len(g.out) == 1 and "No room. Withdrew 0 Linen Cloth" in g.out[0], g.out
    assert g.count("guild", LINEN) == 600


def test_guild_withdraw_stops_when_the_bags_fill():
    """Room for 10 of the 30: the 10 come out, then it stops. It used to grind on for 100 s more."""
    control = withdraw_30_stacks(free_slots=40)
    control.run(30)
    assert control.count("bags", LINEN) == 600, "control: with room, all 30 come out"
    assert not any("No room" in line for line in control.out), control.out
    g = withdraw_30_stacks(free_slots=10)
    g.run(8)
    assert g.count("bags", LINEN) == 200
    assert g.g.CALLS <= 12, g.g.CALLS
    assert len(g.out) == 1 and "No room. Withdrew 200 Linen Cloth from 10 stacks." in g.out[0], g.out


def test_a_part_stack_is_tried_once_then_full_bags_stop_it():
    """No empty slot, but a part stack of the item: a withdrawal may top it up, so it is tried, once."""
    g = withdraw_30_stacks(free_slots=0, part_stack=True)
    g.run(8)
    assert 1 <= g.g.CALLS <= 2, g.g.CALLS
    assert g.count("bags", LINEN) == 20, "the part stack was topped up"
    assert len(g.out) == 1 and "No room." in g.out[0], g.out


def stuck_stack_and_the_games_own_click(game_acts):
    g = make(0.3)
    for slot in (1, 2, 40):
        g.guild_put(slot, LINEN, 20)
    g.lua_do("GSTUCK[1] = true")                          # another guildie holds slot 1: it will not come out
    g.at("guild")
    g.hold("alt")
    g.right_click_guild(40)
    if game_acts:
        g.lua_do("AutoStoreGuildBankItem(1, 40)")         # the client acts on the click too
    g.run(120)
    return g


def test_the_games_own_withdraw_is_not_credited_to_a_stuck_stack():
    """The clicked stack is sent first, so when the game takes it too, its arrival is its own and not a stuck stack's."""
    for acts in (False, True):
        g = stuck_stack_and_the_games_own_click(acts)
        assert g.count("bags", LINEN) == 40 and g.count("guild", LINEN) == 20, "what really happened"
        assert any("Withdrew 40 Linen Cloth from 2 stacks. 1 could not be moved." in line for line in g.out), (acts, g.out)


def stuck_stack_then_full_bags(free_slots):
    g = make(0.3)
    for bag in range(5):
        fill(g, bag, BOAR, 5, range(1, 17))               # every bag slot taken
    for i in range(free_slots):
        g.lua_do(f"BAGS[{4 - i // 16}][{16 - i % 16}] = nil")
    for slot in (1, 2, 3):
        g.guild_put(slot, LINEN, 20)
    g.lua_do("GSTUCK[1] = true")                          # another guildie holds slot 1: it will not come out
    g.at("guild")
    g.hold("alt")
    g.right_click_guild(1)
    g.run(120)
    return g


def test_no_room_is_said_once():
    """A stuck stack, then the bags fill: the line starts "No room." and used to end "Your bags are full." too."""
    control = stuck_stack_then_full_bags(free_slots=4)
    assert control.out == ["|cff66ccffAll At Once:|r Withdrew 40 Linen Cloth from 2 stacks. 1 could not be moved."], control.out
    g = stuck_stack_then_full_bags(free_slots=1)
    assert g.out == ["|cff66ccffAll At Once:|r No room. Withdrew 20 Linen Cloth from 1 stack. 1 could not be moved."], g.out


DROPPED_MOVE = r'''
local pick = C_Container.PickupContainerItem
C_Container.PickupContainerItem = function(bag, slot)
  if CURSOR and CURSOR.bag == -1 and CURSOR.slot == 1 then ClearCursor() return end   -- the server drops this move
  return pick(bag, slot)
end
'''


def bank_withdraw_dropped_move_then_loot(loot):
    g = make(0.3)
    for bag in range(5):
        fill(g, bag, BOAR, 5, range(1, 17))
    for i in range(4):
        g.lua_do(f"BAGS[4][{16 - i}] = nil")              # four free bag slots
    for slot in (1, 2, 3):
        g.put(-1, slot, LINEN, 20)
    g.lua_do("BAGS[-1][3].locked = true")                 # held by the server: waited for, then sent again
    g.lua_do(DROPPED_MOVE)                                 # bank slot 1 never comes out: it fails after its retries
    g.at("bank")
    g.hold("alt")
    g.right_click_bag(-1, 1)
    g.run(8)
    if loot:                                               # you loot while it runs: the bags fill
        g.lua_do("for b = 0, 4 do for s = 1, BAGS[b].size do if not BAGS[b][s] then BAGS[b][s] = { id = 769, n = 5 } end end end")
    g.run(600)
    return g


def test_no_room_is_said_once_at_the_bank_too():
    """The bank's own "No room." finish: a failed stack, then full bags, used to end "Your bags are full." as well."""
    control = bank_withdraw_dropped_move_then_loot(loot=False)
    assert control.out == ["|cff66ccffAll At Once:|r Withdrew 20 Linen Cloth from 1 stack. 2 could not be moved."], control.out
    g = bank_withdraw_dropped_move_then_loot(loot=True)
    assert g.out == ["|cff66ccffAll At Once:|r No room. Withdrew 20 Linen Cloth from 1 stack. 1 could not be moved."], g.out
