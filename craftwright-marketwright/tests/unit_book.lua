-- Craftwright's own book of recipes (Craftwright/Book.lua), read from tests/book_data.lua: what
-- tools/build_recipes.py writes from the game tables in tests/book_tables. It took Hammerprice Crafting's place. The
-- owner, 6 Dec 2026: "it's time to completely break from hammerprice ... i dont even want it installed anymore".
-- Here Craftwright runs with no Hammerprice at all, and plans a route from the book alone.
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

REAL_BOOK = true
PROF = { name = "Tailoring", rank = 40, max = 75, open = false }
function GetProfessionInfo(i) return PROF.name, 136249, PROF.rank, PROF.max, 0, 0, 2948 end
KNOWN = { [2385] = true }
C_SpellBook = { IsSpellKnown = function(spell) return KNOWN[spell] or false end }
function UnitLevel() return 22 end
ITEMS[2580] = { name = "Linen Bolt Thing", icon = 1, stack = 20, sell = 30 }
ITEMS[2996] = { name = "Bolt of Linen Cloth", icon = 2, stack = 20, sell = 40 }
ITEMS[2320] = { name = "Coarse Thread", icon = 3, stack = 20, sell = 3 }
ITEMS[4239] = { name = "Forever Cloak", icon = 4, stack = 1, sell = 500 }
ITEMS[4345] = { name = "Pattern: Linen Thing", icon = 5, stack = 1, sell = 100 }
local CW = LoadAddon()
assert(loadfile(MW_ROOT .. "/Vendor.lua"))("Marketwright", {})   -- merchants: Marketwright reads and keeps them
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local B = CW.Book
check(rawget(_G, "Hammerprice") == nil, "no Hammerprice loaded")
check(B ~= BOOK and B.Known and CW.DATA and CW.DATA.build == "1.60.1.71309", "the real book, with the data file")

-- recipes
local r = B.Known.Recipe(3275)
check(r and r.skill == "First Aid" and r.item == 1251 and r.makes == 1 and r.rank == 1 and r.yellow == 30 and r.grey == 60
  and r.reagents[1] == 2589 and r.reagents[2] == 1, "Linen Bandage, every field")
local t = B.Known.Recipes("Tailoring")
check(#t == 2 and t[1].spell == 2385 and t[2].spell == 1244431, "a profession's recipes, by spell")
check(t[2].makes == 3 and t[2].rank == nil, "makes 3; learned at a skill the data doesn't say: none")
check(B.Known.Recipe(7421) and B.Known.Recipe(7421).item == nil, "an enchant makes no item")
check(table.concat(B.Known.Skills(), ",") == "Enchanting,First Aid,Poisons,Tailoring", "the professions")
check(B.Known.Recipe(116) == nil, "not a profession's: not in the book")

-- colors and chances, as the game draws them: green halfway from yellow to grey
check(B.Known.DifficultyAt(3275, 1) == "optimal" and B.Known.DifficultyAt(3275, 30) == "medium"
  and B.Known.DifficultyAt(3275, 45) == "easy" and B.Known.DifficultyAt(3275, 60) == "trivial", "orange, yellow, green, grey")
check(B.Level.Chance(3275, 29) == 1 and B.Level.Chance(3275, 45) == 0.5 and B.Level.Chance(3275, 60) == 0, "the chance of a point")

-- profession lines and icons
check(B.SkillLine("Tailoring") == 197 and B.LINES[2948] == "Tailoring", "Forever's line and the game's")
check(B.ICONS.Tailoring == 136249, "icons")
check(B.Auto[3275] and B.Auto[7421] and not B.Auto[2385], "learned with the profession")
check(B.OnCooldown(1244431) and not B.OnCooldown(2385), "a cooldown of its own")

-- this character, read from the game
local mine = B.MyProfessions()
check(mine.Tailoring and mine.Tailoring.rank == 40 and mine.Tailoring.max == 75, "your profession, from the game")
local L = B.Level.Learners("Tailoring")
check(L[1] and L[1].me and L[1].rank == 40 and L[1].known[2385] and not L[1].known[1244431], "you, and what you know")
KNOWN[1244431] = true
check(not B.MyKnown("Tailoring")[1244431], "read once...")
FireEvent("NEW_RECIPE_LEARNED", 1244431)
check(B.MyKnown("Tailoring")[1244431], "...and again when you learn one")
KNOWN[1244431] = nil B.Forget()
local chars = B.Characters()
check(chars["Jesus Macy"] and chars["Jesus Macy"].level == 22 and chars["Jesus Macy"].max.Tailoring == 75, "your level and cap, kept")

-- trainers: what the ones you've visited listed, and their fees
check(B.Level.LearnAt(1244431) == 70, "no trainer seen: learned at yellow")
CraftwrightDB.trainerLists = { [3363] = { Tailoring = { at = 1, top = 65, spells = { [1244431] = 65 }, fees = { [1244431] = 900 } } } }
check(B.Level.LearnAt(1244431) == 65 and B.Trainer.Cost(1244431) == 900 and B.Trainer.Get(1244431).rank == 65, "a trainer's list: its skill and fee")
check(B.Level.LearnAt(2385) == 15, "the data's own skill comes first")

-- merchants: what they charge, kept
MERCHANT = { { id = 2320, price = 10 }, { id = 4345, price = 500 }, { id = 2996, price = 300, stack = 5 } }
FireEvent("MERCHANT_SHOW")
check(B.Plan.Vendor(2320) == 10 and B.Plan.Vendor(4345) == 500 and B.Plan.Vendor(2996) == 60, "a merchant's prices, each")
check(B.Plan.Vendor(2589) == nil, "one no merchant sold: none")

-- the tooltip's craft cost (Profit.lua, under Marketwright's lines): the materials at what buying them costs, each made
local P = CW.Profit
check(P.CraftCost(2580) == 2 * 60 + 10, "Linen Bolt Thing: 2 cloth at 60c and thread at 10c (got " .. tostring(P.CraftCost(2580)) .. ")")
check(P.TipRows(2580) == nil, "no Shift: no craft row")
SHIFT = true
local rows = P.TipRows(2580)
check(rows and rows[1][1] == "Craft" and rows[1][2] == "1s 30c in materials", "the row, nothing listed to weigh it against (got "
  .. tostring(rows and rows[1][2]) .. ")")
