-- The market window (MW.Index, /mw market): Sectors, Chains and Movers, read like a stock market from the Forge's
-- figures only (sales a day, usual price, how many are listed now, each day's price and listed). Signals from price
-- and supply against yesterday's; spreads from Craftwright's recipes; question chips, sorting and drilling in.
dofile(TEST_ROOT .. "/stubs.lua")
-- which buttons a frame takes clicks from (RegisterForClicks), kept to check
do
  local cf = CreateFrame
  CreateFrame = function(...)
    local f = cf(...)
    if type(f) == "table" then rawset(f, "RegisterForClicks", function(self, ...) self.clicks = { ... } end) end
    return f
  end
end
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end

for _, f in ipairs({ "Marketwright.lua", "Restore.lua", "Errors.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua",
                     "Record.lua", "Demand.lua", "Flips.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Repair.lua",
                     "Charts.lua", "Index.lua", "FlipsPanel.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local X = MW.Index

-- the game's item types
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
Item(13444, "Major Mana Potion", 0, "Consumable", "Potion")
Item(13446, "Major Healing Potion", 0, "Consumable", "Potion")
Item(12359, "Thorium Bar", 7, "Trade Goods", "Metal & Stone")
Item(12360, "Arcanite Bar", 7, "Trade Goods", "Metal & Stone")
Item(12363, "Arcane Crystal", 7, "Trade Goods", "Metal & Stone")
Item(12808, "Essence of Undeath", 7, "Trade Goods", "Elemental")
Item(14047, "Runecloth", 7, "Trade Goods", "Cloth")
Item(2589, "Linen Cloth", 7, "Trade Goods", "Cloth")          -- 1g a day: under the floor
Item(8831, "Purple Lotus", 7, "Trade Goods", "Herb")
Item(12784, "Arcanite Reaper", 2, "Weapon", "Two-Handed Axes", "INVTYPE_2HWEAPON", 1)   -- gear: not a good
Item(8925, "Crystal Vial", 7, "Trade Goods", "Other")
Item(14048, "Bolt of Runecloth", 7, "Trade Goods", "Cloth")

local TODAY = 20794
-- the Forge's figures: usual, sold a day, listed at the last scan, yesterday's middle price and listed, today's last price
-- (and today's middle listed, which only says today has a figure: the window reads the last scan)
local FORGE = {}
local function Forge(id, usual, sold, listed, py, ly, pt, lt)
  FORGE[id] = { sold = sold, hrs = 20, usual = usual, udays = 2, typ = pt, low = pt, listed = listed,
                d = (TODAY - 1) .. ":" .. py .. ":" .. ly .. "," .. TODAY .. ":" .. pt .. ":" .. lt }
end
Forge(13444, 30000, 200, 38, 30000, 60, 33000, 40)      -- +10%, supply 60 to 38: confirmed
Forge(13446, 20000, 100, 100, 20000, 100, 22000, 100)   -- +10%, supply flat: diverging
Forge(12359, 10000, 300, 210, 10000, 200, 9000, 200)    -- -10%, supply flat: markdown
Forge(12808, 30000, 50, 320, 30000, 200, 25000, 300)    -- -17%, supply +60%: oversupplied, 6 days of it
Forge(14047, 2000, 5000, 300, 2000, 400, 2000, 400)     -- flat; 300 listed against 5,000 a day: short supply
Forge(2589, 100, 100, 900, 100, 900, 100, 900)
Forge(8831, 5000, 100, 50, 5000, 80, 6000, 50)          -- +20%, supply -37%: confirmed
Forge(12360, 1500000, 30, 30, 1500000, 30, 1400000, 30) -- -7%: markdown
Forge(12363, 800000, 25, 20, 800000, 20, 800000, 20)
Forge(12784, 1000000, 10, 5, 1000000, 5, 1000000, 5)
Forge(14048, 12000, 100, 40, 12000, 40, 12000, 40)    -- flat: a second profession's chain, moving nothing else
local FORGE_ON = true
MW.ForgeItems = function() return FORGE_ON and FORGE or nil end
MW.Brain = { at = SERVER - 3600, scans = 100, days = 2 }

-- Craftwright's book: two potions from Purple Lotus and a vial, a transmute on a cooldown, one whose ore isn't priced,
-- and Tailoring's bolt from 4 Runecloth
Craftwright = {
  Book = {
    Known = {
      Skills = function() return { "Alchemy", "Mining", "Tailoring" } end,
      Recipes = function(skill)
        if skill == "Mining" then return { { spell = 16153, item = 12359, makes = 1, reagents = { 10620, 1 } } } end
        if skill == "Tailoring" then return { { spell = 18401, item = 14048, makes = 1, reagents = { 14047, 4 } } } end
        return {
          { spell = 17580, item = 13444, makes = 1, reagents = { 8831, 2, 8925, 1 } },
          { spell = 17556, item = 13446, makes = 1, reagents = { 8831, 4, 8925, 1 } },
          { spell = 17187, item = 12360, makes = 1, reagents = { 12359, 1, 12363, 1 } },
        }
      end,
    },
    Cooldowns = { c310 = { skill = "Alchemy", spells = { [17187] = 169200 } } },
  },
  Vendor = function(id) if id == 8925 then return 500 end end,
}

-- the day-by-day field reads as the Forge writes it
FORGE[2589].d = "20793:100:900,20794::40"
local days, listed = MW.ForgeDays(2589)
check(days and #days == 2 and days[2][1] == 20794 and days[2][2] == nil and days[2][3] == 40 and listed == 900, "ForgeDays: a missing price left empty")
FORGE[2589].d = "20793:100:900,20794:100:900"
MW.Brain = { at = SERVER - 3600, scans = 100, days = 2 }   -- a new brain: read again

local d = X.Compute()
check(d and d.today == TODAY, "today: the Forge's newest day")
local function near(a, b) return a and math.abs(a - b) < 1e-6 end
local ids = {}
for _, g in ipairs(d.goods) do ids[#ids + 1] = g.id end
check(#d.goods == 9 and not d.byId[2589] and not d.byId[12784], "goods: under 40g a day and gear left out (got " .. table.concat(ids, ",") .. ")")
local g = d.byId[13444]
check(near(g.p, 10) and near(g.lp, 100 * (38 / 60 - 1)) and g.lt == 38 and g.why == "Confirmed" and near(g.cover, 38 / 200) and near(g.moved, 600000) and near(g.gold, 6000000),
  "Major Mana: +10%, supply 60 to 38, confirmed")
check(d.byId[13446].why == "Diverging" and d.byId[12359].why == "Markdown" and d.byId[12808].why == "Oversupplied"
  and d.byId[14047].why == nil and d.byId[8831].why == "Confirmed", "each signal")
check(d.sectors[1].name == "Metal & Stone" and near(d.sectors[1].w, 3000000 + 45000000 + 20000000), "sectors: the most gold first")
local pot
for _, s in ipairs(d.sectors) do if s.name == "Potion" then pot = s end end
check(pot and near(pot.chg, 10) and pot.adv == 2 and pot.dec == 0 and near(pot.cover, (6000000 * 0.19 + 2000000 * 1) / 8000000), "potions: +10%, 2 up")
local cs = {}
for _, ch in ipairs(d.chains) do cs[ch.id] = ch end
check(#d.chains == 4 and not cs[12359], "chains: the bar from unpriced ore left out")
check(cs[13444] and cs[13444].cin == 12500 and cs[13444].gap == 20500 and cs[13444].gy == 19500 and cs[13444].change == 1000
  and cs[13444].aday == 4100000, "Major Mana: 2 lotus and a vendor vial in, the spread and yesterday's")
-- by profession: Alchemy's mana potion makes 4,100,000 a day (the healing potion loses, the transmute is a cooldown);
-- yesterday the same two made 3,900,000. Tailoring's bolt: 4,000 a bolt, 100 a day, flat.
local pa, pt = d.profs[1], d.profs[2]
check(#d.profs == 2 and pa.name == "Alchemy" and pt.name == "Tailoring", "professions: the most gold a day first, Mining's unpriced bar none")
check(pa.n == 2 and pa.pos == 1 and near(pa.w, 4100000) and near(pa.chg, 100 * (4100000 / 3900000 - 1)) and pa.wid == 1 and pa.nar == 0
  and pa.best.id == 13444, "Alchemy: 2 chains (no cooldown), 1 positive, 410g a day, +5.1%, 1 widening, its best")
check(pt.n == 1 and near(pt.w, 400000) and near(pt.chg, 0) and pt.wid == 0 and pt.nar == 0 and pt.best.id == 14048, "Tailoring: flat")
local none = X.Professions({ { id = 1, skill = "Cooking", gap = -5, gy = nil, change = nil, aday = -500, sold = 100, made = 1 } })
check(#none == 1 and none[1].w == 0 and none[1].chg == nil and none[1].best == nil and none[1].pos == 0, "a profession losing on everything: none best, no change")
check(X.Verdict(cs[13444]) == "Short supply" and X.Verdict(cs[13446]) == "Negative spread" and X.Verdict(cs[12360]) == "Every 47h", "verdicts")

-- the window
SlashCmdList.MARKETWRIGHT("market")
check(X.Shown(), "/mw market opens it")
local wf = X.Frame()
check(#wf.points >= 1, "it has a place on screen")

-- its size: a corner grip scales the whole window, its top left staying put, kept for next time. The owner, 7 Dec
-- 2026: "i want to be able to increase MW Market window size"
do
  local g = wf.grip
  check(g and g:IsShown(), "a size grip in its corner")
  local W = wf:GetWidth()
  -- the game's answers for where things are: the window at 100, 700 (its own units), the UI at scale 1
  wf.GetScale = function(self) return self.scale or 1 end
  wf.GetLeft = function(self) return 100 / (self.scale or 1) end
  wf.GetTop = function(self) return 700 / (self.scale or 1) end
  UIParent.GetEffectiveScale = function() return 1 end
  local cx = 100 + W - 5          -- the mouse on the grip, 5 in from the right edge
  GetCursorPosition = function() return cx, 300 end
  g.scripts.OnMouseDown(g)
  cx = 100 + 1.5 * W - 5          -- dragged out: the window half as big again
  g.scripts.OnUpdate(g, 0.02)
  check(math.abs((wf.scale or 1) - 1.5) < 0.001, "dragged out: half as big again (got " .. tostring(wf.scale) .. ")")
  local p = wf.points[1]
  check(p and p[1] == "TOPLEFT" and math.abs(p[4] * 1.5 - 100) < 0.01 and math.abs(p[5] * 1.5 - 700) < 0.01,
    "its top left where it was (got " .. tostring(p and p[4]) .. ", " .. tostring(p and p[5]) .. ")")
  check(MarketwrightDB.scales and MarketwrightDB.scales.market == wf.scale, "kept for next time")
  g.scripts.OnMouseUp(g)
  check(not g.scripts.OnUpdate, "let go: it stops following the mouse")
  -- no bigger than SCALE_MAX, no smaller than SCALE_MIN
  g.scripts.OnMouseDown(g)
  cx = 100 + 10 * W
  g.scripts.OnUpdate(g, 0.02)
  check(wf.scale == MW.Kit.SCALE_MAX, "at most " .. MW.Kit.SCALE_MAX .. " (got " .. tostring(wf.scale) .. ")")
  cx = 100
  g.scripts.OnUpdate(g, 0.02)
  check(wf.scale == MW.Kit.SCALE_MIN, "at least " .. MW.Kit.SCALE_MIN .. " (got " .. tostring(wf.scale) .. ")")
  g.scripts.OnMouseUp(g)
  -- double-click: back to its usual size, and nothing kept
  g.scripts.OnDoubleClick(g)
  check(wf.scale == 1 and MarketwrightDB.scales.market == nil, "double-click: its usual size again")
  -- a size kept from before is used when the window is made
  MarketwrightDB.scales.market = 1.25
  local f2 = MW.Kit.Window("MarketwrightTestScale", 200, 100, "T")
  MW.Kit.ScaleGrip(f2, "market")
  check(f2.scale == 1.25, "a kept size: used when it's made (got " .. tostring(f2.scale) .. ")")
  MarketwrightDB.scales.market = 99
  local f3 = MW.Kit.Window("MarketwrightTestScale2", 200, 100, "T")
  MW.Kit.ScaleGrip(f3, "market")
  check(f3.scale == MW.Kit.SCALE_MAX, "a kept size out of range: held to the most")
  MarketwrightDB.scales.market = nil
  wf.GetLeft, wf.GetTop, wf.GetScale = nil, nil, nil
  wf.scale = 1
end
local function seen() local t = {} for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then t[fs.text] = fs end end return t end
local function rowsOf(tbl, key) local t = {} for _, r in ipairs(tbl.rows) do if r:IsShown() then t[#t + 1] = r.cells[key].a.text end end return table.concat(t, ",") end
local function clean(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function nothingCut()
  local cut = {}
  for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text:find("%.%.%.$") then cut[#cut + 1] = fs.text end end
  return #cut == 0, table.concat(cut, " / ")
end
local sp = wf.panels.sectors
check(sp:IsVisible() and not wf.panels.chains:IsVisible(), "Sectors first")
check(rowsOf(sp.secs, "name") == "Metal & Stone,Cloth,Potion,Elemental,Herb", "sectors listed (got " .. rowsOf(sp.secs, "name") .. ")")
check(rowsOf(sp.goods, "name") == "Arcanite Bar,Arcane Crystal,Thorium Bar", "the top sector's goods, most gold first (got " .. rowsOf(sp.goods, "name") .. ")")
local ok, cut = nothingCut()
check(ok, "nothing cut short on Sectors (got " .. cut .. ")")
-- a sector: click it
local potRow
for _, r in ipairs(sp.secs.rows) do if r.entry and r.entry.s and r.entry.s.name == "Potion" then potRow = r end end
potRow.scripts.OnClick(potRow)
check(rowsOf(sp.goods, "name") == "Major Mana Potion,Major Healing Potion" and sp.head.title.text == "Potion", "Potion's goods")
check(potRow.on:IsShown(), "the sector marked")
-- ask: confirmed rallies, across every sector, most gold moved first
local function chip(chips, text) for _, b in ipairs(chips.list) do if b.text.text == text then return b end end end
chip(sp.chips, "Confirmed rallies"):Click()
check(clean(rowsOf(sp.goods, "name")) == "Major Mana Potion  Potion,Purple Lotus  Herb", "confirmed rallies (got " .. clean(rowsOf(sp.goods, "name")) .. ")")
check(sp.head.title.text == "Confirmed rallies" and chip(sp.chips, "Confirmed rallies").on, "the chip on")
chip(sp.chips, "Short supply"):Click()
check(clean(rowsOf(sp.goods, "name")) == "Runecloth  Cloth", "short supply: under 2 hours")
chip(sp.chips, "Overstocked"):Click()
check(clean(rowsOf(sp.goods, "name")) == "Essence of Undeath  Elemental", "overstocked: over a day and a half")
chip(sp.chips, "Overstocked"):Click()
check(not chip(sp.chips, "Overstocked").on and sp.head.title.text == "Potion", "again: back to the sector")
-- sorting: by change, highest first, then turned round
local chgHead
for _, h in ipairs(sp.goods.heads) do if h.col.key == "p" then chgHead = h end end
potRow.scripts.OnClick(potRow)
chip(sp.chips, "Divergences"):Click() chip(sp.chips, "Divergences"):Click()
check(X.st.sectors.sort == "gold", "a sector sorts by gold")
-- Metal & Stone by change
for _, r in ipairs(sp.secs.rows) do if r.entry and r.entry.s.name == "Metal & Stone" then r.scripts.OnClick(r) end end
chgHead:Click()
check(rowsOf(sp.goods, "name") == "Arcane Crystal,Arcanite Bar,Thorium Bar" and chgHead.mark:IsShown() and chgHead.mark.down, "by change, highest first (got " .. rowsOf(sp.goods, "name") .. ")")
chgHead:Click()
check(rowsOf(sp.goods, "name") == "Thorium Bar,Arcanite Bar,Arcane Crystal" and not chgHead.mark.down, "again: lowest first")
-- a good's card, and the spreads it's part of
chip(sp.chips, "Confirmed rallies"):Click()
sp.goods.rows[2].scripts.OnClick(sp.goods.rows[2])
check(sp.card:IsVisible() and clean(sp.card.name.text) == "Purple Lotus  Herb" and sp.card.badge.text == "Confirmed", "Purple Lotus's card")
check(clean(sp.card.stats[1].value.text) == "60s +20%" and sp.card.stats[3].sub.text == "yesterday 80", "its price and supply (got " .. clean(sp.card.stats[1].value.text) .. ")")
-- what it's used in: every craft that takes it, sortable by any heading. The owner, 7 Dec 2026: "how can we sort of
-- efficiently see output prices and such that might be pushing it up", and of the mockup: "all things should be
-- sortable right"
local cd = sp.card
local used = cd.used
local function usedNames() local t = {} for _, r in ipairs(used.rows) do if r:IsShown() then t[#t + 1] = clean(r.cells.name.a.text) end end return table.concat(t, ",") end
check(not cd.spreads[1]:IsShown() and not cd.spreadsHead:IsShown(), "Purple Lotus isn't crafted: no spread of its own")
check(used.rows[1]:GetWidth() == wf:GetWidth() - 24 - 16, "inside the card: its width, not the panel's (got " .. used.rows[1]:GetWidth() .. ")")
check(used:IsVisible() and cd.usedHead.text == "WHAT IT'S USED IN" and cd.usedCount.text == "2 crafts", "its list, and how many (got " .. tostring(cd.usedCount.text) .. ")")
check(usedNames() == "Major Mana Potion  Alchemy,Major Healing Potion  Alchemy", "the most used a day first, a tie by item (got " .. usedNames() .. ")")
local r1, r2 = used.rows[1].cells, used.rows[2].cells
check(r1.use.a.text == "2" and r2.use.a.text == "4", "how many a craft takes (got " .. r1.use.a.text .. ", " .. r2.use.a.text .. ")")
check(clean(r1.p.a.text) == "3g 30s +10%" and r1.lp.a.text == "-37%" and r1.pull.a.text == "400" and r1.why.a.text == "Confirmed",
  "the potion's price and change, listed change, used a day, signal (got " .. clean(r1.p.a.text) .. " / " .. r1.lp.a.text .. " / " .. r1.pull.a.text .. ")")
check(r2.lp.a.text == "0%" and r2.pull.a.text == "400" and r2.why.a.text == "Diverging", "the other potion (got " .. r2.lp.a.text .. ")")
check(used.rows[1].tint:IsShown() and not used.rows[2].tint:IsShown(), "up with its supply falling: tinted")
check(cd.usedSay.text == "1 of the 2 is up with supply falling: Major Mana Potion", "what's pulling on it, said (got " .. tostring(cd.usedSay.text) .. ")")
ok, cut = nothingCut()
check(ok, "nothing cut short with the card open (got " .. cut .. ")")
local function head(label) for _, h in ipairs(used.heads) do if h.col.label == label then return h end end end
for _, c in ipairs(used.cols) do check(c.sort, "every heading sorts (" .. c.label .. ")") end
head("Each"):Click()
check(usedNames():find("^Major Healing") and head("Each").mark:IsShown() and head("Each").mark.down, "by each, most first (got " .. usedNames() .. ")")
head("Each"):Click()
check(usedNames():find("^Major Mana"), "again: fewest first")
head("Craft"):Click()
check(usedNames():find("^Major Healing"), "by name, A first")
head("Listed"):Click()
check(usedNames():find("^Major Healing"), "by listed change, most first (0% over -37%)")
head("Signal"):Click()
check(usedNames():find("^Major Mana"), "by signal, Confirmed first")
head("Price"):Click()
head("Used a day"):Click()
check(X.st.used.sort == "pull" and X.st.used.dir == -1, "back to used a day, most first")
-- more than fit: scroll
X.USED_ROWS_SAVED = used.n
used.n = 1
X.Draw()
check(cd.usedCount.text == "1 of 2, scroll for more", "more than fit: says scroll (got " .. tostring(cd.usedCount.text) .. ")")
used.scripts.OnMouseWheel(used, -1)
check(usedNames() == "Major Healing Potion  Alchemy", "scrolled: the next")
used.n = X.USED_ROWS_SAVED
X.st.used.off = 0
X.Draw()
-- another good's card starts at the top of its list
X.st.used.off = 1
-- a craft in the list: its card, and from there its own spread opens its chain
used.rows[2].scripts.OnClick(used.rows[2])
check(X.st.sectors.item == 13446 and clean(cd.name.text):find("^Major Healing Potion") and X.st.used.off == 0, "a craft in the list: its card")
check(cd.spreads[1]:IsShown() and cd.spreads[1].what.text == "Crafting it yourself" and cd.spreadsHead:IsShown(), "a crafted good: its own spread")
check(not used:IsShown() and not cd.usedHead:IsShown(), "used in nothing: no list")
X.st.chains.prof = "Tailoring"   -- another profession open on Chains: the chain still opens in its own
sp.card.spreads[1]:Click()
local cp = wf.panels.chains
check(X.tab == "chains" and cp:IsVisible() and X.st.chains.picked == 13446 and cp.card:IsVisible(), "the card's spread opens its chain")
check(X.st.chains.prof == "Alchemy" and rowsOf(cp.profs, "name") == "Alchemy,Tailoring" and cp.profs.rows[1].on:IsShown()
  and cp.head.title.text == "Alchemy", "under it, its profession's chains (got " .. rowsOf(cp.profs, "name") .. ")")
check(cp.profs.rows[1].cells.gold.a.text == "410g" and cp.profs.rows[1].cells.chg.a.text == "+5.1%" and cp.profs.rows[1].cells.wn.a.text == "1 / 0"
  and cp.profs.rows[1].cells.best.a.text == "Major Mana Potion", "Alchemy's row (got " .. cp.profs.rows[1].cells.chg.a.text .. ")")
-- the two "Chg" columns, named for what they are. The owner, 7 Dec 2026: "so what is CHG in like chains, the amount of
-- gold listed? ... on its own not sure what it means"
local function headOf(tbl, label) for _, h in ipairs(tbl.heads) do if h.col.label == label then return h end end end
local function tipOf(f) TIP = {} f.scripts.OnEnter(f) return table.concat(TIP, " | ") end
local gh, vh = headOf(cp.profs, "Gold/day vs yday"), headOf(cp.list, "vs yday")
check(gh and gh.text.text == "GOLD/DAY VS YDAY" and vh and vh.text.text == "VS YDAY", "the two columns' new names, whole")
check(not headOf(cp.profs, "Chg") and not headOf(cp.list, "Chg"), "no Chg left on Chains")
check(tipOf(gh):find("against the same crafts at yesterday's", 1, true) and tipOf(gh):find("moved it most", 1, true), "the profession column says what it is (got " .. tipOf(gh) .. ")")
check(tipOf(vh):find("Spread per craft against yesterday's prices", 1, true) and tipOf(vh):find("Click to sort", 1, true), "the chain column says what it is, and still sorts")
local rt = tipOf(cp.profs.rows[1])
check(rt:find("Moved most by Major Mana Potion: +20g a day.", 1, true), "a profession's row: the craft that moved it most (got " .. rt .. ")")
-- a chain's figures say what they are: on each heading, and worked through in its tooltip. The owner, 7 Dec 2026:
-- "the tooltip does not really help in the sense that what is in out spread etc"
for _, c in ipairs(cp.list.cols) do check(c.tip, "the chain list's " .. c.label .. " heading says what it is") end
check(tipOf(headOf(cp.list, "In")):find("materials cost", 1, true) and tipOf(headOf(cp.list, "Spread")):find("Out less In", 1, true)
  and tipOf(headOf(cp.list, "Gold a day")):find("not you alone", 1, true), "In, Spread and Gold a day explained")
local ct = table.concat((function() local t = {} for _, l in ipairs(X.ChainTip(X.last.chainOf[13446])) do t[#t + 1] = type(l) == "table" and l[1] or l end return t end)(), " | ")
check(ct:find("In 2g 45s: 4 Purple Lotus at 60s, Crystal Vial at 5s from a vendor.", 1, true), "in: each material and its price (got " .. ct .. ")")
check(ct:find("Out 2g 20s: what it sells for.", 1, true) and ct:find("Spread -25s: out less in", 1, true), "out, and the spread as out less in")
check(ct:find("Yesterday -5s, so -20s vs yday.", 1, true) and ct:find("Vol 100 sell a day", 1, true) and ct:find("Gold a day -25g", 1, true),
  "yesterday, volume, gold a day (got " .. ct .. ")")
local two = X.ChainTip({ id = 13444, made = 2, oout = 66000, cin = 12500, gap = 53500, sold = 200, aday = 1, mats = {} })
check(two[3] == "Out 6g 60s: 2 made at 3g 30s each.", "two made: each one's price (got " .. tostring(two[3]) .. ")")
local rt2 = tipOf(cp.profs.rows[2])
check(rt2:find("Nothing moved since yesterday.", 1, true), "Tailoring's bolt held still: says so (got " .. rt2 .. ")")
-- the most either way: a fall bigger than a rise names the fall
do
  local P = X.Professions({
    { skill = "S", gap = 100, gy = 50, aday = 1000, sold = 10, made = 1, id = 1, change = 50 },    -- +500 a day
    { skill = "S", gap = 10, gy = 90, aday = 100, sold = 10, made = 1, id = 2, change = -80 },     -- -800 a day
  })
  check(P[1].mover and P[1].mover.id == 2 and P[1].moved == -800, "the biggest move either way (got " .. tostring(P[1].moved) .. ")")
end
check(cp.card.title.text == "Major Healing Potion" and cp.card.mats[1].cells.name.text == "4 Purple Lotus" and cp.card.mats[2].cells.why.text == "Vendor"
  and cp.card.v.text == "Negative spread", "the chain's card: what goes in")
check(cp.card.notes[1]:IsShown() and cp.card.notes[1].text:find("Purple Lotus is in a confirmed rally", 1, true), "a note: a material in a rally")
-- chains: the asks
chip(cp.chips, "Best spreads"):Click()
check(clean(rowsOf(cp.list, "out")) == "Major Mana Potion  Alchemy" and cp.list.rows[1].cells.out.b.text == "2 Purple Lotus, Crystal Vial"
  and not cp.profs.rows[1].on:IsShown(), "best spreads, across every profession (got " .. clean(rowsOf(cp.list, "out")) .. ")")
chip(cp.chips, "Cooldowns"):Click()
check(clean(rowsOf(cp.list, "out")) == "Arcanite Bar  Alchemy" and cp.list.rows[1].cells.aday.a.text == "Every 47h", "cooldowns")
chip(cp.chips, "Negative"):Click()
check(clean(rowsOf(cp.list, "out")) == "Major Healing Potion  Alchemy", "negative spreads")
local hrt = tipOf(cp.list.rows[1])
check(hrt:find("In 2g 45s: 4 Purple Lotus", 1, true) and hrt:find("Spread -25s: out less in", 1, true), "a chain's row: its sum worked through (got " .. hrt .. ")")
chip(cp.chips, "Negative"):Click()
check(rowsOf(cp.list, "out") == "Major Mana Potion,Major Healing Potion" and cp.head.title.text == "Alchemy", "again: back to the profession, most gold a day first (got " .. rowsOf(cp.list, "out") .. ")")
cp.profs.rows[2].scripts.OnClick(cp.profs.rows[2])
check(rowsOf(cp.list, "out") == "Bolt of Runecloth" and cp.head.title.text == "Tailoring" and cp.profs.rows[2].on:IsShown()
  and not cp.profs.rows[1].on:IsShown(), "Tailoring: its chains (got " .. rowsOf(cp.list, "out") .. ")")
ok, cut = nothingCut()
check(ok, "nothing cut short on Chains (got " .. cut .. ")")
-- movers
wf.tabs.movers:Click()
local mp = wf.panels.movers
check(mp:IsVisible(), "Movers")
check(rowsOf(mp.list, "name") == "Major Mana Potion,Major Healing Potion,Purple Lotus", "top gainers by gold volume (got " .. rowsOf(mp.list, "name") .. ")")
chip(mp.whys, "Confirmed"):Click()
check(rowsOf(mp.list, "name") == "Major Mana Potion,Purple Lotus" and mp.head.title.text == "Top gainers: confirmed", "confirmed only")
chip(mp.sides, "Top losers"):Click()
check(rowsOf(mp.list, "name") == "Arcanite Bar,Thorium Bar,Essence of Undeath" and chip(mp.whys, "Markdown"), "top losers, signals for a fall (got " .. rowsOf(mp.list, "name") .. ")")
check(clean(mp.list.rows[1].cells.moved.a.text) == "-300g", "Arcanite: 10g down times 30 a day")
check(mp.box:IsVisible() and mp.box.rows[1].name.text:find("^Runecloth") and mp.box.rows[1].what.text == "300 up, 5000 sell a day", "short supply box")
local opened
MW.Charts.Show = function(id) opened = id end
mp.list.rows[2].scripts.OnClick(mp.list.rows[2])
check(opened == 12359, "a mover: its page")
-- right-click an item anywhere in the window: its page. The owner, 10 Dec 2026: "i want to be able to right click mw
-- market in items and open it in the standard mw panel"
local function right(row)
  opened = nil
  local takes = false
  for _, c in ipairs(row.clicks or {}) do if c == "RightButtonUp" then takes = true end end
  if takes then row.scripts.OnClick(row, "RightButton") end
  return opened
end
check(right(mp.list.rows[1]) == mp.list.rows[1].entry.id and opened ~= nil, "a mover, right-clicked: its page")
wf.tabs.sectors:Click()
local card = X.st.sectors.item
local gRow = sp.goods.rows[1]
check(gRow:IsShown() and right(gRow) == gRow.entry.id and opened ~= nil and X.st.sectors.item == card,
  "a good, right-clicked: its page, and the card stays (got " .. tostring(opened) .. ")")
check(right(sp.secs.rows[1]) == nil, "a sector isn't an item: right-click does nothing")
local gTip = {}
for _, l in ipairs(gRow.entry.tip) do gTip[#gTip + 1] = type(l) == "table" and l[1] or l end
check(table.concat(gTip, " | "):find("Right-click for its page.", 1, true), "a good's tooltip says so")
-- on Purple Lotus's card, a craft it's used in
X.st.sectors.item = 8831
X.Draw()
check(used.rows[1]:IsShown() and right(used.rows[1]) == used.rows[1].entry.id and opened ~= nil, "a craft it's used in, right-clicked: its page")
X.st.sectors.item = card
X.Draw()
wf.tabs.chains:Click()
local cRow = cp.list.rows[1]
check(cRow:IsShown() and right(cRow) == X.last.chainOf[cRow.entry.id].id and opened ~= nil, "a chain, right-clicked: the page of what it makes")
check(right(cp.profs.rows[1]) == nil, "a profession: nothing")
wf.tabs.movers:Click()
ok, cut = nothingCut()
check(ok, "nothing cut short on Movers (got " .. cut .. ")")
local any = false
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text:find("Item %d") then any = fs.text end end
check(not any, "no item numbers on screen (got " .. tostring(any) .. ")")
-- the mouse wheel moves a long list
local many = {}
for i = 1, 14 do
  local id = 50000 + i
  Item(id, "Good " .. string.char(64 + i), 7, "Trade Goods", "Herb")
  Forge(id, 100000, 100, 50, 100000, 50, 110000, 50)
  many[#many + 1] = id
end
MW.Brain = { at = SERVER - 3600, scans = 100, days = 2 }
X.Show("movers")
chip(mp.sides, "Top gainers"):Click()
check(mp.head.count.text == "8 of 17, scroll for more", "8 of 17 (got " .. mp.head.count.text .. ")")
local first = mp.list.rows[1].cells.name.a.text
mp.list.scripts.OnMouseWheel(mp.list, -1)
check(mp.list.rows[1].cells.name.a.text ~= first and X.st.movers.off == 3, "the wheel scrolls")
-- no Forge figures: says so, and what it's read from
FORGE_ON = false
X.Show()
check(seen()["No figures from the Forge yet."] and not wf.panels.movers:IsVisible(), "no Forge figures: says so")
FORGE_ON = true
for _, e in pairs(FORGE) do e.d = nil end
MW.Brain = { at = SERVER - 3600, scans = 100, days = 2 }
X.Show()
check(seen()["The Forge hasn't sent its day-by-day figures yet."], "no day-by-day figures yet: says so")

-- today is the last scan, not the middle of today's: Vulture Gizzard on 7 Dec 2026, the Forge's own figures. Scarce at
-- 3g 50s in the morning, 756 up at 2g 19s by 3:43 pm; the middle of the day said +62% and supply halved.
FORGE = {}
Item(8396, "Vulture Gizzard", 7, "Trade Goods", "Other")
FORGE[8396] = { sold = 316.9, hrs = 40.9, usual = 23360, udays = 2, typ = 21944, low = 21944, listed = 756,
                d = "20793:21569:365,20794:35000:180" }
MW.Brain = { at = SERVER - 1800, scans = 114, days = 2 }
local dz = X.Compute()
local gz = dz and dz.byId[8396]
check(gz and gz.now == 21944 and gz.was == 21569 and near(gz.p, 100 * (21944 / 21569 - 1)) and gz.lt == 756 and gz.ly == 365
  and near(gz.lp, 100 * (756 / 365 - 1)) and gz.why == nil and near(gz.cover, 756 / 316.9),
  "Vulture Gizzard: the last scan against yesterday, flat on price and supply doubled (got " .. tostring(gz and gz.now) .. ", " .. tostring(gz and gz.why) .. ")")
-- no figure today: what's up now isn't known
FORGE[8396].d = "20792:21569:365,20793:21000:300"
FORGE[1] = { sold = 10, hrs = 40, usual = 100, typ = 100, low = 100, listed = 5, d = "20794:100:5" }   -- today, from another item
MW.Brain = { at = SERVER - 900, scans = 114, days = 2 }
dz = X.Compute()
gz = dz and dz.Good(8396)
check(gz and gz.listed == nil and gz.lt == nil and gz.now == 21944 and gz.was == 21000, "no figure today: no supply, the last price")

-- the day's path from the Forge's scans (X.Path): its range, how long the price held, and a last scan that stands alone
local D0 = TODAY * 86400
local function P(...) local t = {} for i, v in ipairs({ ... }) do t[i] = v end return t end
-- Vulture Gizzard's day: 3g 50s all morning, then 2g 19s at the last scan alone
local giz = { P(D0 - 30000, 21569), P(D0 + 30000, 35000), P(D0 + 32000, 35000), P(D0 + 36000, 34800), P(D0 + 40000, 35000),
              P(D0 + 44000, 35500), P(D0 + 56580, 21944) }
local h = X.Path(giz, TODAY)
check(h and h.n == 6 and h.lo == 21944 and h.hi == 35500 and h.thi == D0 + 44000 and h.last == 21944 and h.lone and h.before == 35500
  and h.held == 1, "the Gizzard's day: 6 scans, 2g 19s to 3g 55s, the last one alone")
check(X.PathText(h) == "One scan's reading: the scan before said 3g 55s.", "and the card says so (got " .. tostring(X.PathText(h)) .. ")")
-- a second scan at the new price: it held, so it's not one scan's reading
giz[#giz + 1] = P(D0 + 60000, 22100)
h = X.Path(giz, TODAY)
check(h and not h.lone and h.held == 2 and h.since == D0 + 56580 and h.n == 7, "a second scan agrees: not alone, held 2 scans")
check(X.PathText(h) == "Today 2g 19s to 3g 55s over 7 scans. The last 2 at this price.", "its line (got " .. tostring(X.PathText(h)) .. ")")
-- within 10% of the last counts as the same price; a move under 25% isn't one scan's reading
h = X.Path({ P(D0 + 100, 10000), P(D0 + 200, 10900), P(D0 + 300, 10000) }, TODAY)
check(h and h.held == 3 and not h.lone, "within 10%: the same price, held 3")
h = X.Path({ P(D0 + 100, 10000), P(D0 + 200, 10000), P(D0 + 300, 12400) }, TODAY)
check(h and h.held == 1 and not h.lone and X.PathText(h) == "Today 1g to 1g 24s over 3 scans. The last scan moved it.", "24% up: moved, not alone (got " .. tostring(X.PathText(h)) .. ")")
h = X.Path({ P(D0 + 100, 10000), P(D0 + 200, 10000), P(D0 + 300, 12600) }, TODAY)
check(h and h.lone and h.before == 10000, "26% up, alone: one scan's reading")
h = X.Path({ P(D0 + 100, 10000), P(D0 + 200, 7400) }, TODAY)
check(h and h.lone, "26% down, alone: one scan's reading too")
-- flat all day, held since yesterday, one scan today, none today
h = X.Path({ P(D0 + 100, 5000), P(D0 + 200, 5000), P(D0 + 300, 5000) }, TODAY)
check(X.PathText(h) == "Today 50s at all 3 scans.", "flat all day")
h = X.Path({ P(D0 - 500, 5000), P(D0 + 200, 5000), P(D0 + 300, 5200) }, TODAY)
check(h.held == 3 and X.PathText(h) == "Today 50s to 52s over 2 scans. At this price since yesterday.", "held since yesterday (got " .. tostring(X.PathText(h)) .. ")")
h = X.Path({ P(D0 - 500, 5000), P(D0 + 200, 5000) }, TODAY)
check(h.n == 1 and X.PathText(h):find("^One scan today, "), "one scan today")
check(X.Path({ P(D0 - 500, 5000) }, TODAY) == nil and X.Path(nil, TODAY) == nil, "no scan today: nothing")
-- from the brain's field (MW.ForgeScans) to the card: the Gizzard again, as the Forge writes it
FORGE = {}
local t0 = D0 - 30000
local mins = {}
for i = 2, 7 do mins[#mins + 1] = math.floor((giz[i][1] - t0) / 60) .. ":" .. (giz[i][2] ~= giz[i - 1][2] and giz[i][2] or "") end
FORGE[8396] = { sold = 316.9, hrs = 40.9, usual = 23360, udays = 2, typ = 21944, low = 21944, listed = 756,
                d = "20793:21569:365,20794:35000:180", s = t0 .. ":21569," .. table.concat(mins, ",") }
local sc = MW.ForgeScans(8396)
check(sc and #sc == 7 and sc[1][1] == t0 and sc[1][2] == 21569 and sc[3][2] == 35000 and sc[7][2] == 21944
  and sc[7][1] == t0 + 60 * math.floor((D0 + 56580 - t0) / 60), "the brain's scans read back (MW.ForgeScans)")
check(sc[1][3] == nil, "no sn: no listed counts")
-- sn: how many each scan had listed, beside it, empty when the same as the one before
FORGE[8397] = { s = "6000:50,10:,20:55", sn = "300,,280" }
FORGE[8398] = { s = "6000:50,10:,20:55", sn = "300,280" }        -- one short: left off
FORGE[8399] = { s = "6000:50,10:,20:55", sn = "300,x,280" }      -- not a count: left off
FORGE[8400] = { s = "6000:50,10:,20:55", sn = ",,280" }          -- the first not said
local s7 = MW.ForgeScans(8397)
check(s7 and s7[1][3] == 300 and s7[2][3] == 300 and s7[3][3] == 280 and s7[3][2] == 55, "each scan's listed read back")
local s8, s9, s0 = MW.ForgeScans(8398), MW.ForgeScans(8399), MW.ForgeScans(8400)
check(s8 and s8[1][3] == nil and s8[3][2] == 55, "a count short: prices kept, no listed")
check(s9 and s9[1][3] == nil, "junk in it: no listed")
check(s0 and s0[1][3] == nil and s0[2][3] == nil and s0[3][3] == 280, "not said until the third")
MW.Brain = { at = SERVER - 600, scans = 114, days = 2 }
dz = X.Compute()
gz = dz and dz.byId[8396]
check(gz and gz.path and gz.path.lone and gz.path.n == 6, "the good carries its path")
X.st.sectors.sector, X.st.sectors.item = gz and gz.sec, 8396
X.Show("sectors")
check(sp.card:IsVisible() and clean(sp.card.path.text) == "One scan's reading: the scan before said 3g 55s." and sp.card.path.tc and sp.card.path.tc[1] == Marketwright.Kit.T.warn[1] and sp.card.path.tc[2] == Marketwright.Kit.T.warn[2],
  "the card says it's one scan's reading, in warning colour (got " .. clean(sp.card.path.text) .. ")")
local ok2, cut2 = nothingCut()
check(ok2, "nothing cut short with the path line (got " .. cut2 .. ")")
-- the newest price there is: this PC's search, when it's newer than the Forge's last scan (8 Dec 2026: Purple Lotus's
-- last scan said 67s 67c, the item page's search 30s 39c, and the window went on with +577%)
local lastScan = sc[7][1]
local realSearched, SEARCH = MW.Searched, nil
MW.Searched = function(id) if id == 8396 then return SEARCH end end
local function Card(at)
  MW.Brain = { at = at, scans = 114, days = 2 }
  local dd = X.Compute()
  X.st.sectors.sector, X.st.sectors.item = gz.sec, 8396
  X.Show("sectors")
  return dd.byId[8396]
end
check(math.floor((lastScan + 60) / 86400) == TODAY, "the test's search is today's")
SEARCH = { b = 34000, q = 40, v = 35000, t = lastScan + 60 }
local gs = Card(SERVER - 590)
check(gs.now == 35000 and gs.was == 21569 and math.abs(gs.p - (35000 / 21569 - 1) * 100) < 1e-6 and gs.searched, "a newer search: its price, and the change from it (got " .. tostring(gs.now) .. ", " .. tostring(gs.p) .. ")")
check(clean(sp.card.path.text) == "From this PC's search " .. MW.Ago(lastScan + 60) .. ". The Forge's last scan, " .. MW.Ago(lastScan) .. ", said 2g 19s."
  and sp.card.path.tc[1] == Marketwright.Kit.T.dim[1], "the card says where the price is from, not in warning colour (got " .. clean(sp.card.path.text) .. ")")
check(gs.listed == 756, "supply stays the Forge's scan")
SEARCH = { b = 21000, q = 40, v = 22500, t = lastScan + 60 }
Card(SERVER - 580)
check(clean(sp.card.path.text):find("The Forge's last scan agrees.", 1, true), "within 10% of the scan: agrees (got " .. clean(sp.card.path.text) .. ")")
SEARCH = { b = 34000, q = 40, v = 35000, t = lastScan - 60 }
gs = Card(SERVER - 570)
check(gs.now == 21944 and not gs.searched and clean(sp.card.path.text):find("^One scan's reading"), "a search older than the scan: the scan (got " .. tostring(gs.now) .. ")")
SEARCH = { b = 34000, q = 40, v = 35000, t = (TODAY - 1) * 86400 + 100 }
gs = Card(SERVER - 560)
check(gs.now == 21944, "yesterday's search, before today's scans: the scan")
SEARCH = { q = 0, t = lastScan + 60 }
gs = Card(SERVER - 550)
check(gs.now == 21944, "a search that found none: no price from it")
SEARCH = nil
-- and this copy's newest full scan, the same way: the Forge's figures are as old as the last /reload (8 Dec 2026: The
-- Big One was 1g 90s in a scan 6 minutes old and the window went on with the Forge's 2g 98s from an hour before; the
-- owner: "today's needs to be basically live"). Its count is today's supply too: a full scan has every listing.
local realScanned, SCAN = MW.Scanned, nil
MW.Scanned = function(id) if id == 8396 and SCAN then return SCAN[1], SCAN[2], SCAN[3], SCAN[4], SCAN[5] end end
SCAN = { 18000, 912, 19000, lastScan + 300 }
gs = Card(SERVER - 540)
check(gs.now == 19000 and gs.was == 21569 and gs.searched and gs.searched.by == "scan", "a newer full scan here: its typical price (got " .. tostring(gs.now) .. ")")
check(gs.listed == 912 and gs.lt == 912 and math.abs(gs.cover - 912 / 316.9) < 1e-6, "and its count is today's supply (got " .. tostring(gs.listed) .. ", " .. tostring(gs.lt) .. ")")
check(clean(sp.card.path.text) == "From this PC's scan " .. MW.Ago(lastScan + 300) .. ". The Forge's last scan, " .. MW.Ago(lastScan) .. ", said 2g 19s.",
  "the card says it's this PC's scan (got " .. clean(sp.card.path.text) .. ")")
SCAN = { 18000, 912, 19000, lastScan + 300, "Mate-Realm" }
Card(SERVER - 535)
check(clean(sp.card.path.text):find("^From Mate's scan "), "a guildmate's scan that came by sync: named (got " .. clean(sp.card.path.text) .. ")")
SCAN = { 18000, 912, 19000, lastScan }
gs = Card(SERVER - 530)
check(gs.now == 21944 and not gs.searched and gs.listed == 756, "a scan no newer than the Forge's last: the Forge's (got " .. tostring(gs.now) .. ")")
SCAN = { nil, 0, nil, lastScan + 300 }
gs = Card(SERVER - 525)
check(gs.now == 21944 and gs.listed == 0 and gs.gone and not gs.searched, "a newer scan that didn't have it: no price from it, and none listed: it sold out (got " .. tostring(gs.listed) .. ")")
-- the newest of the scan and the search
SCAN, SEARCH = { 18000, 912, 19000, lastScan + 300 }, { b = 34000, q = 40, v = 35000, t = lastScan + 600 }
gs = Card(SERVER - 520)
check(gs.now == 35000 and gs.searched.by == nil and gs.listed == 756, "a search newer than the scan: the search, supply the Forge's (got " .. tostring(gs.now) .. ")")
SEARCH = { b = 34000, q = 40, v = 35000, t = lastScan + 200 }
gs = Card(SERVER - 515)
check(gs.now == 19000 and gs.searched.by == "scan", "a scan newer than the search: the scan (got " .. tostring(gs.now) .. ")")
SEARCH = nil
-- yesterday is still the middle of yesterday's scans
check(gs.was == 21569, "yesterday's price: not touched")
-- the window open when a newer price comes: worked out again by itself, a moment later
SCAN = { 18000, 912, 19000, lastScan + 300 }
Card(SERVER - 510)
check(X.Refresh and X.REFRESH == 5, "X.Refresh is there, 5 seconds apart at most")
local computes, realCompute = 0, X.Compute
X.Compute = function() computes = computes + 1 return realCompute() end
SCAN = { 15000, 900, 16000, lastScan + 900 }
X.Refresh()
check(computes == 0, "not in the same breath")
Advance(1)
check(computes == 1 and X.last.byId[8396].now == 16000, "a moment later: worked out again with the newer scan (got " .. computes .. ", " .. tostring(X.last.byId[8396].now) .. ")")
X.Refresh() X.Refresh()
Advance(3)
check(computes == 1, "again within 5 seconds: waits")
Advance(3)
check(computes == 2, "and then once, for both asks (got " .. computes .. ")")
-- a full scan landing (the scan's time moves) asks for it; anything else that changes does not
local SCANAT = lastScan + 900
MW.Scanned = function(id) if id == 8396 and SCAN then return SCAN[1], SCAN[2], SCAN[3], SCAN[4], SCAN[5] end return nil, 0, nil, SCANAT end
Advance(10) MW.Changed() Advance(10)
local before = computes
MW.Changed() Advance(10)
check(computes == before, "something else changed: not worked out again (got " .. computes - before .. ")")
SCANAT = SCANAT + 900
MW.Changed() Advance(10)
check(computes == before + 1, "a new full scan: worked out again (got " .. computes - before .. ")")
-- a search of your own asks for it; one of Marketwright's own in the background does not
local realQuiet = MW.AH.UserQuiet
MW.AH.UserQuiet = function() return nil end
MW.NoteSearch(8396, { { price = 300, qty = 5 } }) Advance(10)
check(computes == before + 1, "a background search: not worked out again")
MW.AH.UserQuiet = function() return 100 end
MW.NoteSearch(8396, { { price = 300, qty = 5 } }) Advance(10)
check(computes == before + 2, "a search of yours: worked out again (got " .. computes - before .. ")")
-- closed: nothing
X.Frame():Hide()
SCANAT = SCANAT + 900
MW.Changed() X.Refresh() Advance(10)
check(computes == before + 2, "the window closed: not worked out")
-- asked for while open, closed before its moment came: not worked out either
X.Show("sectors")
local opened = computes
X.Refresh()
X.Frame():Hide()
Advance(10)
check(computes == opened, "closed before its moment: not worked out (got " .. computes - opened .. ")")
MW.AH.UserQuiet = realQuiet
X.Compute = realCompute
MarketwrightDB.markets = nil   -- the search just noted
SCAN = nil
MW.Scanned = realScanned
MW.Searched = realSearched
check(X.PathText(nil, { t = lastScan + 60 }) == "From this PC's search " .. MW.Ago(lastScan + 60) .. ".", "no scan to set beside it")
-- an older Forge sends no scans: the card says so, nothing breaks
FORGE[8396].s = nil
MW.Brain = { at = SERVER - 300, scans = 114, days = 2 }
X.Show("sectors")
check(sp.card:IsVisible() and sp.card.path.text == "The Forge hasn't sent each scan's price yet.", "an older Forge: says so, no error (got " .. tostring(sp.card.path.text) .. ")")

-- without Craftwright: no list, nothing breaks
do
  local cw = Craftwright
  Craftwright = nil
  local c2 = X.Compute()
  check(c2 and X.UsedIn(c2, 8831) == nil, "without Craftwright: no used-in list")
  Craftwright = cw
  -- a craft that makes 2 uses half as many a day for what sells; a second recipe for the same item: one row
  local recipes = cw.Book.Known.Recipes
  cw.Book.Known.Recipes = function(skill)
    if skill ~= "Alchemy" then return recipes(skill) end
    return { { spell = 17580, item = 13444, makes = 2, reagents = { 8831, 2, 8925, 1 } },
             { spell = 17581, item = 13444, makes = 2, reagents = { 8831, 3 } } }
  end
  Forge(13444, 30000, 200, 38, 30000, 60, 33000, 40)
  local c3 = X.Compute()
  local l3 = X.UsedIn(c3, 8831)
  check(#l3 == 1 and l3[1].id == 13444, "two recipes for one item: one row (got " .. #l3 .. ")")
  check(l3[1].pull == 200 and l3[1].use == 2 and l3[1].makes == 2, "makes 2: 200 sold a day uses 200 (got " .. tostring(l3[1].pull) .. ")")
  cw.Book.Known.Recipes = recipes
end

-- a material a vendor keeps that's also on the auction house: the cheaper of the two (Nightcrawlers: 36c listed, 1s at
-- a vendor). The vial: 500 at a vendor.
do
  local at = SERVER - 200
  local function vial()
    at = at + 1
    MW.Brain = { at = at, scans = 114, days = 2 }
    for _, ch in ipairs(X.Compute().chains) do
      if ch.id == 13444 then for _, m in ipairs(ch.mats) do if m.id == 8925 then return m, ch end end end
    end
  end
  Forge(8831, 5000, 100, 50, 5000, 80, 6000, 50)
  Forge(8925, 300, 500, 400, 450, 400, 300, 400)
  local m, ch = vial()
  check(m and m.now == 300 and m.was == 450 and not m.vendor and ch.cin == 2 * 6000 + 300,
    "listed at 3c against a vendor's 5c: the auction house's (got " .. tostring(m and m.now) .. ")")
  Forge(8925, 300, 500, 400, 900, 400, 300, 400)
  m = vial()
  check(m and m.now == 300 and m.was == 500, "yesterday's 9c: no more than the vendor's 5c (got " .. tostring(m and m.was) .. ")")
  Forge(8925, 800, 500, 400, 800, 400, 800, 400)
  m, ch = vial()
  check(m and m.now == 500 and m.was == 500 and m.vendor and ch.cin == 2 * 6000 + 500, "listed at 8c: the vendor's 5c")
  Forge(8925, 500, 500, 400, 500, 400, 500, 400)
  m = vial()
  check(m and m.now == 500 and m.vendor, "the same price: the vendor, who never runs out")
  FORGE[8925] = nil
  MW.Brain = { at = at + 1, scans = 114, days = 2 }
end

print(fails == 0 and "INDEX OK" or ("INDEX FAILS " .. fails))
