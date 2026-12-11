-- Craftwright's writ list (Craftwright/Writs.lua): CRAFT is the cheapest recipe someone you know has, not one nobody
-- knows; and the crafters and the Forge's items are read once for the whole list, not once a writ.
dofile(TEST_ROOT .. "/stubs.lua")
time = time or os.time
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
ITEMS[11590] = { name = "Mechanical Repair Kit", icon = 11, stack = 20, sell = 100 }
ITEMS[3577] = { name = "Gold Bar", icon = 13, stack = 20, sell = 10 }
ITEMS[264090] = { name = "Craftsman's Writ: Mechanical Repair Kit", icon = 14, stack = 1, sell = 0 }
local CW = LoadAddon()
for _, f in ipairs({ "Flags.lua", "Writs.lua" }) do assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {}) end
assert(loadfile(ADDON_ROOT .. "/Writs.lua"))("Craftwright", CW)
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local MW = Marketwright
local WR = CW.Writs

-- two recipes for the kit: 1 Gold Bar (40c), which nobody knows, and 2 Gold Bars (80c), which you know
RECIPES[5001] = { spell = 5001, name = "Mechanical Repair Kit", item = 11590, makes = 1, reagents = { 3577, 2 }, skill = "Engineering", yellow = 1, grey = 2, rank = 1 }
RECIPES[5003] = { spell = 5003, name = "Mechanical Repair Kit", item = 11590, makes = 1, reagents = { 3577, 1 }, skill = "Engineering", yellow = 1, grey = 2, rank = 1 }
CW.Book.Known.Makers = function(id)
  local out = {}
  for sp, r in pairs(RECIPES) do if r.item == id then out[#out + 1] = sp end end
  table.sort(out)
  return out
end
local PRICES = { [11590] = { 60, 4 }, [3577] = { 40, 50 } }
MW.Item = function(id) local p = PRICES[id] if p then return p[1], p[2], p[1], SERVER - 600 end return nil end
local MINE = { { name = "Me-Realm", me = true, known = { [5001] = true } } }
local GUILD = {}
local calls = { mine = 0, guild = 0, forge = 0 }
MW.Crafters = MW.Crafters or {}
MW.Crafters.Mine = function() calls.mine = calls.mine + 1 return MINE end
MW.Crafters.Guild = function() calls.guild = calls.guild + 1 return GUILD end
local FORGE = { [264090] = { typ = 6799, sold = 68.4, hrs = 20, listed = 108 } }
MW.ForgeItems = function() calls.forge = calls.forge + 1 return FORGE end
MW.ForgeSold = nil

local kit
for _, w in ipairs(MW.Writs.All()) do if w.want == "Mechanical Repair Kit" then kit = w end end
check(CW.Profit.CraftCost(11590) == 40, "the tooltip's craft cost: the cheapest recipe, known or not")
local r = WR.Row(kit)
check(r.who and r.who.me and r.craft == 80, "CRAFT: the recipe you know, 80c (got " .. tostring(r.craft) .. ")")
check(r.how == "buy" and r.cost == 60, "buying at 60c is the cheaper way (got " .. tostring(r.how) .. " " .. tostring(r.cost) .. ")")
-- a guildmate knows the cheap one: now it counts
GUILD[1] = { name = "Tink-Realm", known = { [5003] = true } }
r = WR.Row(kit)
check(r.craft == 40 and r.how == "craft" and r.cost == 40, "someone knows the 40c recipe: craft")
-- nobody knows either: the any-recipe cost, greyed, and buy
GUILD[1], MINE[1].known = nil, {}
r = WR.Row(kit)
check(r.craft == 40 and r.who == nil and r.how == "buy", "nobody knows a recipe: its cost is still shown, and it's bought")
check(WR.Who(11590) == nil and select(2, WR.Who(11590)) == true, "WR.Who alone: nobody, though a recipe exists")

-- the whole list: the crafters and the Forge's items read once
MINE[1].known = { [5001] = true }
local realMakers = CW.Book.Known.Makers
CW.Book.Known.Makers = function(id) local out = realMakers(id) if #out == 0 then out[1] = 5001 end return out end   -- every writ's item has a recipe
calls = { mine = 0, guild = 0, forge = 0 }
local rows = WR.Rows()
CW.Book.Known.Makers = realMakers
check(#rows > 100, "every writ")
check(calls.mine == 1 and calls.guild == 1, "the crafters read once for the list (got " .. calls.mine .. " and " .. calls.guild .. ")")
check(calls.forge == 1, "the Forge's items read once (got " .. calls.forge .. ")")
local got
for _, x in ipairs(rows) do if x.item == 11590 then got = x end end
check(got and got.craft == 80 and got.who and got.who.me and got.writPrice == 6799, "the kit's row in the list: the same figures")

print(fails == 0 and "FIX CWPROFIT WRITS OK" or ("FIX CWPROFIT WRITS FAILS " .. fails))
