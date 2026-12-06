-- Vendor flips: gear is a click an auction, so each auction must make the floor; a stackable item's whole buy is one
-- click, so the buy must.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[201] = { name = "Shoulders", icon = 7, stack = 1, sell = 1000 }
ITEMS[202] = { name = "Bracers", icon = 7, stack = 1, sell = 1000 }
ITEMS[203] = { name = "Dust", icon = 7, stack = 20, sell = 100 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
FL.DB().on = true   -- vendor flips: off until turned on
FL.DB().flipMinGear = 100   -- gear at 1s each, as these were written for
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
local m = MW.I.Market()
local T0 = GetServerTime() - 600
local rows = {}
for i = 1, 141 do rows[#rows + 1] = "201,1,992,0,4," end                   -- 141 shoulders at 8c under: 11s 28c in all
for _, b in ipairs({ 500, 950, 980 }) do rows[#rows + 1] = "202,1," .. b .. ",0,4," end   -- +5s, +50c, +20c
for i = 1, 7 do rows[#rows + 1] = "203,20,1980,0,4," end                   -- 140 dust at 1c under: +1s 40c, one buy
m.prev = { t = T0, enc = "csv", veryLong = 4, data = "key,count,buyout,minBid,timeLeft,owner\n" .. table.concat(rows, "\n") }
m.items = "201,992,141,992\n202,500,3,950\n203,99,140,99"
m.scanAt, m.auctions, m.itemCount = T0, #rows, 3
MW.I.ResetItems()
local fl
FL.FindFlips(function(x) fl = x end)
Advance(0.1)
local by = {}
for _, r in ipairs(fl.rows) do by[r.id] = r end
check(not by[201], "141 shoulders at 8c a click: not worth it, though 11s 28c in all")
check(by[202] and by[202].n == 1 and by[202].cost == 500 and by[202].profit == 500, "bracers: only the 5s one (got " .. tostring(by[202] and by[202].n) .. ")")
check(by[203] and by[203].n == 140 and by[203].profit == 140, "dust: one buy of 140 makes 1s 40c")
-- at the auction house: the check buys only the bracers worth a click
CW.UI.Show() Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
FL.UI.Render() Advance(0.1)
local br
for _, r in ipairs(FL.S.flips.rows) do if r.id == 202 then br = r end end
FL.FlipDo(br)
MW.AH.Deliver("item", 202, { { price = 500, qty = 1, buyout = 500, auctionID = 1 }, { price = 950, qty = 1, buyout = 950, auctionID = 2 },
  { price = 980, qty = 1, buyout = 980, auctionID = 3 } }, true)
Advance(0.1)
check(br.live and #br.live.auctions == 1 and br.live.auctions[1].auctionID == 1 and br.n == 1, "the check keeps the one worth a click")
-- only small ones left: says why
br.live = nil
FL.FlipDo(br)
MW.AH.Deliver("item", 202, { { price = 950, qty = 1, buyout = 950, auctionID = 2 } }, true)
Advance(0.1)
check(br.gone and FL.S.msg.text == "None worth 1s a click now: Bracers", "said why (got " .. tostring(FL.S.msg.text) .. ")")
-- a game that wants a click to ask a price: the click after the check asks it, from then on
local dust
for _, r in ipairs(FL.S.flips.rows) do if r.id == 203 then dust = r end end
AHCALLS = {}
FL.FlipDo(dust)
MW.AH.Deliver("commodity", 203, { { price = 99, qty = 140 } }, true)
Advance(0.1)
check(AHCALLS[#AHCALLS][1] == "start" and AHCALLS[#AHCALLS][3] == 140, "after the check, the price asked for at once")
FireEvent("ADDON_ACTION_BLOCKED", "Craftwright", "C_AuctionHouse.StartCommoditiesPurchase()")
Advance(0.1)
check(FL.DB().startByClick and not FL.S.quote and FL.S.flipReady == dust, "blocked: the next click asks it")
local a = FL.Action()
check(a.label == "Buy 140 Dust for 1g 38s", "the Buy button offers it (got " .. tostring(a.label) .. ")")
Marketwright_FlipBuy()
check(AHCALLS[#AHCALLS][1] == "start", "the click asks the price")
FL.CancelPurchase()
FL.DB().startByClick = nil
-- a stack checked at less than the stack minimum (1s): not bought, and it says why
dust.gone, dust.live, dust.noDirect = nil, nil, true   -- a check, as a sweep's row gets
AHCALLS = {}
FL.FlipDo(dust)
MW.AH.Deliver("commodity", 203, { { price = 99, qty = 22 } }, true)
Advance(0.1)
check(dust.gone and not dust.live, "22 dust at +22c in all: under the 1s minimum")
check(FL.S.msg.text == "None worth 1s a click now: Dust", "said why (got " .. tostring(FL.S.msg.text) .. ")")
local asked = false
for _, c in ipairs(AHCALLS) do if c[1] == "start" then asked = true end end
check(not asked and not FL.S.quote, "no price asked for, nothing bought")
-- the floor at 10s: the 5s bracers go
FireEvent("AUCTION_HOUSE_CLOSED") Advance(0.1)
FL.DB().flipMin, FL.DB().flipMinGear = 1000, 1000
fl = nil
FL.FindFlips(function(x) fl = x end)
Advance(0.1)
by = {}
for _, r in ipairs(fl.rows) do by[r.id] = r end
check(not by[202] and not by[203], "at 10s: neither")
print(fails == 0 and "FLIPS CLICKS OK" or ("FLIPS CLICKS FAILS " .. fails))
