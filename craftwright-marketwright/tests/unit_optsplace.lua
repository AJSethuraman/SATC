-- The settings open beside the window (the route stays in view), on a side the planner isn't on; the route shows
-- what it costs in all.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 100, grey = 250, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 1
KNOWN[2663] = true
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
PROF.rank, PROF.max = 1, 75
CraftwrightDB.target.Blacksmithing = 40
CW.Replan() Advance(3)
CW.UI.Show() Advance(0.1) CW.UI.Render()
local f = _G.CraftwrightFrame
-- the screen: 1920 wide; the window from 700 to 1060
function UIParent:GetRight() return 1920 end
function UIParent:GetEffectiveScale() return 1 end
function f:GetLeft() return 700 end
function f:GetRight() return 1060 end
function f:GetEffectiveScale() return 1 end
CW.UI.ShowOpts()
local opts = _G.CraftwrightSettings
check(opts and opts.w == 600 and opts.h == 432, "the settings window, 600 x 432")
check(opts and opts:IsShown(), "settings open")
local p = opts and opts.points[1]
check(p and p[1] == "TOPLEFT" and p[2] == f and p[3] == "TOPRIGHT", "beside the window, to its right")
-- the planner open on the right: the settings go left
local pf = CreateFrame("Frame", "CraftwrightPlanner", UIParent)
function pf:GetLeft() return 1066 end
function pf:GetRight() return 1546 end
function pf:GetEffectiveScale() return 1 end
pf:Show()
CW.UI.ShowOpts()
p = opts.points[1]
check(p and p[1] == "TOPRIGHT" and p[3] == "TOPLEFT", "the planner on the right: settings on the left")
-- the window at the screen's left edge, the money list on its right: past the money list
function f:GetLeft() return 0 end
function f:GetRight() return 360 end
pf:Hide()
local mf = CreateFrame("Frame", "CraftwrightMoney", UIParent)
function mf:GetLeft() return 366 end
function mf:GetRight() return 978 end
function mf:GetEffectiveScale() return 1 end
mf:Show()
CW.UI.ShowOpts()
p = opts.points[1]
check(p and p[1] == "TOPLEFT" and p[2] == mf and p[3] == "TOPRIGHT", "the money list beside it: the settings go past it")
-- no room anywhere: over the window, as before
function UIParent:GetRight() return 1000 end
CW.UI.ShowOpts()
p = opts.points[1]
check(p and p[1] == "TOPRIGHT" and p[3] == "TOPRIGHT", "no room: over the window")
-- the settings open first, then the money list opens beside the window: the settings move past it
function UIParent:GetRight() return 1920 end
mf:Hide()
opts:Hide()
f:Hide()
CW.UI.ShowMoney()
local real = _G.CraftwrightMoney
check(real ~= mf, "the real money list was built")
real:Hide()
f:Show()
function real:GetLeft() return 366 end
function real:GetRight() return 978 end
function real:GetEffectiveScale() return 1 end
CW.UI.ShowOpts()
p = opts.points[1]
check(p and p[1] == "TOPLEFT" and p[2] == f, "nothing beside the window yet: settings right of it")
real:Show()
p = opts.points[1]
check(p and p[1] == "TOPLEFT" and p[2] == real and p[3] == "TOPRIGHT", "the money list opened after: the settings moved past it")
real:Hide()
p = opts.points[1]
check(p and p[1] == "TOPLEFT" and p[2] == f, "the money list closed: back beside the window")
-- the route's total
local total
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and tostring(fs.text):find("^Total to spend") then total = fs.text end end
print("  " .. tostring(total))
check(total and total:find("^Total to spend %d") and not total:find("%.%.%.$"), "the route says its total, whole (got " .. tostring(total) .. ")")
print(fails == 0 and "OPTS PLACE OK" or ("OPTS PLACE FAILS " .. fails))
