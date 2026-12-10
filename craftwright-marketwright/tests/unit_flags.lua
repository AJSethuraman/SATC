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
check(G.Lines(4363)[1]:sub(1, 14) == "Darkmoon Faire", "the page line without an icon starts with its words")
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
check(t:find("|T134481:14|t Darkmoon Faire | on now", 1, true), "tooltip: the Faire's row with its icon (got " .. t .. ")")
check(t:find("|T134943:14|t Craftsman's Writ | 1", 1, true), "tooltip: the writ's row with its icon, how many")
check(t:find("Darkmoon Faire", 1, true) < t:find("Craftsman's Writ", 1, true), "in the order added")
check(not Tip(14047, "Runecloth"):find("Writ"), "no row for an item without a flag")
check(tone["on now"][1] == 1 and tone["on now"][2] == 0.55, "the Faire on: its row orange")
check(tone["1"][1] < 1, "a writ's row stays grey: never on or off")
SERVER = time({ year = 2026, month = 12, day = 20, hour = 12 })
t = Tip(11590, "Mechanical Repair Kit")
check(t:find("Darkmoon Faire | from Mon 4 Jan", 1, true) and tone["from Mon 4 Jan"][1] < 1, "the Faire gone: grey, and when it's next")
SERVER = time({ year = 2026, month = 12, day = 10, hour = 12 })

-- the page: under the name, each flag's line with its icon
MW.Charts.Show(11590, nil, "week")
local fl = _G.MarketwrightCharts.flagLines
check(fl[1]:GetText() == "|T134481:14|t Darkmoon Faire. On till Sun 13 Dec." and fl[2]:IsShown()
  and fl[2]:GetText() == "|T134943:14|t Writ: not seen on the auction house.",
  "the page: a line each, icons first (got " .. tostring(fl[1]:GetText()) .. " / " .. tostring(fl[2]:GetText()) .. ")")
check(fl[2].points[1][3] == fl[1].points[1][3] - 16, "the second under the first")
local l1 = fl[1]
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
check(clean(rowsOf(sp.goods, "name")) == "|T134481:12|t Dreamfoil  Herb,|T134481:12|t Copper Modulator  Parts,|T134481:12|t Green Iron Bracers  Armor",
  "most gold a day first, each with its kind (got " .. clean(rowsOf(sp.goods, "name")) .. ")")
check(sp.head.say.text:find("^On till Sun 13 Dec%."), "its line: on till Sunday (got " .. tostring(sp.head.say.text) .. ")")
sp.goods.rows[3].scripts.OnClick(sp.goods.rows[3])
check(X.st.sectors.item == 3835 and sp.card:IsShown(), "the bracers' card opens")
chip(sp.flagChips, "Craftsman's Writ"):Click()
check(clean(rowsOf(sp.goods, "name")) == "|T134943:12|t Advanced Target Dummy  Devices,|T134943:12|t Runecloth Bag  Container", "the writs' list (got " .. clean(rowsOf(sp.goods, "name")) .. ")")
check(not chip(sp.flagChips, "Darkmoon Faire").on, "one list at a time")
chip(sp.chips, "Short supply"):Click()
check(not chip(sp.flagChips, "Craftsman's Writ").on and sp.head.title.text == "Short supply", "an ask chip takes over")
chip(sp.chips, "Short supply"):Click()
chip(sp.flagChips, "Craftsman's Writ"):Click()
chip(sp.flagChips, "Craftsman's Writ"):Click()
check(not chip(sp.flagChips, "Craftsman's Writ").on and X.st.sectors.q == nil, "again: off, back to the sector")

