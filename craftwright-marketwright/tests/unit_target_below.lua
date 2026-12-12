-- A target at or below your skill plans nothing, so it is refused with a reason, and an empty route says why it is
-- empty. The owner, 12 Dec 2026: Blacksmithing at its 150 cap, 75 typed as the target, "the panel is just not
-- populating" with nothing saying why.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 5000
KNOWN[2663] = true
PROF.rank, PROF.max = 150, 150
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
CraftwrightDB.flipMin, CraftwrightDB.flipMinGear = false, false
CraftwrightDB.target = { Blacksmithing = 225 }
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local S = CW.S
CW.UI.Show() Advance(0.1)
local function routeSays(text)
  CW.UI.Render()
  for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text == text then return true end end
end

-- at the cap, aiming past it: the route says to train
check(S.plan and S.plan.done, "at the cap: nothing to craft")
check(routeSays("At your skill cap (150). Train Expert to go on."), "the route says to train Expert")

-- 75 typed at 150: refused, the old target kept, and it says why
CW.SetTarget(75) Advance(0.1)
check(S.target == 225, "the target stays 225 (got " .. tostring(S.target) .. ")")
check(S.msg and S.msg.text == "Your Blacksmithing is already 150. To plan a lower range: /craft plan",
  "says why (got " .. tostring(S.msg and S.msg.text) .. ")")
check(CW.CharTargets().Blacksmithing ~= 75, "75 not saved")
-- 150, the skill itself, is refused too
CW.SetTarget(150) Advance(0.1)
check(S.target == 225, "a target equal to the skill is refused")

-- below the cap with room: a target reached says so
PROF.rank, PROF.max = 120, 150
CW.Replan() Advance(0.1)
CW.SetTarget(140) Advance(0.1)
check(S.target == 140 and S.plan and not S.plan.done, "120 to 140 plans")
PROF.rank = 140
CW.Replan() Advance(0.1)
check(S.plan and S.plan.done and routeSays("Target reached: 140."), "reached: the route says so")

-- nothing planned, then a new target: the old "Nothing planned" message is replaced
PROF.rank = 120
CW.Replan() Advance(0.1)
SlashCmdList.CRAFTWRIGHT("clear") Advance(0.1)
CW.SetTarget(145) Advance(0.1)
check(not CW.Idle() and S.msg and S.msg.text == "Leveling Blacksmithing again.",
  "a new target while nothing's planned says so (got " .. tostring(S.msg and S.msg.text) .. ")")

print(fails == 0 and "TARGET BELOW OK" or ("TARGET BELOW FAILS " .. fails))
