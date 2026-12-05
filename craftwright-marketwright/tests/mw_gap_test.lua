-- Sales over long stretches: kept (up to 11 hours apart), counted by how likely each listing that could have run out
-- was bought rather than ran out; a guildmate's count or changed listings the same; a stretch 0.7.1 dropped, restored.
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
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(30)
local m = MW.I.Market()
local KEY = MW.MarketKey()
check(MW.I.MAX_GAP == 11 * 3600, "stretches up to 11 hours count")

-- the rule, 5 hours apart. Item 1: two lots that couldn't run out (12+ hours), one bought; item 2: two, neither bought.
-- Both gone lots are cheaper than the one bought: if still up when it was, they went first (buyers take the cheapest).
-- The 30 min-2 hour one was up at a moment in the 5 hours a quarter of the time: 2.5; the 2-12 hour one 91%: 9.1.
-- So 10 + 2.5 + 9.1 = 22
local prev = { [1] = { 10, 1000, 4, "", 10, 1000, 4, "", 10, 900, 2, "", 10, 950, 3, "" },
               [2] = { 5, 500, 4, "", 5, 500, 4, "" } }
local cur = { [1] = { 10, 1000, 4, "" }, [2] = { 5, 500, 4, "", 5, 500, 4, "" } }
local sold = MW.SoldBetween(prev, cur, 5 * 3600, 4, false)
check(sold[1] == 22 and not sold[2], "5 hours: 22 of item 1 (got " .. tostring(sold[1]) .. "), none of item 2")
-- at the price of the one bought (nothing dearer bought): the share sure lots sold at, a steady chance an hour.
-- Market share 1/4, the item's (1 + 2 x 1/4) / 4 = 0.375: the 30 min-2 hour lot 11% (1.1), the 2-12 hour one 65% (6.5)
local prev2 = { [1] = { 10, 1000, 4, "", 10, 1000, 4, "", 10, 1000, 2, "", 10, 1000, 3, "" }, [2] = { 5, 500, 4, "", 5, 500, 4, "" } }
local cur2 = { [1] = { 10, 1000, 4, "" }, [2] = { 5, 500, 4, "", 5, 500, 4, "" } }
local s2 = MW.SoldBetween(prev2, cur2, 5 * 3600, 4, false)
check(s2[1] == 18, "at the same price: 10 + 1.1 + 6.5 = 18 (got " .. tostring(s2[1]) .. ")")
-- dearer than one up all along: it would have been left for the cheaper one, so it ran out
local s3 = MW.SoldBetween({ [1] = { 10, 1000, 4, "", 10, 1000, 4, "", 10, 1200, 3, "" } }, { [1] = { 10, 1000, 4, "" } }, 5 * 3600, 4, false)
check(s3[1] == 10, "dearer than one up all along: not counted (got " .. tostring(s3[1]) .. ")")
-- the same an hour apart: the cheapest-first rule as before (the lots with 2+ hours left are sure then)
sold = MW.SoldBetween(prev, cur, 3600, 4, false)
check(sold[1] == 30, "an hour: the 2-12 hour lot sure, the cheaper short one bought before the dearer: 30 (got " .. tostring(sold[1]) .. ")")
-- no listing anywhere that couldn't run out bought: the ones that could, not counted
prev = { [3] = { 10, 900, 2, "", 10, 950, 3, "" }, [4] = { 5, 500, 4, "" } }
cur = { [4] = { 5, 500, 4, "" } }
sold = MW.SoldBetween(prev, cur, 5 * 3600, 4, false)
check(not sold[3], "nothing to say anything sold: what could have run out isn't counted")

-- your own scans 3 hours apart: counted
local function scan(rows)
  REPL = rows
  MarketwrightDB.lastRequest = 0
  FireEvent("AUCTION_HOUSE_SHOW") Advance(60)
  FireEvent("AUCTION_HOUSE_CLOSED")
end
local function sold1(id) local d = m.days[MW.DayOf(GetServerTime())] return d and d.s[id] or 0 end
local before = sold1(15997)
scan({ { 15997, 10000, 270000, 4, "" }, { 15997, 815, 22005, 4, "" } })
SERVER = SERVER + 3 * 3600 NOW = (NOW or 0) + 3 * 3600
scan({ { 15997, 815, 22005, 4, "" } })
check(sold1(15997) - before == 10000, "scans 3 hours apart: the lot of 10,000 gone counted (got " .. sold1(15997) - before .. ")")

-- a guildmate's count: 3 hours, taken; 12 hours, not
local function msg(kind, head, body)
  FireEvent("CHAT_MSG_ADDON", "Marketwright1", "7:1:1:" .. kind .. head .. "\n" .. body, "GUILD", "Bob-Forever")
  Advance(2)
end
local now = GetServerTime()
local b8 = sold1(8069)
msg("P", table.concat({ KEY, "Bob@" .. now - 60, now - 60 - 12 * 3600, now - 60, "Bob", 3 }, "\t"), "8069:5000")
check(sold1(8069) == b8, "a guildmate's count over 12 hours: not taken")
msg("P", table.concat({ KEY, "Bob@" .. now - 30, now - 30 - 3 * 3600, now - 30, "Bob", 3 }, "\t"), "8069:50")
print(fails == 0 and "MW GAP OK" or ("MW GAP FAILS " .. fails))