-- writs, specifically: how many, what the writ sells for and how fast, and for a writ what it wants costs
Item(264090, "Craftsman's Writ: Mechanical Repair Kit", 12, "Quest", "Quest", nil, 1, 134943)
Item(11590, "Mechanical Repair Kit", 7, "Trade Goods", "Devices")
Item(12643, "Dense Weightstone", 7, "Trade Goods", "Other")
FORGE[264090] = { typ = 1250, low = 1200, sold = 3.2, hrs = 20, listed = 6, d = TODAY .. ":1250:6" }
FORGE[11590] = { typ = 3000, low = 3000, hrs = 2, listed = 5, d = TODAY .. ":3000:5" }   -- too few hours for sales
local W = MW.Writs
check(W.WritFor(11590) == 264090, "Mechanical Repair Kit's writ: from the saved names")
check(W.Fig(264090) == MW.Money(1250) .. ", est. 3 sold a day", "the writ: its price and sales a day (got " .. tostring(W.Fig(264090)) .. ")")
check(W.Fig(11590) == MW.Money(3000) .. ", 5 listed", "no sales figure yet: how many are listed")
FORGE[264090].sold = 0.4
check(W.Fig(264090):find("under 1 sold a day", 1, true), "under one a day")
FORGE[264090].sold = 3.2
check(W.Fig(999) == nil and W.Fig(nil) == nil, "nothing on the Forge: nil")
t = Tip(11590, "Mechanical Repair Kit")
check(t:find("Craftsman's Writ | 1\n", 1, true) and t:find("   Its writ | " .. MW.Money(1250) .. ", est. 3 sold a day", 1, true),
  "tooltip: 1, then its writ's price and sales (got " .. t .. ")")
t = Tip(264090, "Craftsman's Writ: Mechanical Repair Kit")
check(t:find("Craftsman's Writ | 1 Mechanical Repair Kit", 1, true) and t:find("   Mechanical Repair Kit | " .. MW.Money(3000) .. ", 5 listed", 1, true),
  "a writ's tooltip: what it wants and what that costs (got " .. t .. ")")
MW.Charts.Show(264090, nil, "week")
check(_G.MarketwrightCharts.flagLines[1]:GetText() == "|T134943:14|t 1 Mechanical Repair Kit: " .. MW.Money(3000) .. ", 5 listed.",
  "a writ's page (got " .. tostring(_G.MarketwrightCharts.flagLines[1]:GetText()) .. ")")
MW.Charts.Show(11590, nil, "week")
check(_G.MarketwrightCharts.flagLines[2]:GetText() == "|T134943:14|t Writ: " .. MW.Money(1250) .. ", est. 3 sold a day.",
  "the item's page: its writ (got " .. tostring(_G.MarketwrightCharts.flagLines[2]:GetText()) .. ")")
