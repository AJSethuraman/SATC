dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2880] = { name = "Weak Flux", icon = 2, stack = 20, sell = 25 }
ITEMS[2835] = { name = "Rough Stone", icon = 3, stack = 20, sell = 1 }
ITEMS[3470] = { name = "Rough Grinding Stone", icon = 4, stack = 20, sell = 2 }
ITEMS[9999] = { name = "Breastplate", icon = 7, stack = 1, sell = 100 }
ITEMS[2589] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 1 }
RECIPES[3326] = { spell = 3326, name = "Rough Grinding Stone", skill = "Blacksmithing", item = 3470, makes = 1, reagents = { 2835, 2 }, yellow = 45, grey = 65, rank = 25 }
RECIPES[2667] = { spell = 2667, name = "Breastplate", skill = "Blacksmithing", item = 9999, makes = 1, reagents = { 2840, 12, 2880, 2, 2589, 3, 3470, 2 }, yellow = 70, grey = 110, rank = 55 }
MARKET[2840] = 600; MARKET[2835] = 250; MARKET[2589] = 80; MARKET[3470] = 2000; MARKET[9999] = 15000
VENDOR[2880] = 95
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
-- grinding stones skipped as a step of their own, so the breastplate's two ways are compared
local function run(known, make, from, to)
  return CW.Build("Blacksmithing", from, to, { known = known, learn = true, sell = true, make = make, skip = { [3326] = true } })
end
-- known breastplate, grinding stone recipe unknown, skill 62-75: grinding is yellow until 65 (gives points), learnable at 25
local p = run({ [2667] = true }, true, 62, 75)
for _, st in ipairs(p.steps) do
  print(("  %d-%d %s crafts %.1f +%d made, learnMake %s, cost %s"):format(st.from, st.to, RECIPES[st.spell].name, st.crafts,
    st.subCrafts or 0, st.learnMake and RECIPES[st.learnMake[1].spell].name or "-", tostring(st.cost and math.floor(st.cost))))
end
local st = p.steps[1]
check(st.spell == 2667 and st.make and st.make[3470], "breastplate makes its own stones")
check(st.learnMake and st.learnMake[1].spell == 3326, "and learns the stone recipe for it")
-- making the stones gives points: fewer breastplate crafts for 62->65 than buying them
local q = run({ [2667] = true }, false, 62, 65)
local m = run({ [2667] = true }, true, 62, 65)
print(("  62-65 breastplate crafts: buying stones %.2f, making them %.2f"):format(q.steps[1].crafts, m.steps[1].crafts))
check(m.steps[1].crafts < q.steps[1].crafts, "made stones' skill-ups cut the main crafts")
-- owning the raw stone: blend makes the made way win even when stones are cheap to buy
MARKET[3470] = 300
local cheap = run({ [2667] = true }, true, 65, 75)
print("  stones cheap to buy, 65-75 (stones grey): make=" .. tostring(cheap.steps[1].make ~= nil))
CW.S.prof = { skill = "Blacksmithing" }
print(fails == 0 and "UNIT OK" or (fails .. " UNIT FAILURES"))
