-- The stretch 0.7.1 dropped is put back once, where 0.7.1 dropped it, and nowhere else
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
SERVER = 1796503000
local function load(db)
  MarketwrightDB = db
  Marketwright = nil
  for _, f in ipairs({ "Marketwright.lua", "Restore.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "Settings.lua" }) do
    assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
  end
  PRINTS = {}
  FireEvent("ADDON_LOADED", "Marketwright")
  FireEvent("PLAYER_LOGIN")
  Advance(10)
  return Marketwright
end
local db = { salesV = 3, salesGap = 7200, markets = { ["-Horde"] = { days = {}, spans = {}, pairs = {}, scans = {} } } }
local MW = load(db)
local m = db.markets["-Horde"]
local d = m.days[MW.DayOf(1796501795)]
check(m.pairs["The@1796501795"] and d and math.abs(d.h - 5.06) < 0.01, "put back: 5 hours (got " .. tostring(d and d.h) .. ")")
check(d and d.s[15997] == 24261 and d.s[4387] == 862, "the long-stretch counts (shells " .. tostring(d and d.s[15997]) .. ")")
check(db.salesGap == nil, "once")
check(table.concat(PRINTS, "\n"):find("5 hours of sales dropped earlier are back"), "said so")
-- loaded again: not twice
MW = load(db)
d = db.markets["-Horde"].days[MW.DayOf(1796501795)]
check(math.abs(d.h - 5.06) < 0.01 and d.s[15997] == 24261, "not added twice")
-- a copy 0.7.1 never ran on: nothing
local db2 = { salesV = 3, markets = { ["-Horde"] = { days = {}, spans = {}, pairs = {}, scans = {} } } }
load(db2)
check(not db2.markets["-Horde"].pairs["The@1796501795"], "not on a copy that never dropped it")
print(fails == 0 and "MW RESTORE OK" or ("MW RESTORE FAILS " .. fails))
