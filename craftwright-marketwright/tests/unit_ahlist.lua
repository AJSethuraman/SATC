-- At the auction house: one list of everything to do there from here on, kept as it is while you're there
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[2835] = { name = "Rough Stone", icon = 3, stack = 20, sell = 1 }
ITEMS[3470] = { name = "Rough Grinding Stone", icon = 4, stack = 20, sell = 2 }
ITEMS[2880] = { name = "Weak Flux", icon = 2, stack = 20, sell = 25 }
ITEMS[7001] = { name = "Plans: Something", icon = 6, stack = 1, sell = 10 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2, 2880, 1 }, yellow = 50, grey = 60, rank = 1 }
RECIPES[3326] = { spell = 3326, name = "Rough Grinding Stone", skill = "Blacksmithing", item = 3470, makes = 1, reagents = { 2835, 2 }, yellow = 58, grey = 70, rank = 1 }
MARKET[2840] = 100; MARKET[2835] = 300; MARKET[2853] = 1; MARKET[3470] = 1
VENDOR[2880] = 10
KNOWN[2663] = true KNOWN[3326] = true
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
CraftwrightDB.buyAhead = true
CraftwrightDB.target = { Blacksmithing = 65 }
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
CW.Replan() Advance(0.1)
CW.UI.Show() Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
local L = CW.S.ahList
check(L and #L.rows == 2, "two rows: bars, then stone (got " .. tostring(L and #L.rows) .. ")")
check(L.rows[1].id == 2840 and L.rows[2].id == 2835, "in step order")
check(L.rows[2].first == 2 and L.rows[2].head:find("Rough Grinding Stone"), "the stone under its step")
local a = CW.Action()
print("  " .. a.label .. " | " .. a.sub)
check(a.label == "Buy all: 1 of 2" and a.sub:find("Copper Bar"), "the button: the first row")
-- the panel beside the window
CW.UI.Render()
local sf = _G.CraftwrightShop
check(sf and sf:IsShown(), "the list shows beside the window")

-- prices move and the route changes: the list stays as it was
MARKET[2840] = 900 MARKET[2835] = 1
CW.Replan() Advance(0.1)
a = CW.Action()
check(CW.S.ahList == L and #L.rows == 2 and a.sub:find("Copper Bar"), "same list, same next row after a re-plan (got " .. a.sub .. ")")
MARKET[2840] = 100 MARKET[2835] = 300
CW.Replan() Advance(0.1)
a = CW.Action()

-- buying: one click, paid by itself at the expected price, ticked off
a.run()
local q = AHCALLS[#AHCALLS]
check(q[1] == "start" and q[2] == 2840, "asks for the bars' price")
FireEvent("COMMODITY_PRICE_UPDATED", 100, 100 * q[3])
Advance(0.5)
check(AHCALLS[#AHCALLS][1] == "confirm", "paid by itself")
FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
check(L.rows[1].done, "bars ticked off")
a = CW.Action()
print("  " .. a.label .. " | " .. a.sub)
check(a.label == "Buy all: 2 of 2" and a.sub:find("Rough Stone"), "on to the stone")
-- a click on a row does that one
CW.S.quote = nil
CW.AHDo(L.rows[2])
check(AHCALLS[#AHCALLS][1] == "start" and AHCALLS[#AHCALLS][2] == 2835, "a row's click buys that row")
FireEvent("COMMODITY_PRICE_UPDATED", 300, 300 * AHCALLS[#AHCALLS][3])
Advance(0.5)
FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
check(L.rows[2].done, "stone ticked off")
a = CW.Action()
check(not (a.label or ""):find("^Buy"), "all done: nothing more to buy here (got " .. tostring(a.label) .. ")")
-- the route changes after all that: Update shows what it needs now, less what's bought
MARKET[2840] = 900 MARKET[2835] = 1
CW.Replan() Advance(0.1)
a = CW.Action()
check(not (a.label or ""):find("^Buy"), "no surprise rows on their own once the list is done")
CW.RebuildAHList()
a = CW.Action()
print("  after Update: " .. tostring(a.label) .. " | " .. tostring(a.sub))
check(#CW.S.ahList.rows <= 1, "Update: only what's new (got " .. #CW.S.ahList.rows .. " rows)")
-- leaving: the list goes
FireEvent("AUCTION_HOUSE_CLOSED") Advance(0.1)
CW.UI.Render()
check(CW.S.ahList == nil and not sf:IsShown(), "gone when the AH closes")

-- learning from a recipe in your bags: the button does it
LEARN_SRC[2667] = { kind = "item", item = 7001, price = 100, from = "vendor" }
RECIPES[2667] = { spell = 2667, name = "Something", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 1 }, yellow = 70, grey = 90, rank = 55 }
VENDOR[7001] = 100
AddItem(7001, 1)
CraftwrightDB.skip.Blacksmithing = { [2663] = true, [3326] = true }
CW.Replan() Advance(0.1)
a = CW.Action()
print("  " .. tostring(a.label) .. " | " .. tostring(a.sub))
check(a.useItem == 7001 and a.label:find("^Learn"), "learn: uses the recipe from your bags")
CW.UI.Render()
local use = _G.CraftwrightUseButton
check(use and use:IsShown() and use:GetAttribute("type") == "item" and use:GetAttribute("item") == "item:7001", "a secure button over the big one uses it")
CraftwrightDB.skip.Blacksmithing = {}
RemoveItem(7001, 1)
CW.Replan() Advance(0.1) CW.UI.Render()
check(not use:IsShown(), "and goes away after")
print(fails == 0 and "AHLIST OK" or ("AHLIST FAILS " .. fails))
