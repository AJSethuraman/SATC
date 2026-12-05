-- Recipes to learn: only ones you can get (a trainer that teaches it, a vendor, the AH listing it now), at their price
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[9001] = { name = "Widget A", icon = 1, stack = 1, sell = 1 }
ITEMS[9002] = { name = "Widget B", icon = 1, stack = 1, sell = 1 }
ITEMS[9003] = { name = "Widget C", icon = 1, stack = 1, sell = 1 }
ITEMS[9103] = { name = "Plans: Widget C", icon = 1, stack = 1, sell = 50 }
-- A: known, dear. B: a trainer recipe at 50 nobody's trainer listed (a quest's). C: plans on the AH.
RECIPES[901] = { spell = 901, name = "Widget A", skill = "Blacksmithing", item = 9001, makes = 1, reagents = { 2840, 6 }, yellow = 70, grey = 90, rank = 50 }
RECIPES[902] = { spell = 902, name = "Widget B", skill = "Blacksmithing", item = 9002, makes = 1, reagents = { 2840, 1 }, yellow = 70, grey = 90, rank = 50 }
RECIPES[903] = { spell = 903, name = "Widget C", skill = "Blacksmithing", item = 9003, makes = 1, reagents = { 2840, 2 }, yellow = 70, grey = 90, rank = 50 }
RECIPES[904] = { spell = 904, name = "Widget D", skill = "Blacksmithing", item = 9002, makes = 1, reagents = { 2840, 1 }, yellow = 90, grey = 110, rank = 70 }
MARKET[2840] = 100
KNOWN[901] = true
LEARN_SRC[903] = { kind = "item", item = 9103, dynamic = true }
MARKET[9103] = 5000        -- an average from days ago
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.learn = true
CraftwrightDB.target = { Blacksmithing = 65 }
PROF.rank, PROF.max = 50, 75
-- trainers you've visited listed Blacksmithing recipes up to 60 (A and D aren't among them; A is known)
Hammerprice.db.trainers = { [9990] = { rank = 30, cost = 200 }, [9991] = { rank = 60, cost = 900 } }
RECIPES[9990] = { spell = 9990, skill = "Blacksmithing", item = 9001, reagents = { 2840, 100 }, yellow = 40, grey = 50, rank = 30 }
RECIPES[9991] = { spell = 9991, skill = "Blacksmithing", item = 9001, reagents = { 2840, 100 }, yellow = 70, grey = 80, rank = 60 }
Hammerprice.Craft.Trainer = {
  Get = function(sp) return Hammerprice.db.trainers[sp] end,
  Cost = function(sp) local t = Hammerprice.db.trainers[sp] return t and t.cost end,
  Rank = function(sp) local t = Hammerprice.db.trainers[sp] return t and t.rank end,
}
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

check(CW.TrainerTeaches(9991), "a recipe a trainer listed: taught")
check(not CW.TrainerTeaches(902), "in the listed range but no trainer listed it: not a trainer's")
check(CW.TrainerTeaches(904), "above what the trainers you've seen list: a higher trainer's")
local fee, guess = CW.TrainerFee(9991)
check(fee == 900 and not guess, "recorded fee")
fee, guess = CW.TrainerFee(904)
check(fee == 900 and guess, "unrecorded: at least the dearest fee at or below its skill (got " .. tostring(fee) .. ")")

local function route()
  CW.Replan() Advance(0.1)
  local t = {}
  for _, st in ipairs(CW.S.plan.steps) do t[#t + 1] = st.spell .. ":" .. (st.learnCost or 0) end
  return table.concat(t, " ")
end
-- B is cheapest but nobody teaches it; C's plans only have an old average: A, the known one
local r = route()
print("  nothing to learn: " .. r)
check(r:match("^901:"), "uses the known recipe (got " .. r .. ")")
-- a scan an hour ago saw the plans listed at 30s: C, with the plans' price in the route
PRICEDB[9103] = { b = 3000, q = 1, t = SERVER - 3600, v = 5000 }
r = route()
print("  plans listed: " .. r)
check(r:match("^903:3000"), "learns C, paying the listing's 30s (got " .. r .. ")")
check(CW.S.plan.learn == 3000, "recipes in the route's cost")
-- the trainer listed B after all: B, with its fee
Hammerprice.db.trainers[902] = { rank = 50, cost = 400 }
r = route()
print("  B taught: " .. r)
check(r:match("^902:400"), "learns B at its 4s fee (got " .. r .. ")")
-- learning off: only what you know
CraftwrightDB.learn = false
r = route()
check(r:match("^901:0"), "learning off: the known recipe")
print(fails == 0 and "LEARNABLE OK" or ("LEARNABLE FAILS " .. fails))
