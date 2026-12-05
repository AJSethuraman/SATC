-- Mail taken: the mailbox shows it gone before it lands in the bags. A plan made in between can't stay.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[2835] = { name = "Rough Stone", icon = 3, stack = 20, sell = 1 }
ITEMS[3470] = { name = "Rough Grinding Stone", icon = 4, stack = 20, sell = 2 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 70, rank = 1 }
RECIPES[3326] = { spell = 3326, name = "Rough Grinding Stone", skill = "Blacksmithing", item = 3470, makes = 1, reagents = { 2835, 2 }, yellow = 45, grey = 70, rank = 25 }
-- stone is dear on the auction house: the route only grinds stones while you own them
MARKET[2840] = 900; MARKET[2835] = 5000; MARKET[2853] = 100; MARKET[3470] = 100
KNOWN[2663] = true KNOWN[3326] = true
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local function first() return CW.S.plan and CW.S.plan.steps[1] and CW.S.plan.steps[1].spell end

MAIL[2835] = 40
CW.Replan() Advance(0.1)
check(first() == 3326, "40 stone in the mail: grind stones (got " .. tostring(first()) .. ")")
-- taken: the mailbox shows none left, and a plan is made before the bags have them
MAIL[2835] = 0
CW.Replan() Advance(0.1)
check(first() == 2663, "in between: looks like no stone, bracers")
-- they land
AddItem(2835, 40)
FireEvent("BAG_UPDATE_DELAYED")
Advance(2)
check(first() == 3326, "in the bags: planned again, stones (got " .. tostring(first()) .. ")")
-- nothing changed: no new plan
local plans = 0
local replan = CW.Replan
CW.Replan = function(...) plans = plans + 1 return replan(...) end
FireEvent("BAG_UPDATE_DELAYED") Advance(2)
check(plans == 0, "a bag update that changes nothing plans nothing (" .. plans .. ")")
CW.Replan = replan
print(fails == 0 and "MAILRACE OK" or (fails .. " MAILRACE FAILURES"))
