-- The market window (MW.Index), fixes from the 11 Dec 2026 review:
--   a flagged item's card says "-" for a sales or supply figure that isn't known, not 0
--   an item this copy's newest full scan didn't have (sold out) has 0 listed, and its card says so
--   "what it's used in" leaves out a craft whose name the game hasn't loaded: never "item 777777"
--   a guildmate's copy, which never gets day-by-day figures, isn't told to /reload for them
--   Movers' Gold vol under 1g reads in silver and copper, not "+0g"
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
                     "Faire.lua", "Writs.lua", "Holidays.lua", "Repair.lua", "Charts.lua", "Index.lua", "FlipsPanel.lua",
                     "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local X = MW.Index

local KIND = {}
local function Item(id, name, class, itemType, subType, equip, stack)
  ITEMS[id] = { name = name, icon = 1, stack = stack or 20, sell = 1 }
  KIND[id] = { class, itemType, subType, equip or "" }
end
C_Item.GetItemInfoInstant = function(id)
  local k = KIND[id]
  if not k then return nil end
  return id, k[2], k[3], k[4], 1, k[1], 0
end
Item(3835, "Green Iron Bracers", 4, "Armor", "Mail", "INVTYPE_WRIST", 1)     -- the Faire takes it
Item(13463, "Dreamfoil", 7, "Trade Goods", "Herb")                            -- the Faire sells it
Item(14047, "Runecloth", 7, "Trade Goods", "Cloth")
Item(13444, "Major Mana Potion", 0, "Consumable", "Potion")
Item(2589, "Linen Cloth", 7, "Trade Goods", "Cloth")

local TODAY = 20797
SERVER = TODAY * 86400 + 12 * 3600
local FORGE = {}
local function Forge(id, usual, sold, listed, py, ly, pt, lt)
  FORGE[id] = { sold = sold, hrs = 20, usual = usual, udays = 2, typ = pt, low = pt, listed = listed,
                d = (TODAY - 1) .. ":" .. py .. ":" .. ly .. "," .. TODAY .. ":" .. pt .. ":" .. lt }
end
Forge(13463, 9000, 200, 500, 9000, 400, 8000, 500)
Forge(14047, 2000, 5000, 300, 2000, 400, 2000, 400)
Forge(13444, 30000, 200, 38, 30000, 60, 33000, 40)
Forge(2589, 4000, 100, 50, 4000, 50, 4040, 50)        -- on the 40g floor, up 1%: 40s a day moved
-- the bracers: seen yesterday only, and watched under MW.FORGE_HRS: no sales figure, and today's supply not known
FORGE[3835] = { sold = 0.5, hrs = 1, usual = 20000, udays = 2, typ = 18000, low = 18000, listed = 4, d = (TODAY - 1) .. ":20000:4" }
local realForgeItems = MW.ForgeItems
MW.ForgeItems = function() return FORGE end
local function Brain() MW.Brain = { at = SERVER - 3600, scans = 100, days = 2 } end
Brain()

