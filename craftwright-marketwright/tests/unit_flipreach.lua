-- The watch list skips stackables your last full scan says can't make your minimum: its biggest listing at 15% under
-- today's lowest, or what was under a vendor's price then, whichever is more. A newer scan that says it could puts it
-- back. Something the scan didn't have isn't dropped for that.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[201] = { name = "Thin Hide", icon = 8, stack = 20, sell = 100 }
ITEMS[202] = { name = "Thick Hide", icon = 8, stack = 20, sell = 100 }
ITEMS[203] = { name = "Iron Ore", icon = 8, stack = 20, sell = 100 }
ITEMS[204] = { name = "Tin Ore", icon = 8, stack = 20, sell = 100 }
ITEMS[205] = { name = "Salt", icon = 8, stack = 20, sell = 100 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
FL.DB().on = true   -- vendor flips: off until turned on
-- all under a vendor's price today: what's tested is which of those are watched (only cloth and those are, 0.8.24)
FL.DB().flipSeen = {}
for id in pairs(ITEMS) do FL.DB().flipSeen[id] = CW.Now() end
FL.DB().flipMin, FL.DB().flipMinGear = 100, 1000
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
local m = MW.I.Market()
local function scan(t, rows, items)
  m.prev = { t = t, enc = "csv", veryLong = 4, data = "key,count,buyout,minBid,timeLeft,owner\n" .. rows }
  m.items = items
  m.scanAt, m.auctions, m.itemCount = t, 4, 4
  MW.I.ResetItems()
end
local function has(list, id) for _, x in ipairs(list) do if x == id then return true end end return false end
local T0 = GetServerTime() - 600
-- thin hide: 105 each, its biggest listing 5 (best case 5 x 8.7c = 43c, under 1s)
-- thick hide: 105 each, a listing of 40 (best case 3s 48c); iron ore: a stack of 20 at 90 each (2s under, now)
-- tin ore: twenty listings of one at 40 each (a batch of one would make 65c, but 12s were under)
-- salt: 105 each, but not in the scan's listings
scan(T0, "201,5,525,0,4,\n201,3,315,0,4,\n202,40,4200,0,4,\n203,20,1800,0,4," .. string.rep("\n204,1,40,0,4,", 20),
  "201,105,8,105\n202,105,40,105\n203,90,20,90\n204,40,20,40\n205,105,10,105")
for _, id in ipairs({ 201, 202, 203, 204, 205 }) do FL.SellPrice(id) end
local w = FL.FlipWatchList()
check(has(w, 201) and has(w, 202) and has(w, 203) and has(w, 205), "before the scan's been read: every near one watched")
CW.UI.Show() Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
FL.UI.Render() Advance(0.5)
check(FL.S.reach and FL.S.reach.big[201] == 5 and FL.S.reach.big[202] == 40, "the scan's biggest listings, read with the flips")
check(FL.S.reach and FL.S.reach.under[203] == 200, "and what was under a vendor's price (got " .. tostring(FL.S.reach and FL.S.reach.under[203]) .. ")")
w = FL.FlipWatchList()
check(not has(w, 201), "thin hide can't make 1s: not watched")
check(has(w, 202), "thick hide could: watched")
check(has(w, 203), "iron ore is worth it now: watched")
check(has(w, 204), "tin ore, by what was under: watched")
check(has(w, 205), "salt, not in the scan: still watched")
-- a higher minimum: thick hide's 3s 48c best case no longer makes it
FL.DB().flipMin = 400
w = FL.FlipWatchList()
check(not has(w, 202) and not has(w, 201), "at 4s: neither hide")
FL.DB().flipMin = 100
-- a newer scan with a big batch of thin hide: back on the list
scan(T0 + 300, "201,40,4200,0,4,\n202,40,4200,0,4,\n203,20,1800,0,4,",
  "201,105,40,105\n202,105,40,105\n203,90,20,90\n205,105,10,105")
FL.UI.Render() Advance(0.5)
check(FL.S.reach and FL.S.reach.t == T0 + 300, "the newer scan read")
check(has(FL.FlipWatchList(), 201), "thin hide watched again")
print(fails == 0 and "FLIP REACH OK" or ("FLIP REACH FAILS " .. fails))
