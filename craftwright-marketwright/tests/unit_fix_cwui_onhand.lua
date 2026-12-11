-- On hand's count box: the plan counts crafts (onN), a job counts items. A recipe that makes 5 a craft and 10 crafts
-- planned starts a job of 50, not 10. And On hand's profession picker lists the professions of its own crafts.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[7001] = { name = "Copper Bolts", icon = 6, stack = 20, sell = 5 }
RECIPES[7100] = { spell = 7100, name = "Copper Bolts", skill = "Blacksmithing", item = 7001, makes = 5, reagents = { 2840, 1 }, yellow = 20, grey = 60, rank = 1 }
KNOWN[7100] = true
function UnitName() return "Hammer" end
PROF.rank, PROF.max = 60, 75
C_SpellBook = { IsSpellKnown = function(spell) return KNOWN[spell] or false end }
local CW = LoadAddon()
CW.DEFAULT_SHARE = 1
local MW = Marketwright
MW.Sync.On = function() return false end
Hammerprice = Hammerprice or { Inventory = {} }
Hammerprice.Inventory.Characters = function()
  return { { guid = "Player-1", name = "Hammer-Forever", rec = { level = 15, crafting = { professions = { Blacksmithing = { rank = 60, max = 75 } },
    known = { [7100] = true } } } } }
end
CHARINFO = { Hammer = { level = 15, max = { Blacksmithing = 75 } } }
local PRICES = { [2840] = { 90, 500, 100 }, [7001] = { 300, 200, 310 } }
MW.Item = function(id) local p = PRICES[id] if p then return p[1], p[2], p[3], SERVER - 600 end return nil, 0, nil, SERVER - 600 end
MW.SoldPerDay = function(id) if id == 7001 then return 10, 20 end end
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
FireEvent("PLAYER_LOGIN")
Advance(16)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

-- the count box, from a row as P.OnHand hands it over: onN is crafts
local got
local real = CW.StartJob
CW.StartJob = function(row, n) got = n end
local row = { spell = 7100, item = 7001, makes = 5, onN = 10, who = { { me = true, mine = true, name = "Hammer" } }, mats = { { id = 2840, n = 1 } } }
CW.UI.AskCount(row, nil)
local K = CW.UI.countBox
check(K.eb:GetText() == "50", "10 crafts of 5 each: the box says 50 (got " .. tostring(K.eb:GetText()) .. ")")
check(K.hint.text == "From what you hold: 50 (10 crafts)", "the hint counts items, and says the crafts (got " .. tostring(K.hint.text) .. ")")
K.Go()
check(got == 50, "the job is for 50, which is 10 crafts (got " .. tostring(got) .. ")")
-- one a craft: as before
got = nil
CW.UI.AskCount({ spell = 7100, item = 7001, makes = 1, onN = 1, who = row.who, mats = row.mats }, nil)
check(K.eb:GetText() == "1" and K.hint.text == "From what you hold: 1 craft", "one a craft: 1 craft (got " .. tostring(K.hint.text) .. ")")
K:Hide()
CW.StartJob = real

-- the profession picker under On hand
AddItem(2840, 100)
CraftwrightDB.moneyScope = "me"
CraftwrightDB.moneyOnHand = true
CW.UI.ShowMoney()
local plan = CW.Profit.OnHand("me")
check(#plan.crafts > 0 and plan.crafts[1].skill == "Blacksmithing", "On hand has a Blacksmithing craft")
CW.UI.ProfMenu()
local has = false
for _, f in ipairs(ALLFRAMES) do
  if rawget(f, "t") and f.scripts.OnClick and f:IsVisible() and f.t.text == "Blacksmithing" then has = true end
end
check(has, "On hand: the profession picker lists Blacksmithing")
print(fails == 0 and "unit_fix_cwui_onhand OK" or ("unit_fix_cwui_onhand: " .. fails .. " failed"))
