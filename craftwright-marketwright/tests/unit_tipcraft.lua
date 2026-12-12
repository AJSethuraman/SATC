-- Shift over a crafted item: its tooltip adds what it's made from, how many of each and what they cost, and the
-- materials' total (MW.CraftOf). The owner, 10 Dec 2026: "a shift function for MW would be to show if it is a crafted
-- item, what it takes to craft, how much it takes".
dofile(TEST_ROOT .. "/stubs.lua")
time = time or os.time
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end
for _, f in ipairs({ "Marketwright.lua", "Restore.lua", "Errors.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua",
                     "Record.lua", "Demand.lua", "Flips.lua", "History.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)

ITEMS[11590] = { name = "Mechanical Repair Kit", icon = 1, stack = 20, sell = 100 }
ITEMS[3577] = { name = "Gold Bar", icon = 2, stack = 20, sell = 10 }
ITEMS[7068] = { name = "Elemental Fire", icon = 3, stack = 10, sell = 10 }
ITEMS[2589] = { name = "Linen Cloth", icon = 4, stack = 20, sell = 10 }
Seen(11590, { b = 2350, q = 65, v = 2350, t = MW.I.Now() })
local PRICE = { [3577] = 600, [7068] = 450 }
local RECIPES = {
  [9001] = { item = 11590, makes = 1, skill = "Engineering", reagents = { 3577, 2, 7068, 1 } },
  [9000] = { item = 11590, makes = 1, skill = "Engineering", reagents = { 3577, 5 } },   -- costs more: 30s, and first
}
_G.Craftwright = { Book = { Known = {
  Makers = function(id) local out = {} for sp, r in pairs(RECIPES) do if r.item == id then out[#out + 1] = sp end end table.sort(out) return out end,
  Recipe = function(sp) return RECIPES[sp] end,
} }, Profit = { BuyPrice = function(id) return PRICE[id] end } }

local tip = {}
local fakeTip = { AddDoubleLine = function(self, l, r) tip[#tip + 1] = l .. " | " .. r end,
                  AddLine = function(self, l) tip[#tip + 1] = l end }
local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function Tip(id, name)
  tip = {}
  fakeTip.GetItem = function() return name, "|cffffffff|Hitem:" .. id .. "::::::::20:::::|h[" .. name .. "]|h|r" end
  GameTooltip.scripts.OnTooltipSetItem(fakeTip)
  return plain(table.concat(tip, "\n"))
end

local c = MW.CraftOf(11590)
check(c and c.skill == "Engineering" and #c.mats == 2 and c.total == 2 * 600 + 450, "the cheaper recipe: 2 Gold Bars and an Elemental Fire")
local t = Tip(11590, "Mechanical Repair Kit")
check(not t:find("Made from", 1, true), "no Shift: nothing (got " .. t .. ")")
SHIFT = true
t = Tip(11590, "Mechanical Repair Kit")
check(t:find("  Made from | Engineering", 1, true), "Shift: made from, the profession (got " .. t .. ")")
check(t:find("    2 Gold Bar | " .. MW.Money(1200) .. "  (" .. MW.Money(600) .. " each)", 1, true), "2 Gold Bars: the two, and each")
check(t:find("    1 Elemental Fire | " .. MW.Money(450), 1, true) and not t:find("Elemental Fire | " .. MW.Money(450) .. "  (", 1, true), "one: no each")
check(t:find("  Materials | " .. MW.Money(1650), 1, true), "the total")
check(t:find("Made from", 1, true) > t:find("Price |", 1, true), "under the price")
-- a recipe making 3: each one's share too
RECIPES[9001].makes, RECIPES[9000] = 3, nil
t = Tip(11590, "Mechanical Repair Kit")
check(t:find("Engineering, makes 3", 1, true) and t:find("  Materials | " .. MW.Money(1650) .. "  (" .. MW.Money(550) .. " each)", 1, true), "makes 3: 5s 50c each (got " .. t .. ")")
RECIPES[9001].makes = 1
-- a material with no price
PRICE[7068] = nil
t = Tip(11590, "Mechanical Repair Kit")
check(t:find("Elemental Fire | no price", 1, true) and t:find("Materials | not all priced", 1, true), "unpriced: said")
PRICE[7068] = 450
-- not crafted: nothing
t = Tip(2589, "Linen Cloth")
check(not t:find("Made from", 1, true), "not crafted: nothing")
-- an item no scan has seen: the made-from rows alone, under the heading
tip = {}
MW.I.Market().searched[11590] = nil
t = Tip(11590, "Mechanical Repair Kit")
check(t:find("Marketwright", 1, true) and t:find("Made from", 1, true), "no price seen: made from still shows (got " .. t .. ")")
-- without Craftwright: nothing
local cw = _G.Craftwright
_G.Craftwright = nil
check(MW.CraftOf(11590) == nil, "without Craftwright: nil")
_G.Craftwright = cw

-- pressing Shift over an item shows the tooltip again, through the item's own Set call, never RefreshData (that
-- tainted the tooltip over players and NPCs; unit_tipmodifier.lua has the rest)
local refreshed, set = 0, 0
Enum = Enum or {}
Enum.TooltipDataType = Enum.TooltipDataType or { Item = 0, Unit = 2 }
GameTooltip.RefreshData = function() refreshed = refreshed + 1 end
GameTooltip.GetPrimaryTooltipInfo = function()
  return { getterName = "GetBagItem", getterArgs = { 0, 1, n = 2 }, tooltipData = { type = Enum.TooltipDataType.Item, id = 11590 } }
end
GameTooltip.SetBagItem = function() set = set + 1 end
local shown = GameTooltip.IsShown
GameTooltip.IsShown = function() return true end
FireEvent("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
check(set == 1, "Shift down: the tooltip again")
FireEvent("MODIFIER_STATE_CHANGED", "LCTRL", 1)
check(set == 1, "Ctrl: nothing")
GameTooltip.IsShown = function() return false end
FireEvent("MODIFIER_STATE_CHANGED", "RSHIFT", 0)
check(set == 1, "no tooltip up: nothing")
check(refreshed == 0, "never RefreshData")
GameTooltip.IsShown = shown
GameTooltip.RefreshData, GameTooltip.GetPrimaryTooltipInfo, GameTooltip.SetBagItem = nil, nil, nil
SHIFT = false

if fails > 0 then error(fails .. " check(s) failed") end
print("DONE")