local function clean(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function chip(chips, text) for _, b in ipairs(chips.list) do if b.text.text == text then return b end end end
local function seen() local t = {} for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then t[fs.text] = fs end end return t end
local function numbered()
  for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text:find("[Ii]tem %d") then return fs.text end end
  return nil
end
local function rowOf(tbl, id) for _, r in ipairs(tbl.rows) do if r:IsShown() and r.entry and r.entry.id == id then return r end end end

---------------------------------------------------------------------------------------------------------------------
-- 1. a flagged item with no sales figure and no supply today: "-", as its row says, never 0
check(MW.ForgeSold(3835) == nil, "the fixture: the bracers have no sales figure yet")
X.Show("sectors")
local wf = X.Frame()
local sp = wf.panels.sectors
chip(sp.flagChips, "Darkmoon Faire"):Click()
local row = rowOf(sp.goods, 3835)
check(row ~= nil, "the bracers are on the Faire's list")
if row then
  check(row.cells.sold.a.text == "-" and clean(row.cells.cover.a.text) == "- · -", "their row: not known (got " .. tostring(row.cells.sold.a.text) .. " | " .. clean(row.cells.cover.a.text) .. ")")
  row.scripts.OnClick(row)
  local s = sp.card.stats
  check(sp.card:IsShown() and clean(sp.card.name.text):find("^Green Iron Bracers"), "their card")
  check(clean(s[2].value.text) == "-", "sold a day not known: - (got " .. clean(s[2].value.text) .. ")")
  check(s[2].sub.text == "no sales figure yet", "and no gold of it (got " .. tostring(s[2].sub.text) .. ")")
  check(clean(s[3].value.text) == "- · -", "listed not known: - (got " .. clean(s[3].value.text) .. ")")
end
-- a good's card is as it was
row = rowOf(sp.goods, 13463)
if row then
  row.scripts.OnClick(row)
  local s = sp.card.stats
  check(clean(s[3].value.text):find("^500 · "), "Dreamfoil's card: 500 listed (got " .. clean(s[3].value.text) .. ")")
  check(clean(s[2].value.text) == "200" and s[2].sub.text == "180g of it", "Dreamfoil: 200 a day, 180g of it (got " .. clean(s[2].value.text) .. " | " .. tostring(s[2].sub.text) .. ")")
end

---------------------------------------------------------------------------------------------------------------------
-- 2. sold out in this copy's newest full scan: 0 listed from that scan, the price the last one known
local forgeScan = TODAY * 86400 + 3600
local realScans, realScanned = MW.ForgeScans, MW.Scanned
MW.ForgeScans = function(id) if id == 14047 then return { { forgeScan, 2000 } } end end
local SCAN
MW.Scanned = function(id) if id == 14047 and SCAN then return SCAN[1], SCAN[2], SCAN[3], SCAN[4], SCAN[5] end end
local function Rune() Brain() local d = X.Compute() return d.byId[14047], d end
SCAN = nil
local g = Rune()
check(g.listed == 300 and not g.gone, "no scan here: the Forge's 300")
SCAN = { nil, 0, nil, forgeScan + 3600 }
g = Rune()
check(g.listed == 0 and g.lt == 0 and g.cover == 0 and g.now == 2000, "a newer full scan without it: 0 listed, the last price (got " .. tostring(g.listed) .. ", " .. tostring(g.cover) .. ", " .. tostring(g.now) .. ")")
check(g.gone and g.gone.t == forgeScan + 3600 and not g.searched, "and it's marked as that scan's")
check(X.PathText(g.path, g.searched, g.gone) == "This PC's scan " .. MW.Ago(forgeScan + 3600) .. " had none listed.", "the card's line (got " .. tostring(X.PathText(g.path, g.searched, g.gone)) .. ")")
X.st.sectors.q, X.st.sectors.sector, X.st.sectors.item = nil, g.sec, 14047
X.Show("sectors")
check(clean(sp.card.path.text) == "This PC's scan " .. MW.Ago(forgeScan + 3600) .. " had none listed.", "on the card (got " .. clean(sp.card.path.text) .. ")")
check(clean(sp.card.stats[3].value.text) == "0 · <1h", "the card: 0 listed (got " .. clean(sp.card.stats[3].value.text) .. ")")
chip(sp.chips, "Short supply"):Click()
check(rowOf(sp.goods, 14047) ~= nil, "it's under Short supply")
chip(sp.chips, "Short supply"):Click()
SCAN = { nil, 0, nil, forgeScan + 3600, "Mate-Realm" }
g = Rune()
check(X.PathText(g.path, g.searched, g.gone):find("^Mate's scan "), "a guildmate's scan: named (got " .. tostring(X.PathText(g.path, g.searched, g.gone)) .. ")")
SCAN = { nil, 0, nil, forgeScan }
g = Rune()
check(g.listed == 300 and not g.gone, "a scan no newer than the Forge's: the Forge's 300 (got " .. tostring(g.listed) .. ")")
-- a scan from another day isn't today's supply, even when it's newer than the Forge's last scan of the item
MW.ForgeScans = function(id) if id == 14047 then return { { forgeScan - 3 * 86400, 2000 } } end end
SCAN = { nil, 0, nil, forgeScan - 2 * 86400 }
g = Rune()
check(g.listed == 300 and not g.gone, "a scan from two days ago: the Forge's (got " .. tostring(g.listed) .. ")")
MW.ForgeScans = function(id) if id == 14047 then return { { forgeScan, 2000 } } end end
-- a search of yours after that scan found some: not sold out
local realSearched = MW.Searched
SCAN = { nil, 0, nil, forgeScan + 3600 }
MW.Searched = function(id) if id == 14047 then return { b = 2100, q = 12, v = 2100, t = forgeScan + 7200 } end end
g = Rune()
check(g.listed == 300 and not g.gone and g.now == 2100, "a search after the scan found some: not gone (got " .. tostring(g.listed) .. ")")
MW.Searched = realSearched
-- the Forge's scans of the item not known: nothing to say the scan here is newer
MW.ForgeScans = function() return nil end
g = Rune()
check(g.listed == 300 and not g.gone, "no Forge scan times: the Forge's 300")
MW.ForgeScans, MW.Scanned, SCAN = realScans, realScanned, nil

---------------------------------------------------------------------------------------------------------------------
-- 3. what it's used in: a craft the game hasn't named is left out until it has
local RECIPES = { { spell = 1, item = 777777, makes = 1, reagents = { 13463, 2 } } }
Craftwright = { Book = { Known = { Skills = function() return { "Alchemy" } end, Recipes = function() return RECIPES end } } }
local function DreamCard()
  Brain()
  X.st.sectors.q, X.st.sectors.sector, X.st.sectors.item = nil, "Herb", 13463
  X.Show("sectors")
  return sp.card
end
local cd = DreamCard()
check(cd:IsShown() and clean(cd.name.text):find("^Dreamfoil"), "Dreamfoil's card")
check(not numbered(), "no item number on screen (got " .. tostring(numbered()) .. ")")
check(not cd.usedHead:IsShown() and not cd.used:IsShown(), "its only craft unnamed: no list")
check(X.waiting[777777], "and the name is waited for")
RECIPES[2] = { spell = 2, item = 13444, makes = 1, reagents = { 13463, 1 } }
cd = DreamCard()
check(not numbered(), "one named, one not: still no item number (got " .. tostring(numbered()) .. ")")
check(cd.usedHead:IsShown() and cd.usedCount.text == "1 craft", "the named one listed and counted (got " .. tostring(cd.usedCount.text) .. ")")
check(cd.usedSay.text == "1 of the 1 is up with supply falling: Major Mana Potion", "the line counts the named ones (got " .. tostring(cd.usedSay.text) .. ")")
Item(777777, "Dreamy Draught", 0, "Consumable", "Potion")
cd = DreamCard()
check(clean(cd.used.rows[1].cells.name.a.text) == "Dreamy Draught  Alchemy" or clean(cd.used.rows[2].cells.name.a.text) == "Dreamy Draught  Alchemy", "its name comes: listed")
check(cd.usedCount.text == "2 crafts", "and counted (got " .. tostring(cd.usedCount.text) .. ")")
Craftwright = nil

---------------------------------------------------------------------------------------------------------------------
-- 4. Movers: a move under 1g a day in silver and copper
Brain()
X.Show("movers")
local mp = wf.panels.movers
chip(mp.sides, "Top gainers"):Click()
row = rowOf(mp.list, 2589)
check(row ~= nil, "Linen Cloth is a gainer")
if row then check(clean(row.cells.moved.a.text) == "+40s", "40c up times 100 a day: +40s (got " .. clean(row.cells.moved.a.text) .. ")") end
row = rowOf(mp.list, 13444)
if row then check(clean(row.cells.moved.a.text) == "+60g", "1g and over: whole gold as before (got " .. clean(row.cells.moved.a.text) .. ")") end
check(row ~= nil, "Major Mana Potion is a gainer")
for _, fs in ipairs(FONTSTRINGS) do
  if fs:IsVisible() and fs.text then check(not clean(fs.text):find("^[+-]0g$"), "no +0g on screen") end
end

---------------------------------------------------------------------------------------------------------------------
-- 5. no day-by-day figures: the Forge PC waits for them, a guildmate's copy is told it hasn't got them
local key = MW.MarketKey()
MW.ForgeItems = realForgeItems
MarketwrightDB.forge = { [key] = { at = SERVER - 600, items = { [14047] = { sold = 5000, hrs = 20, usual = 2000, udays = 2 } } } }
MW.Brain = nil
local d, why = X.Compute()
check(d == nil and why == "guild", "the guild's copy of the figures: no day by day, and why (got " .. tostring(why) .. ")")
X.Show("sectors")
local on = seen()
check(on["The market window works on the Forge PC only."] and on["This copy gets the Forge's sales figures, not its day-by-day prices."],
  "a guildmate's copy: says what it has")
for text in pairs(on) do check(not text:find("/reload", 1, true), "and nothing about /reload (got " .. text .. ")") end
-- a brain with nothing for this auction house: still the guild's copy
MW.Brain = { at = SERVER - 3600, scans = 100, days = 2, markets = { ["Elsewhere"] = { [1] = { sold = 1 } } } }
d, why = X.Compute()
check(why == "guild", "a brain without this auction house: the guild's copy (got " .. tostring(why) .. ")")
-- the Forge's own answer without day-by-day figures yet: wait and /reload
MW.Brain = { at = SERVER - 3600, scans = 100, days = 2, markets = { [key] = { [14047] = { sold = 5000, hrs = 20, usual = 2000, udays = 2 } } } }
d, why = X.Compute()
check(d == nil and why == "days", "the Forge's own figures without them: days (got " .. tostring(why) .. ")")
X.Show("sectors")
on = seen()
check(on["The Forge hasn't sent its day-by-day figures yet."] and on["They come with its next answer: /reload once it has sent one."], "the Forge PC: as before")
MarketwrightDB.forge = nil
MW.Brain = nil
d, why = X.Compute()
check(d == nil and why == "forge", "no figures at all: forge")

if fails > 0 then error(fails .. " check(s) failed") end
print("Fix mw-index window: OK")
