-- The step you're on: once you've acted on it, small price moves don't switch it
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[2835] = { name = "Rough Stone", icon = 3, stack = 20, sell = 1 }
ITEMS[3470] = { name = "Rough Grinding Stone", icon = 4, stack = 20, sell = 2 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 90, rank = 1 }
RECIPES[3326] = { spell = 3326, name = "Rough Grinding Stone", skill = "Blacksmithing", item = 3470, makes = 1, reagents = { 2835, 2 }, yellow = 20, grey = 90, rank = 1 }
MARKET[2840] = 900; MARKET[2835] = 1000; MARKET[2853] = 1; MARKET[3470] = 1
KNOWN[2663] = true KNOWN[3326] = true
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local function first() return CW.S.plan and CW.S.plan.steps[1] and CW.S.plan.steps[1].spell end

CW.Replan() Advance(0.1)
check(first() == 2663, "bracers: bars 900 against stone 1000")
-- not started: a small move switches
MARKET[2835] = 850
CW.Replan() Advance(0.1)
check(first() == 3326, "not started yet: stone at 850 wins")
MARKET[2835] = 1000
CW.Replan() Advance(0.1)
check(first() == 2663, "back to bracers")
-- started: crafting it commits to it
CW.Craft(2663, 1)
CW.S.crafting = nil
check(CraftwrightDB.commit and CraftwrightDB.commit[CW.Char()].spell == 2663, "committed to bracers")
MARKET[2835] = 850
CW.Replan() Advance(0.1)
check(first() == 2663, "started: stone 6% cheaper doesn't switch it")
local said = CW.S.msg and CW.S.msg.text or ""
check(not said:find("instead of"), "nothing said")
-- a lot cheaper: switches, and says so
MARKET[2835] = 400
CW.Replan() Advance(0.1)
check(first() == 3326, "stone at less than half: switches")
check(CW.S.msg and CW.S.msg.text:find("instead of Copper Bracers"), "says it switched (got " .. tostring(CW.S.msg and CW.S.msg.text) .. ")")
check(CraftwrightDB.commit[CW.Char()] == nil, "the old step let go")
local logged = false
for _, l in ipairs(CraftwrightDB.log) do if l:find("step: Copper Bracers") and l:find("Rough Grinding Stone") then logged = true end end
check(logged, "the log has the change and why")
-- kept across a reload
CW.Commit("test")
check(CraftwrightDB.commit[CW.Char()].spell == 3326, "committed to stones")
-- skipping the step you're on lets it go
CW.Skip(3326) Advance(0.1)
check(CraftwrightDB.commit[CW.Char()] == nil and first() == 2663, "skipped: back to bracers")
print(fails == 0 and "COMMIT OK" or (fails .. " COMMIT FAILURES"))
