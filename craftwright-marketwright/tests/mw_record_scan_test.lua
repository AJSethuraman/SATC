-- A full scan of ours reaches the Forge's record: its prices and its listings with their sellers for a collector;
-- held for a collector by anyone else (Marketwright/Record.lua)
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
local sent = {}
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function(prefix, text) sent[#sent + 1] = text return 0 end
function IsInGuild() return true end
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Record.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
MarketwrightBrain = { v = 1, collector = true }
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(30)
local function scan(rows)
  REPL = rows
  MarketwrightDB.lastRequest = 0
  FireEvent("AUCTION_HOUSE_SHOW") Advance(60)
  FireEvent("AUCTION_HOUSE_CLOSED")
end
scan({ { 8068, 6000, 18000, 4, "Abe" }, { 2589, 20, 2000, 3, "Bo" } })
local m = MW.I.Market()
local s, p = {}, {}
for _, b in ipairs(MarketwrightDB.outbox and MarketwrightDB.outbox.b or {}) do
  if b.k == "s" then s[#s + 1] = b elseif b.k == "p" then p[#p + 1] = b end
end
check(#s == 1 and #p == 1, "a collector's scan: its prices and its listings (got " .. #s .. ", " .. #p .. ")")
local st = s[1] and MW.I.Unpack(s[1].enc, s[1].data) or ""
check(st:find("^[^\n]*\t" .. m.scanAt .. "\t") and st:find("\n8068,"), "prices, with the scan's time (got " .. st:sub(1, 80) .. ")")
local pt = p[1] and MW.I.Unpack(p[1].enc, p[1].data) or ""
check(pt:find("Abe") and pt:find("Bo") and p[1].h:find("\t" .. m.scanAt .. "\t"), "listings with who sells them (got " .. pt:sub(1, 120) .. ")")
check(not MarketwrightDB.held or #MarketwrightDB.held == 0, "a collector holds nothing for anyone")
-- not a collector: held
MarketwrightBrain = nil
SERVER = SERVER + 3600 NOW = (NOW or 0) + 3600
scan({ { 8068, 5909, 17727, 4, "Abe" } })
check(MarketwrightDB.held and #MarketwrightDB.held == 1 and MarketwrightDB.held[1].t == m.scanAt, "anyone else: their scan held for a collector")
print(fails == 0 and "MW RECORD SCAN OK" or ("MW RECORD SCAN FAILS " .. fails))
