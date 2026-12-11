-- Friendly nameplates go on for a route to an NPC and your own settings come back after it, also when the route
-- ended in combat (the game won't change them then) or the game was reloaded mid-route.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 50, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 1
KNOWN[2663] = true
local COMBAT = false
function InCombatLockdown() return COMBAT end
local CW = LoadAddon()
CraftwrightDB = { seen = true, autoTravel = false }
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local function plates() return CVARS.nameplateShowFriends .. "/" .. CVARS.nameplateShowFriendlyNPCs end
local karolek = { npc = 3365, name = "Karolek", uiMap = 1638, x = 0.4, y = 0.6 }
local other = { npc = 3366, name = "Tamar", uiMap = 1638, x = 0.5, y = 0.6 }

-- out of combat: on, then back
CVARS.nameplateShowFriends, CVARS.nameplateShowFriendlyNPCs = "0", "0"
CW.GoTo(karolek, "vendor")
check(plates() == "1/1", "on while routing (got " .. plates() .. ")")
CW.EndRoute()
check(plates() == "0/0", "back after the route (got " .. plates() .. ")")
check(CraftwrightDB.plateRestore == nil, "nothing left to put back")

-- the route ends in combat: back when combat ends
CW.GoTo(karolek, "vendor")
COMBAT = true
CW.EndRoute()
check(plates() == "1/1", "set-up: the game refuses the change in combat")
COMBAT = false
FireEvent("PLAYER_REGEN_ENABLED")
check(plates() == "0/0", "combat over: your settings are back (got " .. plates() .. ")")
check(CraftwrightDB.plateRestore == nil, "and nothing is left to put back")

-- ended in combat, then a new route before combat ends: your own settings are still the ones kept
CW.GoTo(karolek, "vendor")
COMBAT = true
CW.EndRoute()
COMBAT = false
CW.GoTo(other, "vendor")
FireEvent("PLAYER_REGEN_ENABLED")
check(plates() == "1/1", "a route is up: the plates stay on")
CW.EndRoute()
check(plates() == "0/0", "the second route over: back to yours, not to \"on\" (got " .. plates() .. ")")

-- one route straight into another (GoTo ends the first)
CW.GoTo(karolek, "vendor")
CW.GoTo(other, "vendor")
CW.EndRoute()
check(plates() == "0/0", "two routes in a row: back to yours (got " .. plates() .. ")")

-- turned off in combat: still put back when combat ends
CW.GoTo(karolek, "vendor")
COMBAT = true
CW.SetOn(false)
COMBAT = false
FireEvent("PLAYER_REGEN_ENABLED")
check(plates() == "0/0", "turned off in combat: back when it ends (got " .. plates() .. ")")
CW.SetOn(true)

-- a setting of yours that was already on stays on
CVARS.nameplateShowFriends, CVARS.nameplateShowFriendlyNPCs = "1", "0"
CW.GoTo(karolek, "vendor")
CW.EndRoute()
check(plates() == "1/0", "what you had on stays on (got " .. plates() .. ")")
CVARS.nameplateShowFriends = "0"

-- a reload mid-route: the game kept the plates on, the next login puts yours back
CW.GoTo(karolek, "vendor")
check(type(CraftwrightDB.plateRestore) == "table" and CraftwrightDB.plateRestore.nameplateShowFriends == "0", "your settings are kept in saved data while routing")
CW.S.route = nil   -- the session is gone
FireEvent("PLAYER_LOGIN")
Advance(0.1)
check(plates() == "0/0", "after a reload mid-route: back at login (got " .. plates() .. ")")
check(CraftwrightDB.plateRestore == nil, "and cleared")

print(fails == 0 and "unit_fix_cwcore_plates OK" or ("unit_fix_cwcore_plates: " .. fails .. " FAILED"))
