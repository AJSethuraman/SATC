-- An item's page in Marketwright: its price now against its usual, how fast what's up sells, where yours stand, what
-- to list at, what's worth buying to flip, resell or instead of crafting, a caution on the sales figure, and its days
-- as graphs (the week, the last 3 days) or a table. Every line fits its box, whole.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[858] = { name = "Lesser Healing Potion", icon = 1, stack = 5, sell = 25 }
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
local MC = MW.Charts
-- commodities take copper here
C_AuctionHouse = { SupportsCopperValues = function() return true end, MakeItemKey = function(id) return { itemID = id } end,
                   GetItemKeyInfo = function() return { isCommodity = true } end }
local today = MW.Today()
local function At(d) local t = d * 86400 + 12 * 3600 while MW.DayOf(t) > d do t = t - 3600 end while MW.DayOf(t) < d do t = t + 3600 end return t end
local m = MW.I.Market()
-- six days scanned (none 2 days ago): the lowest 1s, 1s 10c, 90c, ..., the usual (the middle) 1s
local lows = { [1] = 100, [3] = 110, [4] = 90, [5] = 100, [6] = 95 }
for k, low in pairs(lows) do
  MW.NoteDaily("858," .. low .. ",200," .. (low + 10), At(today - k))
  m.days[today - k] = { h = 10, s = { [858] = 50 } }
end
-- now: 80c lowest (20% under), 300 up, 3 others near the lowest; 600 sell a day
local NOW = { 80, 300, 88, SERVER - 60, 3 }
MW.Item = function(id) if id == 858 then return NOW[1], NOW[2], NOW[3], NOW[4], NOW[5] elseif id == 2840 then return 30, 500, 32, SERVER - 60 end end
MW.SoldPerDay = function(id) if id == 858 then return 600, 50 end end

local p = MC.Panel(858)
check(p.usual == 100, "its usual lowest: the middle of the days' lowest, 1s (got " .. tostring(p.usual) .. ")")
check(p.verdict == "cheap" and math.abs(p.off + 0.2) < 1e-9, "80c against 1s: cheap, 20% under")
check(p.rangeLo == 80 and p.rangeHi == 110 and p.rangeDays == 5, "its lowest ran 80c to 1s 10c over 5 days")
check(math.abs(p.through - 12) < 1e-9, "300 up at 600 a day: 12 hours (got " .. tostring(p.through) .. ")")
-- the thresholds: 15% under is cheap, 14% isn't; 15% over is high
NOW[1] = 85 check(MC.Panel(858).verdict == "cheap", "85c: cheap")
NOW[1] = 86 check(MC.Panel(858).verdict == "about usual", "86c: about usual")
NOW[1] = 114 check(MC.Panel(858).verdict == "about usual", "1s 14c: about usual")
NOW[1] = 115 check(MC.Panel(858).verdict == "high", "1s 15c: high")
check(MC.PageLines(MC.Panel(858))[1][2] == "Lowest 1s 15c: high, 15% over its usual 1s.", "high: said")
NOW[1] = 100 check(MC.PageLines(MC.Panel(858))[1][2] == "Lowest 1s: about its usual 1s.", "about usual: said")
NOW[1] = 80

-- selling: a copper under the lowest; at your share (1 in 4: three others near the lowest) a stack of 5 goes in
-- 5 / 150 a day = 48 minutes
p = MC.Panel(858)
check(p.sellAt == 79 and not p.sellIsMine, "list at 79c (got " .. tostring(p.sellAt) .. ")")
check(math.abs(p.share - 0.25) < 1e-9 and p.sellUnits == 5 and math.abs(p.sellHours - 0.8) < 1e-9, "5 at a quarter of 600 a day: 48 minutes")
local stackLine
for _, l in ipairs(MC.PageLines(p)) do if l[2]:find("^A stack") then stackLine = l[2] end end
check(stackLine == "A stack of 5 sells in about 48 minutes at 1 in 4 sales (3 others near the lowest).", "none of yours up: a stack, said once (got "
  .. tostring(stackLine) .. ")")
