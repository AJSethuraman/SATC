-- The shared look and Marketwright alone: themes (ten, and a custom one), the repaint, Marketwright's settings window,
-- the master switch, the minimap button, /mw and /mw status. No Craftwright, no Hammerprice.
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
Hammerprice = nil
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
local SENT = {}
C_ChatInfo.SendAddonMessage = function(...) SENT[#SENT + 1] = { ... } return 0 end
function IsInGuild() return true end
local CHAT = {}
local realPrint = print
print = function(t, ...) if type(t) == "string" and t:find("Marketwright:", 1, true) then CHAT[#CHAT + 1] = t else realPrint(t, ...) end end
-- a minimap to sit on
Minimap = CreateFrame("Frame", "Minimap", UIParent)
function Minimap:GetWidth() return 140 end
function Minimap:GetCenter() return 1800, 900 end
function Minimap:GetEffectiveScale() return 1 end
function GetCursorPosition() return 1800, 1000 end
function GetMinimapShape() return "ROUND" end

for _, f in ipairs({ "Marketwright.lua", "Restore.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
local Kit = MW.Kit
check(Kit, "the kit loads")
check(not rawget(_G, "Craftwright"), "no Craftwright here")
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(1)
local T = Kit.T

local function hex(c) return Kit.ToHex(c[1], c[2], c[3]) end
-- Forge by default: today's colours
check(hex(T.bg) == "#0F1117" and hex(T.head) == "#151720" and hex(T.panel) == "#1D1F2B" and hex(T.panel2) == "#272A3A"
  and hex(T.ink) == "#0C0E18" and hex(T.accent) == "#FF8C26", "Forge: window, rail, card, raised, ink, accent (got " .. hex(T.bg) .. " " .. hex(T.accent) .. ")")
check(Kit.Current() == "Forge", "Forge in use")
-- every theme's surfaces as the design table has them
local WANT = {
  ["Navy and amber"] = { "#0F1217", "#151920", "#1D222B", "#272E3A", "#0C1018" },
  ["Plum and coral"] = { "#140F17", "#1C1520", "#251D2B", "#33273A", "#130C18" },
  ["Deep teal"] = { "#0F1617", "#151F20", "#1D2A2B", "#27393A", "#0C1718" },
  ["Moss and gold"] = { "#10170F", "#172015", "#1E2B1D", "#293A27", "#0D180C" },
  ["Oxblood and sand"] = { "#170F10", "#201517", "#2B1D1E", "#3A2729", "#180C0D" },
  ["Slate and ice"] = { "#0F1317", "#151B20", "#1D242B", "#27303A", "#0C1218" },
  ["Ink and violet"] = { "#0F0F17", "#151520", "#1D1D2B", "#27273A", "#0C0C18" },
  ["Cocoa and copper"] = { "#17120F", "#201915", "#2B221D", "#3A2E27", "#18100C" },
  ["Graphite and lime"] = { "#0F170F", "#152015", "#1D2B1D", "#273A27", "#0C180C" },
}
check(#Kit.THEMES == 10, "ten themes")
for name, w in pairs(WANT) do
  check(Kit.SetTheme(name), name .. ": set")
  local got = { hex(T.bg), hex(T.head), hex(T.panel), hex(T.panel2), hex(T.ink) }
  check(table.concat(got, " ") == table.concat(w, " "), name .. ": " .. table.concat(got, " "))
  check(hex(T.accent) == Kit.Theme(name).accent, name .. ": its accent")
end

-- the settings window: /mw opens it, everything fits
Kit.SetTheme("Forge")
SlashCmdList.MARKETWRIGHT("")
check(MW.Settings.Shown(), "/mw opens the window")
local function visible()
  local t = {}
  for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then t[#t + 1] = fs.text end end
  return t
end
local function cut()
  for _, t in ipairs(visible()) do if t:find("%.%.%.$") then return t end end
end
check(not cut(), "nothing cut short in the window (cut: " .. tostring((cut())) .. ")")
local seen = {}
for _, t in ipairs(visible()) do seen[t] = true end
for _, want in ipairs({ "Marketwright", "SCANNING", "Scan when the auction house opens", "Scan now", "TOOLTIPS",
  "Show my prices in item tooltips", "Keep Hammerprice's tooltip too", "GUILD", "Share scans with guildmates", "CHAT",
  "Chat lines go to the tab", "LOOK IT UP", "Item link or name", "Price", "Your sales", "Log", "Print debug lines to chat",
  "LOOK", "Theme", "Forge", "Show the minimap button", "/mw opens this window", "ON", "AUCTIONS", "ITEMS KNOWN", "GUILDMATES" }) do
  check(seen[want], "the window shows " .. want)
end
-- a painted part of the window takes the next theme at once
local win = _G.MarketwrightSettings
Kit.SetTheme("Deep teal")
check(hex(T.bg) == "#0F1617", "teal in the table")
Kit.SetTheme("Forge")

-- the checkboxes do what the commands do
local db = MarketwrightDB
local function clickCheck(label)
  for _, f in ipairs(ALLFRAMES) do
    if f:IsVisible() and f.scripts.OnClick and f.text and f.text.text == label then f.scripts.OnClick(f) return true end
  end
end
db.autoScanChosen = nil
local was = db.autoScan
check(clickCheck("Scan when the auction house opens"), "the auto scan box")
check(db.autoScan == not was and db.autoScanChosen, "it flips auto scan and marks it chosen, as /mw auto does")
clickCheck("Scan when the auction house opens")
local tip = db.tooltip
clickCheck("Show my prices in item tooltips")
check(db.tooltip == not tip, "the tooltip box: /mw tip")
clickCheck("Show my prices in item tooltips")
clickCheck("Keep Hammerprice's tooltip too")
check(db.keepHammerprice, "Hammerprice's too: /mw hp")
clickCheck("Keep Hammerprice's tooltip too")
check(not db.keepHammerprice, "and back")
clickCheck("Share scans with guildmates")
check(db.sync == false, "sharing off: /mw sync")
clickCheck("Share scans with guildmates")
check(db.sync ~= false, "and on")
clickCheck("Print debug lines to chat")
check(db.debug, "debug: /mw debug")
clickCheck("Print debug lines to chat")
check(not db.debug, "and off")

-- /mw status: the lines /mw used to print
CHAT = {}
SlashCmdList.MARKETWRIGHT("status")
local all = table.concat(CHAT, "\n")
check(all:find("no scan yet", 1, true) and all:find("sharing with guildmates", 1, true) and all:find("/mw price", 1, true),
  "/mw status prints the status block (got " .. all .. ")")
check(MW.Settings.Shown(), "status leaves the window as it was")
SlashCmdList.MARKETWRIGHT("")
check(not MW.Settings.Shown(), "/mw again closes it")
SlashCmdList.MARKETWRIGHT("")

-- the master switch
CHAT = {}
SlashCmdList.MARKETWRIGHT("off")
check(not MW.On() and db.off, "/mw off")
check(table.concat(CHAT, " "):find("off: no scans", 1, true), "says what off means")
local got
MW.OnLook(function(ids) got = ids end)
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.GetItemKeyInfo = function() return { isCommodity = true } end
MW.NoteBrowse({ { itemKey = { itemID = 2589 }, minPrice = 10, totalQuantity = 5 } })
check(got == nil and not (MW.I.Market().browsed and MW.I.Market().browsed[2589]), "off: the auction house's list isn't read")
CHAT = {}
MW.Scan(true)
check(table.concat(CHAT, " "):find("Marketwright is off", 1, true), "off: a scan by hand says it's off")
local before = #SENT
if MW.Sync and MW.Sync.Send then MW.Sync.Send("C", "x", function() return "hello" end) end
Advance(5)
check(#SENT == before, "off: nothing goes to guildmates")
local onBtn
for _, f in ipairs(ALLFRAMES) do if f:IsVisible() and f.text and (f.text.text == "OFF") and f.scripts.OnClick then onBtn = f end end
check(onBtn, "the header button says OFF")
onBtn.scripts.OnClick(onBtn)
check(MW.On() and not db.off, "and turns it back on")
MW.NoteBrowse({ { itemKey = { itemID = 2589 }, minPrice = 10, totalQuantity = 5 } })
check(got and got[2589], "on: the list is read again")
SlashCmdList.MARKETWRIGHT("toggle")
check(not MW.On(), "/mw toggle")
SlashCmdList.MARKETWRIGHT("on")
check(MW.On(), "/mw on")

-- the minimap button
local mb = _G.MarketwrightMinimapButton
check(mb and mb:IsShown(), "a minimap button")
SlashCmdList.MARKETWRIGHT("minimap")
check(db.minimapHide and not mb:IsShown(), "/mw minimap hides it")
SlashCmdList.MARKETWRIGHT("minimap")
check(not db.minimapHide and mb:IsShown(), "and brings it back")
mb.scripts.OnClick(mb, "RightButton")
check(not MW.On(), "right click: off")
mb.scripts.OnClick(mb, "RightButton")
check(MW.On(), "right click: on")
local shown = MW.Settings.Shown()
mb.scripts.OnClick(mb, "LeftButton")
check(MW.Settings.Shown() ~= shown, "left click: the window")
mb.scripts.OnEnter(mb)
check(table.concat(TIP, " | "):find("Right click: turn on or off", 1, true), "its tooltip says the clicks")
mb.scripts.OnDragStart(mb)
mb.scripts.OnUpdate(mb, 0.1)
mb.scripts.OnDragStop(mb)
check(math.abs((db.minimapAngle or 0) - 90) < 1, "dragged to the top: its angle saved (got " .. tostring(db.minimapAngle) .. ")")

-- themes: a bad hex changes nothing; a dark accent is lifted; a renamed theme finds its new name
check(not Kit.SetTheme("Custom", "#zzzzzz", "#FF0000"), "a bad hex is refused")
check(hex(T.accent) == "#FF8C26", "and the colour stays")
check(Kit.SetTheme("Custom", "#4A2B5E", "#101010"), "a custom theme")
local r, g, b = T.accent[1], T.accent[2], T.accent[3]
local L = (math.max(r, g, b) + math.min(r, g, b)) / 2
check(L >= 0.449, "a very dark accent is lifted (lightness " .. L .. ")")
check(db.theme.name == "Custom" and db.theme.main == "#4A2B5E", "saved as custom")
db.theme = { name = "Default" }
check(Kit.Load() == "Forge" and db.theme.name == "Forge", "an old name maps to Forge")
-- the theme picker: ten rows and the custom part, all fitting
Kit.ShowThemes(win)
check(Kit.ThemesShown(), "the picker opens")
check(not cut(), "the picker: nothing cut short (cut: " .. tostring((cut())) .. ")")
local rows = 0
for _, f in ipairs(ALLFRAMES) do if f.theme and f:IsVisible() then rows = rows + 1 end end
check(rows == 10, "ten theme buttons (got " .. rows .. ")")
for _, f in ipairs(ALLFRAMES) do if f.theme == "Plum and coral" then f.scripts.OnClick(f) end end
check(Kit.Current() == "Plum and coral", "a click picks one")
Kit.SetTheme("Forge")

print(fails == 0 and "MW KIT OK" or ("MW KIT FAILS " .. fails))
