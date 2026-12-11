-- Crafters.lua and Settings.lua, two faults found in review, 11 Dec 2026:
--   1. a recipe just learned could be missed: the profession window's read and the spellbook's shared one "one is
--      waiting already" mark, so whichever was asked for second was dropped
--   2. the settings window is 846 tall and a screen is 768 at the game's usual size: its top or bottom was off screen
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
local settings
local window0 = MW.Kit.Window
MW.Kit.Window = function(name, ...) local f = window0(name, ...) if name == "MarketwrightSettings" then settings = f end return f end
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(30)

-- 1. the spellbook is read after a recipe is learned, whatever the profession window had waiting
local C = MW.Crafters
local scans, withList = 0, 0
local scan0 = C.Scan
C.Scan = function(extra, ...) scans = scans + 1 if extra then withList = withList + 1 end return scan0(extra, ...) end
FireEvent("NEW_RECIPE_LEARNED") Advance(5)
check(scans == 1, "control: a recipe learned, nothing else waiting: read once (got " .. scans .. ")")
scans = 0
FireEvent("TRADE_SKILL_LIST_UPDATE") Advance(3)        -- the window's list read; not again for some seconds
FireEvent("TRADE_SKILL_LIST_UPDATE")                   -- another update waiting
Advance(0.5)
FireEvent("NEW_RECIPE_LEARNED")                        -- learned while that one waits
Advance(5)
check(scans == 1, "a recipe learned while the window's read waits: still read (got " .. scans .. ")")
-- and the other way: the window opened while a read of the spellbook waits
Advance(30)
C_TradeSkillUI = { GetAllRecipeIDs = function() return { 2663 } end, GetRecipeInfo = function() return { learned = true } end }
scans, withList = 0, 0
FireEvent("SKILL_LINES_CHANGED")
Advance(0.5)
FireEvent("TRADE_SKILL_SHOW")
Advance(5)
check(withList == 1, "the window opened while a spellbook read waits: its list is still read (got " .. withList .. ")")
check(scans == 2, "and the spellbook too (got " .. scans .. ")")
-- many of one kind in a row are still one read
scans = 0
Advance(30)
for _ = 1, 5 do FireEvent("LEARNED_SPELL_IN_SKILL_LINE") end
Advance(5)
check(scans == 1, "five in a row: one read (got " .. scans .. ")")
C_TradeSkillUI = nil

-- 2. the settings window fits the screen
local h0 = UIParent.GetHeight
UIParent.GetHeight = function() return 768 end
MW.Settings.Show()
check(settings, "the settings window was built")
local H = settings and settings:GetHeight() or 0
check(H > 768, "it is taller than a 768 screen at full size (" .. H .. ")")
local s = settings and settings.scale
check(s and s < 1 and H * s <= 768 and H * s > 700, "on a 768 screen it's drawn smaller, to fit (scale " .. tostring(s) .. ")")
settings:Hide()
UIParent.GetHeight = function() return 1200 end
MW.Settings.Show()
check(settings.scale == 1, "on a taller screen it's full size again (scale " .. tostring(settings.scale) .. ")")
settings:Hide()
UIParent.GetHeight = function() return nil end
MW.Settings.Show()
check(settings.scale == 1, "no screen height to go by: full size (scale " .. tostring(settings.scale) .. ")")
UIParent.GetHeight = h0
print(fails == 0 and "FIX MWSHARE MISC OK" or ("FIX MWSHARE MISC FAILS " .. fails))
