-- Craftwright's timing (Craftwright/Time.lua): off at login then /craft on, purchases and trips are still timed; nothing
-- is timed while it is off.
dofile(TEST_ROOT .. "/stubs.lua")
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.off = true
FireEvent("PLAYER_LOGIN")
Advance(16)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local Tm = CW.Time
local function timed() local st = Tm.Store() return st and #st.buy or 0 end

check(not CW.On(), "off at login")
-- while off: nothing timed
for _ = 1, 3 do pcall(CW.AHDone, "buy", 2589, 1) Advance(2) end
check(timed() == 0, "off: no purchase timed (got " .. timed() .. ")")
CW.SetOn(true)
check(CW.On(), "/craft on")
check(Tm.hooked, "the timing is hooked in after /craft on")
for _ = 1, 4 do pcall(CW.AHDone, "buy", 2589, 1) Advance(2) end
check(timed() == 3, "four purchases 2 seconds apart: three timed (got " .. timed() .. ")")
check(Tm.Click("buy") == 2, "a purchase takes 2 seconds (got " .. tostring(Tm.Click("buy")) .. ")")

print(fails == 0 and "FIX CWPROFIT TIMEOFF OK" or ("FIX CWPROFIT TIMEOFF FAILS " .. fails))
