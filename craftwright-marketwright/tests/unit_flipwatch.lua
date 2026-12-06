-- At the auction house, likely flips (stackables at or near what a vendor pays) are searched one at a time while
-- nothing else is, so the list stays current between full scans
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[103] = { name = "Dust", icon = 8, stack = 20, sell = 100 }
ITEMS[104] = { name = "Powder", icon = 8, stack = 20, sell = 100 }
ITEMS[105] = { name = "Sword", icon = 7, stack = 1, sell = 100 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
-- all under a vendor's price today: what's tested is which of those are watched (only cloth and those are, 0.8.24)
CraftwrightDB.flipSeen = {}
for id in pairs(ITEMS) do CraftwrightDB.flipSeen[id] = CW.Now() end
CraftwrightDB.flipMinGear = 100   -- gear at 1s each, as these were written for
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
local m = MW.I.Market()
local T0 = GetServerTime() - 600
m.prev = { t = T0, enc = "csv", veryLong = 4, data = "key,count,buyout,minBid,timeLeft,owner\n"
  .. "101,20,2400,0,4,\n103,20,2100,0,4,\n104,20,1800,0,4,\n105,1,90,0,4," }
-- linen 120 each (20% over a vendor: not watched), dust 105 (near), powder 90 (under), the sword doesn't stack
m.items = "101,120,20,120\n103,105,20,105\n104,90,20,90\n105,90,1,90"
m.scanAt, m.auctions, m.itemCount = T0, 4, 4
MW.I.ResetItems()
for id in pairs({ [101] = 1, [103] = 1, [104] = 1, [105] = 1 }) do CW.SellPrice(id) end
CW.UI.Show() Advance(0.1)
AHCALLS = {}
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
CW.UI.Render() Advance(0.1)
check(#CW.FlipWatchList() == 2 and CW.FlipWatchList()[1] == 104 and CW.FlipWatchList()[2] == 103, "watched: powder (under), then dust (near)")
Advance(4)
check(AHCALLS[1] and AHCALLS[1][1] == "search" and AHCALLS[1][2] == 104, "searched one by itself (got " .. tostring(AHCALLS[1] and AHCALLS[1][2]) .. ")")
MW.AH.Deliver("commodity", 104, { { price = 90, qty = 20 } }, true)
Advance(3.5)
check(AHCALLS[2] and AHCALLS[2][2] == 103, "then the next (got " .. tostring(AHCALLS[2] and AHCALLS[2][2]) .. ")")
-- dust now has 50 listed under a vendor's price: on the list soon after
MW.AH.Deliver("commodity", 103, { { price = 95, qty = 50 }, { price = 105, qty = 20 } }, true)
Advance(16) CW.UI.Render() Advance(0.5)
local dust
for _, r in ipairs(CW.S.flips.rows) do if r.id == 103 then dust = r end end
check(dust and dust.n == 50 and dust.profit == 250 and dust.src == "live", "dust on the list from the search: 50, +2s 50c (got " .. tostring(dust and dust.n) .. ")")
check(CW.FlipIsReady(dust) and CW.S.flipReady == dust and CW.FlipRows()[1] == dust, "and ready to buy, on top")
-- something you clicked goes first: nothing searched meanwhile
local before = #AHCALLS
CW.S.checking = { id = 999, at = GetTime() }
Advance(3.5)
check(#AHCALLS == before, "waits while a click's search is out")
CW.S.checking = nil
-- the main window closed: the list at the auction house stays open, and the watch goes on
CW.UI.Hide() Advance(2)
check(CW.UI.ShopShown(), "the auction house list stays open without the main window")
local function visibleText() local t = {} for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text then t[#t + 1] = fs.text end end return table.concat(t, " | ") end
local txt = visibleText()
check(txt:find("Watching 2, %d+ checked, %d+s ago"), "it says what's being checked between scans, counting up (got " .. txt .. ")")
check(txt:find("scan in %d+m") or txt:find("scan ready") or txt:find("scan starting"), "and when the next full scan is")
local cut = false
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text:find("%.%.%.$") then cut = true print("  cut: " .. fs.text) end end
check(not cut, "nothing cut short")
local b1 = #AHCALLS
Advance(10)
check(#AHCALLS > b1, "still watching with the main window closed")
-- that list closed too: nothing
_G.CraftwrightShop.scripts.OnHide = _G.CraftwrightShop.scripts.OnHide
CW.S.shopClosed = true
CW.UI.Render() Advance(1)
check(not CW.UI.ShopShown(), "closed with its X: stays closed")
local b2 = #AHCALLS
Advance(10)
check(#AHCALLS == b2, "nothing with both closed")
-- nothing under a vendor's price at all: the list still shows, saying so
CW.S.shopClosed = nil
CraftwrightDB.flipMin, CraftwrightDB.flipMinGear = false, false
CW.UI.Render() Advance(1)
check(CW.UI.ShopShown(), "at the auction house with nothing to show: still open")
txt = visibleText()
check(txt:find("Nothing to buy right now", 1, true) and txt:find("Flips off", 1, true), "says nothing's to buy, and that flips are off (got " .. txt .. ")")
-- leaving the auction house: gone
FireEvent("AUCTION_HOUSE_CLOSED") Advance(1)
check(not CW.UI.ShopShown(), "away from the auction house: closed")
print(fails == 0 and "FLIP WATCH OK" or ("FLIP WATCH FAILS " .. fails))
