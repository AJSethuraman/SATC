-- Booty Bay, Gadgetzan and Everlook: one auction house for both sides, with listings of its own. What's seen there is
-- kept in a market of its own until you leave the zone; your faction's prices, sales and history are untouched, and
-- your lots, characters and bank stay your faction's. The Dec 5 Booty Bay scan that went in as the Horde's comes back
-- out: its scan, its sales, the prices it set (put back to the last scan before), its searches, its deposits.
dofile(TEST_ROOT .. "/stubs.lua")
ZONE, TOWN = "Orgrimmar", "Valley of Strength"
function GetRealZoneText() return ZONE end
function GetSubZoneText() return TOWN end
function UnitExists() return false end
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 10 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local function Wait(sec) SERVER = SERVER + sec Advance(sec) end   -- the server clock too
local MW = Marketwright
local I = MW.I
local DB = MarketwrightDB

-- your faction's auction house: its own key, as before
FireEvent("AUCTION_HOUSE_SHOW")
check(MW.MarketKey() == "Forever-Horde" and not MW.Neutral(), "Orgrimmar: the Horde's (got " .. MW.MarketKey() .. ")")
MW.NoteSearch(101, { { price = 100, qty = 20 } })
FireEvent("AUCTION_HOUSE_CLOSED")
check(DB.markets["Forever-Horde"].searched[101].b == 100, "a search there: the Horde's")

-- Booty Bay: kept apart
Wait(600)
ZONE, TOWN = "Stranglethorn Vale", "Booty Bay"
FireEvent("ZONE_CHANGED_NEW_AREA")
check(not MW.Neutral(), "only in the zone: still the Horde's until its auction house opens")
FireEvent("AUCTION_HOUSE_SHOW")
check(MW.MarketKey() == "Forever-Neutral" and MW.Neutral(), "Booty Bay's auction house: a market of its own (got " .. MW.MarketKey() .. ")")
check(MW.HomeKey() == "Forever-Horde", "your faction's key is still the Horde's")
MW.NoteSearch(101, { { price = 900, qty = 3 } })
check(DB.markets["Forever-Neutral"].searched[101].b == 900, "a search at Booty Bay: Booty Bay's")
check(DB.markets["Forever-Horde"].searched[101].b == 100, "the Horde's price untouched (got " .. DB.markets["Forever-Horde"].searched[101].b .. ")")
check(select(2, MW.History.Get(101)) == 900, "Booty Bay's own history while there")
MW.Inventory.NoteLot(101, 20, 50, I.Now(), "bought", true)
check(DB.lots["Forever-Horde"] and DB.lots["Forever-Horde"][101], "a lot bought there: still yours, under the Horde's")
check(not (DB.lots["Forever-Neutral"]), "no lots under Booty Bay")
local visitAt = I.Now()
check(MW.NeutralVisit(visitAt), "now: during a neutral visit")
FireEvent("AUCTION_HOUSE_CLOSED")
Wait(60)
check(MW.Neutral(), "closed, still in the zone: still Booty Bay's (a scan may still be being read)")
-- a subzone change in the same zone changes nothing
TOWN = "The Salty Sailor Tavern"
FireEvent("ZONE_CHANGED_NEW_AREA")
check(MW.Neutral(), "the tavern: still Booty Bay's")
-- leaving: the Horde's again
Wait(600)
ZONE, TOWN = "Duskwood", "Darkshire"
FireEvent("ZONE_CHANGED_NEW_AREA")
check(not MW.Neutral() and MW.MarketKey() == "Forever-Horde", "left the zone: the Horde's again")
check(select(2, MW.History.Get(101)) == 100, "the Horde's history, as it was (got " .. tostring(select(2, MW.History.Get(101))) .. ")")
check(MW.NeutralVisit(visitAt) and not MW.NeutralVisit(I.Now() + 120), "the visit is kept, and ends when you left")
-- Hammerprice's note from the visit doesn't come in as the Horde's; one from after does
Hammerprice = { MarketDB = function() return { items = {
  ["101"] = { b = 999, t = visitAt, v = 999 },
} } end }
MW.History.Import()
Advance(5)
check(select(2, MW.History.Get(101)) == 100, "Hammerprice's Booty Bay price stays out (got " .. tostring(select(2, MW.History.Get(101))) .. ")")
-- Gadgetzan and Everlook too; Orgrimmar never
for _, z in ipairs({ "Tanaris", "Winterspring" }) do
  ZONE, TOWN = z, ""
  FireEvent("AUCTION_HOUSE_SHOW")
  check(MW.Neutral(), z .. ": neutral")
  FireEvent("AUCTION_HOUSE_CLOSED")
  ZONE = "Orgrimmar"
  FireEvent("ZONE_CHANGED_NEW_AREA")
