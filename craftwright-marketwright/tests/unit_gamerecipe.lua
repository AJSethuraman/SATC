-- Recipes as the game has them: what a craft makes at least and at most, and its materials, from the game
-- (C_TradeSkillUI.GetRecipeSchematic) over the book's copy (Book.lua, from the game's data files). Kept once the game
-- says it. A recipe the game doesn't answer is the book's.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[4377] = { name = "Heavy Blasting Powder", icon = 1, stack = 20, sell = 15 }
ITEMS[2592] = { name = "Wool Cloth", icon = 2, stack = 20, sell = 33 }
ITEMS[4378] = { name = "Heavy Dynamite", icon = 3, stack = 20, sell = 350 }
ITEMS[2835] = { name = "Rough Stone", icon = 4, stack = 20, sell = 2 }
ITEMS[4357] = { name = "Rough Blasting Powder", icon = 5, stack = 20, sell = 4 }
-- the book's copies: heavy dynamite "makes 3" from 1 powder; blasting powder makes 1
RECIPES[3946] = { spell = 3946, name = "Heavy Dynamite", skill = "Blacksmithing", item = 4378, makes = 3, reagents = { 4377, 1, 2592, 1 }, yellow = 125, grey = 145, rank = 1 }
RECIPES[3918] = { spell = 3918, name = "Rough Blasting Powder", skill = "Blacksmithing", item = 4357, makes = 1, reagents = { 2835, 1 }, yellow = 20, grey = 40, rank = 1 }
MARKET[4377] = 300 MARKET[2592] = 100 MARKET[2835] = 6
-- the game: heavy dynamite makes 1-5 from 2 powder and 1 wool, and has an optional slot; it doesn't answer for powder
ASKED = {}
C_TradeSkillUI.GetRecipeSchematic = function(spell, recraft)
  ASKED[spell] = (ASKED[spell] or 0) + 1
  if spell == 3946 then
    return { recipeID = 3946, quantityMin = 1, quantityMax = 5, outputItemID = 4378, reagentSlotSchematics = {
      { reagentType = 1, required = true, quantityRequired = 2, reagents = { { itemID = 4377 } } },
      { reagentType = 1, required = true, quantityRequired = 1, reagents = { { itemID = 2592 } } },
      { reagentType = 0, required = false, quantityRequired = 1, reagents = { { itemID = 9999 } } },
    } }
  end
  return { recipeID = spell, quantityMin = 0, quantityMax = 0, reagentSlotSchematics = {} }
end
Enum = Enum or {}
Enum.CraftingReagentType = { Modifying = 0, Basic = 1, Finishing = 2 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN") Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

local r = CW.K.Known.Recipe(3946)
check(r and r.fromGame and r.makesMin == 1 and r.makesMax == 5 and r.makes == 3, "heavy dynamite: 1-5 from the game, counted as 3")
check(r and #r.reagents == 4 and r.reagents[1] == 4377 and r.reagents[2] == 2 and r.reagents[3] == 2592 and r.reagents[4] == 1,
  "its materials from the game: 2 powder and 1 wool, not the optional slot")
check(RECIPES[3946].reagents[2] == 1 and RECIPES[3946].makesMin == nil, "the book's own copy is left as it was")
check(CraftwrightDB.gameRecipes and CraftwrightDB.gameRecipes[3946] and CraftwrightDB.gameRecipes[3946].max == 5, "kept in the save")
check(CW.K.Known.Recipe(3946) == r, "the same record each time")
local inList
for _, x in ipairs(CW.K.Known.Recipes("Blacksmithing")) do if x.spell == 3946 then inList = x end end
check(inList == r, "a profession's recipe list has it too")

local p = CW.K.Known.Recipe(3918)
check(p and not p.fromGame and p.makes == 1 and p == RECIPES[3918], "powder: the game didn't answer, so the book's")
check(ASKED[3918] == 1, "asked once")
CW.K.Known.Recipe(3918)
check(ASKED[3918] == 1, "not asked again this session (got " .. tostring(ASKED[3918]) .. ")")
FireEvent("TRADE_SKILL_SHOW") Advance(0.1)
CW.K.Known.Recipe(3918)
check(ASKED[3918] == 2, "asked again once a profession window opens")
local saved = ASKED[3946] or 0
CW.K.Known.Recipe(3946)
check((ASKED[3946] or 0) == saved, "a kept answer isn't asked for again this session")
check(CW.K.Known.Recipe(3946) == r, "the game saying the same again keeps the same record")

-- a route step's money and tooltip use the game's numbers
local st = { spell = 3946, crafts = 24, learnCost = 0, from = 125, to = 145 }
local b = CW.StepMoney(st)
local powder
for _, l in ipairs(b.lines) do if l.id == 4377 then powder = l.qty end end
check(powder == 48, "24 crafts take 48 powder (got " .. tostring(powder) .. ")")
check(b.backMade == 72 and b.back == 72 * 350, "and make 72 on average, at 3s 50c (got " .. tostring(b.backMade) .. ")")
check(CW.UI.MakesText(r) == "Makes 1-5 a craft, counted as 3", "says it: " .. tostring(CW.UI.MakesText(r)))
check(CW.UI.MakesText(p) == "Makes 1 a craft", "the book's number, said the same way: " .. tostring(CW.UI.MakesText(p)))

-- a save that already has the game's answer uses it with no game at all
CraftwrightDB.gameRecipes[3918] = { min = 1, max = 1, reagents = { 2835, 1 } }
CW.gameRec.copies = {}
check(CW.K.Known.Recipe(3918).fromGame, "the kept answer is used")
-- a hotfix changes a recipe: the kept answer is asked again next session and the game's new one is used. WoW
-- Forever, 9 Dec 2026: 191 recipes' materials cut (Black Cord, 28 Bolts of Mageweave to 8)
CraftwrightDB.gameRecipes[3946] = { min = 1, max = 5, reagents = { 4377, 6, 2592, 1 } }   -- kept before the hotfix
CW.gameRec.asked, CW.gameRec.copies = {}, {}
local before = ASKED[3946] or 0
local h = CW.K.Known.Recipe(3946)
check((ASKED[3946] or 0) == before + 1, "a kept answer is asked again in a new session")
check(h and h.reagents[2] == 2 and CraftwrightDB.gameRecipes[3946].reagents[2] == 2,
  "the game's new amount is used and kept, not the old 6 (got " .. tostring(h and h.reagents[2]) .. ")")
-- and when the game doesn't answer, the kept one stands
CW.gameRec.asked, CW.gameRec.copies = {}, {}
check(CW.K.Known.Recipe(3918).fromGame and CraftwrightDB.gameRecipes[3918], "no answer: the kept one is used")
print(fails == 0 and "GAME RECIPE OK" or ("GAME RECIPE FAILS " .. fails))
