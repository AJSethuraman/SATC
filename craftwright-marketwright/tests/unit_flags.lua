-- Flags: the Darkmoon Faire and Craftsman's Writs, each with an icon in the tooltip and on the page, and a list of its
-- own in the market window (/mw market), gear and slow sellers included
dofile(TEST_ROOT .. "/stubs.lua")
time = time or os.time
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end
for _, f in ipairs({ "Marketwright.lua", "Restore.lua", "Errors.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua",
                     "Record.lua", "Demand.lua", "Flips.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Flags.lua",
                     "Faire.lua", "Writs.lua", "Repair.lua", "Charts.lua", "Index.lua", "FlipsPanel.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local G, X = MW.Flags, MW.Index

local KIND = {}
local function Item(id, name, class, itemType, subType, equip, stack, icon)
  ITEMS[id] = { name = name, icon = icon or 1, stack = stack or 20, sell = 1 }
  KIND[id] = { class, itemType, subType, equip or "" }
end
C_Item.GetItemInfoInstant = function(id)
  local k = KIND[id]
  if not k then return nil end
  return id, k[2], k[3], k[4], 1, k[1], 0
end
Item(19182, "Darkmoon Faire Prize Ticket", 15, "Miscellaneous", "Junk", nil, 1, 134481)
Item(264030, "Craftsman's Writ: Explosive Sheep", 12, "Quest", "Quest", nil, 1, 134943)
Item(3835, "Green Iron Bracers", 4, "Armor", "Mail", "INVTYPE_WRIST", 1)     -- the Faire: gear, sells slowly
Item(4363, "Copper Modulator", 7, "Trade Goods", "Parts")                     -- the Faire
Item(13463, "Dreamfoil", 7, "Trade Goods", "Herb")                            -- the Faire sells it
Item(4392, "Advanced Target Dummy", 7, "Trade Goods", "Devices")              -- a writ, by its number
Item(999001, "Runecloth Bag", 1, "Container", "Bag", "INVTYPE_BAG", 1)        -- a writ, by its name only
Item(14047, "Runecloth", 7, "Trade Goods", "Cloth")                           -- neither
Item(4375, "Whirring Bronze Gizmo", 7, "Trade Goods", "Parts")               -- the Faire, no Forge figures
Item(1178, "Explosive Rocket", 0, "Consumable", "Other")                      -- neither

-- which
local function keys(id) local t = {} for _, f in ipairs(G.Of(id)) do t[#t + 1] = f.key end return table.concat(t, ",") end
check(keys(4363) == "faire" and keys(13463) == "faire", "the Faire's: Copper Modulator, Dreamfoil")
check(keys(4392) == "writ", "a writ asks for Advanced Target Dummy")
check(MW.Writs.IDS[4392] and not MW.Writs.IDS[999001], "Advanced Target Dummy by its number; the bag isn't")
check(keys(999001) == "writ", "Runecloth Bag by its name")
check(keys(14047) == "" and keys(1178) == "", "Runecloth and Explosive Rocket: no flag")
check(keys(11590) == "faire,writ", "Mechanical Repair Kit: both, the Faire first")
check(keys(nil) == "" and keys("x") == "", "no item: none")
-- a flag that fails is passed over, not the item's other flags
local bad = G.Add({ key = "bad", name = "Bad", Has = function() error("boom") end })
check(keys(4363) == "faire", "a flag that errors is skipped")
table.remove(G.list)
check(G.list[#G.list] ~= bad, "taken back off")

-- icons: the game's own, from the items named
check(G.Icon(MW.Faire.flag) == "|T134481:14|t", "the Faire: the Prize Ticket's icon (got " .. G.Icon(MW.Faire.flag) .. ")")
check(G.Icon(MW.Writs.flag) == "|T134943:14|t", "writs: a writ's icon")
local realIcon = C_Item.GetItemIconByID
C_Item.GetItemIconByID = function() return nil end
check(G.Icon(MW.Faire.flag) == "", "no icon from the game: none, and no broken texture")
check(G.Line(4363):sub(1, 14) == "Darkmoon Faire", "the page line without an icon starts with its words")
C_Item.GetItemIconByID = realIcon

-- the tooltip: a row a flag, icon and name on the left
SERVER = time({ year = 2026, month = 12, day = 10, hour = 12 })
local tip = {}
local tone = {}
local fakeTip = { AddDoubleLine = function(self, l, r, _, _, _, rr, rg, rb) tip[#tip + 1] = l .. " | " .. r tone[r] = { rr, rg, rb } end,
                  AddLine = function(self, l) tip[#tip + 1] = l end }
local function Tip(id, name)
  tip = {}
  fakeTip.GetItem = function() return name, "|cffffffff|Hitem:" .. id .. "::::::::20:::::|h[" .. name .. "]|h|r" end
  GameTooltip.scripts.OnTooltipSetItem(fakeTip)
  return table.concat(tip, "\n")
end
local t = Tip(11590, "Mechanical Repair Kit")
check(t:find("|T134481:14|t Darkmoon Faire | turn-in, on now", 1, true), "tooltip: the Faire's row with its icon (got " .. t .. ")")
check(t:find("|T134943:14|t Craftsman's Writ | a writ asks for it", 1, true), "tooltip: the writ's row with its icon")
check(t:find("Darkmoon Faire", 1, true) < t:find("Craftsman's Writ", 1, true), "in the order added")
check(not Tip(14047, "Runecloth"):find("Writ"), "no row for an item without a flag")
check(tone["turn-in, on now"][1] == 1 and tone["turn-in, on now"][2] == 0.55, "the Faire on: its row orange")
check(tone["a writ asks for it"][1] < 1, "a writ's row stays grey: never on or off")
SERVER = time({ year = 2026, month = 12, day = 20, hour = 12 })
t = Tip(11590, "Mechanical Repair Kit")
check(t:find("turn-in, Mon 4 Jan", 1, true) and tone["turn-in, Mon 4 Jan"][1] < 1, "the Faire gone: grey, and when it's next")
SERVER = time({ year = 2026, month = 12, day = 10, hour = 12 })

-- the page: under the name, each flag's line with its icon
MW.Charts.Show(11590, nil, "week")
local l1 = _G.MarketwrightCharts.line1
check(l1:GetText() == "|T134481:14|t Darkmoon Faire turn-in. On till Sun 13 Dec. · |T134943:14|t Writs ask for it.",
  "the page: both, icons first (got " .. tostring(l1:GetText()) .. ")")
MW.Charts.Show(14047, nil, "week")
check(not l1:IsShown(), "no line for Runecloth")

-- the market window: a list for each flag
local TODAY = 20797
local FORGE = {}
local function Forge(id, usual, sold, listed, py, ly, pt, lt)
  FORGE[id] = { sold = sold, hrs = 20, usual = usual, udays = 2, typ = pt, low = pt, listed = listed,
                d = (TODAY - 1) .. ":" .. py .. ":" .. ly .. "," .. TODAY .. ":" .. pt .. ":" .. lt }
end
Forge(3835, 20000, 0.5, 4, 20000, 4, 18000, 4)           -- 1g a day, and gear: not a good
Forge(4363, 3000, 60, 200, 2500, 300, 4000, 200)         -- 1.8g a day: under the 40g floor
Forge(13463, 9000, 200, 500, 9000, 400, 8000, 500)      -- 18g a day
Forge(4392, 40000, 120, 80, 40000, 90, 42000, 80)        -- 48g a day: a good too
Forge(999001, 200000, 3, 10, 200000, 10, 210000, 10)     -- a bag: gear, not a good
Forge(14047, 2000, 5000, 300, 2000, 400, 2000, 400)      -- 100g a day, no flag
MW.ForgeItems = function() return FORGE end
MW.Brain = { at = SERVER - 3600, scans = 100, days = 2 }
local d = X.Compute()
local function ids(list) local t = {} for _, g in ipairs(list or {}) do t[#t + 1] = g.id end table.sort(t) return table.concat(t, ",") end
check(ids(d.flagged.faire) == "3835,4363,13463", "the Faire's list: the bracers and the modulator too, whatever they trade (got " .. ids(d.flagged.faire) .. ")")
check(ids(d.flagged.writ) == "4392,999001", "the writs' list (got " .. ids(d.flagged.writ) .. ")")
check(ids(d.goods) == "4392,13463,14047", "goods unchanged: the 40g floor and no gear (got " .. ids(d.goods) .. ")")
check(d.byId[3835] and d.byId[3835].id == 3835, "a flagged item opens its card")
check(not d.byId[4375], "an item the Forge has no figures for: not listed")

local function rowsOf(tbl, key) local r = {} for _, row in ipairs(tbl.rows) do if row:IsShown() then r[#r + 1] = row.cells[key].a.text end end return table.concat(r, ",") end
local function clean(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function chip(chips, text) for _, b in ipairs(chips.list) do if b.text.text == text then return b end end end
SlashCmdList.MARKETWRIGHT("market")
local sp = X.Frame().panels.sectors
check(chip(sp.flagChips, "Darkmoon Faire") and chip(sp.flagChips, "Craftsman's Writ"), "a chip for each flag")
chip(sp.flagChips, "Darkmoon Faire"):Click()
check(sp.head.title.text == "Darkmoon Faire" and chip(sp.flagChips, "Darkmoon Faire").on, "the Faire's list, its chip on")
check(clean(rowsOf(sp.goods, "name")) == "Dreamfoil  Herb,Copper Modulator  Parts,Green Iron Bracers  Armor",
  "most gold a day first, each with its kind (got " .. clean(rowsOf(sp.goods, "name")) .. ")")
check(sp.head.say.text:find("^On till Sun 13 Dec%."), "its line: on till Sunday (got " .. tostring(sp.head.say.text) .. ")")
sp.goods.rows[3].scripts.OnClick(sp.goods.rows[3])
check(X.st.sectors.item == 3835 and sp.card:IsShown(), "the bracers' card opens")
chip(sp.flagChips, "Craftsman's Writ"):Click()
check(clean(rowsOf(sp.goods, "name")) == "Advanced Target Dummy  Devices,Runecloth Bag  Container", "the writs' list (got " .. clean(rowsOf(sp.goods, "name")) .. ")")
check(not chip(sp.flagChips, "Darkmoon Faire").on, "one list at a time")
chip(sp.chips, "Short supply"):Click()
check(not chip(sp.flagChips, "Craftsman's Writ").on and sp.head.title.text == "Short supply", "an ask chip takes over")
chip(sp.chips, "Short supply"):Click()
chip(sp.flagChips, "Craftsman's Writ"):Click()
chip(sp.flagChips, "Craftsman's Writ"):Click()
check(not chip(sp.flagChips, "Craftsman's Writ").on and X.st.sectors.q == nil, "again: off, back to the sector")

if fails > 0 then error(fails .. " check(s) failed") end
print("Flags: OK")
