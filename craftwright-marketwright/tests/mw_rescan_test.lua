-- At the auction house when the wait for the next full scan runs out: auto scan asks for it then, not only on opening
dofile(TEST_ROOT .. "/stubs.lua")
local after0 = C_Timer.After
C_Timer.After = function(d, fn) return after0(d > 0 and d or 1 / 60, fn) end
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
REPL = { { 2589, 20, 400, 4, "" } }
local asked = 0
C_AuctionHouse = C_AuctionHouse or {}
local drop = 0   -- asks the server never answers
C_AuctionHouse.ReplicateItems = function()
  asked = asked + 1
  if drop > 0 then drop = drop - 1 return end
  C_Timer.After(2, function() FireEvent("REPLICATE_ITEM_LIST_UPDATE") end)
end
C_AuctionHouse.GetNumReplicateItems = function() return #REPL end
C_AuctionHouse.GetReplicateItemInfo = function(i)
  local r = REPL[i + 1]
  if not r then return nil end
  return "name", 1, r[2], 1, true, 1, 1, 0, 0, r[3], 0, false, nil, r[5], r[5], 0, r[1], true
end
C_AuctionHouse.GetReplicateItemTimeLeft = function(i) return REPL[i + 1][4] end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
MarketwrightDB.autoScan = true
MarketwrightDB.lastRequest = GetServerTime() - 14 * 60   -- a minute still to wait
FireEvent("AUCTION_HOUSE_SHOW")
local function tick(sec) for k = 1, sec * 10 do if k % 10 == 0 then SERVER = SERVER + 1 end Advance(0.1) MW.ScanBarUpdate() end end
tick(5)
check(asked == 0, "opened with a minute to wait: not yet")
tick(70)
check(asked == 1, "the wait ran out while there: asked for then (got " .. asked .. ")")
tick(10)
check(asked == 1, "once")

-- an ask the server never answers: asked again after MW.SCAN_ANSWER, not 15 minutes later
tick(125)                          -- a while after the last scan came
local read0 = MW.I.Market().scanAt
drop = 1
MarketwrightDB.lastRequest = GetServerTime() - 15 * 60 - 1
tick(1)
check(asked == 2, "asked (got " .. asked .. ")")
tick(MW.SCAN_ANSWER - 5)
check(asked == 2, "not again while it may still come")
tick(10)
check(asked == 3, "no answer: asked again (got " .. asked .. ")")
tick(5)
check(MW.I.Market().scanAt ~= read0, "and the scan read")
tick(MW.SCAN_ANSWER * 3)
check(asked == 3, "answered: no more")

-- never answered: MW.SCAN_RETRIES more asks, then the usual 15 minutes
tick(125)
drop = 99
MarketwrightDB.lastRequest = GetServerTime() - 15 * 60 - 1
local before = asked
tick((MW.SCAN_ANSWER + 2) * (MW.SCAN_RETRIES + 3))
check(asked - before == 1 + MW.SCAN_RETRIES, "1 + MW.SCAN_RETRIES asks, then it waits (got " .. (asked - before) .. ")")
print(fails == 0 and "MW RESCAN OK" or ("MW RESCAN FAILS " .. fails))
