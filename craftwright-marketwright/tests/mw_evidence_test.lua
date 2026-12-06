-- How far a sales figure can be trusted (Marketwright.SalesEvidence): most of it from one gap between scans, under a
-- day of scans, listings piling up after the sales, a handful listed, the cheap ones gone at once. And each scan's
-- gap keeping the lowest and listed before and after it, for the items it counted several sales of.
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local after0 = C_Timer.After
C_Timer.After = function(d, fn) return after0(d > 0 and d or 1 / 60, fn) end
REPL = {}
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.ReplicateItems = function() C_Timer.After(1, function() FireEvent("REPLICATE_ITEM_LIST_UPDATE") end) end
C_AuctionHouse.GetNumReplicateItems = function() return #REPL end
C_AuctionHouse.GetReplicateItemInfo = function(i)
  local r = REPL[i + 1]
  if not r then return nil end
  return "name", 1, r[2], 1, true, 1, 1, 0, 0, r[3], 0, false, nil, r[5], r[5], 0, r[1], true
end
C_AuctionHouse.GetReplicateItemTimeLeft = function(i) return REPL[i + 1][4] end
C_EncodingUtil = { CompressString = function(s) return s end, EncodeBase64 = function(s) return s end, DecodeBase64 = function(s) return s end, DecompressString = function(s) return s end }
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "Settings.lua" }) do
  local chunk = loadfile(MW_ROOT .. "/" .. f)
  if chunk or f ~= "Charts.lua" then assert(chunk, f)("Marketwright", {}) end
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(30)
local m = MW.I.Market()

-- a scan's gap keeps, for the items it counted several sales of, the lowest and listed before and after
local function scan(rows)
  REPL = rows
  MarketwrightDB.lastRequest = 0
  FireEvent("AUCTION_HOUSE_SHOW") Advance(60)
  FireEvent("AUCTION_HOUSE_CLOSED")
end
scan({ { 9999, 10, 1000, 4, "" }, { 9999, 10, 1000, 4, "" }, { 9999, 10, 1000, 4, "" }, { 9999, 10, 5000, 4, "" }, { 9998, 2, 200, 4, "" }, { 9998, 2, 200, 4, "" } })
SERVER = SERVER + 1800 NOW = (NOW or 0) + 1800
scan({ { 9999, 10, 5000, 4, "" }, { 9999, 20, 10000, 4, "" }, { 9998, 2, 200, 4, "" } })
local pr
for _, p in pairs(m.pairs or {}) do if p.b == m.scanAt then pr = p end end
check(pr and pr.look == "9999:100:40:500:30", "the gap keeps 9999: 1c... 100 each and 40 up before, 500 and 30 after (got " .. tostring(pr and pr.look) .. ")")
check(pr and not (pr.look or ""):find("9998", 1, true), "an item with 2 sold: not kept")
check(MW.PairLook(nil, "x", {}) == nil and MW.PairLook("a", "b", { [5] = 2 }) == nil, "nothing to keep: nil")
local pairText = MW.I.SoldFromText and true
check(pairText, "pairs still read as before")

-- now the figures, set by hand: today 30 hours of scans
local now = GetServerTime()
local today = MW.DayOf(now)
for d in pairs(m.days) do m.days[d] = nil end
m.days[today] = { h = 30, s = { [4596] = 66, [2589] = 40, [1710] = 20, [3385] = 30, [3386] = 30, [4597] = 66 } }
m.pairs = {}
local function gap(id, a, b, sold, look) m.pairs[id] = { a = a, b = b, by = "x", enc = "csv", data = sold, v = MW.I.SALES_V, look = look } end
local A = now - 3 * 3600
-- Minor Discolored Healing Potion: 63 in one 18-minute gap, the cheap ones (55c) gone and 75s the lowest after, 18 up
-- then; 3 since, and now 101 up
gap("me@1", A, A + 18 * 60, "4596:63,4597:63", "4596:55:40:7500:18,4597:55:40:7500:18")
gap("bob@1", A + 60, A + 18 * 60 + 30, "4596:60,4597:60")   -- a guildmate's copy of the same gap
gap("me@2", now - 5400, now - 3600, "4596:3,4597:30")
-- linen: 5 in each of 8 gaps
for k = 1, 8 do gap("me@l" .. k, now - 20000 - k * 4000, now - 20000 - k * 4000 + 1800, "2589:5,1710:" .. (k <= 4 and 5 or 0)) end
-- 3385: 30 in one gap, no lowest kept with it: the scans kept through the day say 1s before, 2s after; 3386 isn't in
-- the one before
gap("me@3", now - 2 * 3600, now - 2 * 3600 + 1200, "3385:30,3386:30")
m.intra = { [1] = { t = now - 3 * 3600, enc = "csv", data = "3385,100,110" },                      -- an hour before
            [2] = { t = now - 2 * 3600 + 1800, enc = "csv", data = "3385,200,210\n3386,200,210" },   -- 10 minutes after
            [3] = { t = now - 9 * 3600, enc = "csv", data = "3385,1,1\n3386,100,110" } }            -- 7 hours before
m.items = "4596,7500,101,7600\n4597,7500,101,7600\n2589,40,200,45\n1710,500,3,520\n3385,200,50,210\n3386,200,50,210"
m.scanAt = now - 60
m.searched, m.browsed = {}, {}
MW.I.ResetItems()