t = Tip(4392, "Advanced Target Dummy")
check(t:find("   Its writ | not seen on the auction house", 1, true), "a writ the Forge hasn't seen: says so")
-- every writ by number, not by name: the item and the writ's names don't always agree
check(W.WritFor(14046) == 264153 and W.Wants(264153) == "Runecloth Bag", "Runecloth Bag and its writ, by number")
local gw, gi = W.Wants(264089)
check(gw == "Gyromatic Micro-Adjuster" and gi == 10498 and W.WritFor(10498) == 264089, "the Micro-Adjuster writ: the game's Micro-Adjustor")
check(select(2, W.Wants(264116)) == 9224 and select(2, W.Wants(264011)) == 3391, "Demonslaying, Ogre's Strength: by number")
local holes = 0
for _, w in ipairs(W.All()) do if not (w.item and w.writ) then holes = holes + 1 end end
check(#W.All() == 150 and holes == 0, "150 writs, each with its item and writ (" .. holes .. " missing)")
check(W.WritFor(999001) == nil and W.WRIT["Something Else"] == nil, "nothing guessed from a name")
Item(265000, "Craftsman's Writ: Something Else", 12, "Quest", "Quest", nil, 1)
check(keys(265000) == "" and W.Wants(265000) == nil, "a writ for something not on the list: no flag")
check(keys(12643) == "", "Dense Weightstone: Classic's Argent Dawn writ, left out")
check(keys(264090) == "writ", "a writ itself is on the writs' list")
d = X.Compute()
check(ids(d.flagged.writ):find("264090", 1, true), "the market window's writ list has the writ too")

-- the Writ view: the item and its writ side by side, on either's page
local W = MW.Writs
check(W.Share(30, 3.2) == "Est: writs take 1 in 9 of its sales.", "share: 1 in 9 (got " .. tostring(W.Share(30, 3.2)) .. ")")
check(W.Share(58, 73) == "Its writ sells more than it does: most are crafted, not bought.", "share: the writ outsells it")
check(W.Share(10, 9.6) == "Est: writs take all of its sales.", "share: about all")
check(W.Share(nil, 3) == nil and W.Share(30, nil) == nil and W.Share(30, 0) == nil, "share: needs both")
local a, b = W.Pair(11590)
check(a == 11590 and b == 264090, "pair from the item")
a, b = W.Pair(264090)
check(a == 11590 and b == 264090, "pair from the writ")
check(W.Pair(14047) == nil, "no pair without a writ")
-- hourly sales for the 3-hour bars
local h0 = math.floor(MW.I.Now() / 3600) * 3600 - (MW.FORGE_HOURS - 1) * 3600
local function H(n) local t = {} for i = 1, MW.FORGE_HOURS do t[i] = n end return h0 .. ":" .. table.concat(t, ",") end
FORGE[11590].h, FORGE[11590].hrs, FORGE[11590].sold = H(2), 20, 30
FORGE[264090].h = H(1)
MW.Brain.at = MW.Brain.at + 1
local cf = _G.MarketwrightCharts
MW.Charts.Show(11590, nil, "week")
check(cf.writBtn:IsShown() and not cf.writBtn.on, "an item a writ wants: a Writ button, not on")
check(cf.title.boxW < 560 - 208, "the title makes room for it")
cf.writBtn:Click()
local wv = MW.Charts.wv
check(wv and wv:IsShown() and not MW.Charts.pg:IsShown() and cf.writBtn.on, "Writ: its view, the page hidden")
check(wv.cards[1].lab:GetText() == "Mechanical Repair Kit" and wv.cards[1].val:GetText() == "Est: 30 a day",
  "the item's card (got " .. tostring(wv.cards[1].lab:GetText()) .. " / " .. tostring(wv.cards[1].val:GetText()) .. ")")
check(wv.cards[2].lab:GetText() == "Craftsman's Writ: Mechanical Repair Kit" and wv.cards[2].val:GetText() == "Est: 3 a day",
  "the writ's card")
check(wv.cards[1].sub[1]:GetText() == "Typical " .. MW.Money(3000) .. ", 5 listed.", "the item's price and listed (got " .. tostring(wv.cards[1].sub[1]:GetText()) .. ")")
check(wv.share:GetText() == "Est: writs take 1 in 9 of its sales.", "the share line (got " .. tostring(wv.share:GetText()) .. ")")
check(wv.bars[1]:IsShown() and wv.bars[2]:IsShown() and not wv.empty[1]:IsShown(), "both sides' 3-hour bars")
check(wv.bars[1].bars[16]:IsShown() and wv.bars[1].vals[16]:GetText() ~= "", "the item's bars drawn")
check(wv.bars[2].points[1][3] < wv.bars[1].points[1][3], "the writ's under the item's")
MW.Charts.Show(264090)
check(wv:IsShown() and cf.writBtn.on and wv.cards[1].lab:GetText() == "Mechanical Repair Kit", "the writ's page opens on it too, item first")
MW.Charts.Show(14047)
check(not cf.writBtn:IsShown() and not wv:IsShown() and MW.Charts.pg:IsShown(), "no writ: no button, the week")
check(cf.title.boxW == 560 - 208, "the title its full width again")
MW.Charts.Show(11590)
check(wv:IsShown(), "the next writ's page: the Writ view again")
-- what it's made from: 8 Gold Bars a craft (the owner: "if it takes 8 to make and 4 were bought maybe 32 were for that")
Item(3577, "Gold Bar", 7, "Trade Goods", "Metal & Stone")
Item(3860, "Mithril Bar", 7, "Trade Goods", "Metal & Stone")
FORGE[3577] = { typ = 600, sold = 480, hrs = 20, listed = 300 }
FORGE[3860] = { typ = 900, sold = 20, hrs = 20, listed = 40 }
_G.Craftwright = { Book = { Known = {
  Makers = function(id) return id == 11590 and { 9001 } or {} end,
  Recipe = function(sp) return sp == 9001 and { item = 11590, makes = 2, reagents = { 3577, 8, 3860, 4 } } or nil end,
} } }
FORGE[11590].sold, FORGE[264090].sold = 30, 4
MW.Charts.Show(11590, nil, "writ")
local mats = MW.Charts.WritMats(11590, 30, 4)
check(mats and #mats == 2 and mats[1].writs == 16 and mats[1].sales == 120, "4 writs, 8 each, a craft makes 2: 16; its 30 sales: 120")
check(math.abs(mats[1].share - 0.25) < 1e-9 and mats[1].cells[6] == "25%", "a quarter of Gold Bar's 480 a day")
check(mats[2].over and mats[2].cells[6] == "over all", "Mithril: 60 a day against 20 sold: over all of it")
local rows = wv.mats
check(rows[1][1]:GetText() == "MATERIAL" and rows[2][1]:GetText():find("Gold Bar", 1, true) and rows[2][2]:GetText() == "8"
  and rows[2][3]:GetText() == "16" and rows[2][4]:GetText() == "120" and rows[2][5]:GetText() == "480" and rows[2][6]:GetText() == "25%",
  "the table's row (got " .. tostring(rows[2][3]:GetText()) .. " / " .. tostring(rows[2][4]:GetText()) .. ")")
check(rows[3][6].color == Marketwright.Kit.T.warn, "over all: orange")
check(rows[2][1].points[1][3] > wv.h2.l.points[1][3], "above the 3-hour bars")
check(MW.Charts.WritMats(11590, nil, nil)[1].cells[3] == "-", "no sales figure: a dash")
local recipe = _G.Craftwright.Book.Known.Recipe
_G.Craftwright.Book.Known.Recipe = function(sp) return sp == 9001 and { item = 11590, makes = 2, reagents = { 3577, 8 } } or nil end
MW.Charts.Show(11590, nil, "writ")
check(rows[2][1]:IsShown() and not rows[3][1]:IsShown(), "one material: the second row gone")
_G.Craftwright = nil
MW.Charts.Show(11590, nil, "writ")
check(not wv.h4.l:IsShown() and not rows[2][1]:IsShown(), "without Craftwright: no table")
FORGE[11590].sold, FORGE[264090].sold = 30, 3.2
-- a name not loaded this session: the one kept
MW.Flips.DB().names[555001] = "Kept Name"
check(MW.Charts.ItemName(555001) == "Kept Name", "the kept name, not Item 555001")
cf.weekBtn:Click()
check(not wv:IsShown() and MW.Charts.pg:IsShown() and not cf.writBtn.on, "Week: back to the page")
FORGE[11590].hrs = 1
MW.Charts.Show(11590, nil, "writ")
check(wv.cards[1].val:GetText() == "Not counted yet" and wv.share:GetText() == "Not enough counted yet to compare.", "too few hours: says so")
FORGE[11590].hrs = 20
MW.Charts.Show(11590, nil, "week")

-- the page's title: the icon before the name
MW.Charts.Show(4363, nil, "week")
check(_G.MarketwrightCharts.title.text == "|T134481:12|t Copper Modulator", "the page's title: the Faire's icon, then the name (got " .. tostring(_G.MarketwrightCharts.title.text) .. ")")
MW.Charts.Show(14047, nil, "week")
check(_G.MarketwrightCharts.title.text == "Runecloth", "no flag: the name alone")
check(G.Mark(14047) == "" and G.Mark(11590) == "|T134481:12|t ", "Mark: the first flag's icon, or nothing")

-- on the items themselves: a badge in the corner of the item's icon
local function Fake()
  local f = { tex = nil }
  function f:CreateTexture()
    local x = { shown = true, points = {} }
    function x:SetSize(w, h) self.w, self.h = w, h end
    function x:ClearAllPoints() self.points = {} end
    function x:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function x:SetTexture(v) self.tex = v end
    function x:Show() self.shown = true end
    function x:Hide() self.shown = false end
    f.made = (f.made or 0) + 1
    return x
  end
  return f
end
-- bags: each bag frame's UpdateItems, hooked
local slots = { [0] = { [1] = 4363, [2] = 14047, [3] = 4392 } }
C_Container.GetContainerItemID = function(b, s) return slots[b] and slots[b][s] end
local buttons = {}
for s = 1, 3 do local b = Fake() b.bag, b.slot = 0, s function b:GetBagID() return self.bag end function b:GetID() return self.slot end buttons[s] = b end
local hooks = {}
hooksecurefunc = function(t, name, fn) local real = t[name] hooks[#hooks + 1] = name t[name] = function(...) local r = real(...) fn(...) return r end end
ContainerFrameCombinedBags = { UpdateItems = function() end,
  EnumerateValidItems = function() local i = 0 return function() i = i + 1 if buttons[i] then return i, buttons[i] end end end }
ContainerFrame1 = { UpdateItems = function() end, EnumerateValidItems = ContainerFrameCombinedBags.EnumerateValidItems }
G.HookBags()
G.HookBags()
check(#hooks == 2, "each bag frame hooked once (got " .. #hooks .. ")")
ContainerFrameCombinedBags:UpdateItems()
check(buttons[1].mwFlag and buttons[1].mwFlag.shown and buttons[1].mwFlag.tex == 134481, "Copper Modulator in the bag: the ticket in its corner")
check(buttons[1].mwFlag.w == G.BADGE and buttons[1].mwFlag.points[1][1] == "TOPLEFT", "in the top left, " .. G.BADGE .. " across")
check(not buttons[2].mwFlag, "Runecloth: nothing")
check(buttons[3].mwFlag.tex == 134943, "Advanced Target Dummy: a writ's")
-- the slot changes: Runecloth where the modulator was
slots[0][1] = 14047
ContainerFrame1:UpdateItems()
check(not buttons[1].mwFlag.shown, "the slot's item changed: the badge goes")
slots[0][1] = 13463
ContainerFrame1:UpdateItems()
check(buttons[1].mwFlag.shown and buttons[1].made == 1, "back: the same badge shown again, not another made")
slots[0][1] = nil
ContainerFrame1:UpdateItems()
check(not buttons[1].mwFlag.shown, "an empty slot: none")

-- the auction house's browse list: each row as shown, on its item icon
local rows = {}
local function Row(id) local r = Fake() r.cells = { { }, { Icon = { "icon" } } } r.rowData = id and { itemKey = { itemID = id } } return r end
local cbs = {}
ScrollBoxListMixin = { Event = { OnInitializedFrame = "init", OnDataRangeChanged = "range" } }
local box = { RegisterCallback = function(self, e, fn, owner) cbs[e] = fn end,
              ForEachFrame = function(self, fn) for _, r in ipairs(rows) do fn(r) end end }
AuctionHouseFrame = { BrowseResultsFrame = { ItemList = { ScrollBox = box } } }
G.HookAH()
check(cbs.init and cbs.range, "hooked: rows as they're set up, and when the list moves")
rows[1], rows[2] = Row(9313), Row(1178)
cbs.init(nil, rows[1])
check(rows[1].mwFlag.shown and rows[1].mwFlag.tex == 134481 and rows[1].mwFlag.points[1][2] == rows[1].cells[2].Icon,
  "Green Firework's row: the ticket on its item icon")
cbs.range()
check(not rows[2].mwFlag, "Explosive Rocket's row: nothing")
rows[1].rowData = { itemKey = { itemID = 1178 } }
cbs.range()
check(not rows[1].mwFlag.shown, "a row reused for another item: its badge goes")
rows[1].rowData = nil
cbs.range()
check(not rows[1].mwFlag.shown, "a row with no data yet: none")
G.ahHooked = nil
AuctionHouseFrame = nil
G.HookAH()
check(not G.ahHooked, "no auction house yet: waits")

if fails > 0 then error(fails .. " check(s) failed") end
print("Flags: OK")
