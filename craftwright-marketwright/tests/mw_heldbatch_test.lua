-- A guildmate's sweeps and searches reach the Forge through the collector (Marketwright/Record.lua). Until 7 Dec 2026
-- only the collector's own sweeps and searches were recorded; a guildmate's full scans already went over guild sync,
-- their sweeps and searches went nowhere. The owner, 7 Dec 2026: "literally i thought we would make their scans save
-- to load to me", "like literally so high value". Now a guildmate holds each sweep and each batch of searches
-- (MarketwrightDB.heldB), sends the oldest once a collector is heard (Y), and drops it only when the collector says it
-- has it (y). The collector puts it in its outbox under the guildmate's name. A guildmate never sends "=" ("the same
-- as that item's last search"): the Forge reads that as anyone's last search, and the guildmate's last isn't that.
dofile(TEST_ROOT .. "/stubs.lua")
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end

C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return true end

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

-- a guildmate's copy: no Forge add-on
MarketwrightBrain = nil
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Record.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
local R = MW.Record
local SENT, HANDLER = {}, {}
local register = MW.Sync.Register
MW.Sync.Register = function(kind, fn) HANDLER[kind] = fn return register(kind, fn) end
MW.Sync.Send = function(kind, key, make) SENT[#SENT + 1] = { kind = kind, key = key, text = make() } end
MW.Sync.SendLater = function(kind, key, make) SENT[#SENT + 1] = { kind = kind, key = key, text = make() } end
MW.Sync.On = function() return true end
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
check(not R.Collector(), "a guildmate: not a collector")
check(HANDLER.Y and HANDLER.y, "the two new kinds are listened for")
for _, k in ipairs({ "S", "P", "D", "H", "h", "K", "X", "x", "f", "F", "B", "b", "C", "R", "G", "E", "e" }) do
  check(k ~= "Y" and k ~= "y", "Y and y are not a kind already in use (" .. k .. ")")
end
local function sent(k)
  local out = {}
  for _, x in ipairs(SENT) do if x.kind == k then out[#out + 1] = x end end
  return out
end
local function held() return MarketwrightDB.heldB and MarketwrightDB.heldB.b or {} end
local function heldText(h) return MW.I.Unpack(h.enc, h.data) end
local function has(list, x) for _, v in ipairs(list) do if v == x then return true end end return false end
local function linesOf(t)
  local out = {}
  for l in (t .. "\n"):gmatch("([^\n]*)\n") do out[#out + 1] = l end
  return out
end

-- a sweep, as the record test drives one
FireEvent("AUCTION_HOUSE_SHOW")
local sweeping = nil
MW.AH.Sweeping = function() return sweeping end
MW.AH.LastSweep = function() return GetTime(), 40, 3, 2 end
local function key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
local function sweep(at, list)
  sweeping = at
  local p = {}
  for i, e in ipairs(list) do p[i] = { itemKey = key(e[1]), minPrice = e[2], totalQuantity = e[3] } end
  MW.NoteBrowse(p)
  sweeping = nil
  R.Swept(40, #list)
end

-- no collector heard: held, nothing sent
SENT = {}
sweep(100, { { 2589, 50, 400 }, { 2592, 80, 200 }, { 4306, 120, 90 } })
check(#held() == 1, "a guildmate's sweep: held (got " .. #held() .. ")")
local t1 = held()[1] and heldText(held()[1]) or ""
local l1 = linesOf(t1)
check(l1[1] == "w\t1", "packed with its kind and number (got " .. tostring(l1[1]) .. ")")
check(l1[2] and l1[2]:find("\tfull\t"), "the sweep's header (got " .. tostring(l1[2]) .. ")")
check(has(l1, "2589,50,400") and has(l1, "4306,120,90"), "its items")
check(held()[1].by == MW.Me(), "under this player's name")
check(#sent("Y") == 0, "no collector heard: nothing sent")
check(not (MarketwrightDB.outbox and #MarketwrightDB.outbox.b > 0), "a guildmate has no outbox of its own")

-- searches: held as one batch when the house closes; a repeat search is left out, never "="
COMMODITY[2589] = { { 48, 20, { "Abe" }, 7200 } }
MW.AH.Search(2589) FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
SERVER = SERVER + R.SAME_EVERY + 1
MW.AH.Search(2589) FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)   -- the same, long enough later for a "="
FireEvent("AUCTION_HOUSE_CLOSED")
check(#held() == 2, "the searches: held (got " .. #held() .. ")")
local t2 = held()[2] and heldText(held()[2]) or ""
local l2 = linesOf(t2)
check(l2[1] == "q\t2", "packed with its kind and number (got " .. tostring(l2[1]) .. ")")
local rows = {}
for i = 3, #l2 do if l2[i] ~= "" then rows[#rows + 1] = l2[i] end end
check(#rows == 1 and rows[1]:find(",2589,c,48:20:Abe:7200$"), "one search, with its seller (got " .. table.concat(rows, " | ") .. ")")
check(not t2:find(",=\n") and not t2:find(",=$"), "a guildmate never sends \"=\"")

-- a collector for another market: nothing
HANDLER.K("Boss", "another market")
check(#sent("Y") == 0, "a collector for another market: not to them")

-- the collector heard: the oldest goes, and only that one
HANDLER.K("Boss", MW.MarketKey())
local y = sent("Y")
check(#y == 1, "the collector heard: one sent (got " .. #y .. ")")
check(y[1] and y[1].text == MW.Me() .. "\t" .. t1, "the oldest, with who it's from")
-- heard again before the "got it": not sent twice
HANDLER.K("Boss", MW.MarketKey())
check(#sent("Y") == 2, "heard again: from the oldest again, since it may not have reached them")
SENT = {}
R.SendHeldB()
check(#sent("Y") == 0, "on its way: not sent again")

-- someone else's "got it": nothing dropped
HANDLER.y("Boss", "Someone-Else\t1")
check(#held() == 2, "another player's got it: nothing dropped")
HANDLER.y("Boss", MW.Me() .. "\t9")
check(#held() == 2, "a number it doesn't hold: nothing dropped")
-- the collector's "got it": dropped, and the next goes
HANDLER.y("Boss", MW.Me() .. "\t1")
check(#held() == 1 and held()[1].n == 2, "got it: the sweep dropped")
y = sent("Y")
check(#y == 1 and y[1].text == MW.Me() .. "\t" .. t2, "and the searches go next")
HANDLER.y("Boss", MW.Me() .. "\t2")
check(#held() == 0, "got it: the searches dropped")
check((MarketwrightDB.heldB.bytes or 0) == 0, "what it holds is counted down to nothing (got " .. tostring(MarketwrightDB.heldB.bytes) .. ")")

-- a collector gone quiet: held again, not sent
Advance(R.ANNOUNCE * 2 + 1)
SENT = {}
sweep(200, { { 2589, 50, 380 } })
check(#held() == 1 and #sent("Y") == 0, "a collector not heard lately: held, not sent")

-- past HELD_B_MAX the oldest go, never the newest
local was = R.HELD_B_MAX
R.HELD_B_MAX = 1
sweep(300, { { 2589, 50, 370 }, { 2592, 70, 100 } })
check(#held() == 1 and heldText(held()[1]):find("2592,70,100"), "past the most it holds: the oldest go, the newest kept")
check(MarketwrightDB.heldB.bytes == #held()[1].data, "what it holds is counted (got " .. tostring(MarketwrightDB.heldB.bytes) .. ")")
R.HELD_B_MAX = was

-- a "got it" for a batch it no longer has: nothing breaks
HANDLER.y("Boss", MW.Me() .. "\t3")
check(#held() == 1, "a got it for one already dropped: nothing else dropped")

-- the collector's side: this copy becomes the collector and hears a guildmate's sweep and searches
MarketwrightBrain = { v = 1, collector = true }
SENT = {}
HANDLER.Y("Mate", "Mate-Realm\t" .. t1)
HANDLER.Y("Mate", "Mate-Realm\t" .. t2)
local o = MarketwrightDB.outbox
local function batches(k)
  local out = {}
  for _, b in ipairs(o and o.b or {}) do if b.k == k then out[#out + 1] = b end end
  return out
end
local w, q = batches("w"), batches("q")
check(#w == 1 and w[1].by == "Mate-Realm", "the sweep: in the outbox under the guildmate's name")
check(#q == 1 and q[1].by == "Mate-Realm", "the searches: in the outbox under the guildmate's name")
local wt = w[1] and MW.I.Unpack(w[1].enc, w[1].data) or ""
check(wt == table.concat(l1, "\n", 2), "the sweep as it was recorded (got " .. wt .. ")")
local acks = sent("y")
check(#acks == 2 and acks[1].text == "Mate-Realm\t1" and acks[2].text == "Mate-Realm\t2", "got it, for each")
-- anything else in a Y: nothing
local n0 = #o.b
HANDLER.Y("Mate", "Mate-Realm\ts\t3\nmarket\nx")
HANDLER.Y("Mate", "garbage")
check(#o.b == n0, "a scan or garbage in a Y: nothing added")
-- a guildmate's copy that hears a Y adds nothing
MarketwrightBrain = nil
SENT = {}
local h0 = #held()
HANDLER.Y("Mate", "Mate-Realm\t" .. t1)
check(#o.b == n0, "not the collector: nothing added")
check(#held() == h0, "not the collector: not held as its own either (got " .. #held() .. ")")
check(#sent("y") == 0, "not the collector: no got it")

-- the collector still sends "=" for its own repeats
MarketwrightBrain = { v = 1, collector = true }
R.Reset()
FireEvent("AUCTION_HOUSE_SHOW")
COMMODITY[2592] = { { 80, 5, { "Cy" }, 600 } }
MW.AH.Search(2592) FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2592)
SERVER = SERVER + R.SAME_EVERY + 1
MW.AH.Search(2592) FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2592)
R.FlushSearches()
q = batches("q")
local qt = MW.I.Unpack(q[#q].enc, q[#q].data)
check(qt:find(",2592,c,=$"), "the collector's repeat: \"=\" (got " .. (qt:gsub("\n", " | ")) .. ")")

if failures > 0 then error(failures .. " check(s) failed") end
print("mw_heldbatch_test: ok")
