-- Charts: a craft's last week (sales a day, yours, prices, materials) and your sales, from Marketwright's days
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 5000
KNOWN[2663] = true
-- the mailbox: two sales of bracers (one today, one 2 days ago), one of something else
MAILS = {}
function GetInboxNumItems() return #MAILS end
function GetInboxInvoiceInfo(i) local m = MAILS[i] return "seller", m.name, nil, m.bid, m.bid, 0, m.cut, 0, 0, 0, m.n end
function GetInboxHeaderInfo(i) local m = MAILS[i] return nil, nil, "Auction House", "x", m.bid - m.cut, 0, m.daysLeft end
function GetInboxItem() return nil end
C_Item = C_Item or {}
C_Item.GetItemInfoInstant = function(name) for id, it in pairs(ITEMS) do if it.name == name then return id end end end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
local today = MW.Today()
-- noon on day d, your calendar
local function At(d) local t = d * 86400 + 12 * 3600 while MW.DayOf(t) > d do t = t - 3600 end while MW.DayOf(t) < d do t = t + 3600 end return t end
-- a week of scans: prices each day (none 3 days ago), sales counted
local m = MW.I.Market()
for k = 0, 6 do
  local d = today - k
  if k ~= 3 then
    MW.NoteDaily("2853," .. (5000 - k * 100) .. ",30," .. (5200 - k * 100) .. "\n2840,90,500," .. (100 + k * 5), At(d))
    m.days[d] = { h = 12, s = { [2853] = 3 + k } }
  end