end
ZONE = "Orgrimmar"
FireEvent("AUCTION_HOUSE_SHOW")
check(not MW.Neutral(), "Orgrimmar's auction house: never neutral")
FireEvent("AUCTION_HOUSE_CLOSED")

-- The Dec 5 repair, on a copy that has the Booty Bay scan in its Horde market
local A, B = 1796514701, 1796518040   -- the last Horde scan, the Booty Bay scan
SERVER = B + 600
local function pack(s) local e, d = I.Pack(s) return e, d end
local m = { days = {}, spans = {}, scans = {}, pairs = {}, hist = {}, intra = {}, daily = {}, searched = {}, browsed = {}, looks = {} }
DB.markets["-Horde"] = m
DB.repaired = {}
DB.neutralVisits = {}
-- an earlier pair, counted first, and the Booty Bay one after it
local function add(a, b, sold, id) I.AddSales(m, a, b, sold, "test", id, "Jesus", I.SALES_V) end
add(A - 3600, A, { [101] = 10, [102] = 4 }, "Jesus@" .. A)
-- Booty Bay's day (the same day as the Horde scan in your time zone, or the next): as it was before it
local day = I.DayOf(B)
local was = m.days[day] or { h = 0, s = {}, hh = {} }
local before = { h = was.h, s101 = was.s[101] or 0, s102 = was.s[102] or 0, hh = {} }
for h = 0, 23 do before.hh[h] = was.hh and was.hh[h] or 0 end
add(A, B, { [101] = 5000, [103] = 700 }, "Jesus@" .. B)
check(m.days[day].s[101] >= 5000, "set up: Booty Bay's sales were added")
-- snapshots: the Horde's at A, Booty Bay's at B (today's, and the 3-hour slot)
local e1, d1 = pack("101,100,110")
m.intra[math.floor(A / 10800)] = { t = A, enc = e1, data = d1 }
local e2, d2 = pack("101,900,950\n103,70,75")
m.intra[math.floor(B / 10800)] = { t = B, enc = e2, data = d2 }
m.daily[day] = { t = B, enc = e2, data = d2 }
table.insert(m.scans, { t = A, n = 300000 })
table.insert(m.scans, { t = B, n = 41811 })
m.items, m.scanAt, m.auctions, m.itemCount = "101,900,3,950", B, 41811, 1
m.prev = { t = B }
-- history: 101 seen by the Horde today, then Booty Bay; 102 last seen days ago, stepped by Booty Bay's look;
-- 103 only ever at Booty Bay
local ALPHA = MW.History.ALPHA
-- (a first look on a new day steps the usual price: when Booty Bay's day isn't the Horde scan's, it did)
local newDay = I.DayOf(A) ~= day
m.hist[101] = newDay and { l = 900, t = B, a = 120 + (950 - 120) * ALPHA, d = 5 } or { l = 900, t = B, a = 120, d = 4 }
local old102 = 50
m.hist[102] = { l = 70, t = B, a = old102 + (60 - old102) * ALPHA, d = 6 }
m.searched[102] = { b = 70, v = 60, q = 2, t = B + 100 }
m.looks[102] = { { A - 100, 41, 45 }, { B + 100, 70, 60 } }
m.hist[104] = { l = 300, t = A - 86400 * 3, a = 300, d = 9 }   -- not touched at all
m.hist[103] = { l = 70, t = B, a = 75, d = 1 }
m.browsed[101] = { b = 900, q = 3, t = B + 2 }
DB.deposits = { [101] = { each = 30, t = B + 300 }, [104] = { each = 5, t = A - 600 } }
MW.RunRepairs()
local e = m.days[day]
check(math.abs(e.h - before.h) < 1e-9, ("the day's hours as before (%.4f, was %.4f)"):format(e.h, before.h))
check(math.abs((e.s[101] or 0) - before.s101) < 1e-9 and math.abs((e.s[102] or 0) - before.s102) < 1e-9 and not e.s[103],
  "the day's sales as before (101: " .. tostring(e.s[101]) .. ")")
local hhSame = true
for h = 0, 23 do if math.abs((e.hh[h] or 0) - (before.hh[h] or 0)) > 1e-9 then hhSame = false end end
check(hhSame, "each hour's weight as before")
check(not m.pairs["Jesus@" .. B] and #m.spans == 1 and m.pairs["Jesus@" .. A], "Booty Bay's pair out, the Horde's kept")
check(#m.scans == 1 and m.scans[1].t == A, "Booty Bay's scan out of the list")
if I.DayOf(A) == day then
  check(m.daily[day] and m.daily[day].t == A, "the day's prices: the last Horde scan's that day")
else
  check(m.daily[day] == nil, "the day's prices: none (no Horde scan that day)")
end
check(not m.intra[math.floor(B / 10800)] and m.intra[math.floor(A / 10800)], "its 3-hour slot out, the Horde's kept")
check(m.scanAt == nil and m.items == nil and m.prev == nil, "the latest prices and listings were Booty Bay's: cleared")
check(m.hist[101].l == 100 and m.hist[101].t == A and math.abs(m.hist[101].a - 120) < 1e-6 and m.hist[101].d == 4,
  "101: its lowest back to the Horde's at 6:51, its usual as it was (got " .. tostring(m.hist[101].a) .. ")")
check(m.hist[102].l == nil and math.abs(m.hist[102].a - old102) < 1e-6 and m.hist[102].d == 5,
  "102: Booty Bay's step taken back off its usual (got " .. tostring(m.hist[102].a) .. ", " .. tostring(m.hist[102].d) .. ")")
check(m.hist[103] == nil, "103: only ever at Booty Bay, gone")
check(m.hist[104].l == 300 and m.hist[104].d == 9, "104: not touched")
check(not m.searched[102] and not m.browsed[101], "its searches and the house list's prices out")
check(#m.looks[102] == 1 and m.looks[102][1][1] == A - 100, "its search out of the chart, the earlier one kept")
check(not DB.deposits[101] and DB.deposits[104], "its deposits out, the rest kept")
check(MW.NeutralVisit(B) and not MW.NeutralVisit(A), "the stretch is kept as a neutral visit")
check(MW.S.repaired and MW.S.repaired.scans == 1, "it says what it did")
-- not the copy that scanned it (no Jesus here): the exact values aren't used
check(m.hist[102].l == nil, "a guildmate's copy: rebuilt from its own scans only")
-- once only
m.hist[105] = { l = 1, t = B, a = 1, d = 1 }
MW.RunRepairs()
check(m.hist[105], "run once: a second load changes nothing")
-- on the copy that scanned it: the exact values from before
DB.repaired = {}
DB.chars = DB.chars or {}
DB.chars.Jesus = DB.chars.Jesus or {}
m.hist[39] = { l = 5, t = B, a = 10, d = 2 }
MW.RunRepairs()
check(m.hist[39].l == 8900 and m.hist[39].t == 1795366800 and m.hist[39].d == 1, "the scanning copy: 39 exactly as before (got "
  .. tostring(m.hist[39].l) .. ")")
-- an older guildmate's copy still sending the Booty Bay scan as the Horde's: left out
-- an older guildmate's copy still sending the Booty Bay scan as the Horde's: left out; a later one comes in
function IsInGuild() return true end
local function same(x) return x end
C_EncodingUtil = { CompressString = same, EncodeBase64 = same, DecodeBase64 = same, DecompressString = same }
local h = DB.markets["Forever-Horde"]
local TAB, NL = string.char(9), string.char(10)
local function snap(at, n) return "S" .. MW.MarketKey() .. TAB .. at .. TAB .. n .. TAB .. "1" .. TAB .. "Bob" .. NL .. "101,777,5,780" end
FireEvent("CHAT_MSG_ADDON", "Marketwright1", "71:1:1:" .. snap(B, 41811), "GUILD", "Bob-Forever")
Advance(1)
check(h.scanAt ~= B, "a guildmate's Booty Bay scan, sent as the Horde's: left out")
FireEvent("CHAT_MSG_ADDON", "Marketwright1", "72:1:1:" .. snap(B + 700, 300000), "GUILD", "Bob-Forever")
Advance(1)
check(h.scanAt == B + 700, "a guildmate's Horde scan after it: comes in (got " .. tostring(h.scanAt) .. ")")
-- Craftwright: no supply looks at a neutral house
ZONE, TOWN = "Stranglethorn Vale", "Booty Bay"
FireEvent("AUCTION_HOUSE_SHOW")
CW.Move.Note(101, 5, 900, I.Now() + 5000)
FireEvent("AUCTION_HOUSE_CLOSED")
local sup = CraftwrightDB.supply and CraftwrightDB.supply[101]
check(not sup or sup[#sup][1] ~= I.Now() + 5000, "Craftwright: Booty Bay's supply isn't the Horde's")
print(fails == 0 and "NEUTRAL OK" or ("NEUTRAL FAILS " .. fails))
