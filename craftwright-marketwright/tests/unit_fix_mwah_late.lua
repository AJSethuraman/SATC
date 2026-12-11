-- Searches (Marketwright/AH.lua), a repair of 11 Dec 2026: a search that ran out of time is answered once also when
-- another item is searched straight after (the queue's usual next step): a batch of the timed-out one that comes
-- then isn't a second answer. Before, any new search forgot which item had run out of time.
dofile(TEST_ROOT .. "/stubs.lua")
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

-- the house: an item's listings come a batch at a time, GAP seconds after each ask, until it has TOTAL
local ROWS, TOTAL, GAP, STOP = {}, {}, 1.5, nil
C_AuctionHouse = C_AuctionHouse or {}
local A = C_AuctionHouse
A.IsThrottledMessageSystemReady = function() return true end
A.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
A.GetItemKeyInfo = function() return { isCommodity = true } end
A.SendSearchQuery = function(key)
  local id = key.itemID
  ROWS[id] = 1
  C_Timer.After(0.1, function() FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id) end)
end
A.GetNumCommoditySearchResults = function(id) return ROWS[id] or 0 end
A.GetCommoditySearchResultInfo = function(_, i) return { unitPrice = 100 + i, quantity = 5, auctionID = i } end
A.HasFullCommoditySearchResults = function(id) return (ROWS[id] or 0) >= (TOTAL[id] or 1) end
A.RequestMoreCommoditySearchResults = function(id)
  if STOP and ROWS[id] >= STOP then return false end   -- asked for, never comes
  C_Timer.After(GAP, function() ROWS[id] = ROWS[id] + 1 FireEvent("COMMODITY_SEARCH_RESULTS_ADDED", id) end)
  return false
end
A.StartCommoditiesPurchase = function() end
A.ConfirmCommoditiesPurchase = function() end

for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local AH = MW.AH
local got = {}
AH.OnResults(function(_, id, ls, full) got[#got + 1] = { id = id, n = #ls, full = full, at = GetTime() } end)
FireEvent("AUCTION_HOUSE_SHOW")
Advance(0.1)
ITEMS[4306] = ITEMS[4306] or { name = "Silk Cloth", stack = 20, sell = 1 }
ITEMS[2589] = ITEMS[2589] or { name = "Linen Cloth", stack = 20, sell = 1 }
local function logged(what)
  for _, l in ipairs(MarketwrightDB.log or {}) do if l:find(what, 1, true) then return l end end
end

local function answers(id) local n = 0 for _, g in ipairs(got) do if g.id == id then n = n + 1 end end return n end

-- Silk Cloth stops after 3 batches and runs out of time
TOTAL[4306], STOP = 8, 3
AH.Search(4306)
Advance(13)
check(answers(4306) == 1 and got[1].full == false, "ran out of time: answered once, in part (got " .. answers(4306) .. ")")
-- the next search goes out; it's slow (its first batch not whole, the rest never comes)
TOTAL[2589], STOP = 5, 1
AH.Search(2589)
Advance(0.5)
check(AH.Busy(), "the next search is out")
ROWS[4306] = 4
FireEvent("COMMODITY_SEARCH_RESULTS_ADDED", 4306)
Advance(0.5)
check(answers(4306) == 1, "another item searched, then a late batch of the timed-out one: not a second answer (got " .. answers(4306) .. ")")
check(AH.Busy() and answers(2589) == 0, "and the search out isn't disturbed")
-- the other one runs out of time too: both are remembered
Advance(10)
check(answers(2589) == 1 and not AH.Busy(), "the second ran out of time as well: answered once")
ROWS[4306] = 5
FireEvent("COMMODITY_SEARCH_RESULTS_ADDED", 4306)
ROWS[2589] = 2
FireEvent("COMMODITY_SEARCH_RESULTS_ADDED", 2589)
check(answers(4306) == 1 and answers(2589) == 1, "late batches of either: no second answer (got " .. answers(4306) .. ", " .. answers(2589) .. ")")
-- the whole of it, late, with another search out: still an answer
STOP = 1
TOTAL[2592] = 5
AH.Search(2592)
Advance(0.5)
ROWS[4306] = 8
FireEvent("COMMODITY_SEARCH_RESULTS_ADDED", 4306)
check(answers(4306) == 2 and got[#got].full, "the whole list, late: delivered")
check(AH.Busy(), "the search out goes on")
Advance(10)
-- you open the timed-out item yourself in the auction house window: its batches are answers again
ROWS[2589] = 1
A.SendSearchQuery(A.MakeItemKey(2589))
Advance(0.5)
local n = answers(2589)
ROWS[2589] = 3
FireEvent("COMMODITY_SEARCH_RESULTS_ADDED", 2589)
check(answers(2589) == n + 1, "searched again by you: its batches are delivered (got " .. (answers(2589) - n) .. ")")
-- and a new search of ours for it is answered as usual
got, STOP, TOTAL[2589] = {}, nil, 2
AH.Search(2589)
Advance(3)
check(answers(2589) == 1 and got[1].full and got[1].n == 2, "the next search of it: answered as usual (got " .. answers(2589) .. ")")

print(failures == 0 and "FIX MWAH LATE OK" or ("FIX MWAH LATE FAILS " .. failures))
