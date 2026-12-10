-- Craftwright's writ list (Craftwright/Writs.lua): every Craftsman's Writ and the cheapest way to fill it, buying the
-- item or crafting it when someone you know has the recipe, with what the writ itself sells for.
dofile(TEST_ROOT .. "/stubs.lua")
time = time or os.time
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

ITEMS[11590] = { name = "Mechanical Repair Kit", icon = 11, stack = 20, sell = 100 }
ITEMS[4392] = { name = "Advanced Target Dummy", icon = 12, stack = 20, sell = 100 }
ITEMS[3577] = { name = "Gold Bar", icon = 13, stack = 20, sell = 10 }
ITEMS[264090] = { name = "Craftsman's Writ: Mechanical Repair Kit", icon = 14, stack = 1, sell = 0 }
ITEMS[264081] = { name = "Craftsman's Writ: Advanced Target Dummy", icon = 14, stack = 1, sell = 0 }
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

-- the item: on the auction house; its recipe: 2 Gold Bars at 30c, known by a guildmate
RECIPES[5001] = { spell = 5001, name = "Mechanical Repair Kit", item = 11590, makes = 1, reagents = { 3577, 2 }, skill = "Engineering", yellow = 1, grey = 2, rank = 1 }
RECIPES[5002] = { spell = 5002, name = "Advanced Target Dummy", item = 4392, makes = 1, reagents = { 3577, 10 }, skill = "Engineering", yellow = 1, grey = 2, rank = 1 }
CW.Book.Known.Makers = function(id)
  local out = {}
  for sp, r in pairs(RECIPES) do if r.item == id then out[#out + 1] = sp end end
  return out
end
local PRICES = { [11590] = { 500, 4 }, [4392] = { 200, 3 }, [3577] = { 30, 50 } }
MW.Item = function(id) local p = PRICES[id] if p then return p[1], p[2], p[1] end return nil end
local GUILD = { { name = "Tink-Realm", known = { [5001] = true } } }
local MINE = { { name = "Alt-Realm", mine = true, known = {} }, { name = "Me-Realm", me = true, known = {} } }
MW.Crafters = MW.Crafters or {}
MW.Crafters.Mine = function() return MINE end
MW.Crafters.Guild = function() return GUILD end
local FORGE = { [264090] = { typ = 6799, sold = 68.4, hrs = 20, listed = 108 } }
MW.ForgeItems = function() return FORGE end

-- an item the game hasn't named this session: by the names Marketwright kept
MW.Flips.DB().names = MW.Flips.DB().names or {}
MW.Flips.DB().names[777001] = "Runecloth Bag"
-- one row
local all = MW.Writs.All()
for _, w in ipairs(all) do if w.want == "Runecloth Bag" then check(w.item == 777001 or (w.item and ITEMS[w.item]), "a kept name gives the number") end end
local kit
for _, w in ipairs(all) do if w.want == "Mechanical Repair Kit" then kit = w end end
check(#all > 100 and kit and kit.item == 11590 and kit.writ == 264090, "every writ, the item and writ by number")
local r = WR.Row(kit)
check(r.buy == 500 and r.buyFrom == "ah", "buy: the lowest listing")
check(r.craft == 60 and r.who and r.who.name == "Tink-Realm" and r.recipe, "craft: 2 Gold Bars, a guildmate knows it")
check(r.cost == 60 and r.how == "craft", "the cheaper way: craft")
check(r.writPrice == 6799 and math.abs(r.writSold - 68.4) < 1e-9, "the writ: its price and sales")
-- nobody knows the Dummy's recipe: crafting is cheaper but not counted
local dummy
for _, w in ipairs(all) do if w.want == "Advanced Target Dummy" then dummy = w end end
r = WR.Row(dummy)
check(r.craft == 300 and r.who == nil and r.recipe and r.how == "buy" and r.cost == 200, "a recipe nobody knows: buy")
PRICES[4392] = { 200, 0 }
r = WR.Row(dummy)
check(r.buy == nil, "none listed: no buy price")
PRICES[4392] = nil
r = WR.Row(dummy)
check(r.cost == nil and r.how == nil, "nothing listed, nobody knows it: no way yet")
PRICES[4392] = { 200, 3 }
-- you first, then your characters, then a guildmate
MINE[1].known[5001] = true
check(WR.Who(11590).name == "Alt-Realm", "your character before a guildmate")
MINE[2].known[5001] = true
check(WR.Who(11590).me, "you first, before your other character")
MINE[1].known[5001], MINE[2].known[5001] = nil, nil
check(select(2, WR.Who(1178)) == false, "no recipe at all")
-- a vendor's price when it's no more than the auction house's
local vendor = CW.Vendor
CW.Vendor = function(id) if id == 4392 then return 150 end return vendor(id) end
r = WR.Row(dummy)
check(r.buy == 150 and r.buyFrom == "vendor", "a vendor's price, cheaper")
CW.Vendor = vendor
-- the list: cheapest first, no way at the end
local rows = WR.Rows()
check(rows[1].want == "Mechanical Repair Kit" and rows[2].want == "Advanced Target Dummy", "cheapest first (got " .. rows[1].want .. ", " .. rows[2].want .. ")")
check(rows[#rows].cost == nil, "no way to fill it: at the end")

-- the window
SlashCmdList.CRAFTWRIGHT("writs")
local wf = _G.CraftwrightWrits
check(wf and wf:IsShown(), "/cw writs opens it")
local row1 = wf.rows[1]
check(row1.cells.want:GetText():find("Mechanical Repair Kit", 1, true) and row1.cells.craft:GetText() == CW.Money(60)
  and row1.cells.craft.color == Marketwright.Kit.T.good, "the first row: craft in green (got " .. tostring(row1.cells.craft:GetText()) .. ")")
check(row1.cells.buy:GetText() == CW.Money(500) and row1.cells.who:GetText() == "Tink", "buy, and who crafts it, without the realm")
check(row1.cells.writ:GetText() == CW.Money(6799) and row1.cells.day:GetText() == "68", "what the writ sells for, and a day")
check(wf.rows[2].cells.buy.color == Marketwright.Kit.T.good, "the second: buy in green")
local shown
MW.Charts = MW.Charts or {}
local show = MW.Charts.Show
MW.Charts.Show = function(id, opts, mode) shown = { id, mode } end
row1:Click()
check(shown and shown[1] == 11590 and shown[2] == "writ", "a click: its page on the Writ tab")
MW.Charts.Show = show
local first = wf.rows[1].row
wf.scripts.OnMouseWheel(wf, -1)
check(wf.rows[1].row ~= first and wf.rows[1].row.want == rows[4].want, "the wheel scrolls")
for _ = 1, 100 do wf.scripts.OnMouseWheel(wf, -1) end
check(wf.rows[#wf.rows].row and wf.rows[#wf.rows].row.want == rows[#rows].want, "not past the end")
-- from the crafts window
CW.UI.ShowMoney()
wf:Hide()
_G.CraftwrightMoney.writsBtn:Click()
check(wf:IsShown(), "the crafts window's Writs button")

if fails > 0 then error(fails .. " check(s) failed") end
print("DONE")
