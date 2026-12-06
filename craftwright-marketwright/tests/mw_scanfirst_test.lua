-- The full scan goes ahead of sweeps (MW.ScanFirst). The owner, 6 Dec 2026: "i would prefer a scan to go through than
-- sweeps". When one comes due, a sweep under way stops at its next page, the scan is asked for with nothing of ours
-- out, and no sweep starts until its list is in.
dofile(TEST_ROOT .. "/stubs.lua")
local after0 = C_Timer.After
C_Timer.After = function(d, fn) return after0(d > 0 and d or 1 / 60, fn) end
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end
function hooksecurefunc(t, name, f)
  local orig = t[name]
  t[name] = function(...) local r = { orig(...) } f(...) return unpack(r) end
end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end

-- the house: a long list, a page an answer
local shown, NPAGES = 0, 100000   -- more than a sweep gets through in the test
C_AuctionHouse = C_AuctionHouse or {}
local A = C_AuctionHouse
A.IsThrottledMessageSystemReady = function() return true end
A.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
A.GetItemKeyInfo = function() return { isCommodity = true } end
A.GetBrowseResults = function()
  local out = {}
  for i = 1, shown do out[#out + 1] = { itemKey = { itemID = 2589 }, minPrice = 30, totalQuantity = 5 } end
  return out
end
A.HasFullBrowseResults = function() return shown >= NPAGES end
A.SendBrowseQuery = function()
  shown = 1
  C_Timer.After(0.2, function() FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end)
end
A.RequestMoreBrowseResults = function()
  shown = shown + 1
  C_Timer.After(0.2, function() FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", {}) end)
end
-- the full scan: its list 2 seconds after the ask
REPL = { { 2589, 20, 400, 4, "" } }
local asks, pageOutAtAsk = 0, nil
A.ReplicateItems = function()
  asks = asks + 1
  local _, _, out = Marketwright.AH.Sweeping()
  pageOutAtAsk = out or false
  C_Timer.After(2, function() FireEvent("REPLICATE_ITEM_LIST_UPDATE") end)
end
A.GetNumReplicateItems = function() return #REPL end
A.GetReplicateItemInfo = function(i)
  local r = REPL[i + 1]
  if not r then return nil end
  return "name", 1, r[2], 1, true, 1, 1, 0, 0, r[3], 0, false, nil, r[5], r[5], 0, r[1], true
end
A.GetReplicateItemTimeLeft = function(i) return REPL[i + 1][4] end

for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua",
                     "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
local AH = MW.AH
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
MarketwrightDB.autoScan = true
MarketwrightDB.lastRequest = GetServerTime() - 14 * 60   -- a minute still to wait
FireEvent("AUCTION_HOUSE_SHOW")
local function tick(sec) for k = 1, sec * 10 do if k % 10 == 0 then SERVER = SERVER + 1 end Advance(0.1) MW.ScanBarUpdate() end end
tick(5)

-- not due yet: a sweep runs
check(not MW.ScanFirst(), "not due: nothing goes first")
check(AH.Sweep() == true, "a sweep starts")
tick(10)
check(AH.Sweeping() ~= nil and asks == 0, "under way, no scan yet")

-- due: the sweep stops, the scan is asked for with no page out
for _ = 1, 120 do if asks > 0 then break end tick(1) end
check(asks == 1, "the scan asked for when due (got " .. asks .. ")")
check(pageOutAtAsk == false, "no sweep page out when it was asked for")
check(AH.Sweeping() == nil, "the sweep stopped for it")

-- asked, list not in: no sweep
local ok, why = AH.Sweep()
local waited = not ok and why == "scan"
tick(1)
check(waited, "no sweep while the scan's list is out (got " .. tostring(why) .. ")")

-- the list in: sweeps again
tick(3)
check(MW.I.Market().scanAt ~= nil, "the scan read")
check(not MW.ScanFirst(), "read: nothing goes first")
check(AH.Sweep() == true, "a sweep starts again")

-- auto scan off: a sweep isn't held for a scan nobody asked for
AH.SweepEnd(false)
MarketwrightDB.autoScan = false
MarketwrightDB.lastRequest = 0
tick(130)
check(not MW.ScanFirst() and AH.Sweep() == true, "auto scan off: sweeps aren't held")

-- a flip waiting (MW.Flips.SweepHold): the next page waits, for AH.SWEEP_YIELD at most, and once
local due = false
MW.Flips = { SweepHold = function() return due and "a flip's check" or nil end }
AH.SweepEnd(false)
tick(1)
check(AH.Sweep() == true, "a sweep under way")
tick(2)
local p0 = shown
due = true
tick(5)
local p1 = shown
check(p1 - p0 <= 1, "pages wait while a check is due (got " .. (p1 - p0) .. ")")
due = false
tick(2)
check(shown > p1 + 2, "on again once it's checked (got " .. (shown - p1) .. ")")
due = true
local p2 = shown
tick(AH.SWEEP_YIELD - 2)
check(shown - p2 <= 1, "waits again for the next one")
tick(4)
local p3 = shown
check(p3 > p2 + 2, "a check that never goes doesn't hold it past AH.SWEEP_YIELD")
tick(5)
check(shown > p3 + 5, "and not again page by page (got " .. (shown - p3) .. ")")
MW.Flips = nil

print(failures == 0 and "MW SCAN FIRST OK" or ("MW SCAN FIRST FAILS " .. failures))
