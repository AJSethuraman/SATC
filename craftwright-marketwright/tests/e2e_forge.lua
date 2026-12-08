-- The game half of the Forge's end-to-end test (forge/tests/test_end_to_end.py runs it; not in SUITE.txt). A
-- collector's Marketwright records two sweeps, searches where a seller takes a listing down and puts it back up,
-- and two full scans 15 minutes apart, then writes MarketwrightDB the way the game saves it (DUMP). The Python side reads that as the
-- Forge would, sends back a brain, and calls BrainBack(text): the game loads it and drops what the Forge has.
dofile(TEST_ROOT .. "/stubs.lua")
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end
C_EncodingUtil = nil   -- packed as plain text here; the Forge reads deflate from the game (forge/pack.py)

COMMODITY = {}
C_AuctionHouse = C_AuctionHouse or {}
local A = C_AuctionHouse
A.IsThrottledMessageSystemReady = function() return true end
A.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
A.SendSearchQuery = function() end
A.GetItemKeyInfo = function() return { isCommodity = true } end
A.GetNumCommoditySearchResults = function(id) return #(COMMODITY[id] or {}) end
A.GetCommoditySearchResultInfo = function(id, i)
  local r = COMMODITY[id][i]
  return { unitPrice = r[1], quantity = r[2], auctionID = 100 + i, owners = r[3], timeLeftSeconds = r[4] }
end
A.HasFullCommoditySearchResults = function() return true end

MarketwrightBrain = { v = 1, collector = true }   -- the gaming PC's starter brain
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Record.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW")

local sweeping
MW.AH.Sweeping = function() return sweeping end
MW.AH.LastSweep = function() return GetTime(), 40, 3, 2 end
local function key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
local function later(sec) SERVER = SERVER + sec Advance(sec) end
local function sweep(list)
  sweeping = GetTime()
  local rows = {}
  for _, e in ipairs(list) do rows[#rows + 1] = { itemKey = key(e[1]), minPrice = e[2], totalQuantity = e[3] } end
  MW.NoteBrowse(rows)
  sweeping = nil
  MW.Record.Swept(40, #list)
end
local function search(id, rows)
  COMMODITY[id] = rows
  MW.AH.Search(id)
  FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
end

-- sweeps: prices only
sweep({ { 2589, 50, 400 }, { 2592, 80, 200 } })
later(600)
sweep({ { 2589, 50, 380 }, { 2592, 80, 200 } })
-- wool: Abe's dear listing goes (Bo's cheaper ones stay): taken down; then Abe's back: re-posted
search(2592, { { 80, 50, { "Bo" }, 40000 }, { 95, 20, { "Abe" }, 40000 } })
later(300)
search(2592, { { 80, 50, { "Bo" }, 39700 } })
later(300)
search(2592, { { 80, 50, { "Bo" }, 39400 }, { 90, 20, { "Abe" }, 172800 } })
-- linen: Cy's 60 at the cheapest bought out, Di's dearer 10 stay
search(2589, { { 50, 60, { "Cy" }, 40000 }, { 55, 10, { "Di" }, 40000 } })
later(60)
search(2589, { { 55, 10, { "Di" }, 40000 } })
MW.Record.FlushSearches()

-- two full scans of ours, 15 minutes apart: one of linen's two listings with days left is gone (sold)
local m = MW.I.Market()
m.items, m.scanAt, m.auctions, m.itemCount = "2589,50,40,55\n2592,80,70,85", GetServerTime(), 450, 2
m.prev = { t = m.scanAt, enc = "csv", data = "key,count,buyout,minBid,timeLeft,owner\n2589,20,1000,0,4,Cy\n2589,20,1000,0,4,Cy\n2592,50,4000,0,4,Bo", veryLong = 4 }
MW.Record.Scanned(m)
later(900)
m = MW.I.Market()
m.items, m.scanAt, m.auctions, m.itemCount = "2589,50,20,55\n2592,80,70,85", GetServerTime(), 450, 2
m.prev = { t = m.scanAt, enc = "csv", data = "key,count,buyout,minBid,timeLeft,owner\n2589,20,1000,0,4,Cy\n2592,50,4000,0,4,Bo", veryLong = 4 }
MW.Record.Scanned(m)

-- the saved file, as the game writes it
local function q(s) return '"' .. s:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n"):gsub("\r", "\\r") .. '"' end
local function ser(v, out)
  local t = type(v)
  if t == "table" then
    out[#out + 1] = "{\n"
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do
      out[#out + 1] = type(k) == "number" and ("[" .. k .. "] = ") or ("[" .. q(k) .. "] = ")
      ser(v[k], out)
      out[#out + 1] = ",\n"
    end
    out[#out + 1] = "}"
  elseif t == "string" then out[#out + 1] = q(v)
  elseif t == "number" or t == "boolean" then out[#out + 1] = tostring(v)
  else out[#out + 1] = "nil" end
end
local out = { "\nMarketwrightDB = " }
ser(MarketwrightDB, out)
out[#out + 1] = "\n"
DUMP = table.concat(out)
OUTBOX_N = #MarketwrightDB.outbox.b
OUTBOX_ID = MarketwrightDB.outbox.id

-- the Forge's answer comes back: loaded at the next login, and what it has is dropped
function BrainBack(text)
  local chunk = assert((loadstring or load)(text))
  chunk()
  MW.Record.Start()
  return #MarketwrightDB.outbox.b, MW.Brain
end
