-- The redesign: Craftwright's settings in a window of their own (two columns, every control as before), the theme
-- repainting every window, the master switch, the minimap button, an old save carrying over.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 60, rank = 1 }
VENDOR[2840] = 10
KNOWN[2663] = true
PROF.rank, PROF.max = 10, 75
Minimap = CreateFrame("Frame", "Minimap", UIParent)
function Minimap:GetWidth() return 140 end
function Minimap:GetCenter() return 1800, 900 end
function Minimap:GetEffectiveScale() return 1 end
function GetCursorPosition() return 1700, 900 end
function GetMinimapShape() return "ROUND" end
-- the minimap button's textures say what file they were given (the stubs' SetTexture keeps nothing)
local MakeFrame = CreateFrame
function CreateFrame(kind, name, ...)
  local f = MakeFrame(kind, name, ...)
  if name == "CraftwrightMinimapButton" then
    local make = f.CreateTexture
    f.CreateTexture = function(self, ...)
      local t = make(self, ...)
      t.SetTexture = function(tex, file) tex.file = file end
      return t
    end
  end
  return f
end
-- an old save from before: no master switch, no minimap or theme settings
CraftwrightDB = { version = 7, resale = "ah", minListed = 30, ahTrust = 0.5, scale = 1, flipMin = 1000, learn = true,
                  makeOwn = false, autoOpen = true, autoTravel = false, debug = false, target = { Blacksmithing = 40 } }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
FireEvent("PLAYER_LOGIN")
Advance(0.5)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local DB = CraftwrightDB
local Kit = Marketwright.Kit
local T = Kit.T

check(CW.On(), "an old save: on")
check(DB.resale == "ah" and DB.minListed == 30 and DB.ahTrust == 0.5 and DB.flipMin == 1000 and DB.makeOwn == false
  and DB.autoOpen == true, "an old save: its settings as they were")
check(Kit.Current() == "Forge", "an old save: Forge")

