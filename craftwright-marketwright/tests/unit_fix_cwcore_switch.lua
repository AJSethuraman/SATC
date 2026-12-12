-- Craftwright's switch, its errors and the game's "blocked" notices:
--   the Next key while off says it's off (it threw a Lua error)
--   /craft off then /craft on: the profession window that closed meanwhile counts as closed, and half-done auction house,
--     bank and mail state is dropped
--   a "blocked" notice only counts while one of Craftwright's own purchases is out
--   only full bags stop a run as "bags full", not any error with "full" in it
--   "Requires Anvil" belongs to the craft that got it, not to every craft from then on
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[2880] = { name = "Weak Flux", icon = 2, stack = 20, sell = 25 }
ITEMS[2589] = { name = "Linen Cloth", icon = 3, stack = 20, sell = 1 }
ITEMS[2996] = { name = "Bolt of Linen Cloth", icon = 4, stack = 20, sell = 10 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2, 2880, 1 }, yellow = 50, grey = 80, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 1; MARKET[2589] = 10
VENDOR[2880] = 10
KNOWN[2663] = true
QOBJS[9002] = { name = "Anvil", spawns = { [1638] = { { 52.0, 52.0 } } } }
QMODS.ProfessionStations = QMODS.ProfessionStations or {}
QMODS.ProfessionStations.data = { anvil = { 9002 } }
local CW = LoadAddon()
CraftwrightDB = { seen = true, autoTravel = false }
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.target = { Blacksmithing = 60 }
FireEvent("PLAYER_LOGIN")
Advance(0.1)
PLAYER_X, PLAYER_Y = 500, 500
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local S = CW.S

