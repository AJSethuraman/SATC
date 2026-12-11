-- A target one character sets with this copy is its own: another character with no target of its own, and a rank
-- below it, still goes to the most it can reach. (The target is also written by skill for an older copy; that
-- write was read back as the other character's target.)
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 30, grey = 80, rank = 1 }
MARKET[2840] = 100
KNOWN[2663] = true
local NAME = "Alpha"
function UnitName() return NAME end
local CW = LoadAddon()
CraftwrightDB = { seen = true, autoTravel = false }
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

PROF.rank, PROF.max = 120, 225
CW.Replan()
CW.SetTarget(150)
check(CW.S.target == 150, "Alpha: target 150 (got " .. tostring(CW.S.target) .. ")")
check(CraftwrightDB.target.Blacksmithing == 150, "still written by skill, for an older copy")

-- another character, below Alpha's target, that never set one
NAME = "Bravo"
PROF.rank, PROF.max = 100, 225
CW.Replan()
check(CW.Char():find("Bravo"), "set-up: the other character")
check(CW.S.target == 225, "Bravo: the most it can reach, not Alpha's 150 (got " .. tostring(CW.S.target) .. ")")

-- Alpha changes its target again: still not Bravo's
NAME = "Alpha"
PROF.rank = 120
CW.SetTarget(180)
NAME = "Bravo"
PROF.rank = 100
CW.Replan()
check(CW.S.target == 225, "Bravo: unmoved by Alpha's new 180 (got " .. tostring(CW.S.target) .. ")")
NAME = "Alpha"
PROF.rank = 120
CW.Replan()
check(CW.S.target == 180, "Alpha keeps its 180 (got " .. tostring(CW.S.target) .. ")")

-- an older copy of Craftwright wrote a target by skill since: a character with none of its own still goes by it
CraftwrightDB.target.Blacksmithing = 200
NAME = "Bravo"
PROF.rank = 100
CW.Replan()
check(CW.S.target == 200, "Bravo: an older copy's target is still read (got " .. tostring(CW.S.target) .. ")")
NAME = "Alpha"
PROF.rank = 120
CW.Replan()
check(CW.S.target == 180, "Alpha: its own, not the older copy's (got " .. tostring(CW.S.target) .. ")")

print(fails == 0 and "unit_fix_cwcore_target OK" or ("unit_fix_cwcore_target: " .. fails .. " FAILED"))