end
local low, typ = MW.PriceOn(2853, today - 2)
check(low == 4800 and typ == 5000, "two days ago: 48s lowest, 50s typical (got " .. tostring(low) .. ")")
check(MW.PriceOn(2853, today - 3) == nil, "no scan 3 days ago: nothing")
local sold, hours = MW.SalesDay(2853, today - 1)
check(sold == 4 and hours == 12, "yesterday: 4 counted in 12 hours")
-- the mail: read when the mailbox is open
MAILS = {
  { name = "Copper Bracers", bid = 9800, cut = 490, n = 2, daysLeft = 30 },
  { name = "Copper Bracers", bid = 5000, cut = 250, n = 1, daysLeft = 27.9 },
  { name = "Copper Bar", bid = 1000, cut = 50, n = 10, daysLeft = 29.5 },
}
FireEvent("MAIL_SHOW") FireEvent("MAIL_INBOX_UPDATE") FireEvent("MAIL_INBOX_UPDATE") FireEvent("MAIL_CLOSED")
local sales = MW.Inventory.Sales(today - 6, today)
check(#sales == 3, "three sales, each once (got " .. #sales .. ")")
-- the week of a row
-- your other characters as Hammerprice last read them: Marketwright still reads that record while it's installed
Hammerprice = Hammerprice or { Inventory = {} }
Hammerprice.Inventory.Characters = function() return { { guid = "Player-1", name = "Jesus Macy-Forever", rec = { crafting = { professions = { Blacksmithing = { rank = 60 } }, known = { [2663] = true } } } } } end
MW.Item = function(id) if id == 2853 then return 5000, 30, 5200, CW.Now() - 60, 2 elseif id == 2840 then return 90, 500, 100, CW.Now() - 60 end end
MW.SoldPerDay = function(id) if id == 2853 then return 6, 72 end end
local rows = CW.Profit.Find("me")
local MC = MW.Charts
local costOf = { ids = { 2840 }, cost = CW.UI.CostFn(rows[1]) }
local w = MC.Week(2853, costOf)
check(w and #w.days == 7, "seven days")
local y = w.days[6]
check(y.sold == 8 and y.low == 4900 and y.cost == 210, "yesterday: 8 a day, lowest 49s, materials 2s 10c (got " .. tostring(y.sold) .. ", " .. tostring(y.cost) .. ")")
check(w.days[4].low == nil and w.days[4].sold == nil, "3 days ago: blank")
check(w.days[7].mine == 2 and w.mine == 3 and w.net == 9800 - 490 + 5000 - 250, "yours: 2 today, 3 this week, for 140g 60s")
local mw7 = MC.MyWeek()
check(mw7 and mw7.n == 13 and mw7.items[1].name == "Copper Bracers", "your week: 13 sold, the bracers first")
-- the windows: drawn, and the words fit
local function overflow(tag)
  for _, fs in ipairs(FONTSTRINGS) do
    if fs:IsVisible() and fs.text and fs.text ~= "" and fs.boxW and fs:GetUnboundedStringWidth() > fs.boxW + 0.5 then
      fails = fails + 1 print(("OVERFLOW [%s] %q %.0f > %d"):format(tag, fs.text, fs:GetUnboundedStringWidth(), fs.boxW))
    end
  end
end
CW.UI.ShowMoney()
CW.UI.ShowChart(rows[1])
check(CW.UI.ChartsShown(), "the chart opens")
local all = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then all[#all + 1] = fs.text end end
local txt = table.concat(all, "|")
check(txt:find("|SELL|", 1, true) and txt:find("Profit each", 1, true) and txt:find("|Craft cost|", 1, true),
  "the craft's page: its price, Craftwright's profit line, the craft's cost in the price graph's key (got " .. txt:sub(1, 200) .. ")")
local pg = MW.Charts.shown
check(pg and pg.days[1] and pg.days[1].mine == 2, "the days' table: today first, 2 of yours sold")
overflow("chart")
CW.UI.ShowMySales()
all = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then all[#all + 1] = fs.text end end
txt = table.concat(all, "|")
check(txt:find("Your sales: the last week", 1, true) and txt:find("13 sold", 1, true), "your sales")
overflow("my sales")
-- a right-click on a row opens its chart
local row
for _, f in ipairs(ALLFRAMES) do if rawget(f, "row") == rows[1] or (rawget(f, "row") and f.row.item == 2853) then row = f end end
check(row, "a row")
if row then row.scripts.OnClick(row, "RightButton") end
check(CW.UI.ChartsShown(), "right-click: the chart")
-- the last 3 days in 6-hour blocks: sales from the stretches between scans, prices from each scan kept and each search
local now = CW.Now()
local B = 6 * 3600
local cur = MC.BlockStart(now)
check(tonumber(os.date("%H", cur)) % 6 == 0 and os.date("%M%S", cur) == "0000" and now - cur < B, "the block now starts at 12a/6a/12p/6p")
local t5 = cur - 7 * B   -- the 5th of 12
m.pairs = {
  ["Ann@1"] = { a = t5, b = t5 + 4 * 3600, enc = "csv", data = "2853:8" },                 -- 2 an hour, 4 hours of block 5
  ["Cy@1"] = { a = t5 + 2 * 3600, b = t5 + 4 * 3600, enc = "csv", data = "2853:8" },       -- 4 an hour, 2 of them
  ["Bob@1"] = { a = t5 + 2 * B + 3 * 3600, b = t5 + 3 * B + 3 * 3600, enc = "csv", data = "2853:6" },   -- 1 an hour across 7 and 8
}
m.intra = {}
MW.NoteDaily("2840,90,500,100", t5 - 2 * B)                          -- bars only: a gap in the bracers' line
MW.NoteDaily("2853,5000,30,5200\n2840,90,500,100", t5 - B + 3600)
MW.NoteDaily("2853,4700,30,4900\n2840,95,500,105", t5 + 3 * 3600)
MW.NoteDaily("2853,4650,30,4850\n2840,95,500,105", t5 + 3 * 3600 + 600)   -- the same 3 hours: the newer one kept
MW.NoteDaily("2853,9999,30,9999", now - 81 * 3600)                    -- too old to keep
local slots = 0
for _ in pairs(m.intra) do slots = slots + 1 end
check(slots == 3, "one scan kept each 3 hours, 80 hours (got " .. slots .. ")")
local d = MC.Blocks(2853, costOf)
check(d and #d.blocks == 12 and d.blocks[12].t == cur and d.blocks[1].t == cur - 11 * B, "12 blocks, the last one now")
local b5 = d.blocks[5]
check(b5.t == t5 and math.abs(b5.sold - 16) < 0.01 and b5.cover == 6, "block 5: (8 + 8) over 6 hours seen, 16 in the block (got " .. tostring(b5.sold) .. ")")
check(d.blocks[6].sold == nil and d.blocks[7].sold == 6 and d.blocks[8].sold == 6, "a blank block; 1 an hour over 7 and 8 (got "
  .. tostring(d.blocks[7].sold) .. ", " .. tostring(d.blocks[8].sold) .. ")")
check(d.blocks[12].hours == (now - cur) / 3600, "the last block: so far")
check(math.abs(d.sold - 28) < 0.01, "about 28 sold in 3 days")
check(#d.prices == 3 and d.prices[1].low == nil and d.prices[2].low == 5000 and d.prices[3].low == 4650 and d.prices[3].cost == 210,
  "prices at each scan kept, materials at the time (got " .. #d.prices .. ", " .. tostring(d.prices[3] and d.prices[3].cost) .. ")")
-- your sales: in the block they came in
local mine = 0
for _, bl in ipairs(d.blocks) do mine = mine + bl.mine end
check(mine == d.mine, "yours add up by block")
-- a search of it: one more point, the materials' prices carried from the scan before
MW.NoteSearch(2853, { { price = 4600, qty = 3 } })
d = MC.Blocks(2853, costOf)
check(#d.prices == 4 and d.prices[4].low == 4600 and d.prices[4].cost == 210, "a search adds a point (got " .. #d.prices .. ")")
CW.UI.ShowChart(rows[1], "days")
all = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then all[#all + 1] = fs.text end end
txt = table.concat(all, "|")
check(txt:find("|SELL|", 1, true) and txt:find("PRICE, LAST 3 DAYS", 1, true), "3 days: the page, the price over the last 3 days (got " .. txt:sub(1, 300) .. ")")
overflow("days")
-- under the 3 days' price: every 6-hour block's hour, then each day's name across its blocks, a faint line where a day
-- starts. The owner, 6 Dec 2026, when the day's name stood in for 12a: "the sun has 23, but sat has none?"
local PG = MC.pg
local g1 = PG.price
local hours, dayLabels = 0, {}
for _, fs in ipairs(g1.labels) do
  if fs:IsShown() then
    if fs.text:find("^%d+[ap]$") then hours = hours + 1 else dayLabels[#dayLabels + 1] = fs end
  end
end
-- the graph starts at the first block with a price (the mockup: no empty axes), so its blocks are the ones from there
local shown = PG.priceDays
local firstK
for k, b in ipairs(d.blocks) do if b.t == shown[1].t then firstK = k end end
local firstPrice
for _, pt in ipairs(d.prices) do if pt.low and (not firstPrice or pt.t < firstPrice) then firstPrice = pt.t end end
check(firstK and shown[#shown].t == d.blocks[#d.blocks].t and firstPrice >= shown[1].t and firstPrice < shown[1].t + MC.BLOCK and firstK > 1,
  "the price graph from the first price's block to now (got " .. tostring(firstK) .. ", " .. #shown .. " blocks)")
local spans = MC.BlockDays(shown)
check(hours == #shown, "an hour under every 6-hour block (got " .. hours .. " for " .. #shown .. ")")
check(#dayLabels == #spans and #spans >= 3, "a name for each day (got " .. #dayLabels .. " for " .. #spans .. ")")
local lines = 0
for _, l in ipairs(g1.days) do if l:IsShown() then lines = lines + 1 end end
check(lines == #spans - 1, "a line where each day after the first starts (got " .. lines .. ")")
local first = spans[2]
check(first and shown[first.first] and os.date("%H", shown[first.first].t) == "00", "a day starts at 12a")
CW.UI.ShowChart(rows[1], "week")
for _, l in ipairs(PG.price.days) do check(not l:IsShown(), "no day lines on the week's price") end
overflow("week again")
-- sold each 3 hours, the last 2 days: 16 bars, each with its number, the one now pale, one scans saw little of pale,
-- the busiest named. The owner, 6 Dec 2026: "i want to see sales per day and 3 hours still".
check(MC.Short(840) == "840" and MC.Short(2000) == "2k" and MC.Short(2400) == "2.4k" and MC.Short(28058) == "28k",
  "bar numbers: 840, 2k, 2.4k, 28k (got " .. MC.Short(2000) .. ", " .. MC.Short(28058) .. ")")
local B3 = 3 * 3600
local cur3 = MC.BlockStart(now, B3)
check(tonumber(os.date("%H", cur3)) % 3 == 0 and os.date("%M%S", cur3) == "0000" and now - cur3 < B3, "a 3-hour block starts at 12a, 3a, 6a ...")
m.pairs["Ed@1"] = { a = cur3 - 4 * B3, b = cur3 - 3 * B3, enc = "csv", data = "2853:2400" }   -- all of block 12 of 16
m.pairs["Gu@1"] = { a = cur3 - 2 * B3, b = cur3 - 2 * B3 + 3600, enc = "csv", data = "2853:9000" }   -- 1 hour of block 14's 3
m.pairs["Fi@1"] = { a = cur3, b = now, enc = "csv", data = "2853:3000" }                     -- the block now, so far
CW.UI.ShowChart(rows[1], "week")
local g4 = PG.three
check(g4 and g4:IsShown(), "the 3-hour graph on the page")
local d3 = MC.Blocks(2853, { block = B3, blocks = 16 })
check(#d3.blocks == 16 and d3.blocks[16].t == cur3 and d3.blocks[12].t == cur3 - 4 * B3 and math.abs(d3.blocks[12].sold - 2400) < 0.01,
  "16 blocks of 3 hours; block 12 sold 2,400 (got " .. tostring(d3.blocks[12].sold) .. ")")
check(g4.bars[12]:IsShown() and not g4.bars[12].pale and g4.vals[12].text == "2.4k", "its bar says 2.4k (got " .. tostring(g4.vals[12].text) .. ")")
check(g4.bars[14]:IsShown() and g4.bars[14].pale, "1 hour of 3 seen: pale")
check(g4.bars[16]:IsShown() and g4.bars[16].pale, "the block now: pale, still filling")
-- an hour under every 6 hours, not every bar (crowded), and "now" under the last
local hours3, nowLab, want3 = 0, false, 0
for k = 1, 15 do if tonumber(date("%H", d3.blocks[k].t)) % 6 == 0 then want3 = want3 + 1 end end
for _, fs in ipairs(g4.labels) do
  if fs:IsShown() and fs.text:find("^%d+[ap]$") then hours3 = hours3 + 1 end
  if fs:IsShown() and fs.text == "now" then nowLab = true end
end
check(hours3 == want3 and (want3 == 7 or want3 == 8), "an hour under every 6 hours (got " .. hours3 .. " for " .. want3 .. ")")
check(nowLab, "now under the last block")
local hn = function(t) return (os.date("%I%p", t):gsub("^0", ""):gsub("M$", ""):lower()) end
local busy = "busiest " .. hn(cur3 - 4 * B3) .. " to " .. hn(cur3 - 3 * B3)
local seenBusy = false
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text == busy then seenBusy = true end end
check(seenBusy, "the busiest named, not a pale one (want " .. busy .. ")")
check(PG.days.bars[7]:IsShown() and PG.days.bars[7].pale, "today's bar: pale, still filling")
overflow("week with 3 hours")
m.pairs["Ed@1"], m.pairs["Fi@1"], m.pairs["Gu@1"] = nil, nil, nil
-- the Forge's hourly counts, when it has them: the bars are its, not this PC's
local T0 = cur3 - 15 * B3 - 3600   -- an hour before the first block
local counts = {}
for h = 1, 49 do counts[h] = 0 end
counts[1] = 40     -- before the 2 days: a day's, not a block's
counts[2] = 300    -- the first block's first hour
counts[11] = 500   -- block 4 (its first hour)
counts[47] = 700   -- the block now
local realFH = MW.ForgeHours
MW.ForgeHours = function(id) if id == 2853 then return T0, counts end end
local fsr = MC.ForgeSeries(2853, now)
check(fsr and fsr.blocks[1].sold == 300 and fsr.blocks[4].sold == 500 and fsr.blocks[16].sold == 700,
  "the Forge's hours into 3-hour blocks, the first one's too (got " .. tostring(fsr and fsr.blocks[1].sold) .. ", " .. tostring(fsr and fsr.blocks[4].sold) .. ")")
local daySum = 0
for _, dd in ipairs(fsr.days) do daySum = daySum + (dd.sold or 0) end
check(daySum == 1540, "and into days: all of it, the hour before the blocks too (got " .. daySum .. ")")
-- a day from before the Forge's counts start: not watched, no figure at all (not a 0)
check(fsr.days[1].sold == nil and fsr.days[1].seen == nil, "a day before its counts: nil, not 0 (got " .. tostring(fsr.days[1].sold) .. ")")
CW.UI.ShowChart(rows[1], "week")
local fromForge = false
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text == "from the Forge" then fromForge = true end end
check(fromForge and g4.vals[4].text == "500", "the page draws the Forge's (got " .. tostring(g4.vals[4].text) .. ")")
local dayVals, dayGot = true, ""
for i, dd in ipairs(fsr.days) do
  local want = dd.sold and MC.Short(dd.sold) or ""   -- watched and none sold: 0; not watched: blank
  local got = PG.days.vals[i]:IsShown() and PG.days.vals[i].text or ""
  dayGot = dayGot .. i .. "=" .. got .. "/" .. want .. " "
  if got ~= want then dayVals = false end
end
check(dayVals, "each day's bar: the Forge's count, not this PC's (got/want " .. dayGot .. ")")
-- the Forge watched only the last 21 hours: what's before them is blank, not 0 (6 Dec 2026: Monday to Friday read 0)
MW.ForgeHours = function(id) if id == 2853 then return T0, counts, 21 end end
local fw = MC.ForgeSeries(2853, now)
local from = T0 + (49 - 21) * 3600
check(fw.from == from, "watching from the last 21 hours of the counts (got " .. tostring(fw.from) .. ")")
local blank, zero, partB = 0, 0, 0
for _, b in ipairs(fw.blocks) do
  if b.t + B3 <= from then if b.sold == nil then blank = blank + 1 end
  elseif b.t >= from and b.sold == 0 then zero = zero + 1 end
  if b.t < from and b.t + B3 > from and b.part then partB = partB + 1 end
end
local wantBlank = 0
for _, b in ipairs(fw.blocks) do if b.t + B3 <= from then wantBlank = wantBlank + 1 end end
check(wantBlank >= 8 and blank == wantBlank and fw.blocks[16].sold == 700 and fw.blocks[4].sold == nil,
  "the blocks before it: nil; the block now: 700 (got " .. blank .. " of " .. wantBlank .. ")")
check(zero >= 1, "a block it watched and saw none sell: 0, not nil")
local fromDay = MW.DayOf(from)
for _, dd in ipairs(fw.days) do
  if dd.day < fromDay then check(dd.sold == nil, "a day before the watching: nil (day " .. dd.day .. ")") end
end
local fd = fw.days[#fw.days - (MW.DayOf(now) - fromDay)]
check(fd and fd.sold ~= nil and (fd.part or fd.day == MW.DayOf(now)), "the day it started: counted, pale as only part watched")
CW.UI.ShowChart(rows[1], "week")
check(PG.days.vals[1].text == "" and not PG.days.bars[1]:IsShown(), "on the page: a day it didn't watch says nothing (got " .. tostring(PG.days.vals[1].text) .. ")")
check(PG.three.vals[4].text == "" and PG.three.vals[16].text == "700", "and a block it didn't watch (got " .. tostring(PG.three.vals[4].text) .. ")")
-- the line where a day starts: dashed and dim, not solid white (it was the hairline's colour at 0.9)
CW.UI.ShowChart(rows[1], "week")
local mid = nil
for _, l in ipairs(PG.three.days) do if l:IsShown() then mid = l end end
check(mid and mid.style == "dash" and mid.n > 5 and mid.bits[1].rgba[4] <= 0.3, "a day's start on the 3 hours: dashed, dim (got " .. tostring(mid and mid.bits[1].rgba[4]) .. ")")
-- how each hour was watched (MW.ForgeCover, 8 Dec 2026): only close scans count; a block with nothing but a long gap
-- between scans says "?", where it said 0 (Mechanical Repair Kit: "these times that show literally 0 sales are
-- probably just wrong"); one nobody scanned says nothing
local realFC = MW.ForgeCover
local c2 = {}
for h = 1, 49 do c2[h] = counts[h] end
c2[12] = 999          -- a long gap's spread: not counted
local marks = {}
for h = 1, 49 do marks[h] = 0 end
marks[2] = 2          -- block 1: one hour of three close
for h = 11, 13 do marks[h] = 1 end   -- block 4: a long gap only
for h = 47, 49 do marks[h] = 2 end   -- block 16, now: close
MW.ForgeHours = function(id) if id == 2853 then return T0, c2, 55 end end
MW.ForgeCover = function() return T0, marks end
local fc = MC.ForgeSeries(2853, now)
check(fc.blocks[16].sold == 700 and not fc.blocks[16].guess, "close hours: counted (got " .. tostring(fc.blocks[16].sold) .. ")")
check(fc.blocks[4].sold == nil and fc.blocks[4].guess, "a long gap only: no count, a guess (got " .. tostring(fc.blocks[4].sold) .. ")")
check(fc.blocks[2].sold == nil and not fc.blocks[2].guess, "nobody scanning: blank, not a guess")
check(fc.blocks[1].sold == 300 and fc.blocks[1].part, "one hour of three close: counted, pale")
CW.UI.ShowChart(rows[1], "week")
check(PG.three.vals[4].text == "?" and not PG.three.bars[4]:IsShown(), "on the page: \"?\" over a long gap (got " .. tostring(PG.three.vals[4].text) .. ")")
check(PG.three.vals[2].text == "" and PG.three.vals[16].text == "700", "nothing where nobody scanned (got " .. tostring(PG.three.vals[2].text) .. ")")
-- a day with only long gaps: "?"
for h = 1, 49 do marks[h] = (h >= 47) and 2 or 1 end
local fg = MC.ForgeSeries(2853, now)
local gd
for i, dd in ipairs(fg.days) do if dd.guess then gd = i end end
CW.UI.ShowChart(rows[1], "week")
check(gd and PG.days.vals[gd].text == "?", "a day with only long gaps: \"?\" (got " .. tostring(gd and PG.days.vals[gd].text) .. ")")
MW.ForgeCover = realFC
-- read from the brain: a digit for each of its 168 hours, or nothing at all
local realBrain = MW.Brain
MW.Brain = { at = 1, covers = { [MW.MarketKey()] = ("%d"):format(T0) .. ":" .. string.rep("1", 167) .. "2" } }
local rc0, rmarks = MW.ForgeCover()
check(rc0 == T0 and rmarks and #rmarks == 168 and rmarks[168] == 2 and rmarks[1] == 1, "the brain's covers, read")
MW.Brain = { at = 2, covers = { [MW.MarketKey()] = ("%d"):format(T0) .. ":" .. string.rep("1", 167) } }
check(MW.ForgeCover() == nil, "an hour short: not used")
MW.Brain = { at = 3, covers = { [MW.MarketKey()] = ("%d"):format(T0) .. ":" .. string.rep("1", 167) .. "3" } }
check(MW.ForgeCover() == nil, "a mark it doesn't know: not used")
MW.Brain = realBrain
MW.ForgeHours = realFH
CW.UI.ShowChart(rows[1], "week")
-- a page taller than the screen is drawn smaller, to fit; one that fits, full size
local CF = MarketwrightCharts
local realUIH = UIParent.GetHeight
UIParent.GetHeight = function() return CF:GetHeight() / 2 + MC.SCREEN_ROOM end
CW.UI.ShowChart(rows[1], "week")
check(math.abs((CF.scale or 1) - 0.5) < 0.001, "twice the screen's height: half size (got " .. tostring(CF.scale) .. ")")
UIParent.GetHeight = function() return 2000 end
CW.UI.ShowChart(rows[1], "week")
check(CF.scale == 1, "room to spare: full size")
UIParent.GetHeight = realUIH
-- where it opens beside the window that asked: right of it, else left, else under, else over; put there, not attached
-- (the owner, 6 Dec 2026: "i dont want windows to be straight up linked")
local function at(xy, wx, wy) return xy[1] == wx and xy[2] == wy end
check(at({ MC.Spot(100, 400, 660, 900, 560, 700, 1920, 1080) }, 666, 900), "room on the right: right of it, tops level")
check(at({ MC.Spot(1300, 400, 1860, 900, 560, 700, 1920, 1080) }, 734, 900), "none on the right: left of it")
check(at({ MC.Spot(300, 800, 860, 1000, 560, 700, 1366, 1080) }, 300, 794), "none either side: under it")
check(at({ MC.Spot(300, 100, 860, 300, 560, 700, 1366, 1080) }, 300, 1006), "none under: over it")
check(at({ MC.Spot(400, 200, 960, 900, 560, 700, 1366, 1080) }, 806, 900), "room for none: the side with the most, overlapping least")
check(at({ MC.Spot(100, 0, 660, 500, 560, 700, 1920, 1080) }, 666, 700), "kept on screen: its top no lower than its height")
local asker = CreateFrame("Frame", "AskerFrame", UIParent)
asker:SetPoint("TOPLEFT")
asker.GetLeft, asker.GetBottom, asker.GetRight, asker.GetTop = function() return 100 end, function() return 400 end, function() return 660 end, function() return 900 end
asker.GetEffectiveScale = function() return 1 end
local realUW, realUH2, realCFS = UIParent.GetWidth, UIParent.GetHeight, CF.GetEffectiveScale
UIParent.GetWidth, UIParent.GetHeight = function() return 1920 end, function() return 1080 end
CF.GetEffectiveScale = function() return 1 end
CF:Hide()
MC.Show(2853, { anchor = asker }, "week")
local p1, rel, p2, px, py = CF:GetPoint()
check(#CF.points == 1 and p1 == "TOPLEFT" and rel == UIParent and p2 == "BOTTOMLEFT" and px == 666 and py == 900,
  "opened beside the asker, placed on the screen and not attached to it (got " .. tostring(p1) .. " " .. tostring(rel == asker and "asker" or rel == UIParent and "screen" or rel) .. " " .. tostring(px) .. ", " .. tostring(py) .. ")")
UIParent.GetWidth, UIParent.GetHeight, CF.GetEffectiveScale = realUW, realUH2, realCFS
asker:Hide()
-- any item: its own chart, opened from a right-click at the auction house, Ctrl+right-click anywhere, or /mw price
ITEMS[3355] = { name = "Wild Steelbloom", icon = 1, stack = 20, sell = 1 }
local oldItem = MW.Item
MW.Item = function(id) if id == 3355 then return 1200, 40, 1300, now - 60 end return oldItem(id) end
m.items, m.scanAt = "3355,1200,40,1300\n2853,5000,30,5200", now - 60
MW.I.ResetItems()
local function title()
  for _, fs in ipairs(FONTSTRINGS) do
    if fs:IsVisible() and fs.text and fs:GetParent() and fs:GetParent():GetParent() == _G.MarketwrightCharts and fs.font == GameFontHighlight then return fs.text end
  end
end
local function close() if _G.MarketwrightCharts then MarketwrightCharts:Hide() end end
local function rightClick(owner)
  close()
  TIPITEM, TIPOWNER = 3355, owner
  GameTooltip:Show()
  FireEvent("GLOBAL_MOUSE_DOWN", "RightButton")
  FireEvent("GLOBAL_MOUSE_UP", "RightButton")
  TIPITEM, TIPOWNER = nil, nil
  return MC.Shown() and title() == "Wild Steelbloom"
end
AuctionHouseFrame = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
local ahRow = CreateFrame("Button", nil, CreateFrame("Frame", nil, AuctionHouseFrame))
local bagSlot = CreateFrame("Button", nil, UIParent)
MW.S.ahOpen = true
check(rightClick(ahRow), "right-click an item in the auction house window: its chart")
local line
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text:find("^%d+s lowest$") then line = fs.text end end
check(line == "12s lowest", "its price now, on the price line (got " .. tostring(line) .. ")")
local matHead = false
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and (fs.text == "MATERIALS" or fs.text == "Materials") then matHead = true end end
check(not matHead, "no materials column for something not crafted")
overflow("any item")
check(not rightClick(bagSlot), "a plain right-click in your bags: no chart (it puts it up for sale)")
CTRL = true
check(rightClick(bagSlot), "Ctrl+right-click in your bags: its chart")
ALT = true
check(not rightClick(bagSlot), "Alt with it: no (that's AllAtOnce's)")
ALT = false
-- a recipe: its tooltip ends with the item it makes, and GetItem gives that one; the recipe's own chart opens
ITEMS[6662] = { name = "Recipe: Elixir of Strength", icon = 1, stack = 1, sell = 500 }
ITEMS[2454] = { name = "Elixir of Lion's Strength", icon = 2, stack = 20, sell = 5 }
close()
TIPITEM, TIPOWNER = 2454, ahRow
GameTooltip.GetPrimaryTooltipData = function() return { type = 0, id = 6662 } end
GameTooltip:Show()
FireEvent("GLOBAL_MOUSE_DOWN", "RightButton")
FireEvent("GLOBAL_MOUSE_UP", "RightButton")
TIPITEM, TIPOWNER = nil, nil
check(MC.Shown() and title() == "Recipe: Elixir of Strength", "Ctrl+right-click a recipe: the recipe's chart (got " .. tostring(title()) .. ")")
GameTooltip.GetPrimaryTooltipData = function() return { type = 2, id = 999 } end   -- not an item: GetItem's
check(rightClick(bagSlot), "a tooltip that isn't an item's: what GetItem says")
GameTooltip.GetPrimaryTooltipData = nil
check(not rightClick(CreateFrame("Button", nil, _G.CraftwrightMoney)), "not over Craftwright's own rows: they open their own")
CTRL = false
MW.S.ahOpen = false
check(not rightClick(ahRow), "the auction house closed: a plain right-click does nothing")
close()
SlashCmdList.MARKETWRIGHT("price Wild Steelbloom")
check(MC.Shown() and title() == "Wild Steelbloom", "/mw price <name>")
close()
SlashCmdList.MARKETWRIGHT("price steel")
check(MC.Shown() and title() == "Wild Steelbloom", "/mw price <part of a name>")
close()
SlashCmdList.MARKETWRIGHT("price |cffffffff|Hitem:2853::::|h[Copper Bracers]|h|r")
check(MC.Shown() and title() == "Copper Bracers", "/mw price <link>")
MC.Show(3355, nil, "days")
overflow("any item, 3 days")
print(fails == 0 and "CHARTS OK" or ("CHARTS FAILS " .. fails))
