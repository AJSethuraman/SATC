-- Flips that were off (one setting, before 0.8.10) stay off: gear doesn't come on by itself.
dofile(TEST_ROOT .. "/stubs.lua")
CraftwrightDB = { version = 7, flipMin = false }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local ok = CraftwrightDB.flipMin == false and CraftwrightDB.flipMinGear == false and not CW.FlipsOn()
if not ok then print("FAIL: flips were off: gear stays off (got " .. tostring(CraftwrightDB.flipMinGear) .. ")") end
print(ok and "FLIP FLOORS OFF OK" or "FLIP FLOORS OFF FAILS 1")
