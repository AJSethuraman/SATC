-- A route's money is worked out once (CW.PlanMoney) and every place shows that: the planner's rows and totals, the
-- main window's rows and total, and a step's tooltip, which gives one Earns or Costs line. Whole crafts; what you
-- hold is used by the first step that needs it, not by every step; a recipe that makes 2 brings back 2 a craft.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2835] = { name = "Rough Stone", icon = 1, stack = 20, sell = 2 }
ITEMS[4357] = { name = "Rough Blasting Powder", icon = 2, stack = 20, sell = 4 }
ITEMS[2589] = { name = "Linen Cloth", icon = 3, stack = 20, sell = 13 }
ITEMS[4358] = { name = "Rough Dynamite", icon = 4, stack = 20, sell = 30 }
RECIPES[3918] = { spell = 3918, name = "Rough Blasting Powder", skill = "Tailoring", item = 4357, makes = 1, reagents = { 2835, 1 }, yellow = 20, grey = 40, rank = 1 }
RECIPES[3919] = { spell = 3919, name = "Rough Dynamite", skill = "Tailoring", item = 4358, makes = 2, reagents = { 4357, 1, 2589, 1 }, yellow = 30, grey = 60, rank = 1 }
MARKET[2835] = 6 MARKET[2589] = 23
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN") Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
CraftwrightDB.resale, CraftwrightDB.makeOwn = "vendor", true
AddItem(2589, 32)
CW.UI.ShowPlanner("Tailoring") Advance(1)
CW.PlanAny("Tailoring", 1, 60) Advance(2)
local plan = CW.preview and CW.preview.plan
check(plan and #plan.steps > 0, "a route")
CW.UI.Render() Advance(0.1)
local mo = plan and plan.money
check(mo, "the route's money worked out with the window")

-- each step: whole crafts, net = what you buy + recipes - what the crafts bring back
local sum, linenOwned, dyn = 0, 0, nil
for _, st in ipairs(plan and plan.steps or {}) do
  local b = st.bd
  check(b and b.net == b.buy + b.learn - b.back, "a step's net is buy + recipes - back")
  sum = sum + (b and b.net or 0)
  for _, l in ipairs(b and b.lines or {}) do if l.id == 2589 then linenOwned = linenOwned + l.owned end end
  if st.spell == 3919 then dyn = st end
end
check(mo and mo.net == sum, "the total is the steps' sum (got " .. tostring(mo and mo.net) .. " and " .. sum .. ")")
check(linenOwned == 32, "your 32 linen are used once across the route, not by every step (got " .. linenOwned .. ")")
check(dyn, "dynamite on the route")
if dyn then
  local n = math.ceil(dyn.crafts - 1e-9)
  check(dyn.bd.back == n * 2 * 30, "dynamite: " .. n .. " crafts make " .. (n * 2) .. ", at 30c each (got " .. dyn.bd.back .. ")")
end

-- the planner's rows and figures show those numbers
local function visible(txt) for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text == txt then return true end end end
check(mo and visible(CW.Money(math.abs(mo.net))), "the figure at the top is the route's net (" .. tostring(mo and CW.Money(math.abs(mo.net))) .. ")")
check(mo and visible(CW.Money(mo.buy)), "materials at the top: what you buy")
local row
for _, f in ipairs(ALLFRAMES) do if rawget(f, "planned") and rawget(f, "st") == dyn and f:IsVisible() then row = f end end
check(row, "dynamite's row in the planner")
if row and dyn then
  local want = (dyn.bd.net < 0 and "+" or "-") .. CW.Money(math.abs(dyn.bd.net))
  check(row.net.text == want, "its NET is the step's (got " .. tostring(row.net.text) .. ", want " .. want .. ")")
  -- its tooltip: one answer, the same one
  TIP = {}
  row.scripts.OnEnter(row)
  local tip = table.concat(TIP, "\n")
  local answers, said = 0, nil
  for l in (tip .. "\n"):gmatch("([^\n]*)\n") do
    local v = l:match("^Earns  |  (.+)$") or l:match("^Costs  |  (.+)$")
    if v then answers, said = answers + 1, v end
    check(not l:find("^Net  |") and not l:find("^Vendored for") and not l:find("^Materials  |"), "no second set of figures: " .. l)
  end
  check(answers == 1, "one Earns or Costs line (got " .. answers .. "):\n" .. tip)
  check(said == CW.Money(math.abs(dyn.bd.net)), "and it's the row's (got " .. tostring(said) .. ")")
  check(tip:find("Crafts back: " .. (math.ceil(dyn.crafts - 1e-9) * 2) .. " at vendor", 1, true), "it says how many come back:\n" .. tip)
end
-- two steps that both use linen: the first takes what you have, the second buys
local two = { steps = { { spell = 3919, crafts = 20, learnCost = 0 }, { spell = 3919, crafts = 20, learnCost = 0 } } }
CW.PlanMoney(two)
local function owned(st) for _, l in ipairs(st.bd.lines) do if l.id == 2589 then return l.owned, l.buy end end end
local o1, b1 = owned(two.steps[1])
local o2, b2 = owned(two.steps[2])
check(o1 == 20 and b1 == 0, "the first step uses 20 of your 32 (got " .. tostring(o1) .. " owned, " .. tostring(b1) .. " to buy)")
check(o2 == 12 and b2 == 8, "the second, the other 12, and buys 8 (got " .. tostring(o2) .. " owned, " .. tostring(b2) .. " to buy)")
print(fails == 0 and "PLAN MONEY OK" or ("PLAN MONEY FAILS " .. fails))
