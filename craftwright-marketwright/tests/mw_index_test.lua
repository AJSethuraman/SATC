-- The market as indexes (MW.Index): goods grouped by the game's item types, each group's typical price now against its
-- usual, weighted by the gold of each item trading a day; the items moving most; each day's values kept so the next
-- day says how far each group moved. /mw market shows it.
dofile(TEST_ROOT .. "/stubs.lua")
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

-- the game's item types: class 7 trade goods (by kind), 0 consumables (by kind), 6 projectiles (one group)
local KIND = {}
local function Item(id, name, class, itemType, subType) ITEMS[id] = { name = name, icon = 1, stack = 20, sell = 1 } KIND[id] = { class, itemType, subType } end
Item(3860, "Mithril Bar", 7, "Trade Goods", "Metal & Stone")
Item(12359, "Thorium Bar", 7, "Trade Goods", "Metal & Stone")
Item(10513, "Mithril Gyro-Shot", 6, "Projectile", "Bullet")
Item(2447, "Peacebloom", 7, "Trade Goods", "Herb")
Item(929, "Healing Potion", 0, "Consumable", "Potion")
Item(2589, "Linen Cloth", 7, "Trade Goods", "Cloth")      -- 2 days of prices: not yet
Item(2592, "Wool Cloth", 7, "Trade Goods", "Cloth")       -- not listed now
Item(4306, "Silk Cloth", 7, "Trade Goods", "Cloth")       -- no sales counted
Item(818, "Tigerseye", 7, "Trade Goods", "Gem")           -- 20% up, but under 1g a day: not a mover
Item(3575, "Iron Bar", 7, "Trade Goods", "Metal & Stone")
Item(785, "Mageroyal", 7, "Trade Goods", "Herb")
Item(2450, "Briarthorn", 7, "Trade Goods", "Herb")
Item(2318, "Light Leather", 7, "Trade Goods", "Leather")
Item(2319, "Medium Leather", 7, "Trade Goods", "Leather")
Item(4234, "Heavy Leather", 7, "Trade Goods", "Leather")
C_Item.GetItemInfoInstant = function(id)
  local k = KIND[id]
  if not k then return nil end
  return id, k[2], k[3], "", 1, k[1], 0
end
local NOW, PER = {}, {}
MW.Item = function(id) local p = NOW[id] if p then return p[1], p[2], p[3], SERVER end return nil end
MW.SoldPerDay = function(id) return PER[id], 20 end
local BOUGHT = {}
MW.History.Reset = function(id) return BOUGHT[id] end

-- nothing with 3 days of prices yet: no index, and the window says why
check(X.Compute().all.value == nil, "no market yet: no index")
X.Show()
local wf = X.Frame()
local function seen() local t = {} for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then t[fs.text] = fs end end return t end
check(seen()["Not enough yet: it needs items with 3 days of prices and sales counted."],
  "empty: says what it needs")
wf:Hide()

local hist = MW.I.Market().hist or {}
MW.I.Market().hist = hist
local function Usual(id, a, d) hist[id] = { l = a, t = SERVER, a = a, d = d } end
-- usual, now (lowest, listed, typical), sold a day
Usual(3860, 1000, 5)   NOW[3860] = { 1050, 300, 1100 }   PER[3860] = 100     -- 10g a day, +10%
Usual(12359, 2000, 9)  NOW[12359] = { 1400, 80, 1500 }   PER[12359] = 50     -- 10g a day, -25%
Usual(10513, 11, 14)   NOW[10513] = { 88, 400, 88 }      PER[10513] = 50000  -- 55g a day, 8 times its usual
Usual(2447, 100, 4)    NOW[2447] = { 95, 500, 100 }      PER[2447] = 10      -- 10s a day, level
Usual(929, 500, 6)     NOW[929] = { 580, 40, 600 }       PER[929] = 30       -- 1g 50s a day, +20%
Usual(2589, 40, 2)     NOW[2589] = { 400, 900, 400 }     PER[2589] = 900
Usual(2592, 60, 8)     NOW[2592] = { 90, 0, 90 }         PER[2592] = 400     -- none up now
Usual(3575, 500, 7)    NOW[3575] = { 600, 90, 625 }      PER[3575] = 100     -- 5g a day, +25%
Usual(785, 200, 7)     NOW[785] = { 290, 90, 300 }       PER[785] = 100      -- 2g a day, +50%
Usual(2450, 100, 7)    NOW[2450] = { 125, 90, 130 }      PER[2450] = 200     -- 2g a day, +30%
Usual(2318, 100, 7)    NOW[2318] = { 55, 400, 60 }       PER[2318] = 200     -- 2g a day, -40%
Usual(2319, 200, 7)    NOW[2319] = { 95, 400, 100 }      PER[2319] = 100     -- 2g a day, -50%
Usual(4234, 300, 7)    NOW[4234] = { 230, 400, 240 }     PER[4234] = 100     -- 3g a day, -20%
Usual(4306, 120, 8)    NOW[4306] = { 500, 300, 500 }     PER[4306] = nil
Usual(818, 300, 8)     NOW[818] = { 360, 10, 360 }       PER[818] = 3        -- 9s a day
BOUGHT[10513] = { t = SERVER - 300, from = 30, to = 88, gone = 10600, before = 11000 }

