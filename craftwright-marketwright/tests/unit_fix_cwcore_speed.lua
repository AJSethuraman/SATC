-- Work not done over and over: the vendor search is kept 3 seconds (as every other place is), and the sales your
-- share is learned from are read once a second, not once for every item asked about.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[2880] = { name = "Weak Flux", icon = 2, stack = 20, sell = 25 }
ITEMS[2881] = { name = "Strong Flux", icon = 2, stack = 20, sell = 25 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2, 2880, 1 }, yellow = 50, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 1
VENDOR[2880] = 10
KNOWN[2663] = true
QVENDORS[2880] = { 3365, 3366 }
QVENDORS[2881] = { 3366 }
QNPCS[3365] = { name = "Karolek", subName = "Trade Goods", spawns = { [1638] = { { 40.0, 60.0 } } }, friendlyToFaction = "H" }
QNPCS[3366] = { name = "Tamar", subName = "Trade Goods", spawns = { [1638] = { { 45.0, 60.0 } } }, friendlyToFaction = "H" }
local CW = LoadAddon()
CraftwrightDB = { seen = true, autoTravel = false }
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
PLAYER_X, PLAYER_Y = 500, 500
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

-- vendors
local asked = 0
local q = QMODS.QuestieDB.QueryNPCSingle
QMODS.QuestieDB.QueryNPCSingle = function(...) asked = asked + 1 return q(...) end
Advance(5)
local v1 = CW.Vendors({ 2880 })
check(#v1 == 2 and v1[1].sells[1] == 2880, "set-up: two vendors sell the flux (got " .. #v1 .. ")")
local first = asked
check(first > 0, "set-up: the search asks Questie")
for _ = 1, 10 do CW.Vendors({ 2880 }) end
check(asked == first, "asked again within 3 seconds: Questie isn't searched again (" .. (asked - first) .. " more lookups)")
check(CW.Vendors({ 2880 })[1] == v1[1], "the same answer")
-- another list of items is its own search, in the order asked
local v2 = CW.Vendors({ 2881, 2880 })
check(asked > first, "another list: searched")
check(v2[1].npc == 3366 and v2[1].sells[1] == 2881 and v2[1].sells[2] == 2880, "what it sells is in the order asked")
local v3 = CW.Vendors({ 2880, 2881 })
check(v3[1].sells[1] == 2880, "the other order asked: its own answer, in its order (got " .. tostring(v3[1].sells[1]) .. ")")
-- the caller's list is left as it was
local ids = { 2881, 2880 }
CW.Vendors(ids)
check(ids[1] == 2881 and ids[2] == 2880, "the list handed in is not reordered")
-- after 3 seconds: searched again, with where you are now
local before = asked
PLAYER_X = 401
Advance(3.2)
local v4 = CW.Vendors({ 2880 })
check(asked > before, "3 seconds on: searched again")
check(v4[1].dist ~= v1[1].dist or v4[1].npc ~= v1[1].npc, "and the distances are from where you stand now")
QMODS.QuestieDB.QueryNPCSingle = q

-- sales for your share
local MW = Marketwright
local calls = 0
local real = MW.Inventory.Sales
local SALES = { { id = 2853, name = "Copper Bracers", n = 4, t = CW.Now() - 3600 } }
MW.Inventory.Sales = function(...) calls = calls + 1 return SALES end
MW.SoldPerDay = function(id) return 10, 20 end
CraftwrightDB.marketShare = nil
Advance(2)
local share, mine = CW.LearnedShare(2853, 0.25)
check(share and mine == 4, "set-up: a share learned from 4 sold (got " .. tostring(mine) .. ")")
for _ = 1, 20 do CW.LearnedShare(2853, 0.25) CW.LearnedShare(2840, 0.25) end
check(calls == 1, "40 more asks in the same second: the sales are read once (read " .. calls .. " times)")
check(CW.LearnedShare(2840, 0.25) == nil, "an item you sold none of: still nothing learned")
SALES = { { id = 2853, name = "Copper Bracers", n = 4, t = CW.Now() - 3600 }, { id = 2853, name = "Copper Bracers", n = 6, t = CW.Now() - 60 } }
Advance(1.2)
share, mine = CW.LearnedShare(2853, 0.25)
check(calls == 2 and mine == 10, "a second on: read again, with the new sale (got " .. tostring(mine) .. ")")
MW.Inventory.Sales = real

print(fails == 0 and "unit_fix_cwcore_speed OK" or ("unit_fix_cwcore_speed: " .. fails .. " FAILED"))
