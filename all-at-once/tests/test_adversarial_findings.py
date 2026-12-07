"""Adversarial findings for All At Once: cases tests/test_allatonce.py never played, each red against 1.0.0.

Run: cd all-at-once && python -m pytest -q

Written by a reviewer who changed no source (commit 1fd5d297), then moved here with the fixes. Each test carries
a control (the same play without the one thing that breaks it) so a red is the add-on's and not the stand-in's.
Three of the reviewer's findings are the owner's call and are not here: topping up a part stack in a bank with no
empty slot, how fast a full guild tab is reported, and refusing to sell from the vendor's Buyback tab.

The stand-in. tests/game.py moves everything instantly and its ClearCursor destroys the item it holds, so on
top of it this file lays a closer copy of the game (REAL below), installed before the add-on loads:
  - a move or a sale lands LAG seconds after it is sent, and the stack is locked (still in its slot) until then;
  - an item picked up stays in its slot, locked, and ClearCursor puts it back;
  - a stack dropped on a part stack of the same item tops it up, as the game does;
  - a bag can be one that will not take the item (SPECIAL: a quiver, a soul bag, a herb bag);
  - a guild bank slot can be one that will not come out (GSTUCK: another guildie has it locked).
With LAG = 0 and none of the switches set it behaves as tests/game.py does.
"""
import pytest

from game import Game

LINEN, BOAR, BLADE = 2589, 769, 2000

REAL = r'''
LAG = 0
SPECIAL = {}
GSTUCK = {}
USES, FLYING, MOSTFLYING = 0, 0, 0
local function later(fn) if LAG > 0 then C_Timer.After(LAG, fn) else fn() end end
local function get(bag, slot) local b = BAGS[bag] return b and b[slot] end
local function cap(id) return ITEMS[id] and ITEMS[id].stack or 20 end
local BANK = { -1, 5, 6, 7, 8, 9, 10 }
local CARRY = { 0, 1, 2, 3, 4 }

C_Container.GetContainerItemInfo = function(bag, slot)
  local s = get(bag, slot)
  if s then return { itemID = s.id, stackCount = s.n, isLocked = s.locked or false } end
end
function ClearCursor()
  if CURSOR then local s = get(CURSOR.bag, CURSOR.slot) if s then s.locked = nil end CURSOR = nil end
end
C_Container.PickupContainerItem = function(bag, slot)
  local b = BAGS[bag]
  if not b or slot < 1 or slot > b.size then return end
  local t = b[slot]
  if CURSOR then
    local from = CURSOR
    local s = get(from.bag, from.slot)
    if SPECIAL[bag] then return end          -- "that item doesn't go in that container": it stays on the cursor
    if t and t.locked then return end
    CURSOR = nil
    if t then t.locked = true end
    later(function()
      s.locked = nil
      if t then t.locked = nil end
      local now = BAGS[bag][slot]
      if now ~= t or BAGS[from.bag][from.slot] ~= s then return end   -- the slot changed underneath: nothing moves
      if not now then
        BAGS[bag][slot] = s BAGS[from.bag][from.slot] = nil
      elseif now.id == s.id and now.n < cap(s.id) then
        local take = math.min(s.n, cap(s.id) - now.n)
        now.n = now.n + take s.n = s.n - take
        if s.n == 0 then BAGS[from.bag][from.slot] = nil end
      else
        BAGS[bag][slot] = s BAGS[from.bag][from.slot] = now
      end
    end)
  elseif t and not t.locked then
    t.locked = true
    CURSOR = { bag = bag, slot = slot }
  end
end
local function store(s, bags)
  for _, bag in ipairs(bags) do
    local b = BAGS[bag]
    if b and not SPECIAL[bag] then for i = 1, b.size do
      local t = b[i]
      if t and t.id == s.id and not t.locked and t.n < cap(s.id) then
        local take = math.min(s.n, cap(s.id) - t.n)
        t.n = t.n + take s.n = s.n - take
        if s.n == 0 then return true end
      end
    end end
  end
  for _, bag in ipairs(bags) do
    local b = BAGS[bag]
    if b and not SPECIAL[bag] then
      for i = 1, b.size do if not b[i] then b[i] = { id = s.id, n = s.n } s.n = 0 return true end end
    end
  end
end
C_Container.UseContainerItem = function(bag, slot)
  USES = USES + 1
  local s = get(bag, slot)
  if not s or s.locked then return end
  if AT.merchant then
    s.locked = true
    later(function()
      if BAGS[bag][slot] ~= s then return end
      BAGS[bag][slot] = nil
      MONEY = MONEY + (ITEMS[s.id].sell or 0) * s.n
      SOLD[#SOLD + 1] = { id = s.id, n = s.n }
    end)
  elseif AT.guild then
    local room = false
    for g = 1, 98 do if not GUILD[g] then room = true end end
    if not room then return end                                       -- "that tab is full"
    s.locked = true
    FLYING = FLYING + 1
    if FLYING > MOSTFLYING then MOSTFLYING = FLYING end
    later(function()
      s.locked = nil
      FLYING = FLYING - 1
      for g = 1, 98 do if not GUILD[g] then GUILD[g] = { id = s.id, n = s.n } BAGS[bag][slot] = nil break end end
      Fire("GUILDBANKBAGSLOTS_CHANGED")
    end)
  elseif AT.bank then
    s.locked = true
    later(function()
      s.locked = nil
      store(s, bag >= 0 and bag <= 4 and BANK or CARRY)
      if s.n == 0 then BAGS[bag][slot] = nil end
    end)
  end
end
function AutoStoreGuildBankItem(tab, slot)
  local s = GUILD[slot]
  if not s or GSTUCK[slot] then return end
  later(function()
    if GUILD[slot] ~= s then return end
    local c = { id = s.id, n = s.n }
    store(c, CARRY)
    if c.n == 0 then GUILD[slot] = nil else s.n = c.n end
  end)
end
'''


