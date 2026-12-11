-- Window size: every open Craftwright window takes the new size at once, and no global named sf is touched.
-- The planner's NET for a step that breaks even has no sign. No tooltip says "About:".
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2835] = { name = "Rough Stone", icon = 1, stack = 20, sell = 2 }
ITEMS[4357] = { name = "Rough Blasting Powder", icon = 2, stack = 20, sell = 6 }
RECIPES[3918] = { spell = 3918, name = "Rough Blasting Powder", skill = "Tailoring", item = 4357, makes = 1, reagents = { 2835, 1 }, yellow = 20, grey = 40, rank = 1 }
MARKET[2835] = 6
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN") Advance(0.1)
CraftwrightDB.resale, CraftwrightDB.makeOwn = "vendor", true
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
CW.UI.Show() Advance(0.1)
CW.UI.ShowPlanner("Tailoring") Advance(1)
CW.PlanAny("Tailoring", 1, 30) Advance(2)
CW.UI.Render() Advance(0.1)
-- NET: buys 6c of stone, the powder sells back for 6c
local rows = 0
for _, f in ipairs(ALLFRAMES) do
  if rawget(f, "planned") and f:IsVisible() then
    local st = rawget(f, "st")
    if st.bd.net == 0 then rows = rows + 1 check(f.net.text == "0c", "a step that breaks even: 0c, no sign (got " .. tostring(f.net.text) .. ")") end
  end
end
check(rows > 0, "a planner row that breaks even")
-- window size
CW.UI.ShowMoney()
local opts = _G.CraftwrightSettings
if not opts then CW.UI.ToggleOpts() opts = _G.CraftwrightSettings end
local hit
_G.sf = { SetScale = function(_, v) hit = v end }   -- another add-on's global
local b = opts.sizes[3]
b.scripts.OnClick(b)
check(CraftwrightDB.scale == 1.15, "L: 1.15")
check(_G.CraftwrightFrame.scale == 1.15, "the main window")
check(_G.CraftwrightPlanner.scale == 1.15, "the open planner takes it at once (got " .. tostring(_G.CraftwrightPlanner.scale) .. ")")
check(_G.CraftwrightMoney.scale == 1.15, "the open money list takes it at once (got " .. tostring(_G.CraftwrightMoney.scale) .. ")")
check(hit == nil, "a global named sf is left alone")
_G.sf = nil
-- wording
local src = io.open(ADDON_ROOT .. "/UI.lua", "rb"):read("*a")
check(not src:find('"About:', 1, true), "no tooltip line starts About:")
print(fails == 0 and "unit_fix_cwui_misc OK" or ("unit_fix_cwui_misc: " .. fails .. " failed"))
