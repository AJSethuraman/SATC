-- Nothing planned: stopping a job or a trip by hand leaves no route at all, not the leveling route. Kept per character
-- (across /reload) until you ask to level again: a click on the big button, a new target, or /craft level. A job from
-- the money list still runs while nothing's planned, and after it, nothing again. The owner, 5 Dec 2026: "when i say
-- i want to clear a route i just want NOTHING on the route".
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 5000
KNOWN[2663] = true
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
CraftwrightDB.flipMin, CraftwrightDB.flipMinGear = false, false
CraftwrightDB.target = { Blacksmithing = 20 }
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local S = CW.S
CW.UI.Show() Advance(0.1)
check(S.plan and not S.plan.idle and not CW.Idle(), "leveling to start with")

-- a job, stopped: nothing planned, not back to leveling
CW.StartJob({ spell = 2663, item = 2853, mats = { { id = 2840, n = 2, from = "ah" } } }, 5)
Advance(0.1)
check(S.plan and S.plan.job, "making 5 to sell")
CW.StopJob() Advance(0.1)
check(S.plan and S.plan.idle and #S.plan.steps == 0, "stopped: nothing planned")
check(S.msg and S.msg.text == "Stopped making it. Nothing planned.", "says so (got " .. tostring(S.msg and S.msg.text) .. ")")
local a = CW.Action()
check(a.label == "Nothing planned" and a.sub == "Click to level Blacksmithing again", "the button says so (got " .. tostring(a.label) .. ")")
-- the window's route says so too
CW.UI.Render()
local seen
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text == "Nothing planned. Click the button above to level." then seen = true end end
check(seen, "the route says nothing's planned")

-- a job while nothing's planned: it runs, and after it nothing again
CW.StartJob({ spell = 2663, item = 2853, mats = { { id = 2840, n = 2, from = "ah" } } }, 5)
Advance(0.1)
check(S.plan and S.plan.job, "a job from the money list runs")
CraftwrightDB.job[CW.Char()].done = 5
CW.Replan()
check(S.plan and S.plan.idle, "made: nothing planned again, not leveling")

-- a new target: leveling again
CW.SetTarget(60) Advance(0.1)   -- above the skill (55): a lower target is refused
check(not CW.Idle() and S.plan and not S.plan.idle, "a new target: leveling")

-- /craft clear and /craft level
SlashCmdList.CRAFTWRIGHT("clear") Advance(0.1)
check(CW.Idle() and S.plan.idle, "/craft clear: nothing planned")
SlashCmdList.CRAFTWRIGHT("level") Advance(0.1)
check(not CW.Idle() and not S.plan.idle, "/craft level: leveling")

-- stopping a job's own trip by hand keeps the job (you asked for it): only its trips stop
CW.StartJob({ spell = 2663, item = 2853, mats = { { id = 2840, n = 2, from = "ah" } } }, 5)
Advance(0.1)
S.route = { kind = "vendor", name = "Somewhere", npc = 1 }
CW.EndRoute(true) Advance(0.1)
check(S.plan and S.plan.job and not CW.Idle(), "a job's trip stopped: the job stays")
check(S.autoOff, "and no trips on their own")

print(fails == 0 and "IDLE OK" or ("IDLE FAILS " .. fails))
