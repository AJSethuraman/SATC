-- Demand's sweeps (Demand.lua D.Swept): a sweep well short of the last whole one stopped part way and is left out,
-- but the list itself can shrink. Until 11 Dec 2026 the mark never came down: after one sweep of 100 items, every
-- sweep of 85 was thrown away until /reload, so no jump was searched and the watch list stood still. Now, as
-- Record's: the third short sweep running at about the same size is the list's size, and so is a short one when the
-- last whole one is too old to compare with; never one under half.
dofile(TEST_ROOT .. "/stubs.lua")
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end
C_AuctionHouse = C_AuctionHouse or {}
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Record.lua", "Demand.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local D = MW.Demand
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
check(D.On(), "measuring is on")

local token = 0
local realSweeping = MW.AH.Sweeping
-- one sweep of ours, the whole list at once: n items, each q listed at 1g
local function sweep(n, q)
  token = token + 1
  MW.AH.Sweeping = function() return token end
  local ids = {}
  for id = 1001, 1000 + n do ids[id] = { b = 10000, q = q } end
  D.Looked(ids)
  D.Swept()
  MW.AH.Sweeping = realSweeping
end
local function jumps() return #D.Jumps() end

-- the list shrank by 15%: sweeps a minute apart
D.Reset()
sweep(100, 1000)
check(select(2, D.Listed(1001)) == 1000, "a whole sweep: 1,000 listed")
Advance(50) sweep(85, 990)
check(select(2, D.Listed(1001)) == 1000, "one short sweep: left out")
Advance(50) sweep(85, 990)
check(select(2, D.Listed(1001)) == 1000 and jumps() == 0, "a second: left out, no jumps")
Advance(50) sweep(85, 700)
check(select(2, D.Listed(1001)) == 700, "a third at the same size: the list's size now (got " .. tostring(select(2, D.Listed(1001))) .. ")")
Advance(60) sweep(85, 350)
check(select(2, D.Listed(1001)) == 350, "the next is whole")
check(jumps() > 0, "and half gone since the last: jumps wait for their search (got " .. jumps() .. ")")

-- back at the auction house hours later, the list 15% smaller: taken at once, nothing to compare it with
D.Reset()
sweep(100, 1000)
Advance(3 * 3600) sweep(85, 500)
check(select(2, D.Listed(1001)) == 500, "hours on, a smaller list: the list now (got " .. tostring(select(2, D.Listed(1001))) .. ")")
check(jumps() == 0, "no jump across hours")
Advance(60) sweep(85, 250)
check(jumps() > 0, "the sweep after is compared with it")

-- a sweep that stopped part way is still left out: under half, however often and however long after
D.Reset()
sweep(100, 1000)
for _ = 1, 4 do Advance(60) sweep(40, 10) end
check(select(2, D.Listed(1001)) == 1000, "four sweeps of 40 of 100: stopped part way, left out")
Advance(3 * 3600) sweep(40, 10)
check(select(2, D.Listed(1001)) == 1000, "and hours on")
check(jumps() == 0, "no jumps from them")
-- short sweeps of different sizes aren't a run
D.Reset()
sweep(100, 1000)
Advance(60) sweep(85, 900)
Advance(60) sweep(60, 900)
Advance(60) sweep(85, 900)
check(select(2, D.Listed(1001)) == 1000, "85, 60, 85: not three at one size")
-- a whole sweep between ends the run
D.Reset()
sweep(100, 1000)
Advance(50) sweep(85, 900)
Advance(50) sweep(85, 900)
Advance(50) sweep(100, 1000)
Advance(50) sweep(85, 900)
check(select(2, D.Listed(1001)) == 1000, "two short, a whole one, one short: the run starts again")
-- and a whole one within 10% is compared as ever
D.Reset()
sweep(100, 1000)
Advance(60) sweep(95, 500)
check(select(2, D.Listed(1001)) == 500 and jumps() > 0, "95 of 100: whole, and its jumps wait")

print(fails == 0 and "unit_fix_mwresell_sweepshort OK" or ("unit_fix_mwresell_sweepshort: " .. fails .. " failed"))
