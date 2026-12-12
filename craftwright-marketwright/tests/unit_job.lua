-- Making something to sell from the profit list: the plan until it's made, then listed at the auction house
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[2835] = { name = "Rough Stone", icon = 3, stack = 20, sell = 1 }
ITEMS[3470] = { name = "Rough Grinding Stone", icon = 4, stack = 20, sell = 2 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 60, rank = 1 }
RECIPES[3326] = { spell = 3326, name = "Rough Grinding Stone", skill = "Blacksmithing", item = 3470, makes = 1, reagents = { 2835, 2 }, yellow = 45, grey = 65, rank = 25 }
MARKET[2840] = 100; MARKET[2853] = 5000; MARKET[2835] = 30; MARKET[3470] = 1200
KNOWN[2663] = true KNOWN[3326] = true
local CW = LoadAddon()
CW.DEFAULT_SHARE = 1   -- these check the rest with the whole market's sales; the share has its own test
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local btn = _G.CraftwrightActionButton
local function label() Advance(0.05) return btn.label.text or "", btn.sub.text or "" end

CraftwrightDB.resale = "vendor"
CW.Replan() Advance(0.1)
check(not (CW.S.plan and CW.S.plan.job), "leveling first")
AddItem(2840, 10)
CW.StartJob({ spell = 2663, item = 2853, mats = { { id = 2840, n = 2, from = "ah" } } }, 5)
Advance(0.1)
check(CW.S.plan and CW.S.plan.job and CW.S.plan.steps[1].spell == 2663 and CW.S.plan.steps[1].crafts == 5, "the plan is the job: 5 bracers")
PROF.open = true FireEvent("TRADE_SKILL_SHOW") Advance(0.1)
local l, sub = label()
print("  job:", l, "|", sub)
check(l:find("Craft 5") and sub:find("To sell: 0 of 5"), "craft 5, to sell (got " .. l .. " | " .. sub .. ")")
for i = 1, 3 do FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 2663) AddItem(2853, 1) RemoveItem(2840, 2) end
Advance(0.1)
check(CW.Job().done == 3, "3 made")
CW.Replan() Advance(0.1)
check(CW.S.plan.steps[1].crafts == 2, "2 left")
for i = 1, 2 do FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 2663) AddItem(2853, 1) RemoveItem(2840, 2) end
Advance(1)
check(CW.Job() == nil, "done")
check(not CW.S.plan.job, "back to leveling")
check(CW.S.msg and CW.S.msg.text:find("Made 5 Copper Bracers"), "says so (got " .. tostring(CW.S.msg and CW.S.msg.text) .. ")")
-- what it made lists at the auction house even though the route vendors its crafts
Marketwright.SoldPerDay = function(id) if id == 2853 then return 6, 20 end return nil end
Marketwright.Item = function(id) if id == 2853 then return 5000, 30, 5000, CW.Now() - 60 end return nil, 0, nil, CW.Now() - 60 end
local t = CW.ToList(2853)
check(t and t.n == 5, "the 5 made to sell are listed, the route on vendor (got " .. tostring(t and t.n) .. ")")
-- stopping one partway
CW.StartJob({ spell = 2663, item = 2853, mats = {} }, 4)
Advance(0.1)
check(CW.S.plan.job, "another")
SlashCmdList.CRAFTWRIGHT("stop") Advance(0.1)
check(CW.Job() == nil and not CW.S.plan.job, "/craft stop: back to leveling")
print(fails == 0 and "JOB OK" or (fails .. " JOB FAILURES"))
