-- Craftwright tells Marketwright its best crafts and the materials it buys for them, so Marketwright's sales
-- measuring (MW.Demand) searches those first. The owner, 6 Dec 2026: "CW and MW should still be able to work together
-- in terms of like MW watching for CW gold makers".
dofile(TEST_ROOT .. "/stubs.lua")
local CW = LoadAddon()
assert(loadfile(MW_ROOT .. "/Demand.lua"))("Marketwright", {})
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
MarketwrightDB.measure = false   -- what's asked for is tested, not the searches
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
CW.ready = true

CW.Profit.Find = function()
  return {
    { item = 1, profit = 500, mats = { { id = 10, from = "buy" }, { id = 11, from = "make" }, { id = 12, from = "vendor" } } },
    { item = 2, profit = 900, mats = { { id = 10, from = "buy" }, { id = 13, from = "ah" } } },
    { item = 3, profit = -5, mats = { { id = 14, from = "buy" } } },
  }
end
local ids = CW.DemandWants()
check(table.concat(ids, ",") == "2,10,13,1",
  "the most profit first, with what's bought for it, not what's made or from a vendor, nothing losing money (got "
  .. table.concat(ids, ",") .. ")")

-- at the auction house: told, first in Marketwright's list
FireEvent("AUCTION_HOUSE_SHOW")
Advance(3)
local L = MW.Demand.List()
check(table.concat({ L[1], L[2], L[3], L[4] }, ",") == "2,10,13,1", "Marketwright measures them first (got "
  .. table.concat(L, ",") .. ")")

-- only the best CW.DEMAND_CRAFTS
CW.Profit.Find = function()
  local out = {}
  for i = 1, CW.DEMAND_CRAFTS + 3 do out[i] = { item = 100 + i, profit = 1000 - i, mats = {} } end
  return out
end
check(#CW.DemandWants() == CW.DEMAND_CRAFTS, "the best CW.DEMAND_CRAFTS crafts only")

-- told again while you stay
local told = 0
local want0 = MW.Demand.Want
MW.Demand.Want = function(src, list) if src == "craftwright" then told = told + 1 end return want0(src, list) end
Advance(CW.DEMAND_EVERY + 1)
check(told >= 1, "told again after CW.DEMAND_EVERY at the auction house")

-- Craftwright's profit list failing tells Marketwright nothing rather than erroring
CW.Profit.Find = function() error("boom") end
check(#CW.DemandWants() == 0, "a failure: an empty list")

print(fails == 0 and "FEED DEMAND OK" or ("FEED DEMAND FAILS " .. fails))
