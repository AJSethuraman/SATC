-- Vendor flips: listings on the auction house for less than a vendor pays, found in Marketwright's data, shown
-- beside the window at the auction house, and bought only while a vendor still pays more.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[102] = { name = "Green Sword of the Monkey", icon = 7, stack = 1, sell = 5000 }
ITEMS[103] = { name = "Small Thing", icon = 7, stack = 20, sell = 10 }
ITEMS[104] = { name = "Pricey Thing", icon = 7, stack = 20, sell = 100 }
-- 105: the client doesn't know it yet (no vendor price)
ITEMS[106] = { name = "Bought Up", icon = 7, stack = 20, sell = 100 }
ITEMS[107] = { name = "Newly Cheap", icon = 7, stack = 20, sell = 1000 }
local asked = {}
C_Item.RequestLoadItemDataByID = function(id) asked[#asked + 1] = id end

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
local DB = FL.DB()
check(DB.flipMin == 100, "stacks on by default, at 1s")

-- Marketwright's latest full scan, 10 minutes ago: every listing, and each item's lowest
local MW = Marketwright
local m = MW.I.Market()
local T0 = GetServerTime() - 600
local rows = {
  "101,20,1500,0,4,", "101,20,1800,0,4,", "101,20,2200,0,4,",           -- 75c and 90c each under 1s: 40 for 33s
  "102,1,3000,0,4,", "102,1,4000,0,3,", "102,1,6000,0,4,",               -- swords under 50s: two for 70s
  "103,1,5,0,4,",                                                       -- 5c under: under 1s, not shown
  "104,20,10000,0,4,",                                                  -- 5s each: a vendor pays 1s
  "105,1,1,0,4,",                                                       -- vendor price not known yet
  "106,10,500,0,4,",                                                    -- under, but a search since shows it gone
  "107,1,1200,0,4,",                                                    -- over, but a search since shows one at 2s
  "2840,20,400,0,4,",
}
m.prev = { t = T0, enc = "csv", data = "key,count,buyout,minBid,timeLeft,owner\n" .. table.concat(rows, "\n"), veryLong = 4 }
m.items = table.concat({ "101,75,60,90", "102,3000,3,4000", "103,5,1,5", "104,500,20,500", "105,1,1,1", "106,50,10,50",
  "107,1200,1,1200", "2840,20,20,20" }, "\n")
m.scanAt, m.auctions, m.itemCount = T0, #rows, 8
m.searched = { [106] = { b = 150, q = 5, v = 150, t = T0 + 300 }, [107] = { b = 200, q = 3, v = 200, t = T0 + 300 } }
MW.I.ResetItems()

-- the list, from anywhere
local got
FL.FindFlips(function(fl) got = fl end)
Advance(0.3)
check(got and not got.missing, "worked out")
local by = {}
for _, r in ipairs(got and got.rows or {}) do by[r.id] = r end
check(by[101] and by[101].n == 40 and by[101].cost == 3300 and by[101].profit == 700 and by[101].src == "scan",
  "Linen Cloth: 40 under the vendor price for 33s, +7s (got " .. tostring(by[101] and by[101].n) .. ", " .. tostring(by[101] and by[101].profit) .. ")")
check(by[102] and by[102].n == 2 and by[102].cost == 7000 and by[102].profit == 3000, "swords: the two under 50s, +30s")
check(not by[103], "a 5c flip is under the 1s floor")
check(not by[104], "listed over the vendor price: not a flip")
check(not by[106], "a search since shows it no longer under: dropped")
check(by[107] and by[107].src == "low" and not by[107].n and by[107].profit == 800, "a search since shows one at 2s: shown, how many not known")
check(got.unknown == 1 and asked[1] == 105, "an item the client doesn't know yet: its vendor price asked for (" .. #asked .. ")")
check(got.rows[1].id == 102 and got.rows[2].id == 107 and got.rows[3].id == 101, "best first: 30s, 8s, 7s")
check(got.count == 3 and got.total == 4500, "3 flips, +45s (got " .. tostring(got.count) .. ", " .. tostring(got.total) .. ")")

-- /craft flips
PRINTS = {}
SlashCmdList.MARKETWRIGHT("flips")
Advance(0.1)
local said = table.concat(PRINTS, "\n")
print(said)
check(said:find("3 items listed under what a vendor pays, %+45s in all") and said:find("Linen Cloth: 40 for 33s, a vendor pays 40s %(%+7s%)")
  and said:find("Newly Cheap: from 2s each, a vendor pays 10s %(%+8s each%)") and said:find("1 item.s vendor price isn.t loaded yet"),
  "/craft flips lists them")

-- the vendor price comes in: worked out again by itself
CW.UI.Show() Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
ITEMS[105] = { name = "Late Item", icon = 7, stack = 20, sell = 300 }
FL.WantSellPrice(105)   -- asked again (the first ask gave up after 5 seconds)
Advance(0.3)
FireEvent("GET_ITEM_INFO_RECEIVED", 105, true)
check(FL.DB().sellPrices[105] == 300, "the vendor price kept as it comes in")
Advance(11) Advance(0.1)
local fl = FL.S.flips
by = {}
for _, r in ipairs(fl and fl.rows or {}) do by[r.id] = r end
check(fl and fl.unknown == 0 and by[105] and by[105].profit == 299, "the late vendor price: 105 is a flip now (+2s 99c)")

-- at the auction house: Marketwright's list beside it, not on Craftwright's big button
FL.UI.Render()
local sf = _G.MarketwrightFlips
check(sf and sf:IsShown(), "the list shows at the auction house")
local a = CW.Action()
check(not (a.label or ""):find("^Buy"), "Craftwright's big button doesn't buy flips (got " .. tostring(a.label) .. ")")
local heads, cut, shown = {}, {}, 0
for _, fs in ipairs(FONTSTRINGS) do
  local o, inside = fs, false
  while o do if o == sf then inside = true break end o = rawget(o, "parent") end
  if inside and fs:IsVisible() and fs.text and fs.text ~= "" then
    shown = shown + 1
    if fs.text:find("%.%.%.$") then cut[#cut + 1] = fs.text end
    if fs.text:find(" flips  ") then heads[#heads + 1] = fs.text end
  end
end
check(#heads == 1 and heads[1] == "4 flips  ·  +47s 99c  ·  click to buy all", "the summary (got " .. tostring(heads[1]) .. ")")
check(#cut == 0, "everything fits (cut: " .. table.concat(cut, " | ") .. ")")

-- Linen Cloth: one click checks and asks the price; paid by itself below what a vendor pays
local linen = by[101]
AHCALLS = {}
FL.FlipDo(linen)
check(AHCALLS[1] and AHCALLS[1][1] == "search" and AHCALLS[1][2] == 101, "the click: a check")
MW.AH.Deliver("commodity", 101, { { price = 75, qty = 20 }, { price = 90, qty = 20 }, { price = 95, qty = 5, own = true }, { price = 110, qty = 20 } }, true)
Advance(0.1)
check(linen.live and linen.n == 40 and linen.cost == 3300, "the check: 40 under, not my own")
local q = AHCALLS[#AHCALLS]
check(q[1] == "start" and q[2] == 101 and q[3] == 40, "and straight after, the price of 40 asked for: no second click")
a = FL.Action()
print("  " .. tostring(a.label) .. " | " .. tostring(a.sub))
check(a.label == "Getting a price", "the big button waits for it (got " .. tostring(a.label) .. ")")
-- 100 checked, 80 left: the game fills the rest from dearer listings. Still under what a vendor pays in all, but
-- dearer than the check: not bought
FL.S.flipAuto = FL.S.flipAuto or {} FL.S.flipAuto[101] = GetTime()   -- as if its check had gone by itself: not due again for a while
FireEvent("COMMODITY_PRICE_UPDATED", 85, 3400)
Advance(0.5)
check(AHCALLS[#AHCALLS][1] == "cancel" and not FL.S.quote, "dearer than the check (33s), though under 40s: cancelled")
check(FL.S.msg and FL.S.msg.text == "Some sold since the check. Checking again.", "said why (got " .. tostring(FL.S.msg and FL.S.msg.text) .. ")")
check(FL.FlipRowNext() == 101, "and it's next to be checked by itself, not left for a press (got " .. tostring(FL.FlipRowNext()) .. ")")
check(not linen.live and not linen.done, "a click checks again first")
-- a click while it's waiting on the auction house: said, not lost without a word
FL.S.checking = { id = 999, at = GetTime() }
FL.FlipDo(linen)
check(FL.S.msg.text == "Linen Cloth next, when the auction house is free." and FL.S.flipWant and FL.S.flipWant.row == linen,
  "a click while a check of ours is out: it waits its turn, and says so (got " .. tostring(FL.S.msg.text) .. ")")
FL.S.checking = nil
FL.FlipDo(linen)
check(AHCALLS[#AHCALLS][1] == "search", "the click checks again")
check(not FL.S.flipWant, "and the waiting one's that click: not a second check")
MW.AH.Deliver("commodity", 101, { { price = 75, qty = 20 }, { price = 90, qty = 20 }, { price = 95, qty = 5, own = true }, { price = 110, qty = 20 } }, true)
Advance(0.1)
q = AHCALLS[#AHCALLS]
check(q[1] == "start" and q[3] == 40, "and asks again")
-- fewer listed in all than asked for: the game gives no price; nothing bought, the next click checks again
FL.S.flipAuto = FL.S.flipAuto or {} FL.S.flipAuto[101] = GetTime()
FireEvent("COMMODITY_PRICE_UNAVAILABLE")
Advance(0.1)
check(not FL.S.quote and not linen.live and FL.S.msg.text == "Fewer listed than the check found. Checking again.", "no price: checked again next")
check(FL.FlipRowNext() == 101, "and checked again by itself (got " .. tostring(FL.FlipRowNext()) .. ")")
-- a press while another check of ours is out: it waits its turn, then goes by itself (no second press), and asks the
-- price straight after as a press does
FL.S.checking = { id = 999, at = GetTime() }
AHCALLS = {}
FL.FlipDo(linen)
check(#AHCALLS == 0 and FL.S.flipWant, "waits its turn")
FL.S.checking = nil
Advance(0.3)
check(AHCALLS[#AHCALLS] and AHCALLS[#AHCALLS][1] == "search" and AHCALLS[#AHCALLS][2] == 101 and not FL.S.flipWant,
  "the house free: the press's check goes by itself")
MW.AH.Deliver("commodity", 101, { { price = 75, qty = 20 }, { price = 90, qty = 20 }, { price = 95, qty = 5, own = true }, { price = 110, qty = 20 } }, true)
Advance(0.1)
q = AHCALLS[#AHCALLS]
check(q[1] == "start" and q[3] == 40, "and buys")
FireEvent("COMMODITY_PRICE_UPDATED", 82.5, 3300)
Advance(0.5)
check(AHCALLS[#AHCALLS][1] == "confirm", "paid by itself: under what a vendor pays")
local paidBefore = CW.Paid()[101]
FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
Advance(0.1)
check(linen.done and linen.got == 40 and linen.spent == 3300, "ticked off: 40 for 33s")
check(CW.Paid()[101] == paidBefore and not (DB.transit and DB.transit[CW.Char()] and DB.transit[CW.Char()][101]),
  "not counted as the route's materials")
check(FL.S.msg and FL.S.msg.text == "Bought 40 Linen Cloth: +7s at a vendor", "said (got " .. tostring(FL.S.msg and FL.S.msg.text) .. ")")
FL.FlipDo(linen)
check(AHCALLS[#AHCALLS][1] == "confirm", "a done row does nothing")

-- the price moved before buying: dearer than a vendor pays, so not bought
local late = by[105]
FL.FlipDo(late)
MW.AH.Deliver("commodity", 105, { { price = 1, qty = 1 } }, true)
Advance(0.1)
FL.FlipDo(late)
check(AHCALLS[#AHCALLS][1] == "start" and AHCALLS[#AHCALLS][3] == 1, "asks for one")
FireEvent("COMMODITY_PRICE_UPDATED", 300, 300)
Advance(0.5)
check(AHCALLS[#AHCALLS][1] == "cancel" and not FL.S.quote, "a quote at what a vendor pays: cancelled, not bought")
check(FL.S.msg and FL.S.msg.text == "Dearer now than a vendor pays. Not bought.", "said why")
check(not late.live and not late.done, "checked again before another try")

-- the swords: one auction a click, the most profitable first, never my own
local sword = by[102]
AHCALLS = {}
FL.FlipDo(sword)
check(AHCALLS[1][1] == "search" and AHCALLS[1][2] == 102, "a check first")
MW.AH.Deliver("item", 102, {
  { price = 2500, qty = 1, buyout = 2500, auctionID = 13, own = true },
  { price = 3000, qty = 1, buyout = 3000, auctionID = 11 },
  { price = 4000, qty = 1, buyout = 4000, auctionID = 12 },
  { price = 6000, qty = 1, buyout = 6000, auctionID = 14 },
}, true)
Advance(0.1)
a = FL.Action()
check(a.label == "Buy 1 Green Sword of the Monkey for 30s" and a.sub:find("%+20s"), "the best one first (got " .. tostring(a.label) .. ")")
FL.FlipDo(sword)
check(AHCALLS[#AHCALLS][1] == "bid" and AHCALLS[#AHCALLS][2] == 11 and AHCALLS[#AHCALLS][3] == 3000, "buys auction 11 at its buyout")
-- gear goes fast: the next one is offered while the first is still out
check(FL.Action().label == "Buy 1 more Green Sword of the Monkey for 40s", "the next offered at once (got " .. tostring(FL.Action().label) .. ")")
FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
Advance(0.1)
check(sword.got == 1 and not sword.done and sword.n == 1 and sword.profit == 1000, "one bought, one left (+10s)")
FL.FlipDo(sword)
check(AHCALLS[#AHCALLS][2] == 12, "the next click buys the other")
FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 12)
Advance(0.1)
check(sword.done and sword.got == 2 and sword.spent == 7000, "both bought")
FL.UI.Render()
local soldRow
for _, r in ipairs(FL.S.flips.rows) do if r == sword then soldRow = r end end
check(soldRow, "a bought row stays on the list, ticked")

-- no answer to a purchase: let go, checked again next click
local newly = by[107]
FL.FlipDo(newly)
MW.AH.Deliver("item", 107, { { price = 200, qty = 1, buyout = 200, auctionID = 21 } }, true)
Advance(0.1)
check(newly.n == 1 and newly.src == "live", "the check tells how many: 1")
FL.FlipDo(newly)
Advance(11)
check(not FL.S.flipBuy and not newly.live and FL.S.msg.text:find("No answer"), "no answer in 10 seconds: let go")

-- a new scan: worked out again, rows bought from keep their state
m.prev.t = linen.doneAt - 1   -- a guildmate's scan from just before you bought
m.scanAt = linen.doneAt - 1
MW.I.ResetItems()
FL.UI.Render() Advance(0.1)
local keep
for _, r in ipairs(FL.S.flips.rows) do if r.id == 101 then keep = r end end
check(keep == linen and keep.done, "a rebuild with no newer scan: the bought row is still ticked")
m.prev.t = GetServerTime() + 5
m.scanAt = GetServerTime() + 5
MW.I.ResetItems()
FL.UI.Render() Advance(0.1)
keep = nil
for _, r in ipairs(FL.S.flips.rows) do if r.id == 101 then keep = r end end
check(keep and keep ~= linen and not keep.done and keep.n == 40, "a full scan newer than buying, still showing them: a fresh row")

-- the floor: 10s
DB.flipMin, DB.flipMinGear = 1000, 1000
FL.UI.Render() Advance(0.1)
by = {}
for _, r in ipairs(FL.S.flips.rows) do by[r.id] = r end
check(not by[107] and not by[105], "at 10s, the small ones go (an untouched 8s one too)")
-- off
DB.flipMin, DB.flipMinGear = false, false
FL.UI.Render() Advance(0.1)
check(#FL.FlipRows() == 0, "off: none")
PRINTS = {}
SlashCmdList.MARKETWRIGHT("flips")
check(table.concat(PRINTS, "\n"):find("both minimums are off"), "/mw flips says they are off")
DB.flipMin, DB.flipMinGear = 100, 100

-- the settings: a typed-in minimum for each kind
MW.Settings.Show()
local labels = {}
for _, fs in ipairs(FONTSTRINGS) do if (fs.text == "Stacks" or fs.text == "Gear, each") and fs:IsVisible() then labels[#labels + 1] = fs end end
check(#labels == 2, "a settings row for each kind")

-- leaving: gone
FireEvent("AUCTION_HOUSE_CLOSED") Advance(0.1)
FL.UI.Render()
check(not sf:IsShown() and not FL.S.flips, "gone when the AH closes")

-- listing a craft: "Check the price" works (it called a function defined further down the file)
FireEvent("AUCTION_HOUSE_SHOW") Advance(0.1)
local ok, err = pcall(CW.CheckListPrice, 2840)
check(ok, "Check the price of a craft to list: " .. tostring(err))

print(fails == 0 and "FLIPS OK" or ("FLIPS FAILS " .. fails))
