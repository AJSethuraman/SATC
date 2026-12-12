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
check(MC.PageLines(MC.Panel(858))[1][2] == "Lowest 1s 15c: high, 15% over its usual lowest 1s.", "high: said")
NOW[1] = 100 check(MC.PageLines(MC.Panel(858))[1][2] == "Lowest 1s: at its usual lowest 1s.", "about usual: said")
NOW[1] = 80

-- selling: a copper under the lowest; at your share (1 in 4: three others near the lowest) a stack of 5 goes in
-- 5 / 150 a day = 48 minutes
p = MC.Panel(858)
check(p.sellAt == 79 and not p.sellIsMine, "list at 79c (got " .. tostring(p.sellAt) .. ")")
check(math.abs(p.share - 0.25) < 1e-9 and p.sellUnits == 5 and math.abs(p.sellHours - 0.8) < 1e-9, "5 at a quarter of 600 a day: 48 minutes")
local stackLine
for _, l in ipairs(MC.PageLines(p)) do if l[2]:find("^A stack") then stackLine = l[2] end end
check(stackLine == "A stack of 5: est. 48 minutes to sell at 1 in 4 sales (3 others near the lowest).", "none of yours up: a stack, said once (got "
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
local frame = _G.MarketwrightCharts
local function Texts()
  local t, e, fss = {}, {}, {}
  for _, fs in ipairs(FONTSTRINGS) do
    if fs:IsVisible() and fs.text and fs.text ~= "" then t[#t + 1] = fs.text e[fs.text] = (e[fs.text] or 0) + 1 fss[#fss + 1] = fs end
  end
  return table.concat(t, " | "), e, fss
end
local function Fits(fss, where)
  for _, fs in ipairs(fss) do
    if fs.boxW and fs:GetUnboundedStringWidth() > fs.boxW + 0.5 then fails = fails + 1 print(("OVERFLOW (%s) %q width %.0f > box %d"):format(where, fs.text, fs:GetUnboundedStringWidth(), fs.boxW)) end
    if fs.text:find("%.%.%.$") then fails = fails + 1 print("FAIL: cut (" .. where .. "): " .. fs.text) end
  end
end
-- the table first: the page's words, each a line of its own, whole (the owner: the full sentences were "too wordy")
MC.Show(858, nil, "table")
frame = _G.MarketwrightCharts
local tx, ex, fss = Texts()
check(ex["Lowest 80c: cheap, 20% under its usual lowest 1s."], "the price and its verdict")
check(ex["Typical 88c, the middle of the cheapest 15%."], "typical, and what it means")
check(ex["Ran 80c to 1s 10c over 5 days."], "the range")
check(ex["300 listed, est. 600 sell a day: est. 12 hours to sell out."], "the supply")
check(ex["12 listed at 82c; 3 cheaper listings (26 items), as of 8 min ago."], "yours")
check(ex["List at 79c, 1c under the lowest."], "to sell: the price and how far under")
check(ex["Your 12: est. 2 hours to sell at 1 in 4 sales (3 others near the lowest)."], "how fast, and the share it assumes")
check(ex["Flip under 25c (vendor price): not now, lowest 80c."], "to flip")
check(ex["Resell under 95c (usual lowest 1s less the 5% cut): buy now, lowest 80c."], "to resell: buy now")
check(tx:find("CAUTION", 1, true) and tx:find("Sales estimate, use with care:", 1, true) and tx:find("almost none sold.", 1, true),
  "the caution, whole, over more than one line")
check(ex["LOWEST"] and ex["TYPICAL"] and ex["1s 10c"] and not ex["SELL"], "the table, not the decision page")
check(ex["SOLD: estimated from the hours scanned. YOURS: what you sold."], "the table's note")
Fits(fss, "table")
-- the decision page (Week): three cards first, then where the price sits, the sales, how fast and yours, the price
MC.Show(858, nil, "week")
tx, ex, fss = Texts()
local cards = MC.cards
check(cards[1][1] == "SELL" and cards[1][2] == "List at 79c" and cards[1][3] == "1c under the lowest. Your 12: est. 2 hours to sell.",
  "SELL: list at 79c, and how long yours take (got " .. tostring(cards[1][2]) .. " / " .. tostring(cards[1][3]) .. ")")
check(cards[2][1] == "BUY TO RESELL" and cards[2][2] == "Buy now" and cards[2][3] == "Lowest 80c, under its usual lowest 1s less the cut.",
  "no recipe: whether to buy to resell (got " .. tostring(cards[2][2]) .. ")")
check(cards[3][1] == "CHEAP NOW?" and cards[3][2] == "Cheap" and cards[3][3] == "20% under its usual lowest 1s.", "cheap now (got " .. tostring(cards[3][2]) .. ")")
check(ex["SELL"] and ex["List at 79c"] and ex["BUY TO RESELL"] and ex["Buy now"] and ex["CHEAP NOW?"] and ex["Cheap"], "the cards on screen")
check(tx:find("Sales estimate, use with care:", 1, true) and tx:find("almost none sold.", 1, true), "the caution under the cards, whole")
check(not ex["PRICE NOW"] and not ex["LOWEST"], "none of the table's words")
-- where the price sits: the list price, the lowest; the biggest pile (81c and 82c: 32). No vendor mark: the owner, 7 Dec
-- 2026, "in 'where the price sits' i think the vendor line is not that useful" (the cards still say what a vendor pays)
local L = MC.line
check(L and #L.marks == 2, "two marks: list, lowest (typical isn't a tenth over) (got " .. tostring(L and #L.marks) .. ")")
check(ex["WHERE THE PRICE SITS"] and ex["list 79c"] and ex["80c lowest"], "the marks' words")
check(not ex["25c vendor"], "no vendor mark")
check(ex["32 at 81c: the wall"], "the biggest pile, called the wall as in the mockup (got " .. tx:sub(1, 400) .. ")")
local piled = 0
for _, n in ipairs(L.piles) do piled = piled + n end
check(piled == 43 and L.over.n == 0, "every listing piled on the line (got " .. piled .. ")")
-- a listing far over every mark is counted off the line, not piled at the top
local far = MC.PriceLine({ low = 80, sellAt = 79 }, { { n = 50, each = 80 }, { n = 2, each = 5000 } })
local farPiled = 0
for _, n in ipairs(far.piles) do farPiled = farPiled + n end
check(farPiled == 50 and far.over.n == 2 and far.over.top == 5000, "2 at 50s: off the line (got " .. farPiled .. " piled, " .. far.over.n .. " over)")
-- the sales: this PC's, each day; none counted each 3 hours: said, no empty axes
check(ex["SOLD EACH DAY, THIS WEEK"] and ex["from this PC's scans"], "sold each day, and where from")
check(ex["today"] and ex["Mon"] or ex["Tue"], "the days under the bars, today last")
check(ex["SOLD EACH 3 HOURS, LAST 2 DAYS"] and ex["None counted in the last 2 days yet."], "no 3 hours counted: said in the box")
-- how fast it sells, and yours
check(ex["HOW FAST IT SELLS"] and ex["Est: 600 a day"] and ex["300 listed"] and ex["est. gone in 12 hours"], "how fast")
check(ex["YOURS"] and ex["12 listed at 82c"], "yours")
check(tx:find("3 cheaper ahead of yours, as of 8 min ago.", 1, true), "where yours stand")
-- the price this week: its key, the scale, each day's lowest over its dot
check(ex["PRICE, THIS WEEK"] and ex["Lowest"] and ex["Typical"] and not ex["Craft cost"], "the price graph's key, no craft cost without one")
check(ex["1s 20c"] and ex["95c"] and ex["1s 10c"], "the scale and each day's lowest")
-- drawn as the mockup has it (the owner, 6 Dec 2026: "the in game just looks so much worse")
local PG = MC.pg
local ref = PG.price.refs and PG.price.refs[1]
check(ref and ref.line:IsShown() and ref.line.v == 79 and ref.line.style == "dash" and ref.line.n > 10 and ref.fs.text == "79c" and ex["List at"],
  "list at: dashed across the price graph, 79c at its left, in the key (got " .. tostring(ref and ref.fs.text) .. ")")
check(PG.price.lo <= 79, "the scale stretched to take it in (got " .. tostring(PG.price.lo) .. ")")
local gridA = 0
for _, g in ipairs(PG.price.grid) do if g:IsShown() then gridA = math.max(gridA, g.rgba[4]) end end
check(gridA > 0 and gridA <= 0.2, "the price's grid lines a hairline, not solid white (alpha " .. gridA .. ")")
local styles = {}
for _, e in ipairs(PG.line.marks) do
  if e.fs:IsShown() then styles[e.fs.text] = e.dash:IsShown() and e.dash.style or (e.line:IsShown() and "solid") or "none" end
end
check(styles["80c lowest"] == "solid" and styles["list 79c"] == "solid",
  "the lowest and list solid (got " .. tostring(styles["80c lowest"]) .. ", " .. tostring(styles["list 79c"]) .. ")")
local wallK = MC.line.wall.k
local wallA, pileA = nil, nil
for k, t in ipairs(PG.line.piles) do
  if t:IsShown() then if k == wallK then wallA = t.rgba[4] else pileA = t.rgba[4] end end
end
check(wallA == 1 and pileA and pileA < 0.8, "the wall bright, the small piles dimmer (got " .. tostring(wallA) .. ", " .. tostring(pileA) .. ")")
local typed = MC.PriceLine({ low = 80, typical = 100, vendor = 25 })
local tStyle = {}
for _, mk in ipairs(typed.marks) do tStyle[mk.label] = mk.style or "solid" end
check(tStyle["1s typical"] == "dot" and tStyle["80c lowest"] == "solid" and not tStyle["25c vendor"], "typical dotted, no vendor mark")
check(PG.fast.sub[1]:IsShown() and not PG.fast.sub[2]:IsShown(), "how fast: one line of words, then its bar under it")
PG.fast.Set("HOW FAST IT SELLS", "Est: 9 a day", "From the Forge: every copy's scans, 21 hours watched, and more words than one line holds by far.")
check(PG.fast.sub[1]:IsShown() and not PG.fast.sub[2]:IsShown(), "a long line still one line: it ran into the bar under it")
MC.Show(858, nil, "week")
check(PG.fast.bar.rgba[4] <= 0.2, "a neutral card's bar a hairline, not solid white (alpha " .. tostring(PG.fast.bar.rgba[4]) .. ")")
check(PG.days.rule and PG.days.scale[1]:IsShown() and PG.days.scale[1].text == MC.Short(PG.days.rule) and PG.days.grid[1].rgba[4] <= 0.2,
  "sold each day: a faint line at a round number, its count at the right (got " .. tostring(PG.days.rule) .. ")")
local soFar = false
for _, fs in ipairs(PG.days.labels) do if fs:IsShown() and fs.text:find("^so far, %d+h$") then soFar = true end end
check(soFar, "so far, Nh under today")
check(MC.Round(28000) == 20000 and MC.Round(1000) == 500 and MC.Round(60) == 50 and MC.Round(3) == 2 and MC.Round(1) == nil,
  "a round number under 90% of the tallest: 20k for 28k, 500 for 1k, 50 for 60, 2 for 3 (got " .. tostring(MC.Round(28000)) .. ", " .. tostring(MC.Round(1000)) .. ")")
local pw = PG.priceWeek
-- an item with prices only the last 2 days: the week's graph starts at the first of them, not with 4 empty days
MW.NoteDaily("859,120,50,130", At(today - 2))
MW.NoteDaily("859,125,50,135", At(today - 1))
MC.Show(859, nil, "week")
local pw2 = MC.pg.priceWeek
check(pw2 and #pw2 == 3 and pw2[1].low == 120 and pw2[1].day == today - 2, "2 days of prices: the week's graph from the first (got " .. tostring(pw2 and #pw2) .. " days)")
MC.Show(858, nil, "week")
tx, ex, fss = Texts()
local nWithLow = 0
for _, dd in ipairs(pw or {}) do if dd.low then nWithLow = nWithLow + 1 end end
check(pw and pw[1].low ~= nil and nWithLow >= 2, "the week's price from its first day with a price (got " .. tostring(pw and #pw) .. " days, " .. nWithLow .. " priced)")
Fits(fss, "week")
check(frame.h and frame.h > 600, "the window holds the page (height " .. tostring(frame.h) .. ")")
-- the last 3 days: the same page, the price at each scan
MC.Show(858, nil, "days")
tx, ex, fss = Texts()
check(ex["SELL"] and ex["PRICE, LAST 3 DAYS"] and not ex["PRICE, THIS WEEK"], "3 days: the page, the price over 3 days")
Fits(fss, "days")
-- with the Forge's every-scan prices: each scan on the typical line, a spike in the middle included
local hiBefore = PG.price.dataHi
local realScans = MW.ForgeScans
MW.ForgeScans = function(id) if id == 858 then return { { SERVER - 7200, 90 }, { SERVER - 3600, 150 }, { SERVER - 1800, 92 } } end end
MC.Show(858, nil, "days")
check(PG.forgeScans and PG.price.dataHi == 150 and hiBefore < 150, "the Forge's scans drawn, its 1s 50c spike too (got " .. tostring(PG.price.dataHi) .. ")")
tx, ex = Texts()
check(not PG.supplyShown and not PG.supply:IsShown() and not ex["LISTED, LAST 3 DAYS"], "no listed counts from the Forge: no supply graph")
-- with each scan's listed count: the supply under the price, at the same times, as counts not gold
MW.ForgeScans = function(id) if id == 858 then return { { SERVER - 7200, 90, 1200 }, { SERVER - 3600, 150, 400 }, { SERVER - 1800, 92, 2400 } } end end
MC.Show(858, nil, "days")
tx, ex, fss = Texts()
check(PG.supplyShown and PG.supply:IsShown() and ex["LISTED, LAST 3 DAYS"], "the supply graph, headed LISTED")
check(PG.supply.dataLo == 400 and PG.supply.dataHi == 2400, "from 400 to 2,400 listed (got " .. tostring(PG.supply.dataLo) .. " to " .. tostring(PG.supply.dataHi) .. ")")
check(ex["2.4k"] and not ex["24s"], "the counts read as counts, not gold")
Fits(fss, "days with supply")
MW.ForgeScans = realScans
-- the week: each day's listed, from the Forge's days
local realDays = MW.ForgeDays
local ud = math.floor(SERVER / 86400)
MW.ForgeDays = function(id) if id == 858 then return { { ud - 2, 100, 300 }, { ud - 1, 100, 500 }, { ud, 100, 900 } } end end
MC.Show(858, nil, "week")
tx, ex, fss = Texts()
check(PG.supplyShown and ex["LISTED, THIS WEEK"] and PG.supply.dataHi == 900, "the week: each day's listed (got " .. tostring(PG.supply.dataHi) .. ")")
Fits(fss, "week with supply")
MW.ForgeDays = realDays
-- the window remembers, and the Week button switches back
MC.Show(858, nil, "table")
MC.Show(858)
tx, ex = Texts()
check(ex["LOWEST"] and not ex["SELL"], "shown again: the table still")
frame.weekBtn = nil
for _, f in ipairs(ALLFRAMES) do if rawget(f, "text") and type(f.text) == "table" and f.text.text == "Week" then frame.weekBtn = f end end
check(frame.weekBtn and frame.weekBtn:IsVisible(), "a Week button")
if frame.weekBtn then frame.weekBtn.scripts.OnClick(frame.weekBtn) end
tx, ex, fss = Texts()
check(ex["SELL"] and ex["SOLD EACH DAY, THIS WEEK"] and not ex["LOWEST"], "Week: the page back")
Fits(fss, "week again")

-- a vendor paying more than listing nets: SELL says vendor it, and the vendor beats the lowest: flip it
ITEMS[858].sell = 90
MC.Show(858)
check(MC.cards[1][2] == "Vendor it" and MC.cards[1][3] == "A vendor pays 90c, more than listing nets.", "a vendor pays more: vendor it")
check(MC.cards[3][1] == "FLIP" and MC.cards[3][2] == "Flip it" and MC.cards[3][3] == "A vendor pays 90c. The lowest is 80c.", "and flip it")
ITEMS[858].sell = 25
-- against crafting it (Craftwright's cost): craft it, the margin on the line
MC.Show(858, { cost = function(price) local l = price(2840) return l and l * 2 end }, "week")
tx, ex, fss = Texts()
check(MC.cards[2][1] == "CRAFT OR BUY" and MC.cards[2][2] == "Craft it" and MC.cards[2][3] == "60c in materials. Buying costs 80c. +15c each after the cut.",
  "materials 60c: craft it, +15c (79c less the cut, less 60c) (got " .. tostring(MC.cards[2][3]) .. ")")
check(ex["60c to craft"] and ex["your margin: 15c each"] and ex["Craft cost"], "the craft's mark, the margin, and its cost in the price key")
Fits(fss, "craft")
NOW[1] = 50
MC.Show(858, { cost = function(price) local l = price(2840) return l and l * 2 end }, "week")
check(MC.cards[2][2] == "Buy it" and MC.cards[2][3] == "Buying costs 50c, under the 60c in materials.", "the lowest under the materials: buy it")
NOW[1] = 80
-- bought out a moment ago (MW.History.Reset): the third card says so
local realReset = MW.History.Reset
MW.History.Reset = function(id) if id == 858 then return { t = SERVER - 300, from = 30, to = 80, gone = 11000, before = 11400 } end end
MC.Show(858)
check(MC.cards[3][2] == "Bought out" and MC.cards[3][3] == MW.Commas(11000) .. " at 30c gone 5 min ago. It may fall back.", "bought out: said (got " .. tostring(MC.cards[3][3]) .. ")")
MW.History.Reset = realReset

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
tx, ex = Texts()
check(MC.cards[1][2] == "No price yet" and MC.cards[1][3] == "Not scanned yet.", "an item never scanned")
check(ex["No prices seen yet."], "no price graph: said in its box, no empty axes")
-- listed, with no hours of scans behind it yet: said so, not "0 hours"
local keepDays = m.days
m.days = {}
MW.Item = function(id) if id == 2840 then return 30, 500, 32, SERVER - 60 end end
MC.Show(2840, nil, "week")
tx, ex, fss = Texts()
check(ex["Not counted yet"] and ex["Takes two scans a few hours apart."] and ex["500 listed"], "no scans: not counted yet, not 0 a day")
check(ex["No sales counted yet."], "no days counted: said in the box")
check(ex["One look so far: 30c lowest, 32c typical."], "one price so far: said, the graph waits")
Fits(fss, "no scans")
m.days = keepDays

print(fails == 0 and "PAGE OK" or ("PAGE FAILS " .. fails))
