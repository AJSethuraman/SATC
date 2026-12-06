-- An item's page in Marketwright: its price now against its usual, how fast what's up sells, where yours stand, what
-- to list at, what's worth buying to flip, resell or instead of crafting, a caution on the sales figure, and its days
-- as a table. Every line fits its box, whole.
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
NOW[1] = 80

-- selling: a copper under the lowest; at your share (1 in 4: three others near the lowest) a stack of 5 goes in
-- 5 / 150 a day = 48 minutes
p = MC.Panel(858)
check(p.sellAt == 79 and not p.sellIsMine, "list at 79c (got " .. tostring(p.sellAt) .. ")")
check(math.abs(p.share - 0.25) < 1e-9 and p.sellUnits == 5 and math.abs(p.sellHours - 0.8) < 1e-9, "5 at a quarter of 600 a day: 48 minutes")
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
check(all:find("Lowest 80c, typical 88c: cheap, 20% under its usual 1s.", 1, true), "the price and its verdict")
check(all:find("Its lowest ran 80c to 1s 10c over 5 days.", 1, true), "the range")
check(all:find("300 up, about 600 sell a day: what's up sells through in about 12 hours.", 1, true), "the supply")
check(all:find("12 up. In the scan", 1, true) and all:find("3 listings (26) cheaper.", 1, true), "yours")
check(all:find("List at 79c, a step under the lowest.", 1, true), "to sell")
check(all:find("To flip: under 25c, what a vendor pays.", 1, true), "to flip")
check(all:find("The lowest, 80c, is under it.", 1, true), "to resell: the lowest is under it")
check(all:find("CAUTION", 1, true) and all:find("Sales estimate, use with care:", 1, true) and all:find("almost none sold.", 1, true),
  "the caution, whole, over more than one line")
check(not all:find("MATERIALS", 1, true), "no materials column without a crafting cost")
check(all:find("LOWEST", 1, true) and all:find("1s 10c", 1, true), "the days' table")
for _, fs in ipairs(seen) do
  if fs.boxW then
    local wd = fs:GetUnboundedStringWidth()
    if wd > fs.boxW + 0.5 then fails = fails + 1 print(("OVERFLOW %q width %.0f > box %d"):format(fs.text, wd, fs.boxW)) end
  end
  if fs.text:find("%.%.%.$") then fails = fails + 1 print("FAIL: cut: " .. fs.text) end
end
-- the window's height takes the whole page: the note's top inside it
local noteY
for _, fs in ipairs(seen) do if fs.text:find("^SOLD: about how many") then noteY = fs.points[1] and fs.points[1][3] end end
check(noteY and -noteY + 14 <= frame.h, "the window holds the page (note at " .. tostring(noteY) .. ", height " .. tostring(frame.h) .. ")")

-- a vendor paying more than the lowest brings after the cut: said
ITEMS[858].sell = 90
MC.Show(858)
all = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then all[#all + 1] = fs.text end end
all = table.concat(all, " | ")
check(all:find("A vendor pays 90c, more than that brings after the cut.", 1, true), "a vendor pays more: said")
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
check(not all:find("PRICE NOW", 1, true) and not all:find("LOWEST", 1, true) and not all:find("Lowest 80c", 1, true)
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
check(all:find("Not in a scan yet.", 1, true), "an item never scanned")

print(fails == 0 and "PAGE OK" or ("PAGE FAILS " .. fails))