def make(lag=0.0):
    game = Game()
    game.bags()
    game.bank()
    game.item(LINEN, "Linen Cloth", sell=13)
    game.item(BOAR, "Chunk of Boar Meat", sell=4)
    game.item(BLADE, "Epic Blade", sell=5000, quality=4, stack=1)
    game.lua_do(REAL)
    game.lua_do(f"LAG = {lag}")
    game.load()
    return game


def linen(g, stacks, n=20):
    """This many stacks of linen, from bag 0 slot 1 on."""
    for i in range(stacks):
        g.put(i // 16, i % 16 + 1, LINEN, n)


def fill(g, bag, id, n, slots):
    for s in slots:
        g.put(bag, s, id, n)


def alt_right_click(g, where, bag, slot, seconds=600):
    g.at(where)
    g.hold("alt")
    g.right_click_bag(bag, slot)
    g.run(seconds)


# ---------------------------------------------------------------------------------------------------------------------
# The click itself


def press_then_let_go(mouse_leaves):
    g = make()
    for i, n in enumerate((20, 20, 7)):
        g.put(0, i + 1, LINEN, n)
    g.at("merchant")
    g.hold("alt")
    g.lua_do("GameTooltip:SetBagItem(0, 2)")
    g.fire("GLOBAL_MOUSE_DOWN", "RightButton")
    if mouse_leaves:
        g.lua_do("GameTooltip.scripts.OnHide(GameTooltip)")      # the mouse slides off the item: its tooltip hides
    g.fire("GLOBAL_MOUSE_UP", "RightButton")
    g.run()
    return g


def test_sliding_off_the_item_before_letting_go_sells_nothing():
    """Press Alt + right button on an item at a vendor, change your mind, slide the mouse off it and let go.

    Expected: nothing is sold. Sliding off before releasing is how every button in the game is cancelled, and the
    game itself does nothing with that click. The source says so too, above `local hover`: "Cleared when the
    tooltip hides, so a click can never act on an item the mouse has left."

    What happens: the item is remembered at button-DOWN in `aim`, and `aim` is never cleared when the tooltip
    hides, so the button-up sells every stack of the item the mouse has already left.
    """
    assert press_then_let_go(mouse_leaves=False).money() == 47 * 13, "control: a click that stays on the item sells"
    g = press_then_let_go(mouse_leaves=True)
    assert g.count("bags", LINEN) == 47 and g.money() == 0, g.out


def sell_two_blades(known):
    g = make()
    g.put(0, 1, BLADE, 1)
    g.put(0, 2, BLADE, 1)
    if not known:
        g.lua_do("local old = C_Item.GetItemInfo "
                 "C_Item.GetItemInfo = function(id) if id == 2000 then return nil end return old(id) end")
    alt_right_click(g, "merchant", 0, 1)
    return g


def test_an_item_the_game_cannot_describe_yet_is_not_sold():
    """Alt + right-click an epic at a vendor while GetItemInfo has nothing for it yet (it returns nil until the
    item's data has arrived from the server; the add-on allows for that when it builds the name:
    `C_Item.GetItemInfo(itemID) or ("item " .. itemID)`).

    Expected: nothing is sold. "Never an epic or better" (README) cannot be kept for an item whose quality is
    unknown, and unknown is not the same answer as "not an epic".

    What happens: quality and price both come back nil, both guards pass (`sellPrice == 0` and
    `quality and quality >= EPIC` are false for nil), and both epics are sold: "Sold 2 item 2000".
    """
    known = sell_two_blades(known=True)
    assert known.count("bags", BLADE) == 2, "control: with its details known, the epic is refused"
    g = sell_two_blades(known=False)
    assert g.count("bags", BLADE) == 2, g.out


# ---------------------------------------------------------------------------------------------------------------------
# Which window it thinks is open


@pytest.mark.parametrize("where,closed", [
    ("merchant", "MERCHANT_CLOSED"), ("bank", "BANKFRAME_CLOSED"), ("guild", "GUILDBANKFRAME_CLOSED")])
def test_closing_the_window_mid_run_still_says_what_was_done(where, closed):
    """Alt + right-click with 32 stacks, then close the window (walk away, press Escape) while it is working.

    Expected: one line saying what was done before it stopped. Step() is written to print exactly that:
    "The vendor closed. Sold ...", "The bank closed. ...", "The guild bank closed. ...".

    What happens: the event handler runs first and ends with `if not (atMerchant or atBank or atGuild) then
    run = nil end`, which throws the job away without a word. Step() then finds no job, so its three "closed"
    messages can never be printed when one window was open. Some stacks are gone and the chat says nothing.
    """
    g = make()
    linen(g, 32)
    g.at(where)
    g.hold("alt")
    g.right_click_bag(0, 1)
    g.run(0.12)
    moved = 640 - g.count("bags", LINEN)
    assert 0 < moved < 640, "control: it was part way through"
    g.lua_do(f"AT.{where} = false")
    g.fire(closed)
    g.run(30)
    assert g.out, f"{moved} Linen Cloth left the bags and nothing was said"


def guild_bank_known_only_by_its_frame(tab_refreshes):
    g = make(0.2)                                     # so the refresh event arrives after the deposit call, as in play
    for i, n in enumerate((20, 20, 7)):
        g.put(0, i + 1, LINEN, n)
    # the guild bank is open, and the add-on can tell only from the frame: no GUILDBANKFRAME_OPENED reached it
    g.lua_do('AT.guild = true CreateFrame("Frame", "GuildBankFrame")')
    if not tab_refreshes:
        g.lua_do("local old = Fire Fire = function(e, ...) if e ~= 'GUILDBANKBAGSLOTS_CHANGED' then return old(e, ...) end end")
    g.hold("alt")
    g.right_click_bag(0, 1)
    g.run(60)
    return g


def test_guild_bank_found_by_its_frame_is_not_dropped_at_the_first_refresh():
    """GuildOpen() accepts three signs that the guild bank is open: the open event, GuildBankFrame showing, or its
    first slot button showing. Play the second: the frame is up and no open event was heard.

    Expected: every stack is deposited, as it is when the open event was heard.

    What happens: the first stack goes in, the game announces the tab changed (GUILDBANKBAGSLOTS_CHANGED), and the
    event handler's last line asks a different question from GuildOpen(): it looks only at the three event flags,
    finds none set, and deletes the job. One stack is deposited, the rest stay, nothing is said. The two checks
    have to agree and nothing compares them. (Whether this client sends the open event is not something this
    stand-in can tell; if it always does, this path is never taken in play.)
    """
    control = guild_bank_known_only_by_its_frame(tab_refreshes=False)
    assert control.count("guild", LINEN) == 47, "control: found by its frame, with no refresh event, it works"
    g = guild_bank_known_only_by_its_frame(tab_refreshes=True)
    assert g.count("guild", LINEN) == 47, (g.count("guild", LINEN), g.out)


# ---------------------------------------------------------------------------------------------------------------------
# Where the stacks can go


def withdraw_three_stacks(special_bag):
    g = make()
    fill(g, 0, BOAR, 5, range(1, 17))                 # the backpack is full
    if special_bag:
        g.lua_do("SPECIAL[1] = true")                 # bag 1 is a soul bag / quiver / herb bag: 16 empty slots
    for s in (3, 9, 12):
        g.put(-1, s, LINEN, 20)
    alt_right_click(g, "bank", -1, 3)
    return g


def test_withdraw_gets_past_a_bag_that_will_not_take_the_item():
    """Take every stack out of the bank when the first bag with empty slots is one that will not hold the item
    (a warlock's soul bag, a hunter's quiver, a herb bag), and the two bags after it are empty.

    Expected: all three stacks come out into the ordinary bags. There are 48 free slots for them.

    What happens: for each stack the add-on tries six empty slots, in order, and all six are in the bag that
    refuses. It then counts the stack as failed and starts the next one on the same six slots:
    "Withdrew 0 Linen Cloth from 0 more stacks. 3 could not be moved." The same loop serves deposits, so a
    special bag in a bank bag slot does the same in the other direction.
    """
    assert withdraw_three_stacks(special_bag=False).count("bags", LINEN) == 60, "control: ordinary bags take it"
    g = withdraw_three_stacks(special_bag=True)
    assert g.count("bags", LINEN) == 60, g.out


def withdraw_from_guild(stuck):
    g = make()
    g.guild_put(1, LINEN, 5)
    g.guild_put(2, LINEN, 20)
    if stuck:
        g.lua_do("GSTUCK[1] = true")                  # another guildie has that stack picked up: it will not come out
    g.at("guild")
    g.hold("alt")
    g.right_click_guild(2)
    g.run(120)
    return g


def test_guild_withdraw_reports_only_what_came_out():
    """Take every stack out of the guild bank when one of them cannot come out (locked by another guildie), and a
    bigger one, sent with it, does.

    Expected: the summary says 20 came out of 1 stack and that 1 could not be moved, which is what happened.

    What happens: "Withdrew 25 Linen Cloth from 2 more stacks." A withdrawal is judged landed when the count in the
    bags has risen by at least its size, and the 20 that arrived is credited to the stuck stack of 5 first. The
    stack of 5 is still in the guild bank, is never retried and is never reported. (Needs a stack that stays put
    while a larger one beside it moves; rare.)
    """
    control = withdraw_from_guild(stuck=False)
    assert any("Withdrew 25 Linen Cloth from 2" in line for line in control.out), "control: both come out, 25"
    g = withdraw_from_guild(stuck=True)
    assert g.count("bags", LINEN) == 20 and g.count("guild", LINEN) == 5, "what really happened"
    assert any("Withdrew 20 Linen Cloth" in line for line in g.out), g.out


# ---------------------------------------------------------------------------------------------------------------------
# A slow server. PATIENCE is 20 steps of 0.05 s, which is 1 second; its comment says "(3 s)". GUILD_PATIENCE is 2 s.
# A move that takes longer than that is sent again and put at the BACK of the queue; if it has landed by the time
# its turn comes round, it is dropped without being counted. Each test below passes with a 0.3 s server.


def sell_13_stacks(lag):
    g = make(lag)
    linen(g, 13)
    alt_right_click(g, "merchant", 0, 1)
    return g


def test_slow_vendor_the_summary_counts_every_stack_sold():
    """Sell 13 stacks to a vendor whose sales take 2 seconds to come back, inside the 3 seconds the source says it
    waits ("PATIENCE = 20 -- steps (3 s)").

    Expected: "Sold 260 Linen Cloth ...": all 13 stacks were sold and paid for.

    What happens: "Sold 240 Linen Cloth from 12 more stacks." Twenty steps of 0.05 s is 1 second, not 3. Sales
    that take longer are re-queued, and one that lands before its second turn is forgotten. With 7 stacks at
    1.2 s it reports 6. The gold is right; the line in chat is not.
    """
    fast = sell_13_stacks(0.3)
    assert any("Sold 260 Linen Cloth" in line for line in fast.out), "control: a 0.3 s vendor is counted right"
    g = sell_13_stacks(2.0)
    assert g.money() == 260 * 13, "all 13 stacks really were sold"
    assert any("Sold 260 Linen Cloth" in line for line in g.out), g.out


def bank_13_stacks(lag):
    g = make(lag)
    linen(g, 13)
    alt_right_click(g, "bank", 0, 1)
    return g


def test_slow_bank_every_stack_still_goes_in():
    """Deposit 13 stacks into an empty 28-slot bank when each move takes 2 seconds to land (inside the stated 3).

    Expected: all 13 stacks end up in the bank; there are 28 empty slots.

    What happens: one stack is left in the bags and the summary says "1 could not be moved" (with 28 stacks, six
    are left). After 1 second a move in flight is given up on and its target slot is no longer reserved, so a
    later stack is sent to the same slot. The first arrives, the second cannot, and after four more tries it is
    counted as failed with the bank half empty.
    """
    fast = bank_13_stacks(0.3)
    assert fast.count("bank", LINEN) == 260, "control: a 0.3 s bank takes all 13"
    g = bank_13_stacks(2.0)
    assert g.count("bags", LINEN) == 0 and g.count("bank", LINEN) == 260, g.out


def guild_deposit_10_stacks(lag):
    g = make(lag)
    linen(g, 10)
    alt_right_click(g, "guild", 0, 1)
    return g


def test_slow_guild_bank_deposits_stay_one_at_a_time():
    """Deposit 10 stacks into the guild bank when each takes 2.5 seconds to land. The source says of the guild
    bank that its copy of the tab "can lag by seconds".

    Expected: never more than one deposit in flight. README: "Guild bank deposits go strictly one at a time, each
    after the tab has refreshed: the game picks the target slot from its own copy of the tab, and a stale copy
    sends two deposits to the same slot."

    What happens: after 2 seconds the first deposit is re-queued behind the other nine and the next stack is sent
    while the first is still in flight, then the next. Several are in flight at once, which is the very case the
    rule exists to prevent.
    """
    fast = guild_deposit_10_stacks(0.3)
    assert fast.g.MOSTFLYING == 1, "control: at 0.3 s they do go one at a time"
    g = guild_deposit_10_stacks(2.5)
    assert g.g.MOSTFLYING == 1, f"{g.g.MOSTFLYING} deposits in flight at once"


def test_slow_guild_bank_the_deposit_summary_counts_every_stack():
    """The same 10 stacks into the same 2.5-second guild bank.

    Expected: "Deposited 200 Linen Cloth ...": all ten stacks arrived.

    What happens: "Deposited 20 Linen Cloth from 1 more stack." Nine of the ten were re-queued, landed before
    their second turn, and were dropped from the count.
    """
    fast = guild_deposit_10_stacks(0.3)
    assert any("Deposited 200 Linen Cloth" in line for line in fast.out), "control: counted right at 0.3 s"
    g = guild_deposit_10_stacks(2.5)
    assert g.count("guild", LINEN) == 200, "all ten really arrived"
    assert any("Deposited 200 Linen Cloth" in line for line in g.out), g.out


def guild_withdraw_10_stacks(lag):
    g = make(lag)
    for s in range(1, 11):
        g.guild_put(s, LINEN, 20)
    g.at("guild")
    g.hold("alt")
    g.right_click_guild(1)
    g.run(600)
    return g


def test_slow_guild_bank_the_withdraw_summary_counts_every_stack():
    """Take 10 stacks out of a guild bank whose withdrawals take 2.5 seconds to land.

    Expected: "Withdrew 200 Linen Cloth ...": all ten stacks came out.

    What happens: "Withdrew 160 Linen Cloth from 8 more stacks." Same cause: re-queued, landed, forgotten.
    """
    fast = guild_withdraw_10_stacks(0.3)
    assert any("Withdrew 200 Linen Cloth" in line for line in fast.out), "control: counted right at 0.3 s"
    g = guild_withdraw_10_stacks(2.5)
    assert g.count("bags", LINEN) == 200, "all ten really came out"
    assert any("Withdrew 200 Linen Cloth" in line for line in g.out), g.out
