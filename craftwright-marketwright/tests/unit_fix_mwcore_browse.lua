-- The auction house's own list, a page at a time: gear that comes in versions keeps its lowest and its count across
-- pages, and a list higher than an old typical price doesn't show the old one as the price.
dofile(TEST_ROOT .. "/stubs.lua")
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end

C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end
C_AuctionHouse = C_AuctionHouse or {}
local A = C_AuctionHouse
local ASKED
A.IsThrottledMessageSystemReady = function() return true end
A.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
A.SendSearchQuery = function(key) ASKED = key end
local BROWSE, COMMOD = {}, {}
A.GetBrowseResults = function() return BROWSE end
A.GetItemKeyInfo = function(key) return { isCommodity = COMMOD[key.itemID] or false } end

for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)

ITEMS[4387] = { name = "Iron Strut", icon = 1, stack = 20, sell = 125 }
ITEMS[9001] = { name = "Gear Piece", icon = 1, stack = 1, sell = 100 }
COMMOD[4387] = true
local told
MW.OnLook(function(ids, kind) if kind == "browse" then told = ids end end)
local function row(id, suffix, price, qty) return { itemKey = { itemID = id, itemLevel = 20, itemSuffix = suffix }, minPrice = price, totalQuantity = qty } end

-- page 1: the cheap version, 3 at 80c
BROWSE = { row(9001, 1017, 80, 3) }
FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
local b, q = MW.Item(9001)
check(b == 80 and q == 3, "page 1: 3 at 80c (got " .. tostring(b) .. " " .. tostring(q) .. ")")
-- page 2, only what was added: another version, 1 at 3g
told = nil
FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", { row(9001, 1200, 30000, 1) })
b, q = MW.Item(9001)
check(b == 80, "page 2 added: the lowest is still page 1's 80c (got " .. tostring(b) .. ")")
check(q == 4, "page 2 added: both versions counted, 4 (got " .. tostring(q) .. ")")
check(MW.S.keys[9001] and MW.S.keys[9001].itemSuffix == 1017, "a search still asks for the cheapest version (got " .. tostring(MW.S.keys[9001] and MW.S.keys[9001].itemSuffix) .. ")")
check(told and told[9001] and told[9001].b == 80 and told[9001].q == 4, "listeners get both pages' figures (got "
  .. tostring(told and told[9001] and told[9001].b) .. " " .. tostring(told and told[9001] and told[9001].q) .. ")")
-- page 3: a cheaper one yet: the lowest and the version to search move to it
FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", { row(9001, 55, 70, 2) })
b, q = MW.Item(9001)
check(b == 70 and q == 6, "a cheaper version on a later page takes the lowest (got " .. tostring(b) .. " " .. tostring(q) .. ")")
check(MW.S.keys[9001].itemSuffix == 55, "and is the one a search asks for")
-- the game, at times: the whole list so far once more, then the page that was added: nothing counted twice
BROWSE = { row(9001, 1017, 80, 3), row(9001, 1200, 30000, 1) }
FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", { row(9001, 1200, 30000, 1) })
b, q = MW.Item(9001)
check(b == 80 and q == 4, "a page met twice counts once (got " .. tostring(b) .. " " .. tostring(q) .. ")")
-- a new list starts over: what the last one held isn't added to it
BROWSE = { row(9001, 1200, 29000, 1) }
FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
b, q = MW.Item(9001)
check(b == 29000 and q == 1, "a new list: its own figures alone (got " .. tostring(b) .. " " .. tostring(q) .. ")")
check(MW.S.keys[9001].itemSuffix == 1200, "and its own version")

-- the typical price: an old scan's, lower than the list's lowest now, is not shown as the price
local m = MW.Market()
m.items, m.scanAt = "4387,1000,50,1000,2", SERVER - 3 * 86400
BROWSE = { { itemKey = { itemID = 4387, itemLevel = 0, itemSuffix = 0 }, minPrice = 2500, totalQuantity = 40 } }
FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
local v
b, q, v = MW.Item(4387)
check(b == 2500 and q == 40, "the list's lowest and count")
check(v == 2500, "typical: never under the newer lowest (got " .. tostring(v) .. ")")
-- the list cheaper than the scan's typical: the typical stays the scan's
BROWSE = { { itemKey = { itemID = 4387, itemLevel = 0, itemSuffix = 0 }, minPrice = 700, totalQuantity = 40 } }
FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
b, q, v = MW.Item(4387)
check(b == 700 and v == 1000, "a cheaper list: the typical stays the scan's (got " .. tostring(b) .. " " .. tostring(v) .. ")")

print(failures == 0 and "unit_fix_mwcore_browse OK" or ("unit_fix_mwcore_browse: " .. failures .. " FAILED"))
