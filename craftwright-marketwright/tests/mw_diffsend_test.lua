-- After two scans of ours, guildmates get the changed listings ("D") and the count ("P")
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
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(30)
-- Bob is around
FireEvent("CHAT_MSG_ADDON", "Marketwright1", "1:1:1:H" .. MW.MarketKey() .. "\t0\t1\n", "GUILD", "Bob-Forever")
Advance(10)
local nb, nq = MW.Scanned(8068)
check(nb == nil and nq == nil, "no full scan yet: nothing to say of an item, not \"none listed\" (got " .. tostring(nq) .. ")")
local function scan(rows)
  REPL = rows
  MarketwrightDB.lastRequest = 0
  FireEvent("AUCTION_HOUSE_SHOW") Advance(60)
  FireEvent("AUCTION_HOUSE_CLOSED")
end
scan({ { 8068, 6000, 18000, 4, "" }, { 2589, 20, 2000, 4, "" } })
SERVER = SERVER + 3600 NOW = (NOW or 0) + 3600
sent = {}
scan({ { 8068, 5909, 17727, 4, "" }, { 2589, 20, 2000, 4, "" } })
Advance(120)
local kinds = {}
for _, t in ipairs(sent) do local k = t:match("^%d+:1:%d+:(%a)") if k then kinds[k] = (kinds[k] or 0) + 1 end end
check(kinds.D and kinds.P and kinds.S, "sent prices, the count and the changed listings (got " .. table.concat((function() local o = {} for k, v in pairs(kinds) do o[#o + 1] = k .. "=" .. v end return o end)(), ",") .. ")")
local dtext
for _, t in ipairs(sent) do if t:match("^%d+:1:1:D") then dtext = t end end
check(dtext and dtext:find("8068|6000:18000:4|5909:17727:4", 1, true) and not dtext:find("2589|", 1, true), "only the shot changed (got " .. tostring(dtext and dtext:sub(1, 160)) .. ")")
-- the newest full scan, as it had an item (MW.Scanned): what the market window takes today's price from
local sb, sq, sv, st, sfrom = MW.Scanned(8068)
check(sb == 3 and sq == 5909 and sv == 3 and st == MW.Market().scanAt, "the scan's lowest, count and typical, and when (got " .. tostring(sb) .. ", " .. tostring(sq) .. ", " .. tostring(sv) .. ")")
sb, sq, sv, st = MW.Scanned(999999)
check(sb == nil and sq == 0 and sv == nil and st == MW.Market().scanAt, "an item the scan didn't have: none listed, no price")
print(fails == 0 and "MW DIFFSEND OK" or ("MW DIFFSEND FAILS " .. fails))
