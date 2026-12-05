-- Who trains what: special trainers, and each trainer's list as a visit shows it
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[9001] = { name = "Odd Widget", icon = 1, stack = 1, sell = 1 }
ITEMS[9002] = { name = "Plain Widget", icon = 1, stack = 1, sell = 1 }
ITEMS[9003] = { name = "Karn Widget", icon = 1, stack = 1, sell = 1 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 9 }, yellow = 70, grey = 90, rank = 1 }
RECIPES[4001] = { spell = 4001, name = "Odd Widget", skill = "Blacksmithing", item = 9001, makes = 1, reagents = { 2840, 1 }, yellow = 70, grey = 90, rank = 50 }
RECIPES[4002] = { spell = 4002, name = "Plain Widget", skill = "Blacksmithing", item = 9002, makes = 1, reagents = { 2840, 2 }, yellow = 50, grey = 90, rank = 50 }
RECIPES[4003] = { spell = 4003, name = "Karn Widget", skill = "Blacksmithing", item = 9003, makes = 1, reagents = { 2840, 2 }, yellow = 50, grey = 90 }
MARKET[2840] = 100
KNOWN[2663] = true
QMODS.Townsfolk = QMODS.Townsfolk or {}
QMODS.Townsfolk.townsfolk = { Auctioneer = { 8001 } }
QMODS.Townsfolk.professionTrainers = { [164] = { 8002, 8003 } }
QNPCS[8002] = { name = "Vhan", subName = "Journeyman Blacksmith", spawns = { [1638] = { { 48.0, 50.0 } } }, friendlyToFaction = "H" }
QNPCS[8003] = { name = "Karn", subName = "Journeyman Blacksmith", spawns = { [1638] = { { 80.0, 80.0 } } }, friendlyToFaction = "H" }
QNPCS[1937] = { name = "Apothecary Renferrel", subName = "Royal Apothecary Society", spawns = { [1638] = { { 90.0, 90.0 } } }, friendlyToFaction = "H" }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoLearn = false
CraftwrightDB.learn = true
CraftwrightDB.target = { Blacksmithing = 75 }
CW.SPECIAL_TRAINERS[4001] = { Horde = { 1937 } }
PROF.rank, PROF.max = 55, 75
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

-- nothing visited yet: any trainer might teach the plain one
check(CW.TrainerTeaches(4002), "no trainer seen yet: can't tell, so yes")
-- the odd one: only Renferrel, however near the others are
CW.Replan() Advance(4)
local a = CW.Action()
print("  " .. a.label .. " | " .. (a.sub or ""))
check(CW.S.plan.steps[1].spell == 4001, "the plan uses the odd widget")
check(a.label == "Go to Apothecary Renferrel", "to Renferrel, not the nearest blacksmith (got " .. a.label .. ")")

-- a visit to Vhan: his list is remembered
PLATES.npc = 8002
TRAINER = { { name = "Copper Bracers", kind = "used", cost = 10 }, { name = "Karn Widget", kind = "unavailable", cost = 50 } }
RECIPES[4003].rank = 60
FireEvent("TRAINER_SHOW") Advance(3)
local L = CraftwrightDB.trainerLists and CraftwrightDB.trainerLists[8002] and CraftwrightDB.trainerLists[8002].Blacksmithing
check(L and L.spells[2663] and L.spells[4003] == 60 and L.top == 60, "Vhan's list kept")
FireEvent("TRAINER_CLOSED")
-- the plain widget: in the range Vhan's list covers, and not on it: not a trainer's
check(not CW.TrainerTeaches(4002), "in range, not listed: some other way to learn it")
check(CW.TrainerTeaches(4003), "listed: taught")
-- the odd one isn't on Vhan's list either, but it's Renferrel's: still taught
check(CW.TrainerTeaches(4001), "a special trainer's recipe stays")
-- the Karn widget, were only Karn to teach it: Vhan's list lacks something, so he's passed over for it
CraftwrightDB.trainerLists[8002].Blacksmithing.spells[4003] = nil
CraftwrightDB.trainerLists[8003] = { Blacksmithing = { at = 1, top = 60, spells = { [4003] = 60 } } }
local t = CW.TrainerFor(4003)
check(t and t.npc == 8003, "to Karn, whose list has it (got " .. tostring(t and t.name) .. ")")
-- Renferrel counts as your trainer when you talk to him
check(CW.IsOurTrainer(1937), "Renferrel's chat counts as a trainer's")
print(fails == 0 and "WHOTRAINS OK" or ("WHOTRAINS FAILS " .. fails))
