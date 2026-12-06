"""All At Once: hold Alt and right-click an item, and every stack of it is sold, banked or guild-banked.

Run: cd all-at-once && python -m pytest -q
"""
import pytest

from game import Game

LINEN, BOAR, BLADE = 2589, 769, 2000


@pytest.fixture
def g():
    game = Game()
    game.bags()
    game.bank()
    game.item(LINEN, "Linen Cloth", sell=13)
    game.item(BOAR, "Chunk of Boar Meat", sell=4)
    game.item(BLADE, "Epic Blade", sell=5000, quality=4, stack=1)
    game.load()
    return game


def linen_in_bags(g, stacks=(20, 20, 7)):
    for i, n in enumerate(stacks):
        g.put(0, i + 1, LINEN, n)
    g.put(1, 1, BOAR, 5)


def test_vendor_sells_every_stack(g):
    linen_in_bags(g)
    g.at("merchant")
    g.hold("alt")
    g.right_click_bag(0, 2)
    g.run()
    assert g.count("bags", LINEN) == 0
    assert g.money() == 47 * 13
    assert g.count("bags", BOAR) == 5, "only the item clicked"
    assert any("Sold 47 Linen Cloth" in line for line in g.out), g.out


def test_without_the_key_nothing_happens(g):
    linen_in_bags(g)
    g.at("merchant")
    g.right_click_bag(0, 2)
    g.run()
    assert g.count("bags", LINEN) == 47
    assert g.money() == 0


def test_away_from_a_vendor_or_bank_nothing_happens(g):
    linen_in_bags(g)
    g.hold("alt")
    g.right_click_bag(0, 2)
    g.run()
    assert g.count("bags", LINEN) == 47


def test_epics_are_never_sold_all_at_once(g):
    g.put(0, 1, BLADE, 1)
    g.put(0, 2, BLADE, 1)
    g.at("merchant")
    g.hold("alt")
    g.right_click_bag(0, 1)
    g.run()
    assert g.count("bags", BLADE) == 2
    assert any("epic" in line for line in g.out)


def test_bank_deposits_every_stack(g):
    linen_in_bags(g)
    g.at("bank")
    g.hold("alt")
    g.right_click_bag(0, 1)
    g.run()
    assert g.count("bags", LINEN) == 0
    assert g.count("bank", LINEN) == 47
    assert g.count("bags", BOAR) == 5


def test_bank_withdraws_every_stack(g):
    g.put(-1, 3, LINEN, 20)
    g.put(-1, 9, LINEN, 11)
    g.at("bank")
    g.hold("alt")
    g.right_click_bag(-1, 3)
    g.run()
    assert g.count("bank", LINEN) == 0
    assert g.count("bags", LINEN) == 31


def test_guild_bank_deposits_every_stack(g):
    linen_in_bags(g)
    g.at("guild")
    g.hold("alt")
    g.right_click_bag(0, 3)
    g.run(30)
    assert g.count("bags", LINEN) == 0
    assert g.count("guild", LINEN) == 47


def test_guild_bank_withdraws_every_stack(g):
    g.guild_put(1, LINEN, 20)
    g.guild_put(40, LINEN, 20)
    g.guild_put(77, LINEN, 3)
    g.guild_put(5, BOAR, 9)
    g.at("guild")
    g.hold("alt")
    g.right_click_guild(40)
    g.run(30)
    assert g.count("guild", LINEN) == 0
    assert g.count("bags", LINEN) == 43
    assert g.count("guild", BOAR) == 9


def test_the_key_can_be_ctrl(g):
    linen_in_bags(g)
    g.lua_do('SlashCmdList.ALLATONCE("key ctrl")')
    g.at("merchant")
    g.hold("alt")
    g.right_click_bag(0, 1)
    g.run()
    assert g.count("bags", LINEN) == 47, "alt no longer does it"
    g.release()
    g.hold("ctrl")
    g.right_click_bag(0, 1)
    g.run()
    assert g.count("bags", LINEN) == 0
