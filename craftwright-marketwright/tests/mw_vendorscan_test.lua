-- Each scan of yours reads what a vendor pays for what it saw, and the collector sends it to the Forge (Flips.lua
-- F.ScanVendor). The owner, 7 Dec 2026, after vendor flips bought Bottled Screams on a 2g 50s Forever had cut to 50s:
-- "why can we not save vendor price data when an item is scanned on the AH".
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local after0 = C_Timer.After
C_Timer.After = function(d, fn) return after0(d > 0 and d or 1 / 60, fn) end
REPL = {}
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.ReplicateItems = function() C_Timer.After(1, function() FireEvent("REPLICATE_ITEM_LIST_UPDATE") end) end
C_AuctionHouse.GetNumReplicateItems = function() return #REPL end
C_AuctionHouse.GetReplicateItemInfo = function(i)
  local r = REPL[i + 1]
  if not r then return nil end
  return "name", 1, r[2], 1, true, 1, 1, 0, 0, r[3], 0, false, nil, r[5], r[5], 0, r[1], true
end
C_AuctionHouse.GetReplicateItemTimeLeft = function(i) return REPL[i + 1][4] end
C_EncodingUtil = { CompressString = function(s) return s end, EncodeBase64 = function(s) return s end, DecodeBase64 = function(s) return s end, DecompressString = function(s) return s end }
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return true end
ITEMS[273131] = { name = "Bottled Screams", icon = 1, stack = 20, sell = 25000 }
ITEMS[2589] = { name = "Linen Cloth", icon = 1, stack = 20, sell = 13 }
ITEMS[8068] = { name = "Crocolisk Meat", icon = 1, stack = 20, sell = 50 }
ITEMS[4000] = { name = "Unloaded", icon = 1, stack = 20, sell = 90000 }
local cachedAsked = {}
C_Item.IsItemDataCachedByID = function(id) cachedAsked[id] = true return id ~= 4000 end
local infoAsked = {}
local info0 = C_Item.GetItemInfo
C_Item.GetItemInfo = function(id) infoAsked[id] = true return info0(id) end
for _, f in ipairs({ "Marketwright.lua", "Errors.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Record.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Repair.lua", "Charts.lua", "Flips.lua", "FlipsPanel.lua", "Settings.lua" }) do
  local chunk = loadfile(MW_ROOT .. "/" .. f)
  if chunk or f ~= "Charts.lua" then assert(chunk, f)("Marketwright", {}) end
end
MarketwrightBrain = { v = 1, collector = true }
local MW = Marketwright
local FL = MW.Flips
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(30)
local d = FL.DB()
check(d, "setup: flips' saved data")
d.sellPrices = { [273131] = 25000 }   -- known from before
local function scan(rows)
  REPL = rows
  MarketwrightDB.lastRequest = 0
  FireEvent("AUCTION_HOUSE_SHOW") Advance(60)
  FireEvent("AUCTION_HOUSE_CLOSED")
  Advance(5)
end
local function vbatches()
  local out = {}
  for _, b in ipairs(MarketwrightDB.outbox and MarketwrightDB.outbox.b or {}) do
    if b.k == "v" then out[#out + 1] = MW.I.Unpack(b.enc, b.data) end
  end
  return out
end
-- Forever cuts Bottled Screams to 50s; the next scan reads it
ITEMS[273131].sell = 5000
scan({ { 273131, 20, 1997000, 4, "Abe" }, { 2589, 20, 2000, 3, "Bo" }, { 8068, 20, 400, 4, "Cy" }, { 4000, 1, 100, 4, "Di" } })
local m = MW.I.Market()
check(d.sellPrices[273131] == 5000, "the scan read the game's 50s for Bottled Screams (got " .. tostring(d.sellPrices[273131]) .. ")")
check(d.sellAt and d.sellAt[273131] == m.scanAt, "kept with the scan it was read at")
check(d.sellPrices[8068] == 50, "meat listed at 20c under its 50c: read too (got " .. tostring(d.sellPrices[8068]) .. ")")
check(d.sellPrices[2589] == nil, "linen at 1s each, over its 13c, unknown before: not kept")
check(not infoAsked[4000], "an item the game hasn't loaded isn't asked for at the scan")
local vb = vbatches()
check(#vb == 1, "one batch of vendor prices for the Forge (got " .. #vb .. ")")
local v1 = vb[1] or ""
check(v1:find("^[^\n]*\t" .. m.scanAt .. "\n") and v1:find("\n273131,5000") and v1:find("\n8068,50"), "with the scan's time and each price (got " .. v1 .. ")")
-- the same prices at the next scan, the same day: nothing new to send
SERVER = SERVER + 600 NOW = (NOW or 0) + 600
scan({ { 273131, 20, 1997000, 4, "Abe" }, { 8068, 20, 400, 4, "Cy" } })
check(#vbatches() == 1, "unchanged the same day: not sent again (got " .. #vbatches() .. ")")
check(d.sellAt[273131] == MW.I.Market().scanAt, "but read again at this scan")
-- a change is sent at the next scan
ITEMS[8068].sell = 60
SERVER = SERVER + 600 NOW = (NOW or 0) + 600
scan({ { 273131, 20, 1997000, 4, "Abe" }, { 8068, 20, 400, 4, "Cy" } })
vb = vbatches()
check(#vb == 2 and vb[2]:find("\n8068,60") and not vb[2]:find("273131"), "only what changed (got " .. tostring(vb[2]) .. ")")
-- the Forge says a vendor pays less than this copy believes: no flip on it
local realForge = MW.ForgeItems
MW.ForgeItems = function() return { [273131] = { vp = 5000, usual = 30000, sold = 5 } } end
check(FL.Doubt(273131, 25000) == "forge", "the Forge's 50s against a believed 2g 50s: in doubt (got " .. tostring(FL.Doubt(273131, 25000)) .. ")")
check(FL.Doubt(273131, 5000) == nil, "agreeing: no doubt")
check(FL.Doubt(273131, 4000) == nil, "the Forge saying more than believed: the lower is bought on, no doubt")
MW.ForgeItems = realForge
-- not a collector: read, not sent
MarketwrightBrain = nil
ITEMS[8068].sell = 70
SERVER = SERVER + 600 NOW = (NOW or 0) + 600
scan({ { 8068, 20, 400, 4, "Cy" } })
check(d.sellPrices[8068] == 70 and #vbatches() == 2, "anyone else reads them and sends nothing")
-- and a copy that becomes the collector later still sends what it read meanwhile
MarketwrightBrain = { v = 1, collector = true }
SERVER = SERVER + 600 NOW = (NOW or 0) + 600
scan({ { 8068, 20, 400, 4, "Cy" } })
vb = vbatches()
check(#vb == 3 and vb[3]:find("\n8068,70"), "what it read as anyone else wasn't marked sent (got " .. tostring(vb[3]) .. ")")
print(fails == 0 and "MW VENDOR SCAN OK" or ("MW VENDOR SCAN FAILS " .. fails))
