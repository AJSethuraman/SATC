-- Vendor flips moved from Craftwright to Marketwright on 6 Dec 2026, and the owner's settings came with them: "we
-- would scrape the setting for flipping out of CW if it's all in MW, so just copy mine as defaults". Once, at login:
-- the minimums, the sound, the flip book (what's made, what's held), what was seen under a vendor's price, and what
-- vendors refuse. On if Craftwright had them on (either minimum set). Craftwright's keys are left where they were.
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
Hammerprice = nil
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end

local function load()
  Marketwright = nil
  for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Record.lua", "Flips.lua",
                       "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "FlipsPanel.lua", "Settings.lua" }) do
    assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
  end
  FireEvent("ADDON_LOADED", "Marketwright")
  FireEvent("PLAYER_LOGIN")
  Advance(0.1)
  return Marketwright.Flips
end

-- the owner's Craftwright save: stacks at 2s, gear off, the epic loot sound, a book with something held, a refusal
CraftwrightDB = {
  version = 7, flipMin = 200, flipMinGear = false, flipSoundKit = 31578,
  flipBook = { life = { bought = 300, paid = 9000, sold = 280, got = 14000, cost = 8400 },
               held = { ["Me-Realm"] = { [2589] = { n = 20, paid = 600 } } } },
  flipSeen = { [2589] = GetServerTime() - 100 },
  noVendor = { [4306] = true },
  sellPrices = { [2589] = 13, [4306] = 0 }, stackSizes = { [2589] = 20 },
  confirmByClick = true,
}
local FL = load()
local d = FL.DB()
check(d.on == true, "Craftwright had them on: on here")
check(d.flipMin == 200 and d.flipMinGear == false, "the minimums as they were: 2s, gear off")
check(d.flipSoundKit == 31578 and select(2, FL.FlipSound()) == "Epic loot", "the sound")
check(d.flipBook.life.bought == 300 and d.flipBook.life.sold == 280 and FL.FlipMade(d.flipBook.life) == 5600, "the book: in all +56s")
check(d.flipBook.held["Me-Realm"][2589].n == 20, "what's held")
check(d.flipSeen[2589] and d.noVendor[4306] and FL.Refused(4306), "seen lately, and what vendors refuse")
check(d.sellPrices[2589] == 13 and d.stackSizes[2589] == 20 and d.confirmByClick == true, "the kept vendor prices and the click to pay")
check(MarketwrightDB.flipsCarried, "marked: done")
check(CraftwrightDB.flipMin == 200 and CraftwrightDB.flipBook, "Craftwright's own left as they were")
-- a copy, not the same table: Marketwright's book moves on by itself
d.flipBook.life.bought = 301
check(CraftwrightDB.flipBook.life.bought == 300, "a copy, not shared")

-- once: changed in Marketwright, then a new login with Craftwright's old values still there: Marketwright's stay
d.flipMin = 500
d.on = false
FL = load()
check(FL.DB().flipMin == 500 and FL.DB().on == false, "carried once: the next login keeps Marketwright's own")
-- the flip settings gone from Marketwright's save (cleared by hand): the mark still says done, so the defaults, off
MarketwrightDB.flips = nil
FL = load()
check(FL.DB().on == false and FL.DB().flipMin == 100, "flip settings cleared: not carried again (the mark)")

-- someone without Craftwright, who installs it later: nothing to carry the first time, and not the next either
MarketwrightDB = nil
CraftwrightDB = nil
FL = load()
check(FL.DB().on == false and FL.DB().flipMin == 100 and FL.DB().flipMinGear == 1000, "no Craftwright: off, the defaults")
check(MarketwrightDB.flipsCarried, "looked once, marked")
CraftwrightDB = { flipMin = 300 }
FL = load()
check(FL.DB().on == false and FL.DB().flipMin == 100, "Craftwright later: not carried over (it looked once already)")

-- Craftwright with both minimums off: carried off
MarketwrightDB = nil
CraftwrightDB = { flipMin = false, flipMinGear = false }
FL = load()
check(FL.DB().on == false and FL.DB().flipMin == false and FL.DB().flipMinGear == false, "off in Craftwright: off here")
-- Craftwright with only its defaults (stacks 1s, gear 10s): they were on
MarketwrightDB = nil
CraftwrightDB = { flipMin = 100, flipMinGear = 1000 }
FL = load()
check(FL.DB().on == true and FL.DB().flipMin == 100, "Craftwright's defaults: on here")
-- a Craftwright save that never had flip settings: not "on", the defaults
MarketwrightDB = nil
CraftwrightDB = { version = 7, resale = "vendor" }
FL = load()
check(FL.DB().on == false and FL.DB().flipMin == 100, "a Craftwright save with no flip keys: nothing carried, off")
print(fails == 0 and "MW FLIP CARRY OK" or ("MW FLIP CARRY FAILS " .. fails))
