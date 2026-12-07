-- The Forge's sales each hour for an item (MW.ForgeHours), for the item page's charts: read from the brain's
-- h = "t0:n1,...,n168" (forge/brain.py, docs/forge-link.md). Nil when there is none or it doesn't read right; kept
-- per item until the brain changes.
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end

for _, f in ipairs({ "Marketwright.lua", "Restore.lua", "Errors.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua",
                     "Record.lua", "Demand.lua", "Flips.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Repair.lua",
                     "Charts.lua", "FlipsPanel.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)

local T0 = 1796400000 - 1796400000 % 3600
local function H(t0, vals)
  local out = {}
  for k = 1, 168 do out[k] = vals[k] or "0" end
  return t0 .. ":" .. table.concat(out, ",")
end
local function Items(items) MW.Brain = { at = 1796500000, markets = { [MW.MarketKey()] = items } } end

check(MW.ForgeHours(2589) == nil, "no Forge figures: nil")

Items({
  [2589] = { sold = 412.5, hrs = 31.5, h = H(T0, { "1", [2] = "2.5", [167] = "12", [168] = "3.4" }) },
  [2592] = { sold = 30, hrs = 9 },                                         -- none sent
  [3001] = { sold = 9, hrs = 9, h = H(T0 + 60, {}) },                      -- not on an hour
  [3002] = { sold = 9, hrs = 9, h = H(T0, {}):gsub(",0$", "") },           -- 167
  [3003] = { sold = 9, hrs = 9, h = H(T0, {}) .. ",0" },                   -- 169
  [3004] = { sold = 9, hrs = 9, h = H(T0, { [5] = "x" }) },                -- not a number
  [3005] = { sold = 9, hrs = 9, h = H(T0, { [5] = "-1" }) },               -- below none
  [3006] = { sold = 9, hrs = 9, h = H(T0, { [5] = "" }) },                 -- empty
  [3007] = { sold = 9, hrs = 9, h = 12345 },                               -- not a string
  [3008] = { sold = 9, hrs = 9, h = "garbage" },
  [3009] = { sold = 9, hrs = 9, h = ":" .. H(T0, {}):match(":(.*)") },     -- no t0
})
local t0, c, watched = MW.ForgeHours(2589)
check(t0 == T0, "t0 (got " .. tostring(t0) .. ")")
check(watched == 31.5, "and the hours it has watched, so the page leaves the hours before them blank (got " .. tostring(watched) .. ")")
check(type(c) == "table" and #c == 168, "168 counts (got " .. tostring(c and #c) .. ")")
check(c and c[1] == 1 and c[2] == 2.5 and c[3] == 0 and c[167] == 12 and c[168] == 3.4, "oldest first, as numbers")
check(MW.ForgeHours("2589") == T0, "an id given as text")
check(MW.ForgeHours(2592) == nil, "an item the Forge sent no hours for: nil")
check(MW.ForgeHours(9999) == nil, "an item the Forge has nothing on: nil")
for id = 3001, 3009 do check(MW.ForgeHours(id) == nil, id .. ": doesn't read right, nil") end

-- kept: the same array again while the brain is the same
local _, again = MW.ForgeHours(2589)
check(again == c, "kept per item")
-- the brain's figures changed in place under the same `at`: still the kept one (a new brain is a new table or `at`)
MW.Brain.markets[MW.MarketKey()][2589].h = H(T0, { "7" })
_, again = MW.ForgeHours(2589)
check(again == c, "the same brain: the kept one")
-- a new `at`: read again
MW.Brain.at = MW.Brain.at + 600
local _, fresh = MW.ForgeHours(2589)
check(fresh ~= c and fresh[1] == 7, "a new `at`: read again (got " .. tostring(fresh and fresh[1]) .. ")")
-- a new brain: read again
Items({ [2589] = { sold = 5, hrs = 9, h = H(T0 + 3600, { "4" }) } })
t0, fresh = MW.ForgeHours(2589)
check(t0 == T0 + 3600 and fresh[1] == 4, "a new brain: read again")
-- a new brain where the item has none: nil, not the old one
Items({ [2589] = { sold = 5, hrs = 9 } })
check(MW.ForgeHours(2589) == nil, "a new brain without it: nil")
-- an item that didn't read right is not read again under the same brain, and is under a new one
Items({ [3001] = { sold = 9, hrs = 9, h = "bad" } })
check(MW.ForgeHours(3001) == nil, "bad: nil")
MW.Brain.markets[MW.MarketKey()][3001].h = H(T0, {})
check(MW.ForgeHours(3001) == nil, "bad, kept as bad under the same brain")
Items({ [3001] = { sold = 9, hrs = 9, h = H(T0, {}) } })
check(MW.ForgeHours(3001) == T0, "a new brain: read again")

-- a guildmate's copy: the collector's figures (MW.Record's F) carry id, sold, hrs and est only: no hours
MW.Brain = nil
MarketwrightDB.forge = { [MW.MarketKey()] = { at = GetServerTime(), items = { [2589] = { sold = 412.5, hrs = 31, est = 0.2 } } } }
check(MW.ForgeSold(2589) == 412.5, "a guildmate's copy has the Forge's sales a day")
check(MW.ForgeHours(2589) == nil, "and no sales each hour: nil")
-- were a guildmate's figures to carry h, it would be read the same way
MarketwrightDB.forge = { [MW.MarketKey()] = { at = GetServerTime(), items = { [2589] = { sold = 5, hrs = 9, h = H(T0, { "2" }) } } } }
t0, c = MW.ForgeHours(2589)
check(t0 == T0 and c[1] == 2, "from DB.forge too, when there")

print(fails == 0 and "MW FORGEHOURS OK" or ("MW FORGEHOURS FAILS " .. fails))
