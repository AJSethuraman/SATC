-- The plan: a step that runs past what's listed counts as short (it kept its priced cost and nothing said so), and a
-- skill's target and starting point are kept by character (one character's target ended another's route).
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 30, grey = 80, rank = 1 }
MARKET[2840] = 100
KNOWN[2663] = true
local NAME = "Alpha"
function UnitName() return NAME end
local CW = LoadAddon()
CraftwrightDB = { seen = true, autoTravel = false, target = { Blacksmithing = 70 } }   -- an older copy's saved target
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
CraftwrightDB.resale = "keep"
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

-- one recipe, 10 bars listed, 19 crafts wanted: 28 bars aren't for sale
CW.S.books[2840] = { t = CW.Now(), list = { { price = 100, qty = 10 } }, total = 10, unit = 100 }
local p = CW.Build("Blacksmithing", 1, 20, { known = { [2663] = true }, learn = false, sell = true })
local st = p.steps[1]
check(#p.steps == 1 and st.spell == 2663 and math.floor(st.crafts + 0.5) == 19, "one step of 19 bracers")
check(st.unpriced == true, "the step is marked short of a price")
check(st.cost == nil and st.knownCost and math.abs(st.knownCost - 1000) < 1, "what is priced (10 bars) is its known cost, not its cost (got " .. tostring(st.cost) .. " / " .. tostring(st.knownCost) .. ")")
check(p.unpricedSteps == 1, "the plan counts it (got " .. tostring(p.unpricedSteps) .. ")")
check(math.abs(p.cost - 1000) < 1, "the plan's total is still what is known (got " .. tostring(p.cost) .. ")")
-- enough listed: priced as before
CW.S.books[2840] = { t = CW.Now(), list = { { price = 100, qty = 100 } }, total = 100, unit = 100 }
p = CW.Build("Blacksmithing", 1, 20, { known = { [2663] = true }, learn = false, sell = true })
st = p.steps[1]
check(st.unpriced == nil and st.cost and math.abs(st.cost - 3800) < 1 and p.unpricedSteps == 0, "all listed: priced in full (got " .. tostring(st.cost) .. ")")
CW.S.books = {}

-- targets by character
PROF.rank, PROF.max = 40, 75
CW.Replan()
check(CW.S.target == 70, "a target kept by an older copy (by skill) is still read (got " .. tostring(CW.S.target) .. ")")
CW.SetTarget(60)
check(CW.S.target == 60 and CW.S.base == 40, "Alpha: target 60 from 40")
-- another character of the account, further on
NAME = "Bravo"
PROF.rank = 70
CW.Replan()
check(CW.Char():find("Bravo"), "set-up: the other character (got " .. CW.Char() .. ")")
check(CW.S.target == 75, "Bravo: its own target (the most it can reach), not Alpha's 60 (got " .. tostring(CW.S.target) .. ")")
check(CW.S.base == 70, "Bravo: progress starts at its own 70 (got " .. tostring(CW.S.base) .. ")")
check(not (CW.S.plan and CW.S.plan.done), "Bravo's route isn't over")
CW.SetTarget(75)
-- back on Alpha: its own again
NAME = "Alpha"
PROF.rank = 45
CW.Replan()
check(CW.S.target == 60 and CW.S.base == 40, "Alpha keeps its own target and start (got " .. tostring(CW.S.target) .. " from " .. tostring(CW.S.base) .. ")")
-- the full name learned later: what was kept under the first name is carried along
check(CraftwrightDB.targetBy and CraftwrightDB.targetBy[CW.Char()], "kept by character")
CW.FoldNames({ "Alpha" }, "Alpha Longname")
check(CraftwrightDB.targetBy["Alpha Longname-Forever"] and CraftwrightDB.targetBy["Alpha Longname-Forever"].Blacksmithing == 60, "and it follows the character's full name")

print(fails == 0 and "unit_fix_cwcore_plan OK" or ("unit_fix_cwcore_plan: " .. fails .. " FAILED"))
