"""The closing line: the item's name as known when the line prints, and "more" only when the game took the clicked stack.

Run: cd all-at-once && python -m pytest -q
"""
from test_adversarial_findings import make, LINEN

HIDE_NAME = """
HIDE = true
local old = C_Item.GetItemInfo
C_Item.GetItemInfo = function(id) if HIDE then return nil end return old(id) end
"""


def guild_deposit_two_stacks():
    g = make(0.3)
    g.put(0, 1, LINEN, 20)
    g.put(0, 2, LINEN, 20)
    g.lua_do(HIDE_NAME)
    g.at("guild")
    g.hold("alt")
    g.right_click_bag(0, 1)
    return g


def test_a_name_that_loads_during_the_run_is_used():
    g = guild_deposit_two_stacks()
    g.run(0.2)
    g.lua_do("HIDE = false")
    g.run(30)
    assert g.out == ["|cff66ccffAll At Once:|r Deposited 40 Linen Cloth from 2 stacks."], g.out


def test_a_name_that_never_loads_comes_from_the_item_link():
    g = make(0.3)
    g.guild_put(1, LINEN, 20)
    g.guild_put(2, LINEN, 20)
    g.lua_do(HIDE_NAME)
    g.lua_do('function GetGuildBankItemLink(tab, slot) local s = GUILD[slot] '
             'return s and ("|cffffffff|Hitem:" .. s.id .. ":0|h[Linen Cloth]|h|r") or nil end')
    g.at("guild")
    g.hold("alt")
    g.right_click_guild(1)
    g.run(30)
    assert any("Withdrew 40 Linen Cloth from 2 stacks." in line for line in g.out), g.out


def test_with_no_name_anywhere_the_number_is_the_last_resort():
    g = guild_deposit_two_stacks()
    g.run(30)
    assert any("Deposited 40 item 2589" in line for line in g.out), g.out


def test_one_stack_through_the_mouse_is_not_one_more_stack():
    g = make()
    g.put(0, 1, LINEN, 20)
    g.at("merchant")
    g.hold("alt")
    g.right_click_bag(0, 1)
    g.run()
    assert g.out == ["|cff66ccffAll At Once:|r Sold 20 Linen Cloth from 1 stack."], g.out


def test_more_is_kept_when_the_game_handles_the_clicked_stack():
    """A plain use that reaches UseContainerItem: the game sells the clicked stack, the add-on the other two."""
    g = make(0.3)                                         # the clicked stack is still there when the hook runs
    for slot in (1, 2, 3):
        g.put(0, slot, LINEN, 20)
    g.at("merchant")
    g.hold("alt")
    g.lua_do("C_Container.UseContainerItem(0, 1)")
    g.run()
    assert g.count("bags", LINEN) == 0
    assert g.out == ["|cff66ccffAll At Once:|r Sold 40 Linen Cloth from 2 more stacks."], g.out
