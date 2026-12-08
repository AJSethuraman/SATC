-- A click on a leveling route or planner row opens Marketwright's page for what the recipe makes, with its materials
-- beside it (the owner, 8 Dec 2026: "it is useful to immediately see inputs/outputs of items and their volumes").
-- A right-click still skips the recipe.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2835] = { name = "Rough Stone", icon = 1, stack = 20, sell = 2 }
ITEMS[4357] = { name = "Rough Blasting Powder", icon = 2, stack = 20, sell = 4 }
ITEMS[2589] = { name = "Linen Cloth", icon = 3, stack = 20, sell = 13 }
ITEMS[4358] = { name = "Rough Dynamite", icon = 4, stack = 20, sell = 30 }
RECIPES[3918] = { spell = 3918, name = "Rough Blasting Powder", skill = "Tailoring", item = 4357, makes = 1, reagents = { 2835, 1 }, yellow = 20, grey = 40, rank = 1 }
RECIPES[3919] = { spell = 3919, name = "Rough Dynamite", skill = "Tailoring", item = 4358, makes = 2, reagents = { 4357, 1, 2589, 1 }, yellow = 30, grey = 60, rank = 1 }
MARKET[2835] = 6 MARKET[2589] = 23
ITEMS[2840] = { name = "Copper Bar", icon = 5, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 6, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 60, rank = 1 }
MARKET[2840] = 900
KNOWN[2663] = true
-- makes nothing to list, like an enchant; too high to be on a route
RECIPES[7418] = { spell = 7418, name = "Enchant Bracer - Minor Health", skill = "Tailoring", item = 0, makes = 1, reagents = { 2589, 1 }, yellow = 400, grey = 450, rank = 300 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN") Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
AddItem(2589, 32)
CW.UI.ShowPlanner("Tailoring") Advance(1)
CW.PlanAny("Tailoring", 1, 60) Advance(2)
CW.UI.Render() Advance(0.1)

local MC = Marketwright.Charts
local shows = {}
local realShow = MC.Show
MC.Show = function(id, opts, mode) shows[#shows + 1] = { id = id, opts = opts or {} } return realShow(id, opts, mode) end
local skipped = {}
local realSkip = CW.PreviewSkip
CW.PreviewSkip = function(spell) skipped[#skipped + 1] = spell end

local function rowFor(spell, planned)
  for _, f in ipairs(ALLFRAMES) do
    local st = rawget(f, "st")
    if st and st.spell == spell and (rawget(f, "planned") or false) == planned and f:IsVisible() then return f end
  end
end

-- the planner: dynamite's row
local row = rowFor(3919, true)
check(row, "dynamite's row in the planner")
if row then
  row.scripts.OnClick(row, "LeftButton")
  local s = shows[#shows]
  check(#shows == 1 and s.id == 4358, "a click: the dynamite's page (got " .. tostring(s and s.id) .. ")")
  check(s and s.opts.ids and s.opts.ids[1] == 4357 and s.opts.ids[2] == 2589 and #s.opts.ids == 2,
    "with its materials beside it: the powder and the linen")
  check(s and type(s.opts.cost) == "function" and s.opts.cost(function(id) return MARKET[id] or 0, MARKET[id] end) ~= nil,
    "and what they cost")
  check(s and s.opts.anchor ~= nil, "beside the planner")
  check(MC.Shown(), "the page is open")
  row.scripts.OnClick(row, "RightButton")
  check(#shows == 1 and skipped[1] == 3919, "a right-click still skips it, and opens nothing")
  TIP = {}
  row.scripts.OnEnter(row)
  check(table.concat(TIP, "\n"):find("Click for what it makes on the market", 1, true), "its tooltip says so")
end
CW.PreviewSkip = realSkip

-- the main window's route
-- the stubs' profession is Blacksmithing
PROF = { name = "Blacksmithing", rank = 1, max = 75, open = false }
CW.UI.Show()
PROF.open = true FireEvent("TRADE_SKILL_SHOW") Advance(0.1)
CW.SetProfession("Blacksmithing") Advance(2)
CW.UI.Render() Advance(0.1)
local main
for _, f in ipairs(ALLFRAMES) do
  local st = rawget(f, "st")
  if st and not rawget(f, "planned") and rawget(f, "cost") and f:IsVisible() and RECIPES[st.spell] then main = f break end
end
check(main, "a row on the main window's route")
if main then
  local n = #shows
  main.scripts.OnClick(main, "LeftButton")
  check(#shows == n + 1 and shows[#shows].id == RECIPES[main.st.spell].item, "a click there: its page too")
end

-- a recipe that makes nothing to list: said, no page
local n = #shows
local said
local realMsg = CW.Msg
CW.Msg = function(text) said = text end
CW.UI.ShowRecipePage(7418, nil)
CW.Msg = realMsg
check(#shows == n and said and said:find("makes nothing to list", 1, true), "an enchant: says it makes nothing to list (got " .. tostring(said) .. ")")

print(fails == 0 and "RECIPE PAGE OK" or ("RECIPE PAGE FAILS " .. fails))
