-- Vendor flips, fast: sweeps of the whole auction house's list find what's under a vendor's price, it's searched next,
-- and what the search finds is ready to buy, on top of the list, with a sound. Marketwright's Buy key buys it. Gear: each
-- press bids on the next one without waiting for the last to be confirmed.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[102] = { name = "Green Sword", icon = 7, stack = 1, sell = 5000 }
ITEMS[103] = { name = "Iron Bar", icon = 7, stack = 20, sell = 200 }
ITEMS[104] = { name = "Grey Boots", icon = 7, stack = 1, sell = 120 }
local SOUNDS = {}
function PlaySound(s) SOUNDS[#SOUNDS + 1] = s end
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.GetItemKeyInfo = function(key) return { isCommodity = (ITEMS[key.itemID] and ITEMS[key.itemID].stack or 1) > 1 } end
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
local MW, S = Marketwright, FL.S
local m = MW.I.Market()
local T0 = GetServerTime() - 600
-- the last scan: nothing under a vendor's price
m.prev = { t = T0, enc = "csv", veryLong = 4, data = "key,count,buyout,minBid,timeLeft,owner\n101,20,3000,0,4,\n103,20,8000,0,4," }
m.items = "101,150,20,150\n103,400,20,400"
m.scanAt, m.auctions, m.itemCount = T0, 2, 2
MW.I.ResetItems()
for id in pairs(ITEMS) do FL.SellPrice(id) end
-- sweeps: counted, nothing sent (the house is stood in for)
local SWEEPS, sweeping = 0, false
MW.AH.Sweep = function() SWEEPS = SWEEPS + 1 sweeping = true return true end
MW.AH.Sweeping = function() return sweeping and GetTime() or nil end
MW.AH.LastSweep = function() return nil end
CW.UI.Show() Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
FL.UI.Render() Advance(0.1)
check(SWEEPS == 1, "a sweep starts at the auction house (got " .. SWEEPS .. ")")
-- the sweep's page: a sword at 30s (a vendor pays 50s), boots at 1s 10c (10c under: not worth a click), bars at
-- 1s 50c (a vendor pays 2s, 30 of them)
AHCALLS = {}
local function key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
MW.NoteBrowse({ { itemKey = key(102), minPrice = 3000, totalQuantity = 3 }, { itemKey = key(104), minPrice = 110, totalQuantity = 1 },
                { itemKey = key(103), minPrice = 150, totalQuantity = 30 }, { itemKey = key(101), minPrice = 150, totalQuantity = 20 } })
check(S.flipHot and S.flipHot[102] and S.flipHot[103], "the sword and the bars go to be searched")
check(not S.flipHot[104], "boots 10c under: not worth a click")
check(not S.flipHot[101], "linen over a vendor's price: no")
-- the searches go first, one at a time, as fast as the house allows
Advance(0.3)
check(AHCALLS[1] and AHCALLS[1][1] == "search" and (AHCALLS[1][2] == 102 or AHCALLS[1][2] == 103), "searched next (got "
  .. tostring(AHCALLS[1] and AHCALLS[1][2]) .. ")")
local first = AHCALLS[1][2]
if first == 102 then
  MW.AH.Deliver("item", 102, { { price = 3000, qty = 3, buyout = 3000, each = true, auctionID = 11 } }, true)
else
  MW.AH.Deliver("commodity", 103, { { price = 150, qty = 30 }, { price = 400, qty = 20 } }, true)
end
Advance(0.6)
check(AHCALLS[2] and AHCALLS[2][2] ~= first and AHCALLS[2][1] == "search", "then the other, without waiting 3 seconds (got "
  .. tostring(AHCALLS[2] and AHCALLS[2][2]) .. ")")
if first == 102 then MW.AH.Deliver("commodity", 103, { { price = 150, qty = 30 }, { price = 400, qty = 20 } }, true)
else MW.AH.Deliver("item", 102, { { price = 3000, qty = 3, buyout = 3000, each = true, auctionID = 11 } }, true) end
Advance(0.1)
local rows = FL.FlipRows()
local sw, bars
for _, r in ipairs(rows) do if r.id == 102 then sw = r elseif r.id == 103 then bars = r end end
check(sw and bars, "both on the list")
check(FL.FlipIsReady(sw) and FL.FlipIsReady(bars), "both ready: a click buys")
check(FL.FlipIsReady(rows[1]) and FL.FlipIsReady(rows[2]), "ready ones on top")
check(sw and sw.profit == 3 * 2000 and bars and bars.profit == 30 * 50, "profits: 3 swords +20s each, 30 bars +50c each")
check(#SOUNDS >= 1, "a sound")
check(S.flipReady == sw, "the most profit is what the key buys")
-- beside the auction house: ready ones marked green
FL.UI.Render()
local mk
for _, f in ipairs(ALLFRAMES) do if rawget(f, "row") == bars and f:IsVisible() then mk = f.mark end end
check(mk and mk:IsShown() and mk.rgba and mk.rgba[2] > mk.rgba[1], "the bars' row: a green mark (ready)")
-- one already on the list ahead of them, not checked: the ready ones still go above it
table.insert(FL.S.flips.rows, { kind = "flip", id = 101, sell = 100, low = 90, n = 5, cost = 450, profit = 50000, ord = -1 })
rows = FL.FlipRows()
check(FL.FlipIsReady(rows[1]) and FL.FlipIsReady(rows[2]) and rows[3].id == 101, "ready ones above one that isn't")
table.remove(FL.S.flips.rows, 3)
-- searched again and the same: no new sound
Advance(3)
local nS = #SOUNDS
FL.FlipFound(102, { { price = 3000, qty = 3, buyout = 3000, each = true, auctionID = 11 } }, "item", sw)
check(#SOUNDS == nS, "still ready: no sound again")

-- the key: buys the sword, and again at once (gear goes fast): three bids without waiting
AHCALLS = {}
local a = FL.Action()
check(a.run and a.key ~= false and a.label:find("Green Sword"), "the key may buy it (got " .. tostring(a.label) .. ")")
Marketwright_FlipBuy()
Marketwright_FlipBuy()
Marketwright_FlipBuy()
local bids = 0
for _, c in ipairs(AHCALLS) do if c[1] == "bid" and c[2] == 11 then bids = bids + 1 end end
check(bids == 3, "three bids out back to back (got " .. bids .. ")")
-- a fourth: none left to bid on, waits
PRINTS = {}
FL.FlipDo(sw)
bids = 0
for _, c in ipairs(AHCALLS) do if c[1] == "bid" then bids = bids + 1 end end
check(bids == 3 and not AHCALLS[#AHCALLS][1]:find("search"), "a fourth press: nothing more to bid on, no search")
-- they come back: each counted once
FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11) Advance(0.05)
check(S.flipBuy and S.flipBuy.n == 2 and sw.got == 1, "one bought, two still out")
FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11) Advance(0.05)
FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11) Advance(0.05)
check(not S.flipBuy and sw.got == 3 and sw.done, "all three: done (got " .. tostring(sw.got) .. ")")
check(FL.DB().flipBook.life.bought == 3 and FL.DB().flipBook.life.paid == 9000, "the book: 3 for 90s")
-- next: the bars, by the key (a commodity: the price, then it's paid)
a = FL.Action()
check(a.label:find("Iron Bar"), "then the bars (got " .. tostring(a.label) .. ")")
-- a sweep's find not searched in time is dropped
S.flipHot = { [104] = GetTime() - FL.HOT_KEEP - 1 }
check(FL.FlipHotNext() == nil and not S.flipHot[104], "an old find is dropped")
print(fails == 0 and "FLIP FAST OK" or ("FLIP FAST FAILS " .. fails))
