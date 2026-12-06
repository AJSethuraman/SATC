-- Once the Forge has figures for this auction house, they are the only sales a day anywhere: the tooltip's "Sells",
-- Marketwright.SoldPerDay, Craftwright's money math (CW.Demand), ahead of Hammerprice's network. An item without
-- MW.FORGE_HRS hours of watching has none, not Marketwright's count from scans 15 minutes or more apart, which on
-- 6 Dec said Blinding Powder sold 9,214 a day. The owner: "I don't want to keep making these huge sales assumptions
-- when they're clearly not true".
dofile(TEST_ROOT .. "/stubs.lua")
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright

-- before any Forge figures: Marketwright's own count, as it was
local scanFigure = MW.ScanSoldPerDay
MW.ScanSoldPerDay = function(id) if id == 777 then return 9214, 30 end return nil, 0 end
local pd = MW.SoldPerDay(777)
check(pd == 9214, "no Forge figures yet: the scans' count (got " .. tostring(pd) .. ")")

-- the Forge's figures for this house
MW.Brain = { markets = { [MW.MarketKey()] = {
  [2589] = { sold = 412.4, hrs = 31.5, est = 0.2 },
  [5555] = { sold = 5000, hrs = 0.5 },          -- half an hour: not enough
} } }
pd = MW.SoldPerDay(2589)
check(pd == 412.4, "the Forge's figure (got " .. tostring(pd) .. ")")
check(MW.SoldPerDay(5555) == nil, "under 2 hours watched: none")
check(MW.SoldPerDay(777) == nil, "no Forge figure: none, not the scans' 9,214")
check(MW.SalesEvidence(2589) == nil, "the scans' warnings aren't about the Forge's figure")

-- Craftwright: the Forge first, ahead of Hammerprice's network, and nothing else once it has figures
local HP = Hammerprice
HP.Sources = HP.Sources or {}
local current = HP.Sources.Current
HP.Sources.Current = function(id) return { sold = 50 } end
local n, from, hrs = CW.Demand(2589)
check(n == 412.4 and from == "forge" and hrs == 31.5, "Craftwright: the Forge's (got " .. tostring(n) .. ", " .. tostring(from) .. ")")
n = CW.Demand(777)
check(n == nil, "Craftwright: none without a Forge figure, not the network's or the scans' (got " .. tostring(n) .. ")")
MW.Brain = nil
n, from = CW.Demand(777)
check(n == 50 and from == "network", "no Forge figures at all: as before (got " .. tostring(n) .. ", " .. tostring(from) .. ")")
HP.Sources.Current = current
MW.ScanSoldPerDay = scanFigure

print(fails == 0 and "FORGE DEMAND OK" or ("FORGE DEMAND FAILS " .. fails))