local d = X.Compute()
local function near(a, b) return a and math.abs(a - b) < 1e-6 end
-- weights: usual times sold a day; each group's value: 100 times the weighted average of now over usual
local W = { 100000, 100000, 550000, 1000, 15000, 900, 50000, 20000, 20000, 20000, 20000, 30000 }
local WR = { 110000, 75000, 4400000, 1000, 18000, 1080, 62500, 30000, 26000, 12000, 10000, 24000 }
local w, wr = 0, 0
for i = 1, #W do w, wr = w + W[i], wr + WR[i] end
check(near(d.all.value, 100 * wr / w) and d.all.n == 12 and near(d.all.gold, w), "all goods: 12 items, weighted by gold a day (got " .. tostring(d.all.value) .. ")")
local names = {}
for _, g in ipairs(d.groups) do names[#names + 1] = g.name end
check(table.concat(names, ",") == "Projectile,Metal & Stone,Leather,Herb,Potion,Gem", "groups, the most traded first (got " .. table.concat(names, ",") .. ")")
check(near(d.kinds["Metal & Stone"].value, 99), "metal: +10%, -25% and +25%, by gold: 99 (got " .. tostring(d.kinds["Metal & Stone"].value) .. ")")
check(near(d.kinds.Projectile.value, 800) and near(d.kinds.Herb.value, 100 * 57000 / 41000) and near(d.kinds.Potion.value, 120), "the rest")
check(not d.kinds.Cloth, "cloth: 2 days, none up now, no sales: none of it counts")
-- movers: 15% or more off its usual, 1g or more a day
local function ids(list) local t = {} for _, mv in ipairs(list) do t[#t + 1] = mv.id end return table.concat(t, ",") end
check(ids(d.up) == "10513,785,2450,3575,929", "up: the most first (got " .. ids(d.up) .. ")")
check(ids(d.down) == "2319,2318,12359,4234", "down: the most first (got " .. ids(d.down) .. ")")
check(d.kinds.Leather.top.id == 2319 and near(d.kinds.Leather.value, 100 * 46000 / 70000), "leather: -50% its biggest")
check(d.up[1].bought and d.up[1].bought.gone == 10600, "Gyro-Shot: bought out, said so")
check(d.kinds["Metal & Stone"].top.id == 12359 and d.kinds.Herb.top.id == 785 and d.kinds.Projectile.top.id == 10513 and not d.kinds.Gem.top,
  "each group's biggest mover: -25% over +25%, +50% over +30%")
check(X.Pct(8) == "8x" and X.Pct(1.2) == "+20%" and X.Pct(0.75) == "-25%" and X.Pct(1) == "0%", "moves in words")
check(d.all.change == nil, "the first day: nothing to compare")
-- today's values kept; yesterday's said against them; a month back dropped
local m = MW.I.Market()
local today = MW.I.DayOf(MW.I.Now())
check(m.idx[today] and near(m.idx[today].all, d.all.value) and near(m.idx[today]["Metal & Stone"], 99), "today's values kept")
m.idx[today - 1] = { all = 590, ["Metal & Stone"] = 95 }
m.idx[today - 3] = { all = 10 }
m.idx[today - 40] = { all = 1 }
d = X.Compute()
check(near(d.all.change, d.all.value - 590) and d.all.since == today - 1, "all goods: against yesterday")
check(near(d.kinds["Metal & Stone"].change, 4) and d.kinds.Herb.change == nil, "metal up 4 since; herbs not kept yesterday")
check(m.idx[today - 40] == nil and m.idx[today - 3], "a month back dropped, the rest kept")
check(X.Change(11.04) == "+11" and X.Change(-2.5) == "-2.5" and X.Change(nil) == "", "changes in words")

-- the window
SlashCmdList.MARKETWRIGHT("market")
check(X.Shown(), "/mw market opens it")
-- the game draws no frame without a place on screen: shown with none, nothing appeared (6 Dec 2026)
check(#X.Frame().points >= 1, "and it has a place on screen (got " .. #X.Frame().points .. " points)")
local s = seen()
check(s["All goods"] and s[tostring(math.floor(d.all.value + 0.5))], "all goods and its index")
local rows = {}
for _, r in ipairs(wf.rows) do if r:IsShown() then rows[#rows + 1] = r end end
check(#rows == 6 and rows[1].name.text == "Projectile" and rows[1].value.text == "800" and rows[2].name.text == "Metal & Stone"
  and rows[2].value.text == "99" and rows[2].change.text == "+4", "a row a group: index and since (got " .. tostring(rows[2] and rows[2].value.text) .. ")")
check(rows[2].mover.text == "Thorium Bar -25%" and rows[1].mover.text == "Mithril Gyro-Shot 8x", "each group's biggest mover (got "
  .. tostring(rows[1].mover.text) .. ", " .. tostring(rows[2].mover.text) .. ")")
local function is(fs, c) return fs.tc and fs.tc[1] == c[1] and fs.tc[2] == c[2] and fs.tc[3] == c[3] end
check(is(rows[1].mover, MW.Kit.T.warn) and is(rows[2].mover, MW.Kit.T.bad), "bought out: yellow; down: red")
check(rows[2].barLen and near(rows[2].barLen, 1) and not rows[2].barUp, "metal: a sliver down")
check(rows[4].barLen and near(rows[4].barLen, (57000 / 41000 - 1) / 0.5 * 50) and rows[4].barUp, "herbs: 39% of the way up")
check(near(rows[1].barLen, 50) and rows[1].barUp, "Gyro's group: the bar at its end")
local function moverNames(side) local t = {} for _, b in ipairs(wf[side]) do if b:IsShown() then t[#t + 1] = b.name.text end end return table.concat(t, ",") end
check(moverNames("up") == "Mithril Gyro-Shot,Mageroyal,Briarthorn,Iron Bar,Healing Potion" and moverNames("down") == "Medium Leather,Light Leather,Thorium Bar,Heavy Leather",
  "the movers (got " .. moverNames("up") .. ")")
check(wf.up[1].pct.text == "8x" and wf.up[2].pct.text == "+50%" and wf.up[5].pct.text == "+20%" and wf.down[1].pct.text == "-50%" and wf.down[3].pct.text == "-25%", "how far")
local cut = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text:find("%.%.%.$") then cut[#cut + 1] = fs.text end end
check(#cut == 0, "nothing cut short (got " .. table.concat(cut, " / ") .. ")")
-- a group's movers: click it; again for all
rows[2].scripts.OnClick(rows[2])
check(X.shownKind == "Metal & Stone" and moverNames("down") == "Thorium Bar" and wf.upHead.text == "UP MOST IN METAL & STONE"
  and moverNames("up") == "Iron Bar", "metal's movers only (got " .. moverNames("up") .. ")")
check(wf.rows[2].on:IsShown(), "the group marked")
wf.rows[6].scripts.OnClick(wf.rows[6])
check(X.shownKind == "Gem" and moverNames("up") == "None up 15% or more." and moverNames("down") == "None down 15% or more.", "gems: none moving")
wf.rows[6].scripts.OnClick(wf.rows[6])
check(X.shownKind == nil and moverNames("up") == "Mithril Gyro-Shot,Mageroyal,Briarthorn,Iron Bar,Healing Potion", "again: all of them")
-- an item: its page
local opened
MW.Charts.Show = function(id) opened = id end
wf.up[1].scripts.OnClick(wf.up[1])
check(opened == 10513, "a mover's page")
wf.up[1].scripts.OnEnter(wf.up[1])
local tip = table.concat(TIP, " / ")
check(tip:find("Typical 88c now, usual 11c: 8x.", 1, true) and tip:find("Bought out", 1, true), "its tooltip (got " .. tip .. ")")
-- a name the game hasn't loaded: never "Item 2450" (the owner, 6 Dec 2026: "item #s are unacceptable"); left off
-- until it comes, asked for, and the window drawn again when it does
local realName = ITEMS[2450].name
ITEMS[2450].name = nil
if MarketwrightDB.flips and MarketwrightDB.flips.names then MarketwrightDB.flips.names[2450] = nil end
local asked = {}
local realReq = C_Item.RequestLoadItemDataByID
C_Item.RequestLoadItemDataByID = function(id) asked[id] = true end
X.Show()
local any = false
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text:find("Item %d") then any = fs.text end end
check(not any, "no item numbers on screen (got " .. tostring(any) .. ")")
check(moverNames("up") == "Mithril Gyro-Shot,Mageroyal,Iron Bar,Healing Potion" and asked[2450], "the unnamed one left off and asked for (got " .. moverNames("up") .. ")")
ITEMS[2450].name = realName
FireEvent("GET_ITEM_INFO_RECEIVED", 2450, true)
Advance(0.5)
check(moverNames("up") == "Mithril Gyro-Shot,Mageroyal,Briarthorn,Iron Bar,Healing Potion", "its name came: on the list again (got " .. moverNames("up") .. ")")
C_Item.RequestLoadItemDataByID = realReq

print(fails == 0 and "INDEX OK" or ("INDEX FAILS " .. fails))
