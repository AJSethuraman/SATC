-- Which trainers train which ranks: what a visit shows is remembered, so the route doesn't send you back
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 100, grey = 250, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 1
KNOWN[2663] = true
QMODS.Townsfolk = QMODS.Townsfolk or {}
QMODS.Townsfolk.townsfolk = { Auctioneer = { 8001 } }
QMODS.Townsfolk.professionTrainers = { [164] = { 8002, 8003 } }
-- a trainer nearby whose title doesn't say how far it trains, and an expert across town
QNPCS[8002] = { name = "Vhan", subName = "Blacksmithing Trainer", spawns = { [1638] = { { 48.0, 50.0 } } }, friendlyToFaction = "H" }
QNPCS[8003] = { name = "Karn", subName = "Artisan Blacksmith", spawns = { [1638] = { { 70.0, 70.0 } } }, friendlyToFaction = "H" }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoLearn = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

-- at the Journeyman cap (150), aiming higher: Expert needed
PROF.rank, PROF.max = 150, 150
CraftwrightDB.target.Blacksmithing = 225
CW.Replan() Advance(4)
local a = CW.Action()
print("  at the cap: " .. a.label)
check(a.label == "Go to Vhan", "the nearer trainer first: its title doesn't say it can't")
-- Vhan's list has no Expert Blacksmithing
PLATES.npc = 8002
TRAINER = { { name = "Copper Bracers", kind = "used", cost = 10 } }
FireEvent("TRAINER_SHOW") Advance(3)
a = CW.Action()
print("  at Vhan: " .. a.label .. " | " .. (a.sub or ""))
check(CraftwrightDB.trainerTier and CraftwrightDB.trainerTier[8002] == 2, "remembered: Vhan stops at Journeyman")
check(a.label == "Try Karn instead", "on to Karn (got " .. a.label .. ")")
FireEvent("TRAINER_CLOSED")
-- another day (nothing tried this session): straight to Karn
CW.S.tried = nil
Advance(4)
a = CW.Action()
check(a.label == "Go to Karn", "next time, straight to Karn (got " .. a.label .. ")")
-- Karn has it, but you're not high enough level yet: said, and Karn isn't written off
PLATES.npc = 8003
TRAINER = { { name = "Blacksmithing", kind = "unavailable", cost = 500 } }
GetTrainerServiceLevelReq = function() return 20 end
FireEvent("TRAINER_SHOW") Advance(3)
a = CW.Action()
print("  at Karn: " .. a.label .. " | " .. (a.sub or ""))
check(a.label:find("needs a higher level") and a.sub:find("level 20"), "needs level 20, says so")
check(CraftwrightDB.trainerTier[8003] == 3, "Karn trains Expert")
print(fails == 0 and "TRAINER OK" or (fails .. " TRAINER FAILURES"))
