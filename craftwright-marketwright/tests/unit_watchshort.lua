-- The watch is short: only cloth and what was under a vendor's price in the last day (a sweep's find, or a check).
-- The sweep sees every item's lowest about once a minute and has most of the house's turns (45 s of every 55 on
-- 5 Dec), so a list of 223 got 8 checks in 3 minutes and found nothing the sweep didn't. The owner chose this, 5 Dec
-- 2026. The status line says what's happening: the sweep's page, or when the next one starts.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[201] = { name = "Silk Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[202] = { name = "Dust", icon = 8, stack = 20, sell = 100 }
ITEMS[203] = { name = "Powder", icon = 8, stack = 20, sell = 100 }
ITEMS[204] = { name = "Mageweave Cloth", icon = 8, stack = 20, sell = 100 }
C_Item.GetItemInfoInstant = function(id)
  if id == 201 or id == 204 then return id, "Tradeskill", "Cloth", "", 1, 7, 5 end
  return id, "Tradeskill", "Other", "", 1, 7, 11
end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
FL.DB().on = true   -- vendor flips: off until turned on
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW, S = Marketwright, FL.S
local m = MW.I.Market()
local T0 = GetServerTime() - 600
m.prev = { t = T0, enc = "csv", veryLong = 4, data = "key,count,buyout,minBid,timeLeft,owner\n"
  .. "201,20,2000,0,4,\n202,20,2100,0,4,\n203,20,1800,0,4,\n204,20,2600,0,4," }
-- silk 100 (cloth, near), dust 105 (near), powder 90 (under), mageweave 130 (cloth, but 30% over: not near)
m.items = "201,100,20,100\n202,105,20,105\n203,90,20,90\n204,130,20,130"
m.scanAt, m.auctions, m.itemCount = T0, 4, 4
MW.I.ResetItems()
for id = 201, 204 do FL.SellPrice(id) end
local function has(list, id) for _, x in ipairs(list) do if x == id then return true end end return false end
local w = FL.FlipWatchList()
check(#w == 1 and w[1] == 201, "nothing under lately: only cloth near a vendor's price (got " .. table.concat(w, ",") .. ")")
check(not has(w, 204), "cloth well over a vendor's price: not watched")
-- a sweep's page with powder under a vendor's price: watched for a day
MW.S.ahOpen = true
FL.FlipLooked({ [203] = { b = 90, q = 20 } })
check(FL.DB().flipSeen and FL.DB().flipSeen[203], "the sweep's find: noted")
w = FL.FlipWatchList()
check(has(w, 203) and has(w, 201) and not has(w, 202), "powder watched now, dust still not (got " .. table.concat(w, ",") .. ")")
-- a check that finds dust under: noted too
local row = { kind = "flip", id = 202, sell = 100, low = 95, ord = 1 }
FL.FlipLive(row, "commodity", { { price = 95, qty = 20 } }, false, true)
check(has(FL.FlipWatchList(), 202), "a check found it under: watched")
-- a day later: not any more, and forgotten
FL.DB().flipSeen[203] = CW.Now() - FL.WATCH_RECENT - 1
w = FL.FlipWatchList()
check(not has(w, 203) and FL.DB().flipSeen[203] == nil, "a day on: dropped (got " .. table.concat(w, ",") .. ")")
check(has(w, 202), "the newer one stays")

-- the status line
local A = MW.AH
local sweeping, page, lastAt, lastPages = nil, nil, nil, nil
A.Sweeping = function() if sweeping then return sweeping, page end end
A.LastSweep = function() if lastAt then return lastAt, 44, 32500, lastPages end end
A.Sweep = function() return false end
FL.FlipWatchList = function() return {} end
CW.UI.Show() Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(0.5)
FL.UI.Render()
sweeping, page = GetTime(), 5
check(FL.UI.WatchStatus().text == "Sweeping, page 5", "the first sweep: its page (got " .. FL.UI.WatchStatus().text .. ")")
lastAt, lastPages = GetTime() - 60, 66
check(FL.UI.WatchStatus().text == "Sweeping, page 5 of 66", "of how many last time (got " .. FL.UI.WatchStatus().text .. ")")
page = 70
check(FL.UI.WatchStatus().text == "Sweeping, page 70", "past last time's count: no 'of' (got " .. FL.UI.WatchStatus().text .. ")")
sweeping, lastAt = nil, GetTime() - 3
S.watch = nil
FL.UI.Render()
local st = FL.UI.WatchStatus().text
check(st == "Next sweep in " .. (FL.SWEEP_EVERY - 3) .. "s", "between sweeps, nothing watched: when the next starts (got " .. st .. ")")
print(fails == 0 and "WATCH SHORT OK" or ("WATCH SHORT FAILS " .. fails))
