-- Marketwright.Supply keeps an item's looks thinned, not just the newest few: a look comes about once a minute at
-- the auction house, and the newest 12 of those were 11 minutes, so Craftwright's 6-hour and 24-hour comparisons
-- (CW.Move.Of) never had a look to compare with. Looks closer than SU.GAP to the one before take the newest one's
-- place; the newest look is always the last.
dofile(TEST_ROOT .. "/stubs.lua")
time = time or os.time
ZONE, TOWN = "Orgrimmar", "Valley of Strength"
function GetRealZoneText() return ZONE end
function GetSubZoneText() return TOWN end
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 10 }
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local CW = LoadAddon()
if not Marketwright.Supply then assert(loadfile(MW_ROOT .. "/Supply.lua"))("Marketwright", {}) end
local MW = Marketwright
local SU = MW.Supply
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(16)

-- 1,000 listed 20 hours and 5 hours ago, then an hour at the auction house, a look a minute, 400 listed
local T = SERVER
SU.Note(101, 1000, 90, T - 20 * 3600)
SU.Note(101, 1000, 90, T - 5 * 3600)
for i = 60, 0, -1 do SU.Note(101, 400, 95, T - i * 60) end
local l = SU.Of(101)
check(l[1][1] == T - 20 * 3600 and l[2][1] == T - 5 * 3600, "the looks from 20 and 5 hours ago are still there (oldest is "
  .. math.floor((T - l[1][1]) / 60) .. " minutes old)")
check(l[#l][1] == T and l[#l][2] == 400, "the newest look is the last")
check(#l <= 6, "an hour of looks a minute apart: a few kept (got " .. #l .. ")")
for i = 2, #l - 1 do
  check(l[i][1] - l[i - 1][1] >= SU.GAP, "kept looks are SU.GAP apart or more (look " .. i .. ")")
end
local mv = CW.Move.Of(101)
check(mv and mv.gone == 600 and mv.flag == "drain", "Craftwright sees 600 of 1,000 gone in 5 hours (got " .. tostring(mv and mv.gone) .. ")")
check(mv and mv.rise == -600, "and 600 fewer than a day ago (got " .. tostring(mv and mv.rise) .. ")")

-- a look no newer than the last: not kept, as before
local n = #l
SU.Note(101, 5, 95, T)
SU.Note(101, 5, 95, T - 30)
check(#SU.Of(101) == n and SU.Of(101)[n][2] == 400, "the same look again, or an older one: once")

-- the first two looks of an item are both kept, however close
SU.Note(102, 10, 50, T)
SU.Note(102, 9, 50, T + 60)
SU.Note(102, 8, 50, T + 120)
l = SU.Of(102)
check(#l == 2 and l[1][2] == 10 and l[2][2] == 8, "three looks a minute apart: the first and the newest (got " .. #l .. ")")

-- looks SU.GAP apart: all kept, up to SU.MAX, which spans half a day or more
for i = 1, SU.MAX + 3 do SU.Note(103, i, 10, T + i * SU.GAP) end
l = SU.Of(103)
check(#l == SU.MAX and l[1][2] == 4, "the newest " .. SU.MAX .. " kept")
check((SU.MAX - 2) * SU.GAP >= 6 * 3600, "a full list a look a minute spans Craftwright's 6 hours or more")

print(fails == 0 and "unit_fix_mwresell_supplythin OK" or ("unit_fix_mwresell_supplythin: " .. fails .. " failed"))
