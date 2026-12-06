-- WoW Forever names a character in full ("The Sticker") on the guild channel and roster, while UnitName gives the
-- first name ("The"). Marketwright learns the full name (the roster, by GUID) and folds what was kept under the first
-- name into it, Craftwright's too. The owner, 6 Dec 2026: "wow forever always uses full names so we might as well too".
-- The flip book had the same character twice ("The", and "The-" carried over from Craftwright), with 112 Shadow Silk
-- sold long since still held under the second.
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
function UnitName() return "The" end
MarketwrightDB = {
  chars = { The = { mail = {}, bank = { [2589] = 3 } } },
  flips = { on = true, flipMin = 100, flipBook = {
    life = { bought = 0, paid = 0, sold = 0, got = 0, cost = 0 },
    held = { The = { [10285] = { n = 118, paid = 117882 } },
             ["The-"] = { [10285] = { n = 112, paid = 111880 }, [4337] = { n = 62, paid = 46394 } } } } },
}
CraftwrightDB = { learned = { ["The-Forever"] = { [1] = true } },
                  made = { ["The-Forever"] = { [5] = 2 }, ["The Sticker-Forever"] = { [6] = 1 } } }
ROSTER = {}
function GetNumGuildMembers() return #ROSTER end
function GetGuildRosterInfo(i)
  local r = ROSTER[i]
  return r[1], nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, r[2]
end
C_GuildInfo = C_GuildInfo or {}
C_GuildInfo.GuildRoster = function() end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
ITEMS[10285] = { name = "Shadow Silk", icon = 1, stack = 20, sell = 1000 }
ITEMS[4337] = { name = "Thick Spider's Silk", icon = 1, stack = 20, sell = 750 }
AddItem(10285, 118)
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local MW = Marketwright

check(MW.Me() == "The" and not MW.FullName(), "no roster yet: the first name (got " .. MW.Me() .. ")")
check(CW.Char() == "The-Forever", "Craftwright the same (got " .. CW.Char() .. ")")

-- the roster: someone else whose name starts the same, and this character, found by its GUID
ROSTER = { { "The Other-", "Player-9" }, { "The Sticker-", "Player-1" } }
FireEvent("GUILD_ROSTER_UPDATE")
check(MW.FullName() == "The Sticker" and MW.Me() == "The Sticker", "learned from the roster, by GUID (got " .. MW.Me() .. ")")
check(CW.Char() == "The Sticker-Forever", "Craftwright names it in full (got " .. CW.Char() .. ")")
check(MarketwrightDB.fullNames and MarketwrightDB.fullNames["Player-1"] == "The Sticker", "kept, by GUID")

local held = MarketwrightDB.flips.flipBook.held
local mine = held["The Sticker"] or {}
check(held.The == nil and held["The-"] == nil, "the flip book: one name")
check(mine[10285] and mine[10285].n == 118, "Shadow Silk: added up, then no more than you have (got "
  .. tostring(mine[10285] and mine[10285].n) .. ")")
check(mine[10285] and math.abs(mine[10285].paid - (117882 + 111880) * 118 / 230) < 1, "what they cost, in proportion")
check(mine[4337] == nil, "none of these left: dropped")
check(MarketwrightDB.chars["The Sticker"] and MarketwrightDB.chars["The Sticker"].bank[2589] == 3 and MarketwrightDB.chars.The == nil,
  "your record: moved")
check(CraftwrightDB.learned["The Sticker-Forever"] and CraftwrightDB.learned["The Sticker-Forever"][1]
  and CraftwrightDB.learned["The-Forever"] == nil, "Craftwright's: moved")
local made = CraftwrightDB.made["The Sticker-Forever"]
check(made[6] == 1 and made[5] == 2 and CraftwrightDB.made["The-Forever"] == nil, "under both: merged, the full name's kept")

-- someone else's name is never taken; the first name still counts as you
check(not MW.LearnFullName("Theodore", "test") and MW.FullName() == "The Sticker", "a name not starting \"The \": not this character")
check(MW.IsMe("The Sticker") and MW.IsMe("The") and MW.IsMe("The Sticker-Forever") and not MW.IsMe("The Other"), "who's you")

-- the next login: known at once, before any roster
ROSTER = {}
check(MW.Me() == "The Sticker", "known from then on")

print(fails == 0 and "FULL NAME OK" or ("FULL NAME FAILS " .. fails))
