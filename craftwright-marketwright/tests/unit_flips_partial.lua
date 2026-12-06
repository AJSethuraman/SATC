-- Vendor flips with too little gold for all of one: what the gold pays for, the cheapest first; the rest stays on the
-- list. Gear: the best auction you can pay for.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[102] = { name = "Green Sword", icon = 7, stack = 1, sell = 5000 }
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
m.prev = { t = T0, enc = "csv", veryLong = 4, data = "key,count,buyout,minBid,timeLeft,owner\n"
  .. "101,20,1500,0,4,\n101,20,1800,0,4,\n102,1,3000,0,4,\n102,1,4500,0,4," }
m.items = "101,75,40,90\n102,3000,2,3000"
m.scanAt, m.auctions, m.itemCount = T0, 4, 2
MW.I.ResetItems()
CW.UI.Show() Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
FL.UI.Render() Advance(0.1)
local by = {}
for _, r in ipairs(FL.S.flips and FL.S.flips.rows or {}) do by[r.id] = r end
local linen, sword = by[101], by[102]
check(linen and linen.n == 40 and sword and sword.n == 2, "both on the list")

-- 19s 50c of gold: 20 at 75c (15s), then 5 at 90c (4s 50c)
MONEY = 1950
AHCALLS = {}
FL.DB().startByClick = true   -- a game that wants a click for the price: the button offers it
FL.FlipDo(linen)
MW.AH.Deliver("commodity", 101, { { price = 75, qty = 20 }, { price = 90, qty = 20 }, { price = 110, qty = 20 } }, true)
Advance(0.1)
local n, pay, worth, _, part = FL.FlipOffer(linen)
check(n == 25 and pay == 1950 and worth == 2500 and part, "what 19s 50c buys: 25 for 19s 50c (got " .. tostring(n) .. ", " .. tostring(pay) .. ")")
local a = FL.Action()
print("  " .. tostring(a.label) .. " | " .. tostring(a.sub))
check(a.label == "Buy 25 of 40 Linen Cloth for 19s 50c" and a.sub == "What your gold buys. A vendor pays 25s: +5s 50c", "the Buy button's next step says so")
FL.UI.Render() Advance(0.1)
local btn = _G.MarketwrightFlips and _G.MarketwrightFlips.buy
check(btn and btn.text.text == "Buy 25 Linen Cloth  +5s 50c" and not tostring(btn.text.text):find("%.%.%.$"),
  "it fits the button (got " .. tostring(btn and btn.text.text) .. ")")
FL.FlipDo(linen)
local q = AHCALLS[#AHCALLS]
check(q[1] == "start" and q[3] == 25, "asks for 25")
FL.DB().startByClick = nil
FireEvent("COMMODITY_PRICE_UPDATED", 78, 1950)
Advance(0.5)
check(AHCALLS[#AHCALLS][1] == "confirm", "paid: the price the check found")
MONEY = 0
FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
Advance(0.1)
check(not linen.done and linen.n == 15 and linen.cost == 1350 and linen.profit == 150 and linen.got == 25,
  "15 left for 13s 50c, +1s 50c (got " .. tostring(linen.n) .. ", " .. tostring(linen.cost) .. ", " .. tostring(linen.profit) .. ")")
check(FL.S.msg.text == "Bought 25 Linen Cloth: +5s 50c. 15 left", "said so (got " .. FL.S.msg.text .. ")")
-- no gold at all: nothing asked for
FL.FlipDo(linen)
MW.AH.Deliver("commodity", 101, { { price = 90, qty = 15 } }, true)
Advance(0.1)
local before = #AHCALLS
FL.FlipDo(linen)
check(#AHCALLS == before and FL.S.msg.text == "Not enough gold for one.", "no gold: nothing bought")
-- gold again: the rest
MONEY = 500000
FL.FlipDo(linen)
check(AHCALLS[#AHCALLS][1] == "start" and AHCALLS[#AHCALLS][3] == 15, "the rest: 15")
FireEvent("COMMODITY_PRICE_UPDATED", 90, 1350)
Advance(0.5)
FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
Advance(0.1)
check(linen.done and linen.got == 40, "all 40 bought in two goes")

-- gear: 40s of gold, the best one (30s, +20s) can be paid for; with 35s... the 45s one can't
MONEY = 4000
FL.FlipDo(sword)
MW.AH.Deliver("item", 102, { { price = 3000, qty = 1, buyout = 3000, auctionID = 11 }, { price = 4500, qty = 1, buyout = 4500, auctionID = 12 } }, true)
Advance(0.1)
FL.FlipDo(sword)
check(AHCALLS[#AHCALLS][1] == "bid" and AHCALLS[#AHCALLS][2] == 11, "the 30s one")
MONEY = 1000
FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
Advance(0.1)
before = #AHCALLS
FL.FlipDo(sword)
check(#AHCALLS == before and FL.S.msg.text == "Not enough gold for one.", "10s left: not the 45s one")
-- the best one too dear, a cheaper one not: that one
sword.live.auctions = { { auctionID = 21, pay = 4800, units = 1, left = 1 }, { auctionID = 22, pay = 900, units = 1, left = 1 } }
sword.live.at = GetTime()
FL.FlipDo(sword)
check(AHCALLS[#AHCALLS][1] == "bid" and AHCALLS[#AHCALLS][2] == 22, "the one 10s pays for")
-- the list closed with its X: /mw flips brings it back
local sf = _G.MarketwrightFlips
FL.S.panelClosed = true FL.UI.Render() Advance(0.1)
check(not sf:IsShown(), "closed")
SlashCmdList.MARKETWRIGHT("flips") Advance(0.1) FL.UI.Render()
check(sf:IsShown(), "/mw flips at the auction house opens it again")
print(fails == 0 and "FLIPS PARTIAL OK" or ("FLIPS PARTIAL FAILS " .. fails))
