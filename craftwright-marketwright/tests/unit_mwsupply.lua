-- Marketwright records how many of an item are listed at each look (Marketwright.Supply), by auction house, and
-- Craftwright reads it (CW.Move); what Craftwright kept itself is handed over once. Searches that found none are
-- Marketwright's record too (CW.LiveUnit). The owner, 10 Dec 2026: "i think MW should record anything and push to CW".
dofile(TEST_ROOT .. "/stubs.lua")
time = time or os.time
ZONE, TOWN = "Orgrimmar", "Valley of Strength"
function GetRealZoneText() return ZONE end
function GetSubZoneText() return TOWN end
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 10 }
ITEMS[102] = { name = "Wool Cloth", icon = 8, stack = 20, sell = 10 }
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
CraftwrightDB = { supply = {
  [101] = { { SERVER - 7200, 50, 90 }, { SERVER - 3600, 40, 95 } },
  [102] = { { SERVER - 5000, 9, 300 } },   -- taken at Booty Bay, before Marketwright told them apart
} }
local CW = LoadAddon()
assert(loadfile(MW_ROOT .. "/Supply.lua"))("Marketwright", {})
local MW = Marketwright
local SU = MW.Supply
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
MarketwrightDB.neutralVisits = { { SERVER - 5100, SERVER - 4900 } }
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(16)

-- what Craftwright kept: Marketwright's now, your faction's, and Craftwright's own gone
local l = SU.Of(101)
check(l and #l == 2 and l[2][2] == 40 and l[2][3] == 95, "Craftwright's looks handed over (got " .. tostring(l and #l) .. ")")
check(SU.Of(102) == nil, "Booty Bay's look left behind")
check(CraftwrightDB.supply == nil, "Craftwright keeps none of its own")
check(MarketwrightDB.markets[MW.HomeKey()].supply[101], "kept under your faction's auction house")

-- a look through Craftwright: Marketwright keeps it, Craftwright reads it
CW.Move.Note(101, 10, 120, SERVER - 60)
CW.Move.Note(101, 10, 120, SERVER - 60)   -- the same look again: once
local mv = CW.Move.Of(101, 100)
check(mv and mv.looks == 3 and mv.listed == 10 and mv.low == 120, "Craftwright reads Marketwright's looks (got " .. tostring(mv and mv.looks) .. ")")
check(mv.gone == 40, "50 to 10 in the last two hours (got " .. tostring(mv.gone) .. ")")

-- Marketwright's own looks, for items followed: a search of Linen Cloth goes in, Wool Cloth's (not followed) doesn't
MW.NoteSearch(101, { { price = 130, qty = 7 } })
MW.NoteSearch(102, { { price = 300, qty = 3 } })
l = SU.Of(101)
check(#l == 4 and l[4][2] == 7 and l[4][3] == 130, "a search: listed 7 at 1s 30c (got " .. tostring(l[#l][2]) .. ")")
check(SU.Of(102) == nil, "an item nobody follows: not kept")

-- at a neutral auction house: its own, never your faction's
ZONE, TOWN = "Stranglethorn Vale", "Booty Bay"
FireEvent("AUCTION_HOUSE_SHOW")
check(MW.Neutral(), "at Booty Bay")
check(SU.Of(101) == nil, "Booty Bay: none of the Horde's looks")
CW.Move.Note(101, 99, 50, MW.I.Now() + 5)
FireEvent("AUCTION_HOUSE_CLOSED")
ZONE, TOWN = "Orgrimmar", "Valley of Strength"
FireEvent("ZONE_CHANGED_NEW_AREA")
Advance(1)
check(not MW.Neutral(), "home again")
l = SU.Of(101)
check(l and l[#l][2] == 7, "the Horde's looks untouched by Booty Bay's (got " .. tostring(l and l[#l][2]) .. ")")

-- old looks go, every auction house's; no more than SU.MAX of one
for i = 1, SU.MAX + 3 do SU.Note(103, i, 10, SERVER + 3600 + i * SU.GAP) end
check(#SU.Of(103) == SU.MAX and SU.Of(103)[1][2] == 4, "the newest " .. SU.MAX .. " kept")
SU.Prune(SERVER + SU.KEEP + 1800)
check(SU.Of(101) == nil and SU.Of(103) ~= nil, "a look over 3 days old: dropped; a newer: kept")

-- a search that found none: Marketwright's record, and Craftwright says gone
check(CraftwrightDB.gone == nil, "Craftwright keeps no list of its own")
MW.NoteSearch(102, {})
local unit, fresh = CW.LiveUnit(102)
check(unit == nil and fresh == "gone", "none listed: gone, from Marketwright (got " .. tostring(fresh) .. ")")

if fails > 0 then error(fails .. " check(s) failed") end
print("DONE")
