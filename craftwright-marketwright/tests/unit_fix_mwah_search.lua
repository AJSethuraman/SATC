-- Searches (Marketwright/AH.lua), fixes of 11 Dec 2026:
--   a busy item whose batches keep arriving isn't cut off 8 s after it was sent: the 8 s is since its last batch (12 s
--     in all at most), so it's read to the end and answered once, whole;
--   a search that did run out of time is answered once: a batch that comes after isn't delivered as a second answer;
--   the log's lines for a buy, a post and a timed-out search say the item's name, and a post's price as money.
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

-- 8 batches 1.5 s apart: 10.6 s to the last. Read to the end, answered once, whole.
TOTAL[4306] = 8
local t0 = GetTime()
AH.Search(4306)
Advance(9)
check(#got == 0 and AH.Busy(), "batches still arriving 9 s in: not cut off (got " .. #got .. " answers)")
Advance(11)
check(#got == 1 and got[1].full and got[1].n == 8, "read to the end: one answer, whole, 8 listings (got " .. #got .. " answers, " .. tostring(got[1] and got[1].n) .. ")")
check(not AH.Busy(), "and the search is over")

-- gone quiet after 3 batches: answered 8 s after the last of them, once; a batch that turns up later isn't a second answer
got, STOP = {}, 3
t0 = GetTime()
AH.Search(4306)
Advance(3.2)   -- 3 batches by 3.1 s
check(#got == 0, "waiting for the fourth")
Advance(7.5)   -- 10.7 s: under 8 s since the third
check(#got == 0, "under 8 s since its last batch: still waiting (got " .. #got .. ")")
Advance(2)
check(#got == 1 and got[1].full == false and got[1].n == 3, "8 s after its last batch: answered with what came (got " .. #got .. ")")
check(logged("search Silk Cloth: no full answer in 8 s"), "the log names the item (got " .. tostring(MarketwrightDB.log[#MarketwrightDB.log]) .. ")")
ROWS[4306] = 4
FireEvent("COMMODITY_SEARCH_RESULTS_ADDED", 4306)
Advance(1)
check(#got == 1, "a batch after that: not a second answer (got " .. #got .. ")")
-- but the whole of it, late, is still an answer; and a new search of the item is answered as usual
ROWS[4306] = 8
FireEvent("COMMODITY_SEARCH_RESULTS_ADDED", 4306)
check(#got == 2 and got[2].full, "the whole list, late: delivered")
got, STOP, TOTAL[4306] = {}, nil, 2
AH.Search(4306)
Advance(3)
check(#got == 1 and got[1].full and got[1].n == 2, "the next search of it: answered as usual (got " .. #got .. ")")

-- batches that keep coming slowly: 12 s in all at most (20 s until the owner's pick of 11 Dec 2026: a flip check
-- queued behind one busy item waited that long)
got, GAP, TOTAL[2589] = {}, 6, 50
t0 = GetTime()
AH.Search(2589)
Advance(11)
check(#got == 0, "11 s in, a batch every 6 s: still reading")
Advance(3)
check(#got == 1 and got[1].full == false and got[1].at - t0 <= 13.5, "12 s in all: answered with what came (got " .. #got .. ")")
check(logged("search Linen Cloth: no full answer in 12 s"), "and the log says 12 s (got " .. tostring(MarketwrightDB.log[#MarketwrightDB.log]) .. ")")
Advance(30)
check(#got == 1, "the batches still on their way: no second answer (got " .. #got .. ")")
GAP = 1.5

-- a stack bought: its name in the log
A.StartCommoditiesPurchase(2589, 20)
FireEvent("COMMODITY_PRICE_UPDATED", 30, 600)
A.ConfirmCommoditiesPurchase(2589, 20)
FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
check(logged("bought 20 x Linen Cloth for 6s"), "a buy: the item's name (got " .. tostring(MarketwrightDB.log[#MarketwrightDB.log]) .. ")")

-- a post: its name, and the price as money
ItemLocation = { CreateFromBagAndSlot = function(_, b, s) return { bag = b, slot = s } end }
A.SupportsCopperValues = function() return true end
A.GetItemCommodityStatus = function() return 2 end
A.IsSellItemValid = function() return true end
A.PostCommodity = function() return false end
for b = 0, 4 do BAGS[b] = {} end
BAGS[0][1] = { itemID = 2589, stackCount = 20 }
check(AH.Post(2589, 6, 457) == true, "posted")
check(logged("post 6 x Linen Cloth at 4s 57c (commodity)"), "a post: name and money (got " .. tostring(MarketwrightDB.log[#MarketwrightDB.log]) .. ")")
FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
check(logged("posted 6 x Linen Cloth"), "once it's up: the name")
for _, l in ipairs(MarketwrightDB.log or {}) do
  if l:find("post", 1, true) or l:find("bought", 1, true) then check(not l:find("2589", 1, true), "no item number: " .. l) end
end
-- no name to be found: the number
A.StartCommoditiesPurchase(777777, 2)
FireEvent("COMMODITY_PRICE_UPDATED", 30, 60)
FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
check(logged("bought 2 x 777777 for 60c"), "no name known: the number")

print(failures == 0 and "FIX MWAH SEARCH OK" or ("FIX MWAH SEARCH FAILS " .. failures))
