-- The route's total line: when fewer are listed than the route needs (CW.PlanMoney's unpriced count), the total
-- says "+ unpriced" itself, so it is never the part cut when the line is too wide, and its tooltip says it too.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[4357] = { name = "Rough Blasting Powder", icon = 2, stack = 20, sell = 4 }
ITEMS[2589] = { name = "Linen Cloth", icon = 3, stack = 20, sell = 13 }
ITEMS[4358] = { name = "Rough Dynamite", icon = 4, stack = 20, sell = 30 }
RECIPES[3919] = { spell = 3919, name = "Rough Dynamite", skill = "Blacksmithing", item = 4358, makes = 2,
                  reagents = { 4357, 1, 2589, 1 }, yellow = 30, grey = 60, rank = 1 }
MARKET[2589] = 23 MARKET[4357] = 9
KNOWN[3919] = true
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN") Advance(0.1)
CraftwrightDB.resale = "vendor"
PROF.rank, PROF.max = 1, 75
CraftwrightDB.target.Blacksmithing = 40
AddItem(4357, 200)
CW.Replan() Advance(3)
CW.UI.Show() Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local function line()
  for _, fs in ipairs(FONTSTRINGS) do
    local t = tostring(fs.text)
    if fs:IsVisible() and (t:find("^Total to spend") or t:find("^You make")) then return t, fs end
  end
end
CW.UI.Render()
local before = line()
check(before and not before:find("unpriced", 1, true), "everything priced: nothing marked (got " .. tostring(before) .. ")")
-- a search comes back: 5 Linen Cloth listed, far fewer than the route needs
AHFire("HP_COMMODITY_RESULTS", 2589, { { price = 10, qty = 5 } })
Advance(0.1) CW.UI.Render()
local plan = CW.S.plan
check((plan.unpricedSteps or 0) == 0 and plan.money and plan.money.unpriced > 0, "the planner counts none unpriced, the money does")
local t = line()
check(t and t:find("^[%a ]+ [%d%a ]+ %+ unpriced"), "the route's total says + unpriced (got " .. tostring(t) .. ")")
check(t and not t:find("%d unpriced"), "and says it once (got " .. tostring(t) .. ")")
check(CW.UI.RouteTotal(plan):find(" + unpriced", 1, true), "RouteTotal carries it, so the tooltip does too")
-- a plan the planner itself marks: the same words, once
check(CW.UI.RouteTotal({ unpricedSteps = 2, money = { net = 120, unpriced = 0 } }) == "Total to spend " .. CW.Money(120) .. " + unpriced", "the planner's own count marks it too")
check(CW.UI.RouteTotal({ money = { net = -120, unpriced = 0 } }) == "You make " .. CW.Money(120), "nothing missing: bare")
print(fails == 0 and "unit_fix_cwui_route OK" or ("unit_fix_cwui_route: " .. fails .. " failed"))
