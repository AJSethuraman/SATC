-- Trainer titles name the trainer's own rank, one above what it teaches: an "Expert" trains up to Journeyman (Bena
-- Winterhoof can't train Expert). At your target and your cap, Craftwright doesn't send you anywhere.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 100, grey = 250, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 1
KNOWN[2663] = true
QMODS.Townsfolk = QMODS.Townsfolk or {}
QMODS.Townsfolk.townsfolk = { Auctioneer = { 8001 } }
QMODS.Townsfolk.professionTrainers = { [164] = { 8002, 8003, 8004 } }
QNPCS[8002] = { name = "Bena", subName = "Expert Blacksmith", spawns = { [1638] = { { 48.0, 50.0 } } }, friendlyToFaction = "H" }
QNPCS[8004] = { name = "Kray", subName = "Journeyman Blacksmith", spawns = { [1638] = { { 49.0, 50.0 } } }, friendlyToFaction = "H" }
QNPCS[8003] = { name = "Halsey", subName = "Artisan Blacksmith", spawns = { [1638] = { { 70.0, 70.0 } } }, friendlyToFaction = "H" }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = true
CraftwrightDB.autoLearn = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
check(CW.TrainerTier("Journeyman Alchemist") == 1 and CW.TrainerTier("Expert Alchemist") == 2
  and CW.TrainerTier("Artisan Alchemist") == 3 and CW.TrainerTier("Master Alchemist") == 4, "what each title teaches up to")

-- 150 of 150, target 150: reached. Nowhere to go
PROF.rank, PROF.max = 150, 150
CraftwrightDB.target.Blacksmithing = 150
CW.UI.Show()
CW.Replan() Advance(4)
local a = CW.Action()
print("  " .. tostring(a.label) .. " | " .. tostring(a.sub))
check(a.label == "Target reached: 150" and a.sub == "Click to aim for 225 (train Expert first)", "target reached: says so")
check(not CW.S.route and not a.route and not (a.label or ""):find("^Go to"), "and doesn't send you to a trainer")
CW.UI.Render() Advance(1)
check(not CW.S.route, "nothing set off on its own (auto travel on)")
-- at a trainer: still nothing to do
FireEvent("TRAINER_SHOW") Advance(1)
a = CW.Action()
check(a.label == "Target reached: 150", "at a trainer too: no claim it's in the list (got " .. tostring(a.label) .. ")")
FireEvent("TRAINER_CLOSED") Advance(1)
-- aiming higher: Expert, at a trainer who teaches it, not the "Expert" one nearby
a.run() Advance(4)
check(CraftwrightDB.target.Blacksmithing == 225, "the click aims for 225")
a = CW.Action()
print("  " .. tostring(a.label) .. " | " .. tostring(a.sub))
check(a.label == "Going to Halsey" or a.label == "Go to Halsey", "Expert from the Artisan trainer, not Bena (got " .. tostring(a.label) .. ")")
print(fails == 0 and "TRAINER TITLES OK" or ("TRAINER TITLES FAILS " .. fails))