-- buying: a vendor pays 25c (not under it now), to resell under 95c (it is), no crafting cost
check(#p.buy == 2 and p.buy[1].basis == "vendor" and p.buy[1].under == 25 and not p.buy[1].now, "flip: under 25c, not now")
check(p.buy[2].basis == "resell" and p.buy[2].under == 95 and p.buy[2].now, "resell: under 95c (1s less the cut), now")
-- against crafting it: materials 2 bars at their lowest, 60c
p = MC.Panel(858, { cost = function(price) local l = price(2840) return l and l * 2 end })
check(p.buy[3] and p.buy[3].basis == "craft" and p.buy[3].under == 60 and not p.buy[3].now, "crafting costs 60c: buying at 80c isn't cheaper")
-- the days, newest first, a day with nothing scanned left out
check(#p.days == 5 and p.days[1].day == today - 1 and p.days[2].day == today - 3, "5 days in the table, newest first, 2 days ago left out (got " .. #p.days .. ")")

-- yours: 12 up; the last full scan names sellers: yours at 82c, two others' (25 in all) cheaper, one dearer
MW.AH.Listed = function(id) if id == 858 then return 12, SERVER - 3600 end return 0 end
local me = MW.Me():gsub("%-.*$", "")
m.prev = { t = SERVER - 600, enc = "csv", data = "key,count,buyout,minBid,timeLeft,owner\n"
  .. "858,5,400,0,4,Ann\n858,20,1620,0,4,Bob\n858,12,984,0,4," .. me .. "\n858,5,500,0,4,Cy\n8580,5,5,0,4,Zed\n858:12,1,1,0,4,Dee" }
p = MC.Panel(858)
check(p.mine == 12 and p.ours and p.ours.named and p.ours.myEach == 82, "yours at 82c in the scan")
check(p.ours.cheaper == 3 and p.ours.cheaperUnits == 26, "three others' cheaper (26), another item's id not counted (got "
  .. tostring(p.ours.cheaper) .. ", " .. tostring(p.ours.cheaperUnits) .. ")")
check(p.sellUnits == 12, "selling: your 12")
-- the lowest is yours: keep it
NOW[1] = 82
m.prev.t = SERVER - 500
p = MC.Panel(858)
check(p.sellIsMine and p.sellAt == 82, "the lowest is yours: keep 82c (got " .. tostring(p.sellAt) .. ")")
NOW[1] = 80

-- on screen, with a caution on the sales figure, long enough to take two lines
local caution = "Sales estimate, use with care: 63 of 66 came from one 18-minute gap (one buyer or a reseller?), and listings went from 18 to 101 while almost none sold."
MW.SalesEvidence = function(id) if id == 858 then return { line = caution } end end
MC.Show(858)
local frame = _G.MarketwrightCharts
local seen, texts = {}, {}
for _, fs in ipairs(FONTSTRINGS) do
  if fs:IsVisible() and fs.text and fs.text ~= "" then
    seen[#seen + 1] = fs
    texts[#texts + 1] = fs.text
  end
end
local all = table.concat(texts, " ")
-- the page's words in order (a sentence may run over two lines)
local exactLine = {}
for _, t in ipairs(texts) do exactLine[t] = true end
-- each a line of its own, whole (the owner: the full sentences were "too wordy")
check(exactLine["Lowest 80c: cheap, 20% under its usual 1s."], "the price and its verdict")
check(exactLine["Typical 88c, the middle of the cheapest 15%."], "typical, and what it means")
check(exactLine["Ran 80c to 1s 10c over 5 days."], "the range")
check(exactLine["300 listed, about 600 sell a day: sells out in about 12 hours."], "the supply")
check(exactLine["12 listed at 82c; 3 cheaper listings (26 items), as of 8 min ago."], "yours")
check(exactLine["List at 79c, 1c under the lowest."], "to sell: the price and how far under")
check(exactLine["Your 12 sell in about 2 hours at 1 in 4 sales (3 others near the lowest)."], "how fast, and the share it assumes")
check(exactLine["Flip under 25c (vendor price): not now, lowest 80c."], "to flip")
check(exactLine["Resell under 95c (usual 1s less the 5% cut): buy now, lowest 80c."], "to resell: buy now")
check(all:find("CAUTION", 1, true) and all:find("Sales estimate, use with care:", 1, true) and all:find("almost none sold.", 1, true),
  "the caution, whole, over more than one line")
-- the graphs (the week, the first time): a key with each, the price scale, and each day's lowest over its dot
local exact = {}
for _, fs in ipairs(seen) do   -- the week's two graphs: not the one of what's listed now (its prices are its own)
  if rawget(fs, "parent") ~= frame.g3 then exact[fs.text] = (exact[fs.text] or 0) + 1 end
end
-- what's listed now at each price: the newest seen (here the scan), where half are cheaper, and how old
local lines3 = {}
for _, t in ipairs(texts) do if t:find("LISTED AT") or t:find("^Half of") or t:find("^From ") then lines3[#lines3 + 1] = t end end
check(table.concat(lines3, " | ") == "LISTED AT EACH PRICE | Half of the 43 listed are 81c or less. | From the scan 8 minutes ago.",
  "what's listed now, in words (got " .. table.concat(lines3, " | ") .. ")")
check(exactLine["Half are cheaper"] and exactLine["Yours"], "its key: yours there, and the middle's line")
-- the bands: cheapest first, yours in them, a few parked far over the rest said apart rather than squashing the bars
local lad = MC.Ladder({ { n = 10, each = 100 }, { n = 30, each = 110, mine = true }, { n = 50, each = 150 }, { n = 5, each = 200 },
                        { n = 5, each = 5000 } })
check(lad.lo == 100 and lad.hi == 150 and lad.total == 100 and lad.middle == 150, "lowest, the 90% price, all of it, the middle")
check(lad.over == 10 and lad.top == 5000, "10 dearer than the graph, up to 50s")
local inBars, mineBars = 0, 0
for _, b in ipairs(lad.bands) do inBars, mineBars = inBars + b.n, mineBars + b.mine end
check(#lad.bands == MC.LADDER_BANDS and inBars == 90 and mineBars == 30, "12 bars, 90 in them, 30 yours")
check(lad.bands[1].n == 10 and lad.bands[3].n == 30 and lad.bands[MC.LADDER_BANDS].n == 50, "each in its own band (got "
  .. lad.bands[1].n .. ", " .. lad.bands[3].n .. ")")
local one = MC.Ladder({ { n = 7, each = 300 } })
check(#one.bands == 1 and one.bands[1].n == 7 and one.middle == 300, "one price: one bar")
check(MC.Ladder({}) == nil, "nothing listed: no graph")
-- a search of it newer than the scan (Marketwright's flips keep the last): that's what's drawn
local F0 = MW.Flips
MW.Flips = { S = { books = { [858] = { t = SERVER, list = { { price = 90, qty = 3, own = true } } } } } }
local L = MC.Listed(858)
check(L and L.from == "search" and #L.lots == 1 and L.lots[1].n == 3 and L.lots[1].mine, "a newer search: its listings")
MW.Flips.S.books[858].t = SERVER - 99999
check(MC.Listed(858).from == "scan", "a search older than the scan: the scan's")
MW.Flips = F0
check(exact["SOLD EACH DAY, THIS WEEK"] and exact["Everyone"] and exact["Yours"], "the sales graph and its key")
check(exact["SOLD EACH 3 HOURS, LAST 2 DAYS"], "and sold each 3 hours under it")
check(exact["PRICE EACH"] and exact["Lowest"] and exact["Typical"] and not exact["Materials"], "the price graph's key, no materials without a cost")
check(exact["1s 20c"] == 1 and (exact["90c"] or 0) == 2, "the scale: 1s 20c at the top, 90c at the bottom (and over Friday's dot)")
check(exact["95c"] == 1 and exact["1s"] == 2 and exact["1s 10c"] == 1, "each day's lowest written over its dot")
check((exact["Wed"] or 0) >= 2 and (exact["Tue"] or 0) >= 2, "the days under both graphs")
check(not exact["LOWEST"], "no table with the graphs")
for _, fs in ipairs(seen) do
  if fs.boxW then
    local wd = fs:GetUnboundedStringWidth()
    if wd > fs.boxW + 0.5 then fails = fails + 1 print(("OVERFLOW %q width %.0f > box %d"):format(fs.text, wd, fs.boxW)) end
  end
  if fs.text:find("%.%.%.$") then fails = fails + 1 print("FAIL: cut: " .. fs.text) end
end
-- the window's height takes the whole page: the note's top inside it
local noteY
for _, fs in ipairs(seen) do if fs.text:find("^Typical: the middle of the cheapest 15%%%.") then noteY = fs.points[1] and fs.points[1][3] end end
check(noteY and -noteY + 14 <= frame.h, "the window holds the page (note at " .. tostring(noteY) .. ", height " .. tostring(frame.h) .. ")")

-- the last 3 days, then the table; the window remembers which, and its buttons switch
local function Texts()
  local t, e = {}, {}
  for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then t[#t + 1] = fs.text e[fs.text] = true end end
  return table.concat(t, " | "), e
end
MC.Show(858, nil, "days")
local tx, ex = Texts()
check(ex["SOLD EACH 6 HOURS"] and ex["PRICE EACH"] and not ex["SOLD EACH DAY, THIS WEEK"] and not ex["SOLD EACH 3 HOURS, LAST 2 DAYS"], "the last 3 days: its graphs")
check(ex["Typical: middle of the cheapest 15%. Blank: no scan. Pale: few scans."], "the 3 days' note")
check(ex["The last 3 days: none seen sold."], "no stretches between scans: none seen sold, not about 0")
MC.Show(858, nil, "table")
tx, ex = Texts()
check(ex["LOWEST"] and ex["TYPICAL"] and ex["1s 10c"] and not ex["PRICE EACH"] and not ex["Everyone"], "the table, no graphs")
check(ex["SOLD: estimated from the hours scanned. YOURS: what you sold."], "the table's note")
MC.Show(858)
tx, ex = Texts()
check(ex["LOWEST"] and not ex["PRICE EACH"], "shown again: the table still")
frame.weekBtn = nil
for _, f in ipairs(ALLFRAMES) do if rawget(f, "text") and type(f.text) == "table" and f.text.text == "Week" then frame.weekBtn = f end end
check(frame.weekBtn and frame.weekBtn:IsVisible(), "a Week button")
if frame.weekBtn then frame.weekBtn.scripts.OnClick(frame.weekBtn) end
tx, ex = Texts()
check(ex["SOLD EACH DAY, THIS WEEK"] and ex["SOLD EACH 3 HOURS, LAST 2 DAYS"] and not ex["LOWEST"], "Week: the graphs back")
for _, fs in ipairs(FONTSTRINGS) do
  if fs:IsVisible() and fs.boxW and fs.text and fs.text ~= "" then
    if fs:GetUnboundedStringWidth() > fs.boxW + 0.5 then fails = fails + 1 print(("OVERFLOW %q"):format(fs.text)) end
    if fs.text:find("%.%.%.$") then fails = fails + 1 print("FAIL: cut: " .. fs.text) end
  end
end

-- a vendor paying more than the lowest brings after the cut: said
ITEMS[858].sell = 90
MC.Show(858)
all = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then all[#all + 1] = fs.text end end
all = table.concat(all, " ")   -- the sentence runs over two lines
check(all:find("A vendor pays 90c, more than this nets after the 5% cut.", 1, true), "a vendor pays more: said")
ITEMS[858].sell = 25

-- yours, when the scan can't say
m.prev.data = "key,count,buyout,minBid,timeLeft,owner\n858,5,400,0,4,\n858,12,984,0,4,"
m.prev.t = SERVER - 400
check(not MC.Panel(858).ours.named, "a scan that doesn't name sellers")
m.prev.t = SERVER - 7200
local said = false
for _, l in ipairs(MC.PageLines(MC.Panel(858))) do if l[1] == "YOURS" and l[2]:find("before you listed them", 1, true) then said = true end end
check(said, "a scan from before you listed them")

-- Your sales after it: its own pieces back, the page's gone
MC.ShowMySales()
all = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then all[#all + 1] = fs.text end end
all = table.concat(all, " | ")
check(all:find("Your sales: the last week", 1, true) and all:find("GOLD A DAY", 1, true), "your sales")
check(not all:find("PRICE NOW", 1, true) and not all:find("LOWEST", 1, true) and not all:find("lowest is 80c", 1, true)
  and not all:find("PRICE EACH", 1, true) and not all:find("Everyone", 1, true) and not all:find("|Week|", 1, true)
  and not all:find("%u%l%l %u%l%l %d"), "the page's pieces hidden")
-- and back: nothing of Your sales left on the page
MC.Show(858)
all = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then all[#all + 1] = fs.text end end
all = table.concat(all, " | ")
check(not all:find("GOLD A DAY", 1, true) and not all:find("MOST GOLD", 1, true), "Your sales' pieces hidden on the page")

-- not in a scan: says so
MW.Item = function() return nil end
MW.SoldPerDay = function() return nil, 0 end
MC.Show(2840)
all = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then all[#all + 1] = fs.text end end
all = table.concat(all, " | ")
check(all:find("Not scanned yet.", 1, true), "an item never scanned")
-- listed, with no hours of scans behind it yet: said so, not "0 hours"
local keepDays = m.days
m.days = {}
MW.Item = function(id) if id == 2840 then return 30, 500, 32, SERVER - 60 end end
MC.Show(2840, nil, "week")
all = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then all[#all + 1] = fs.text end end
all = table.concat(all, " ")
check(all:find("500 listed. No scans yet to count sales from.", 1, true) and not all:find("(0 so far)", 1, true), "no scans: not \"0 so far\"")
check(all:find("This week: no scans yet to count sales from.", 1, true), "the week with no scans: said, not 0 in 0 hours")
m.days = keepDays

print(fails == 0 and "PAGE OK" or ("PAGE FAILS " .. fails))
