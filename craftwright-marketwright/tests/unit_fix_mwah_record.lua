-- The record kept for the Forge (Marketwright/Record.lua), three fixes of 11 Dec 2026:
--   a sweep written late (cut by another add-on's search, the house closed 25 minutes on) carries the time its last
--     page was read, not the time it was written: the Forge files every row at the header's time;
--   each auction house has its own memory: a neutral house's first sweep is a full one, not "what changed since your
--     faction's", and a search there is never "=" for matching your faction's;
--   a guildmate's held sweep heard twice (its "got it" was lost) goes into the outbox once, and is answered twice.
dofile(TEST_ROOT .. "/stubs.lua")
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end

C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return true end
ZONE, TOWN = "Orgrimmar", "Valley of Strength"
function GetRealZoneText() return ZONE end
function GetSubZoneText() return TOWN end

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

MarketwrightBrain = { v = 1, collector = true }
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
MW.Sync.SendSoon = MW.Sync.SendLater
MW.Sync.On = function() return true end
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
check(R.Collector(), "a collector")
local function batches(k)
  local out = {}
  for _, b in ipairs(MarketwrightDB.outbox.b) do if not k or b.k == k then out[#out + 1] = b end end
  return out
end
local function lines(b)
  local out, head = {}, nil
  for l in (MW.I.Unpack(b.enc, b.data) .. "\n"):gmatch("([^\n]*)\n") do if head == nil then head = l elseif l ~= "" then out[#out + 1] = l end end
  return head, out
end
local function last(k) local b = batches(k) return lines(b[#b]) end
local function has(list, x) for _, v in ipairs(list) do if v == x then return true end end return false end
local function fields(head) local f = {} for v in head:gmatch("[^\t]+") do f[#f + 1] = v end return f end

FireEvent("AUCTION_HOUSE_SHOW")
local HOME = MW.MarketKey()
local sweeping
MW.AH.Sweeping = function() return sweeping, 1 end
MW.AH.LastSweep = function() return GetTime(), 40, 3, 2 end
local function key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
local function rows(list)
  local out = {}
  for _, e in ipairs(list) do out[#out + 1] = { itemKey = key(e[1]), minPrice = e[2], totalQuantity = e[3] } end
  return out
end
local function sweep(at, list)
  sweeping = at
  MW.NoteBrowse(rows(list))
  sweeping = nil
  R.Swept(40, #list)
end

-- 1. a cut sweep written late: the time its page was read
sweeping = 100
local read = SERVER
MW.NoteBrowse(rows({ { 2589, 50, 400 } }))
sweeping = nil
SERVER = SERVER + 1500
Advance(1500)
FireEvent("AUCTION_HOUSE_CLOSED")
local head = last("w")
local f = fields(head)
check(f[3] == "part" and tonumber(f[2]) == read, "a cut sweep written 1,500 s on: the time its page was read (got " .. tostring(f[2]) .. ", read at " .. read .. ")")
-- a later page moves it on
FireEvent("AUCTION_HOUSE_SHOW")
sweeping = 200
MW.NoteBrowse(rows({ { 2589, 50, 400 } }))
SERVER = SERVER + 30
MW.NoteBrowse(rows({ { 2592, 80, 200 } }))
read = SERVER
SERVER = SERVER + 600
FireEvent("AUCTION_HOUSE_CLOSED")
sweeping = nil
f = fields((last("w")))
check(tonumber(f[2]) == read, "two pages: the time of the last one (got " .. tostring(f[2]) .. ")")

-- 2. each auction house its own memory
R.Reset()
FireEvent("AUCTION_HOUSE_SHOW")
sweep(300, { { 14047, 60, 30 }, { 2589, 50, 400 }, { 2592, 80, 200 }, { 4306, 120, 90 } })
local ls
head, ls = last("w")
check(fields(head)[1] == HOME and fields(head)[3] == "full" and #ls == 4, "your faction's first sweep: full")
COMMODITY[2589] = { { 48, 20, { "Abe" }, 7200 } }
MW.AH.Search(2589)
FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
-- a sweep there cut by a search, still waiting to be written when you reach the neutral house
sweeping = 350
MW.NoteBrowse(rows({ { 4306, 120, 80 } }))
sweeping = nil
local nw, nq = #batches("w"), #batches("q")
-- Booty Bay (no close between: the record has to know by itself whose each was)
ZONE, TOWN = "Stranglethorn Vale", "Booty Bay"
FireEvent("AUCTION_HOUSE_SHOW")
check(MW.MarketKey() == "Forever-Neutral", "at the neutral house (got " .. MW.MarketKey() .. ")")
SERVER = SERVER + 100
Advance(100)
sweep(400, { { 2589, 50, 400 }, { 2592, 99, 1 } })
local w = batches("w")
check(#w == nw + 2, "the cut sweep and the neutral one: two batches (got " .. (#w - nw) .. ")")
head, ls = lines(w[nw + 1])
check(fields(head)[1] == HOME and fields(head)[3] == "part" and #ls == 1 and ls[1] == "4306,120,80",
  "the cut sweep: written under the house it was read at (got " .. head .. ")")
head, ls = lines(w[nw + 2])
check(fields(head)[1] == "Forever-Neutral" and fields(head)[3] == "full", "the neutral house's first sweep: full, under its own name (got " .. head .. ")")
check(#ls == 2 and has(ls, "2589,50,400") and has(ls, "2592,99,1"), "with every item, also one at your faction's figures (got " .. table.concat(ls, " ") .. ")")
-- the same listings searched there: its listings, not "="
MW.AH.Search(2589)
FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
local q = batches("q")
check(#q == nq + 1, "the search at your faction's house went out when the house changed (got " .. (#q - nq) .. ")")
if q[nq + 1] then
  head, ls = lines(q[nq + 1])
  check(fields(head)[1] == HOME and #ls == 1 and ls[1]:find(",2589,c,48:20:Abe:7200$"), "under your faction's name (got " .. head .. " / " .. table.concat(ls, " ") .. ")")
end
FireEvent("AUCTION_HOUSE_CLOSED")
head, ls = last("q")
check(fields(head)[1] == "Forever-Neutral" and #ls == 1 and not ls[1]:find(",=$"), "the neutral search: its listings, not \"=\" (got " .. head .. " / " .. table.concat(ls, " ") .. ")")
-- back home: compared with your faction's last sweep, and nothing from the neutral house is called gone or new
ZONE, TOWN = "Orgrimmar", "Valley of Strength"
FireEvent("AUCTION_HOUSE_SHOW")
check(MW.MarketKey() == HOME, "home again")
sweep(500, { { 14047, 60, 30 }, { 2589, 50, 400 }, { 2592, 80, 200 }, { 4306, 120, 80 } })
head, ls = last("w")
check(fields(head)[1] == HOME and fields(head)[3] == "changes" and #ls == 0, "home again: nothing changed since your faction's last (got " .. head .. " / " .. table.concat(ls, " ") .. ")")
SERVER = SERVER + 100
MW.AH.Search(2589)
FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
FireEvent("AUCTION_HOUSE_CLOSED")
head, ls = last("q")
check(fields(head)[1] == HOME and #ls == 1 and ls[1]:find(",=$"), "and the same search there: \"=\" (got " .. head .. " / " .. table.concat(ls, " ") .. ")")

-- 3. a guildmate's held sweep heard twice: kept once, answered twice
local function acks() local n = 0 for _, x in ipairs(SENT) do if x.kind == "y" then n = n + 1 end end return n end
local n0, a0 = #batches("w"), acks()
local msg = "Bob-Forever\tw\t3\n" .. HOME .. "\t1700000500\tpart\t1\t2\n2589,50,400"
HANDLER.Y("Bob-Forever", msg)
HANDLER.Y("Bob-Forever", msg)
check(#batches("w") == n0 + 1, "heard twice: in the outbox once (got " .. (#batches("w") - n0) .. ")")
check(acks() == a0 + 2, "and \"got it\" said both times (got " .. (acks() - a0) .. ")")
check(batches("w")[n0 + 1].by == "Bob-Forever", "under the guildmate's name")
-- their saved file was wiped: number 3 again, another sweep. Kept.
HANDLER.Y("Bob-Forever", "Bob-Forever\tw\t3\n" .. HOME .. "\t1700009999\tpart\t1\t2\n2589,50,390")
check(#batches("w") == n0 + 2, "the same number on another sweep: kept (got " .. (#batches("w") - n0) .. ")")
HANDLER.Y("Cat-Forever", "Cat-Forever\tw\t3\n" .. HOME .. "\t1700000500\tpart\t1\t2\n2589,50,400")
check(#batches("w") == n0 + 3, "another guildmate's number 3: kept")

print(failures == 0 and "FIX MWAH RECORD OK" or ("FIX MWAH RECORD FAILS " .. failures))