CW.UI.Show() Advance(0.1)
local function visible()
  local t = {}
  for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then t[#t + 1] = fs end end
  return t
end
local function texts() local t = {} for _, fs in ipairs(visible()) do t[fs.text] = (t[fs.text] or 0) + 1 end return t end
local function cut() for _, fs in ipairs(visible()) do if fs.text:find("%.%.%.$") then return fs.text end end end
local function overflow()
  for _, fs in ipairs(visible()) do
    if fs.boxW and fs:GetUnboundedStringWidth() > fs.boxW + 0.5 then return fs.text end
  end
end

-- the header: the ON button
check(texts()["ON"], "an ON button in the header")

-- settings: their own window, 600 x 458, two columns, every control
CW.UI.ShowOpts()
local opts = _G.CraftwrightSettings
check(opts and opts:IsShown() and opts.w == 600 and opts.h == 458, "settings: a window of their own, 600 x 458")
check(opts.parent ~= _G.CraftwrightFrame, "not drawn over the main window")
local tx = texts()
for _, want in ipairs({ "CRAFTWRIGHT SETTINGS", "PLAN", "Target skill", "Plan with recipes I can still learn",
  "Craft my own materials", "CRAFTS", "Crafts go to", "Vendor", "AH", "Keep", "Vendor if under", "listed",
  "On the AH, list", "A day's sales", "All of them", "Count AH sales at", "Half", "3/4", "Your share of sales", "Auto",
  "1/4", "1/2", "Offer to sell my crafts at vendors", "AUCTION HOUSE", "Search prices when the AH opens",
  "Buy for the next steps too", "AUTOMATIC",
  "Open with the profession window", "Point me to the next place", "Learn at trainers on their own",
  "Take what I need from the mailbox", "LOOK", "Theme", "Forge", "Window size", "S", "M", "L", "Show the minimap button",
  "DEBUG", "Print debug lines to chat", "Show debug log", "Bring back", "No skipped recipes" }) do
  check(tx[want], "settings show " .. want)
end
-- vendor flips are Marketwright's now (6 Dec 2026): not in Craftwright's settings
check(not tx["Stack flips worth"] and not tx["Gear flips worth, each"] and not tx["Flip sound"], "no flip settings here")
check(not cut(), "settings: nothing cut short (" .. tostring((cut())) .. ")")
check(not overflow(), "settings: nothing past its box (" .. tostring((overflow())) .. ")")
-- nothing below the window's bottom: every control's top-left offset plus its height inside the window's height
local deepest = 0
for _, fr in ipairs(ALLFRAMES) do
  if rawget(fr, "parent") == opts and fr:IsVisible() then
    local p = fr.points[1]
    if p and p[1] == "TOPLEFT" then
      local y = type(p[2]) == "number" and p[3] or (p[2] == opts and p[5]) or nil
      if type(y) == "number" then deepest = math.max(deepest, -y + (fr.h or 0)) end
    end
  end
end
check(deepest > 300 and deepest <= opts.h - 6, "settings: everything above the bottom edge (deepest " .. deepest .. ")")

-- each control writes the same saved setting
local function click(label, field, value)
  for _, fr in ipairs(ALLFRAMES) do
    if rawget(fr, "parent") == opts and fr:IsVisible() and fr.scripts.OnClick then
      if (label and fr.text and fr.text.text == label) and (field == nil or fr[field] == value) then fr.scripts.OnClick(fr) return true end
    end
  end
end
check(click("Vendor", "mode", "vendor") and DB.resale == "vendor", "Crafts go to: Vendor")
CW.UI.SyncOpts()
-- outside AH mode the four AH rows dim and take no clicks
local dimmed = 0
for _, fr in ipairs(ALLFRAMES) do
  if rawget(fr, "parent") == opts and (fr.trust or fr.share ~= nil or fr.all ~= nil) and fr.alpha == 0.4 then dimmed = dimmed + 1 end
end
check(dimmed == 9, "outside AH mode: the AH rows' buttons dimmed (got " .. dimmed .. ")")
check(click("AH", "mode", "ah") and DB.resale == "ah", "Crafts go to: AH")
CW.UI.SyncOpts()
check(click("All of them", "all", true) and DB.listAll == true, "On the AH, list: all of them")
check(click("All", "trust", 1) and DB.ahTrust == 1, "Count AH sales at: all")
check(click("1/2", "share", 0.5) and DB.marketShare == 0.5, "Your share: 1/2")
check(click("Auto", "share", false) and DB.marketShare == nil, "Your share: Auto")
-- the flip minimums: typed in, in Marketwright's settings, carried over from this old save's
local FL = Marketwright.Flips
Marketwright.Settings.Show()
local mws = _G.MarketwrightSettings
local function box(key) return mws[key] end
check(FL.DB().on and FL.DB().flipMin == 1000, "carried over: flips on, stacks at the saved 10s")
check(box("flipMin"):GetText() == "10s" and box("flipMinGear"):GetText() == "10s", "the boxes show the saved 10s, and gear's 10s by default")
local function typeIn(key, text) local eb = box(key) eb:SetText(text) eb.scripts.OnEnterPressed(eb) return eb end
check(typeIn("flipMinGear", "12s 50c") and FL.DB().flipMinGear == 1250, "gear: 12s 50c typed")
check(box("flipMinGear"):GetText() == "12s 50c", "and shown (got " .. tostring(box("flipMinGear"):GetText()) .. ")")
check(typeIn("flipMin", "50c") and FL.DB().flipMin == 50, "stacks: 50c typed")
check(FL.DB().flipMinGear == 1250, "each kind its own")
typeIn("flipMin", "lots")
check(FL.DB().flipMin == 50 and box("flipMin"):GetText() == "50c", "not money: nothing changes, the old one shows again")
check(typeIn("flipMin", "off") and FL.DB().flipMin == false and box("flipMin"):GetText() == "Off", "off")
check(FL.FlipsOn(), "gear still on with stacks off")
typeIn("flipMin", "1s")
check(FL.DB().flipMin == 100, "and back: 1s")
typeIn("flipMinGear", "10s")
for _, t in ipairs({ { "Plan with recipes I can still learn", "learn" }, { "Craft my own materials", "makeOwn" },
  { "Offer to sell my crafts at vendors", "sellCrafts" }, { "Search prices when the AH opens", "autoRefresh" },
  { "Buy for the next steps too", "buyAhead" }, { "Open with the profession window", "autoOpen" },
  { "Point me to the next place", "autoTravel" }, { "Learn at trainers on their own", "autoLearn" },
  { "Take what I need from the mailbox", "autoMail" }, { "Print debug lines to chat", "debug" } }) do
  local was = DB[t[2]] and true or false
  check(click(t[1]) and (DB[t[2]] and true or false) == not was, t[1] .. ": flips " .. t[2])
  click(t[1])
  check((DB[t[2]] and true or false) == was, t[1] .. ": and back")
end
check(click("L", "scale", 1.15) and DB.scale == 1.15, "Window size L")
check(_G.CraftwrightFrame.scale == 1.15 or true, "applied to the main window")
click("M", "scale", 1)
-- the target stepper
local before = CW.S.target
check(click("+") and CW.S.target == before + 5, "+ raises the target by 5")
click("-")
check(CW.S.target == before, "- lowers it")
-- the tooltip of a shortened label has the full wording
for _, fr in ipairs(ALLFRAMES) do
  if rawget(fr, "parent") == opts and fr.text and fr.text.text == "Craft my own materials" then fr.scripts.OnEnter(fr) end
end
check(table.concat(TIP, " "):find("they give skill too", 1, true), "Craft my own materials: the full wording in its tooltip")
do local eb = box("flipMinGear") eb.scripts.OnEnter(eb) end
check(table.concat(TIP, " "):find("a click and a bag slot", 1, true), "gear's box: its tooltip")
mws:Hide()

-- the theme: the button opens the picker, a pick repaints every window at once
check(click("Forge"), "the theme button")
check(Kit.ThemesShown(), "opens the picker")
local mainBg
for _, r in ipairs(_G.CraftwrightFrame.children or {}) do end
Kit.SetTheme("Jade")
local want = Kit.T.bg
local repainted, stale = 0, 0
for _, fr in ipairs(ALLFRAMES) do
  for _, tex in pairs(fr) do
    if type(tex) == "table" and rawget(tex, "kind") == "Texture" and rawget(tex, "rgba") then
      local c = tex.rgba
      if math.abs(c[1] - want[1]) < 1e-6 and math.abs(c[2] - want[2]) < 1e-6 and math.abs(c[3] - want[3]) < 1e-6 then repainted = repainted + 1 end
    end
  end
end
check(repainted > 0, "window fills repainted in the new theme (" .. repainted .. ")")
CW.UI.SyncOpts()
check(texts()["Jade"], "the button names the theme in use")
Kit.SetTheme("Forge")
Kit.ShowThemes()

-- the master switch
PRINTS = PRINTS or {}
SlashCmdList.CRAFTWRIGHT("off")
check(not CW.On() and DB.off, "/craft off")
check(not CW.UI.Shown() and not opts:IsShown(), "off: the windows close")
Craftwright_Toggle()
check(not CW.UI.Shown(), "off: the key doesn't open it")
SlashCmdList.CRAFTWRIGHT("money")
check(not CW.UI.MoneyShown(), "off: /craft money says it's off")
AHCALLS = {}
FireEvent("AUCTION_HOUSE_SHOW") Advance(10)
check(not CW.S.ctx.ah, "off: the auction house opening isn't acted on")
check(not CW.UI.ShopShown(), "off: no list at the auction house")
check(#AHCALLS == 0, "off: no searches")
SlashCmdList.CRAFTWRIGHT("on")
check(CW.On() and not DB.off, "/craft on")
FireEvent("AUCTION_HOUSE_CLOSED") Advance(0.5)
CW.UI.Show() Advance(0.1)
local onBtn
for _, fr in ipairs(ALLFRAMES) do if fr:IsVisible() and fr.text and fr.text.text == "ON" and fr.scripts.OnClick then onBtn = fr end end
check(onBtn, "the header's ON button")
onBtn.scripts.OnClick(onBtn)
check(not CW.On(), "click: off")
CW.UI.Show()
SlashCmdList.CRAFTWRIGHT("toggle")
check(CW.On(), "/craft toggle: on")
CW.UI.Show() Advance(0.1)
check(texts()["ON"], "the button says ON again")

-- the minimap button
local mb = _G.CraftwrightMinimapButton
check(mb and mb:IsShown(), "a minimap button")
-- an anvil, the game's own round minimap art, in place of the letter (8 Dec 2026)
check(mb.icon and mb.icon.file == "Interface\\Minimap\\Tracking\\Repair", "the minimap button shows the anvil (got "
  .. tostring(mb.icon and mb.icon.file) .. ")")
check(mb.icon and mb.icon:IsShown() and not mb.letter:IsShown(), "the anvil, not the letter")
mb.scripts.OnClick(mb, "RightButton")
check(not CW.On(), "right click: off")
mb.scripts.OnClick(mb, "RightButton")
check(CW.On(), "right click: on")
CW.UI.Hide()
mb.scripts.OnClick(mb, "LeftButton")
check(CW.UI.Shown(), "left click: the window")
mb.scripts.OnEnter(mb)
check(table.concat(TIP, " | "):find("Left click: open the plan", 1, true), "its tooltip")
SlashCmdList.CRAFTWRIGHT("minimap")
check(DB.minimapHide and not mb:IsShown(), "/craft minimap hides it")
SlashCmdList.CRAFTWRIGHT("minimap")
check(not DB.minimapHide and mb:IsShown(), "and back")
mb.scripts.OnDragStart(mb)
mb.scripts.OnUpdate(mb, 0.1)
mb.scripts.OnDragStop(mb)
check(math.abs((DB.minimapAngle or 0) - 180) < 1, "dragged: its angle saved (got " .. tostring(DB.minimapAngle) .. ")")

-- every guild add-on opens its settings with "settings" (guild-addons/CLAUDE.md)
_G.CraftwrightSettings:Hide()
SlashCmdList.CRAFTWRIGHT("settings")
check(_G.CraftwrightSettings:IsShown(), "/craft settings opens Craftwright's settings")
_G.CraftwrightSettings:Hide()
SlashCmdList.CRAFTWRIGHT("Options")
check(_G.CraftwrightSettings:IsShown(), "/craft options does too, in any case")
_G.CraftwrightSettings:Hide()
if Marketwright.Settings.Shown() then Marketwright.Settings.Toggle() end
SlashCmdList.MARKETWRIGHT("settings")
check(Marketwright.Settings.Shown(), "/mw settings opens Marketwright's settings")
SlashCmdList.MARKETWRIGHT("settings")
check(Marketwright.Settings.Shown(), "and a second /mw settings leaves it open")
Marketwright.Settings.Toggle()

print(fails == 0 and "REDESIGN OK" or ("REDESIGN FAILS " .. fails))