check(#MW.EvGaps() == 1 + 1 + 8 + 1 + 0, "the guildmate's copy of the same gap counted once (got " .. #MW.EvGaps() .. ")")
local function keys(ev) local t = {} for _, c in ipairs(ev and ev.causes or {}) do t[#t + 1] = c.key end return table.concat(t, ",") end
local ev = MW.SalesEvidence(4596)
check(keys(ev) == "burst,gone,sniped", "the potion: one burst, listings piling up, the cheap ones sniped (got " .. keys(ev) .. ")")
check(ev and ev.causes[1].text == "63 of 66 came from one 18-minute gap (one buyer or a reseller?)", "says the burst (got " .. tostring(ev and ev.causes[1].text) .. ")")
check(ev and ev.causes[2].text:find("^listings went from 18 to 101 while only 3 sold"), "says the pile (got " .. tostring(ev and ev.causes[2].text) .. ")")
check(ev and ev.causes[3].text:find("lowest 55c, then 75s", 1, true), "says the snipe (got " .. tostring(ev and ev.causes[3].text) .. ")")
check(ev and ev.line:find("^Sales estimate, use with care: 63 of 66 came from one 18%-minute gap") and ev.line:find("%.$"), "the line (got " .. tostring(ev and ev.line) .. ")")
-- the same, but 30 sold since: listings went up, and plenty sold too
check(keys(MW.SalesEvidence(4597)) == "burst,sniped", "30 sold since: not piling up (got " .. keys(MW.SalesEvidence(4597)) .. ")")
check(MW.SalesEvidence(2589) == nil, "linen: spread out, plenty up, a day of scans: fine")
check(keys(MW.SalesEvidence(1710)) == "thin", "3 listed: a thin market (got " .. keys(MW.SalesEvidence(1710)) .. ")")
check(MW.SalesEvidence(1710).causes[1].text == "only 3 listed, so the price is whatever one seller asks", "says so")
local function listed(id, q)
  local NL = string.char(10)
  m.items = (NL .. m.items):gsub(NL .. id .. ",(%d+),%d+,", NL .. id .. ",%1," .. q .. ","):sub(2)
  MW.I.ResetItems()
end
listed(1710, 5)
check(keys(MW.SalesEvidence(1710)) == "thin", "5 listed: still thin")
listed(1710, 6)
check(MW.SalesEvidence(1710) == nil, "6 listed: not")
listed(1710, 3)
-- the cheap ones sniped: the lowest 30% up or more (a newer scan through the day is a new entry)
local i2 = m.intra[2]
m.intra[2] = { t = i2.t, enc = "csv", data = "3385,130,140" }
check(keys(MW.SalesEvidence(3385)) == "burst,sniped", "1s, then 1s 30c: sniped")
m.intra[2] = { t = i2.t, enc = "csv", data = "3385,129,140" }
check(keys(MW.SalesEvidence(3385)) == "burst", "1s, then 1s 29c: not")
m.intra[2] = i2
ev = MW.SalesEvidence(3385)
check(keys(ev) == "burst,sniped" and ev.causes[2].text:find("lowest 1s, then 2s", 1, true), "no lowest kept with the gap: the scans through the day either side (got " .. keys(ev) .. ")")
check(keys(MW.SalesEvidence(3386)) == "burst", "3386 not listed in the scan before: nothing to say")
local near1 = m.intra[1]
m.intra[1] = nil
check(keys(MW.SalesEvidence(3385)) == "burst", "the nearest scan before 7 hours earlier: too far to say (got " .. keys(MW.SalesEvidence(3385)) .. ")")
m.intra[1] = near1
check(MW.SalesEvidence(12345) == nil, "no sales figure: nothing to say")
-- 5 sold in all, 4 of them in one gap: a burst needs 5
m.days[today].s[7777] = 5
gap("me@7", now - 600, now - 300, "7777:4")
MW.I.ResetItems()
check(MW.SalesEvidence(7777) == nil, "4 in one gap: too few to call a burst")
-- half the count in one gap: a burst; under half: not
m.days[today].s[7778] = 20
gap("me@8", now - 900, now - 600, "7778:10")
check(keys(MW.SalesEvidence(7778)):find("burst"), "10 of 20 in one gap: a burst")
m.days[today].s[7778] = 21
check(not keys(MW.SalesEvidence(7778)):find("burst"), "10 of 21: not")

-- under a day of scans: every figure says so
m.days[today].h = 8.6
ev = MW.SalesEvidence(2589)
check(keys(ev) == "few" and ev.causes[1].text == "only 8.6 hours of scans so far", "8.6 hours: few scans (got " .. tostring(ev and ev.causes[1].text) .. ")")
check(keys(MW.SalesEvidence(4596)) == "burst,few,gone,sniped", "the potion: all four, in order")
m.days[today].h = 19.9
check(keys(MW.SalesEvidence(2589)) == "few", "19.9 hours: still few")
m.days[today].h = 20
check(MW.SalesEvidence(2589) == nil, "20 hours: enough")
check(MW.EvGapWords(18 * 60) == "18-minute gap" and MW.EvGapWords(3 * 3600) == "3-hour gap", "gap words")

print(fails == 0 and "MW EVIDENCE OK" or ("MW EVIDENCE FAILS " .. fails))