local mwItem = Marketwright.Item
Marketwright.Item = function(id) if id == 2580 then return 200, 5 end return mwItem(id) end
rows = P.TipRows(2580)
check(rows[1][2] == "1s 30c in materials, +60c each" and rows[1][3] == "good", "against the lowest less 5%: 190c - 130c (got " .. rows[1][2] .. ")")
Marketwright.Item = function(id) if id == 2580 then return 100, 5 end return mwItem(id) end
rows = P.TipRows(2580)
check(rows[1][2] == "1s 30c in materials, 35c short each" and rows[1][3] == "warn", "under what the materials cost (got " .. rows[1][2] .. ")")
Marketwright.Item = mwItem
check(P.TipRows(2589) == nil, "made by no recipe: no row")
-- through Marketwright's own tooltip, before any scan: its heading and the craft row, then what it's made from
local tipped = {}
local fakeTip = { AddDoubleLine = function(_, l, r) tipped[#tipped + 1] = l .. " | " .. r end,
                  AddLine = function(_, l) tipped[#tipped + 1] = l end,
                  GetItem = function() return "Linen Bolt Thing", "|Hitem:2580::|h[Linen Bolt Thing]|h" end }
local hook = GameTooltip.scripts and GameTooltip.scripts.OnTooltipSetItem
check(hook, "Marketwright's tooltip hook")
if hook then hook(fakeTip) end
check(tipped[2] == "Marketwright" and tipped[3] == "  Craft | 1s 30c in materials" and tostring(tipped[4]):find("Made from", 1, true),
  "no scan yet: Marketwright's heading, the craft row and what it's made from (got " .. table.concat(tipped, " / ") .. ")")
SHIFT = false
tipped = {}
if hook then hook(fakeTip) end
check(not table.concat(tipped, " / "):find("Craft", 1, true), "no Shift: no craft row in the tooltip (got " .. table.concat(tipped, " / ") .. ")")
SHIFT = true
check(P.CraftCost(4239) == 4 * 60 / 3, "a recipe that makes 3: each one's share (got " .. tostring(P.CraftCost(4239)) .. ")")
rows = P.TipRows(1251)
check(rows and rows[1][2] == "materials not all priced", "a material with no price: says so (got " .. tostring(rows and rows[1][2]) .. ")")
SHIFT = false

-- where a recipe is learned
local s = B.Level.Source(2385)
check(s.kind == "item" and s.items[1] == 4345 and s.item == 4345 and s.price == 500 and s.from == "vendor", "a pattern, from a vendor")
check(B.Level.Source(3275).kind == "auto", "with the profession")
s = B.Level.Source(7421)
check(s.kind == "auto", "the enchant too")
CraftwrightDB.trainerLists = nil
check(B.Level.Source(2835).kind == "trainer" and B.Level.Source(2835).price == nil, "a trainer's, fee not seen yet")

-- cheapest way to get one: crafting it when you know how and it's cheaper
local p, how, spell = B.Plan.Source(2580)
check(p == 2 * 60 + 10 and how == "craft" and spell == 2385, "crafted from vendor materials (got " .. tostring(p) .. " " .. tostring(how) .. ")")
p, how = B.Plan.Source(2320)
check(p == 10 and how == "vendor", "bought from a vendor")
KNOWN[1244431] = true B.Forget()
p, how = B.Plan.Source(4239)
check(how ~= "craft", "a craft on a cooldown isn't a way to get one")
KNOWN[1244431] = nil B.Forget()

-- the profession window
C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionID = 2948, skillLevel = 41, maxSkillLevel = 75 } end
local skill, info = B.Profession.Open()
check(skill == "Tailoring" and info.skillLevel == 41, "the open window, by Forever's line")
C_TradeSkillUI.IsTradeSkillLinked = function() return true end
check(B.Profession.Open() == nil, "someone else's window: not yours")
C_TradeSkillUI.IsTradeSkillLinked, C_TradeSkillUI.GetBaseProfessionInfo = nil, nil

-- Craftwright on the book alone: its professions, and a route
local profs = CW.Professions()
check(profs[1] and profs[1].skill == "Tailoring" and profs[1].rank == 40, "Craftwright sees your Tailoring")
CW.Replan()
Advance(0.1)
local plan = CW.S.plan
check(plan and plan.steps and plan.steps[1] and plan.steps[1].spell == 2385, "and plans a route with what you know (got "
  .. tostring(CW.S.err) .. ")")

-- carried over once from Hammerprice while it's installed: trainers' fees, other characters' levels
Hammerprice = { db = {
  trainers = { [2385] = { rank = 15, cost = 50 }, [9999] = { rank = 1, cost = 5 } },
  characters = { ["Player-2"] = { name = "Stick", surname = "Ler", level = 31, crafting = { professions = { Tailoring = { rank = 120, max = 150 } } } } },
} }
check(B.CarryOver() and CraftwrightDB.trainerFees[2385].cost == 50, "fees carried over")
check(CraftwrightDB.charInfo["Stick Ler-Forever"] and CraftwrightDB.charInfo["Stick Ler-Forever"].level == 31
  and CraftwrightDB.charInfo["Stick Ler-Forever"].max.Tailoring == 150, "another character's level and cap, in full name")
check(B.Trainer.Cost(2385) == 50, "and used")
Hammerprice.db.trainers[2385].cost = 70
check(not B.CarryOver() and B.Trainer.Cost(2385) == 50, "once only")

-- Hammerprice Crafting loaded beside it changes nothing: the book is the data file's alone
Hammerprice.Craft = { Known = {
  Skills = function() return { "Cooking" } end,
  Recipes = function(sk) return sk == "Cooking" and { { spell = 2538, item = 2679, makes = 1, reagents = { 2672, 1 }, yellow = 45, grey = 65, rank = 1 } } or {} end,
} }
Hammerprice.RecipeItems = { [2538] = { 2697 } }
B.Reset()
check(B.Known.Recipe(2538) == nil and B.Known.Recipe(3275), "only the data file's recipes")
Hammerprice = nil

-- the real file, as the game loads it (Craftwright/Data.lua, from build 1.60.1.71346's tables with its hotfixes)
local real = {}
assert(loadfile(ADDON_ROOT .. "/Data.lua"))("Craftwright", real)
local n, profs = 0, 0
for _, list in pairs(real.DATA.recipes) do profs = profs + 1 n = n + #list end
check(real.DATA.build == "1.60.1.71346" and n > 2400 and profs >= 12, "the real book: " .. n .. " recipes over " .. profs)
local function find(skill, spell)
  for _, l in ipairs(real.DATA.recipes[skill] or {}) do if l:match("^" .. spell .. ",") then return l end end
end
check(find("First Aid", 3275) == "3275,1251,1,1,1,30,60,2589:1", "Linen Bandage, as the game has it")
check(find("Mining", 2657) == "2657,2840,1,1,1,25,70,2770:1", "Smelt Copper")
check(real.DATA.teach[2389] == "2598" and real.DATA.teach[2545] == "2698", "Pattern: Red Linen Robe and Recipe: Cooked Crab Claw teach theirs")

print(fails == 0 and "BOOK OK" or ("BOOK FAILS " .. fails))
