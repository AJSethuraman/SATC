-- The auction house's own list (a name typed in its search box): its lowest and how many are up count as the newest
-- look, until a scan or a search is newer. The money list's UP follows it.
dofile(TEST_ROOT .. "/stubs.lua")
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end

C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end

-- the auction house: COMMODITY[id] = { rows = { {unitPrice, quantity} }, full = bool, more = { rows added on asking } }
COMMODITY, ITEMSR, CALLS = {}, {}, {}
READY = true
C_AuctionHouse = C_AuctionHouse or {}
local A = C_AuctionHouse
A.IsThrottledMessageSystemReady = function() return READY end
A.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
A.SendSearchQuery = function(key) CALLS[#CALLS + 1] = "search " .. key.itemID end
A.GetNumCommoditySearchResults = function(id) return #(COMMODITY[id] and COMMODITY[id].rows or {}) end
A.GetCommoditySearchResultInfo = function(id, i) local r = COMMODITY[id].rows[i] return { unitPrice = r[1], quantity = r[2], auctionID = 100 + i } end
A.HasFullCommoditySearchResults = function(id) return COMMODITY[id] and COMMODITY[id].full end
A.RequestMoreCommoditySearchResults = function(id)
  CALLS[#CALLS + 1] = "more " .. id
  local c = COMMODITY[id]
  for _, r in ipairs(c.more or {}) do c.rows[#c.rows + 1] = r end
  c.more, c.full = nil, true
  C_Timer.After(0.3, function() FireEvent("COMMODITY_SEARCH_RESULTS_ADDED", id) end)
  return false
end
A.GetNumItemSearchResults = function(key) return #(ITEMSR[key.itemID] or {}) end
A.GetItemSearchResultInfo = function(key, i) local r = ITEMSR[key.itemID][i] return { buyoutAmount = r[1], quantity = r[2], auctionID = 200 + i, containsOwnerItem = r[3] } end
A.HasFullItemSearchResults = function() return true end
A.StartCommoditiesPurchase = function(id, n) CALLS[#CALLS + 1] = "start " .. id .. " " .. n end
A.ConfirmCommoditiesPurchase = function(id, n) CALLS[#CALLS + 1] = "confirm " .. id .. " " .. n end
A.CancelCommoditiesPurchase = function() CALLS[#CALLS + 1] = "cancel" end
A.PlaceBid = function(aid, c) CALLS[#CALLS + 1] = "bid " .. aid .. " " .. c end

for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)


-- the AH's own list: BROWSE[i] = { itemKey, minPrice, totalQuantity }; commodities by id
BROWSE, COMMOD = {}, {}
A.GetBrowseResults = function() return BROWSE end
A.GetItemKeyInfo = function(key) return { isCommodity = COMMOD[key.itemID] or false } end
ITEMS[4387] = { name = "Iron Strut", icon = 1, stack = 20, sell = 125 }
ITEMS[9001] = { name = "Gear Piece", icon = 1, stack = 1, sell = 100 }
ITEMS[9002] = { name = "Stacky Thing", icon = 1, stack = 20, sell = 10 }
COMMOD[4387] = true
local lookedAt
MW.OnLook(function(ids) lookedAt = ids end)
local m = MW.Market()
-- the scan 16 minutes ago: 920 struts, lowest 12s 35c, typical 12s 35c
m.items, m.scanAt = "4387,1235,920,1235,4\n9001,5000,3,6000\n9002,300,40,320", SERVER - 960
local b, q, v, t, near = MW.Item(4387)
check(b == 1235 and q == 920 and t == SERVER - 960, "the scan's: 920 at 12s 35c")
-- you type "iron strut": the list shows 428 at 12s 50c
BROWSE = { { itemKey = { itemID = 4387, itemLevel = 0, itemSuffix = 0 }, minPrice = 1250, totalQuantity = 428 } }
FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
b, q, v, t, near = MW.Item(4387)
check(b == 1250 and q == 428 and t == SERVER, "the list's: 428 at 12s 50c, now (got " .. tostring(b) .. " " .. tostring(q) .. ")")
check(v == 1250, "the typical price is never under the list's lowest: the scan's 12s 35c gives way to 12s 50c (got " .. tostring(v) .. ")")
check(near == 4, "who sells near the lowest stays the scan's")
check(lookedAt and lookedAt[4387] and lookedAt[4387].q == 428, "told whoever listens")
-- one to an auction: its lowest is a price each, taken; two keys of it (suffixes) add up
BROWSE = { { itemKey = { itemID = 9001, itemLevel = 20, itemSuffix = 0 }, minPrice = 4500, totalQuantity = 2 },
           { itemKey = { itemID = 9001, itemLevel = 20, itemSuffix = 7 }, minPrice = 4800, totalQuantity = 3 } }
FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
b, q = MW.Item(9001)
check(b == 4500 and q == 5, "gear: lowest of the two, both counted (got " .. tostring(b) .. " " .. tostring(q) .. ")")
-- a stack that isn't a commodity: its lowest is a whole stack's buyout, not a price each: left alone
BROWSE = { { itemKey = { itemID = 9002, itemLevel = 0, itemSuffix = 0 }, minPrice = 5000, totalQuantity = 60 } }
lookedAt = nil
FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
b, q = MW.Item(9002)
check(b == 300 and q == 40, "a non-commodity stack: the scan's still")
check(lookedAt == nil, "nothing to tell")
-- more results coming in add to what's there
BROWSE = { { itemKey = { itemID = 4387, itemLevel = 0, itemSuffix = 0 }, minPrice = 1250, totalQuantity = 428 },
           { itemKey = { itemID = 9001, itemLevel = 20, itemSuffix = 0 }, minPrice = 4400, totalQuantity = 1 } }
Advance(5)
FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
b, q, v, t = MW.Item(9001)
check(b == 4400 and q == 1 and t == SERVER, "added results: noted too")
-- a search after: the search's (it has every listing)
SERVER = SERVER + 5
COMMODITY[4387] = { rows = { { 1250, 400 }, { 1300, 50 } }, full = true }
MW.AH.Search(4387)
FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 4387)
Advance(0.1)
b, q, v, t = MW.Item(4387)
check(b == 1250 and q == 450, "a newer search wins (got " .. tostring(q) .. ")")
-- then the list again, newer: the list's
SERVER = SERVER + 5
FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
b, q = MW.Item(4387)
check(q == 428, "a newer look at the list wins")
-- a full scan after that: the scan's, and the list's old numbers are dropped
SERVER = SERVER + 60
m.items, m.scanAt = "4387,1260,300,1270,2", SERVER
MW.I.Prune(m)
b, q = MW.Item(4387)
check(b == 1260 and q == 300, "a newer scan wins")
check(not (m.browsed and m.browsed[4387]), "older than the scan: dropped")
-- gear that comes in versions ("of the Monkey"): one item number, each version listed apart. A search asks for the
-- version the list showed cheapest; a plain item number finds none of them.
local asked
local send = A.SendSearchQuery
A.SendSearchQuery = function(key, ...) asked = key return send(key, ...) end
MW.S.ahOpen = true
BROWSE = { { itemKey = { itemID = 9001, itemLevel = 20, itemSuffix = 0 }, minPrice = 4500, totalQuantity = 2 },
           { itemKey = { itemID = 9001, itemLevel = 24, itemSuffix = 1017 }, minPrice = 80, totalQuantity = 3 },
           { itemKey = { itemID = 9001, itemLevel = 22, itemSuffix = 1200 }, minPrice = 300, totalQuantity = 1 },
           { itemKey = { itemID = 4387, itemLevel = 35, itemSuffix = 0 }, minPrice = 1250, totalQuantity = 428 } }
FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
MW.AH.Search(9001)
check(asked and asked.itemID == 9001 and asked.itemSuffix == 1017 and asked.itemLevel == 24,
  "gear: the cheapest version is searched (got suffix " .. tostring(asked and asked.itemSuffix) .. ")")
check(m.browsed[9001] and m.browsed[9001].b == 80 and m.browsed[9001].q == 6, "its lowest and how many, all versions")
check(m.browsed[9001].k == nil and m.browsed[4387].k == nil, "the version isn't saved")
MW.AH.Search(4387)
check(asked.itemID == 4387 and asked.itemLevel == 0 and asked.itemSuffix == 0, "a stackable: its plain item number")
MW.AH.Search(9002)
check(asked.itemID == 9002 and asked.itemSuffix == 0, "never in the list: its plain item number")
-- the list moves on: the next cheapest version
BROWSE = { { itemKey = { itemID = 9001, itemLevel = 22, itemSuffix = 1200 }, minPrice = 300, totalQuantity = 1 } }
FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
MW.AH.Search(9001)
check(asked.itemSuffix == 1200, "that one bought: the next version")
A.SendSearchQuery = send
print(failures == 0 and "MW BROWSE OK" or ("MW BROWSE FAILS " .. failures))
