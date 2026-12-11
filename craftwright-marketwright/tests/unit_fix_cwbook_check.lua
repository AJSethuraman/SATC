-- The book check (Craftwright/Book.lua, B.Check) only counts a recipe as confirmed when the game gave what it makes
-- and its materials to compare. With no schematic (the call missing, failing, or answering without materials) there
-- was nothing to compare, nothing was found wrong, and the recipe went into CraftwrightDB.bookSeen and to the
-- collector as confirmed: "2 checked, all match the book" for two recipes nobody had looked at.
-- And a finding names an item the game hasn't loaded from the names Craftwright keeps, and asks the game for it.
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

Enum = Enum or {}
Enum.CraftingReagentType = { Modifying = 0, Basic = 1, Finishing = 2 }
-- as the book has them
GAME = {
  [2385] = { name = "Linen Bolt Thing", learned = true, item = 2580, min = 1, max = 1, mats = { { 2996, 2 }, { 2320, 1 } } },
  [1244431] = { name = "Forever Cloak", learned = false, item = 4239, min = 3, max = 3, mats = { { 2996, 4 } } },
}
LIST = { 2385, 1244431 }
local TS = C_TradeSkillUI
TS.GetBaseProfessionInfo = function() return { professionID = 2948, skillLevel = 40, maxSkillLevel = 75 } end
TS.GetAllRecipeIDs = function() local out = {} for i, id in ipairs(LIST) do out[i] = id end return out end
TS.GetRecipeInfo = function(id)
  local g = GAME[id]
  return g and { recipeID = id, name = g.name, learned = g.learned } or nil
end
local function Full(id)
  local g = GAME[id]
  if not g then return nil end
  local slots = {}
  for _, m in ipairs(g.mats) do slots[#slots + 1] = { reagentType = 1, required = true, quantityRequired = m[2], reagents = { { itemID = m[1] } } } end
  return { recipeID = id, outputItemID = g.item, quantityMin = g.min, quantityMax = g.max, reagentSlotSchematics = slots }
end
TS.GetRecipeSchematic = nil

local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local B = CW.Book
local DB = CraftwrightDB
local function report()
  for _, x in ipairs(MarketwrightDB.errors or {}) do if x.kind == "check" and x.key == "book:Tailoring" then return x end end
end
local function count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end
local function run()
  check(B.Check(true), "the check starts")
  Advance(1)
  return DB.bookCheck and DB.bookCheck.Tailoring or { found = {} }
end

-- 1. the game has no schematic call at all: nothing compared, nothing confirmed
local e = run()
check(e.checked == 2 and e.differ == 0 and e.unread == 2, "2 answered, none read in full (got " .. tostring(e.unread) .. ")")
check(count(DB.bookSeen) == 0, "nothing compared: nothing confirmed (got " .. count(DB.bookSeen) .. ")")
check(B.CheckSummary(e) == "Tailoring: 2 checked, 2 the game gave no details for", "the summary says so (got " .. B.CheckSummary(e) .. ")")
check(not B.CheckSummary(e):find("all match", 1, true), "and doesn't say they match")
local rp = report()
check(rp and rp.ok == nil, "none sent as confirmed (got " .. tostring(rp and rp.ok) .. ")")
check(B.CoverageLines()[1] == "Checked against the game: 0 of 6 recipes.", "the total: none (got " .. tostring(B.CoverageLines()[1]) .. ")")

-- 2. the schematic call fails, or answers with nothing: the same
TS.GetRecipeSchematic = function() error("not ready") end
e = run()
check(e.unread == 2 and count(DB.bookSeen) == 0, "the call fails: nothing confirmed")
TS.GetRecipeSchematic = function() return nil end
e = run()
check(e.unread == 2 and count(DB.bookSeen) == 0, "no answer: nothing confirmed")

-- 3. a schematic without its materials (no slots, none, or only optional ones): not confirmed, and not a finding
local shape = "none"
TS.GetRecipeSchematic = function(id)
  local s = Full(id)
  if id == 2385 then
    if shape == "none" then s.reagentSlotSchematics = nil
    elseif shape == "empty" then s.reagentSlotSchematics = {}
    elseif shape == "optional" then s.reagentSlotSchematics = { { reagentType = 0, required = false, quantityRequired = 1, reagents = { { itemID = 7777 } } } }
    elseif shape == "count" then s.quantityMin, s.quantityMax = 0, 0 end
  end
  return s
end
for _, sh in ipairs({ "none", "empty", "optional", "count" }) do
  shape = sh
  DB.bookSeen = nil
  e = run()
  check(e.checked == 2 and e.differ == 0 and e.unread == 1, sh .. ": one not read in full, no finding (got " .. tostring(e.unread) .. ", " .. tostring(e.differ) .. ")")
  check(DB.bookSeen and DB.bookSeen[1244431] and not DB.bookSeen[2385], sh .. ": only the one compared is confirmed")
  check(B.CheckSummary(e) == "Tailoring: 2 checked, 1 the game gave no details for", sh .. ": the summary (got " .. B.CheckSummary(e) .. ")")
end

-- 4. read in full: confirmed, and "all match" said
TS.GetRecipeSchematic = Full
e = run()
check(e.unread == 0 and DB.bookSeen[2385] and DB.bookSeen[1244431], "both read: both confirmed")
check(B.CheckSummary(e) == "Tailoring: 2 checked, all match the book", "all match (got " .. B.CheckSummary(e) .. ")")
rp = report()
check(rp and rp.ok == "2385,1244431", "and sent as confirmed (got " .. tostring(rp and rp.ok) .. ")")
-- one confirmed before stays so when a later check can't read it: nothing says it differs
local at = DB.bookSeen[2385]
TS.GetRecipeSchematic = nil
Advance(5)
e = run()
check(e.unread == 2 and DB.bookSeen[2385] == at, "not read later: what was confirmed is left as it was")
-- a check kept by an older copy has no such count
check(B.CheckSummary({ skill = "Tailoring", checked = 3, differ = 0 }) == "Tailoring: 3 checked, all match the book", "an older check's summary")
-- one not read in full that still differs (the game says you don't know it): a finding
TS.GetRecipeSchematic = nil
GAME[2385].learned = false
e = run()
check(e.differ == 1 and e.unread == 1 and not DB.bookSeen[2385], "not read, but known differs: a finding, and no longer confirmed")
GAME[2385].learned = true

-- 5. a finding names an item the game hasn't loaded: from the names kept, and the game is asked for it
TS.GetRecipeSchematic = Full
GAME[2385].mats = { { 8839, 2 }, { 8840, 1 } }
local asked = {}
C_Item.RequestLoadItemDataByID = function(id) asked[id] = true end
CW.NAMES[8839] = "Blindweed"
e = run()
check(e.found[1] == "Linen Bolt Thing (2385): takes 2 Blindweed, 1 item 8840; the book says 1 Coarse Thread, 2 Bolt of Linen Cloth",
  "a name kept is used; a number only when nothing names it (got " .. tostring(e.found[1]) .. ")")
check(asked[8839] and asked[8840], "the game is asked for the names it hasn't loaded")
check(not asked[2996], "and not for one it has")

print(fails == 0 and "FIX CWBOOK CHECK OK" or ("FIX CWBOOK CHECK FAILS " .. fails))
