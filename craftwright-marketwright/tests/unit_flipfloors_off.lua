-- Flips that were off (one setting, before Craftwright 0.8.10) stay off: gear doesn't come on by itself, and carried
-- over to Marketwright (6 Dec 2026) they're off there too.
dofile(TEST_ROOT .. "/stubs.lua")
CraftwrightDB = { version = 7, flipMin = false }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
Advance(0.1)
local ok = FL.DB().flipMin == false and FL.DB().flipMinGear == false and FL.DB().on == false and not FL.FlipsOn()
if not ok then print("FAIL: flips were off: gear stays off, and flips off (got " .. tostring(FL.DB().flipMinGear) .. ", "
  .. tostring(FL.DB().on) .. ")") end
print(ok and "FLIP FLOORS OFF OK" or "FLIP FLOORS OFF FAILS 1")