-- the Next key while off
CW.SetOn(false)
PRINTS = {}
local ok, err = pcall(Craftwright_Next)
check(ok, "the key while off: no Lua error (got " .. tostring(err) .. ")")
check(PRINTS[#PRINTS] and PRINTS[#PRINTS]:find("Craftwright is off", 1, true), "and it says Craftwright is off (got " .. tostring(PRINTS[#PRINTS]) .. ")")
CW.SetOn(true)

-- off, the profession window closes, on: it counts as closed
PROF.open = true FireEvent("TRADE_SKILL_SHOW") Advance(1)
check(CW.ProfessionOpen(), "set-up: the profession is open")
S.ctx.ah = true
S.ahList, S.shop, S.shopClosed, S.offer, S.checking, S.listing = { rows = {} }, { done = 1 }, true, { id = 1, at = 0 }, { id = 1, at = 0 }, { at = 0 }
S.taking, S.mailTaking, S.learning = { text = "x" }, { n = 1 }, { [1] = true }
CW.SetOn(false)
check(not (S.ahList or S.shop or S.shopClosed or S.offer or S.checking or S.listing), "off: the auction house list and what was out there are dropped")
check(not (S.taking or S.mailTaking or S.learning), "off: bank, mail and trainer work in progress is dropped")
PROF.open = false FireEvent("TRADE_SKILL_CLOSE")
FireEvent("AUCTION_HOUSE_CLOSED")
CW.SetOn(true)
check(not CW.ProfessionOpen(), "on again: the profession window that closed while off counts as closed")
check(S.ctx.ah == false, "and so does the auction house")
-- still open when turned back on: counts as open
PROF.open = true FireEvent("TRADE_SKILL_SHOW") Advance(1)
CW.SetOn(false)
CW.SetOn(true)
check(CW.ProfessionOpen(), "off and on with it open: still open")

-- "blocked": only while a purchase of Craftwright's is out
CraftwrightDB.confirmByClick = nil
S.quote = nil S.msg = nil
FireEvent("ADDON_ACTION_BLOCKED", "SomeOtherAddon", "C_AuctionHouse.ConfirmCommoditiesPurchase()")
check(not CraftwrightDB.confirmByClick, "another add-on's blocked payment: Craftwright keeps paying without a second click")
check(not S.msg, "and says nothing (got " .. tostring(S.msg and S.msg.text) .. ")")
FireEvent("ADDON_ACTION_FORBIDDEN", "SomeOtherAddon", "C_AuctionHouse.StartCommoditiesPurchase()")
check(not S.msg, "another add-on's blocked price: nothing said")
S.ctx.ah = true
CW.StartPurchase(2840, 5, 500)
check(S.quote, "set-up: a price is asked for")
FireEvent("ADDON_ACTION_BLOCKED", "Craftwright", "C_AuctionHouse.ConfirmCommoditiesPurchase()")
check(not CraftwrightDB.confirmByClick, "a price not paid yet: a blocked payment isn't ours")
FireEvent("COMMODITY_PRICE_UPDATED", 100, 500)
Advance(0.5)
CW.ConfirmPurchase()
check(S.quote and S.quote.confirmed, "set-up: paying")
FireEvent("ADDON_ACTION_BLOCKED", "Craftwright", "C_AuctionHouse.ConfirmCommoditiesPurchase()")
check(CraftwrightDB.confirmByClick, "our own payment blocked: a click each from now on")
check(S.quote and not S.quote.confirmed, "and this one waits for the click")
check(S.msg and S.msg.text == "The game wants a click to pay. Click to buy.", "said so (got " .. tostring(S.msg and S.msg.text) .. ")")
CW.CancelPurchase()
-- a new game build: tried again without the click
CraftwrightDB.confirmBuild = "an older build"
FireEvent("ADDON_LOADED", "Craftwright")
check(not CraftwrightDB.confirmByClick, "a new game build: paying without a second click is tried again")
S.ctx.ah = false

-- only full bags are "bags full"
CW.Replan() Advance(1)
for _, text in ipairs({ "Your quest log is full.", "That player's inventory is full.", "Your mailbox is full." }) do
  S.lastRun = nil
  S.crafting = { spell = 2663, total = 5, done = 2, at = GetTime(), lastAt = GetTime(), started = true }
  FireEvent("UI_ERROR_MESSAGE", 50, text)
  check(S.crafting and not S.lastRun, text .. " with room in the bags: the run goes on")
  check(not S.lastError.full, text .. ": not counted as full bags")
end
S.crafting = { spell = 2663, total = 5, done = 2, at = GetTime(), lastAt = GetTime(), started = true }
FireEvent("UI_ERROR_MESSAGE", 50, ERR_INV_FULL)
check(not S.crafting and S.lastRun and S.lastRun.reason == "bags", "the game's own full-bags line stops the run")
S.lastRun = nil
FillBags(2840)
S.crafting = { spell = 2663, total = 5, done = 2, at = GetTime(), lastAt = GetTime(), started = true }
FireEvent("UI_ERROR_MESSAGE", 50, "Your bags are full, friend.")
check(not S.crafting and S.lastRun and S.lastRun.reason == "bags", "another wording, with no room left: stops the run")
RemoveItem(2840, 100000)
S.lastRun, S.crafting, S.lastError = nil, nil, nil
Advance(2)

-- "Requires Anvil": the craft that got it
S.needStation = nil
FireEvent("UI_ERROR_MESSAGE", 50, "Requires Anvil")
check(not S.needStation, "an anvil error with no craft of Craftwright's going: not a trip to an anvil")
S.crafting = { spell = 2663, total = 5, done = 0, at = GetTime(), lastAt = GetTime() }
FireEvent("UI_ERROR_MESSAGE", 50, "You forget what you were doing.")
check(not S.needStation, "\"forget\" is not a forge")
FireEvent("UI_ERROR_MESSAGE", 50, "Requires Anvil")
check(S.needStation == "anvil", "the craft needs an anvil")
S.crafting = nil
AddItem(2840, 40) AddItem(2880, 20) AddItem(2589, 40)
CW.Replan() Advance(1)
local a = CW.Action()
check(a.label == "Go to an anvil", "the bracers: go to an anvil (got " .. tostring(a.label) .. ")")
-- the flag is for that craft: with it set for another recipe, the bracers are not sent to an anvil
S.needStationSpell = 9999
a = CW.Action()
check(a.label ~= "Go to an anvil", "another craft's anvil: the bracers aren't sent there (got " .. tostring(a.label) .. ")")
S.needStationSpell = 2663
-- made by hand in the profession window: the flag goes
FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", nil, 2663)
Advance(1)
check(not S.needStation, "crafted by hand: no anvil trip any more")
-- the error just after the cast failed (the run already counted as stopped) still counts
S.crafting = { spell = 2663, total = 5, done = 0, at = GetTime(), lastAt = GetTime() }
FireEvent("UNIT_SPELLCAST_FAILED", "player", nil, 2663)
FireEvent("UI_ERROR_MESSAGE", 50, "Requires Anvil")
check(S.needStation == "anvil", "the error right after the cast failed: the anvil is needed")

print(fails == 0 and "unit_fix_cwcore_switch OK" or ("unit_fix_cwcore_switch: " .. fails .. " FAILED"))
