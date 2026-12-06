-- The money list: a SELLS figure on thin evidence (Marketwright.SalesEvidence) keeps its number and gets a mark beside
-- it, and the row's tooltip says to take care and why. Only figures from Marketwright's scans.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2589] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 1 }
ITEMS[2996] = { name = "Bolt of Linen Cloth", icon = 8, stack = 10, sell = 25 }
ITEMS[4343] = { name = "Brown Linen Pants", icon = 7, stack = 1, sell = 50 }
RECIPES[2963] = { spell = 2963, name = "Bolt of Linen Cloth", skill = "Tailoring", item = 2996, makes = 1, reagents = { 2589, 2 }, yellow = 25, grey = 35, rank = 1 }
RECIPES[3914] = { spell = 3914, name = "Brown Linen Pants", skill = "Tailoring", item = 4343, makes = 1, reagents = { 2996, 2 }, yellow = 45, grey = 70, rank = 30 }
function UnitName() return "Stickler" end
function GetProfessionInfo() return "Tailoring", 1, 150, 300, 0, 0, 197 end
C_SpellBook = { IsSpellKnown = function(spell) return spell == 2963 or spell == 3914 end }
C_Spell.GetSpellInfo = function(spell) if spell == 2963 then return { castTime = 2000 } end return nil end
local CW = LoadAddon()
CW.DEFAULT_SHARE = 1
local MW = Marketwright
Hammerprice.Inventory.Characters = function()
  return { { guid = "Player-1", name = "Stickler-Forever", rec = { crafting = { professions = { Tailoring = { rank = 150 } }, known = { [2963] = true, [3914] = true } } } } }
end
local PRICES = { [2996] = { 300, 200, 310 }, [2589] = { 35, 900, 40 }, [4343] = { 2000, 10, 2100 } }
MW.Item = function(id) local p = PRICES[id] if p then return p[1], p[2], p[3], SERVER - 600 end return nil, 0, nil, SERVER - 600 end
MW.SoldPerDay = function(id) return ({ [2996] = 15400, [4343] = 3 })[id], 20 end
local EV = {
  [2996] = { causes = { { key = "burst", text = "63 of 66 came from one 18-minute gap (one buyer or a reseller?)" },
                        { key = "gone", text = "listings went from 18 to 101 while only 3 sold: gone isn't always sold, and cancelled or expired ones look the same" } },
             line = "Sales estimate, use with care: ..." },
}
-- the pants: only the whole market's few hours of scans
EV[4343] = { causes = { { key = "few", text = "only 8.6 hours of scans so far" } }, line = "Sales estimate, use with care: ..." }
MW.Status = function() return SERVER - 60, 100, 10, 8.6, 1 end
local asked = {}
MW.SalesEvidence = function(id) asked[id] = true return EV[id] end
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(16)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local function rowOf(item) for _, f in ipairs(ALLFRAMES) do if rawget(f, "row") and f:IsVisible() and f.row.item == item then return f end end end

CW.UI.ShowMoney()
local rb, rp = rowOf(2996), rowOf(4343)
check(rb and rp, "both on the list")
check(rb.row.evidence == EV[2996], "the bolts' figure is on thin evidence")
check(rp.row.evidence == EV[4343], "the pants': only few scans")
check(rb.sellsMark:IsShown() and rb.sellsMark.text == "!", "the bolts: marked")
check(not rp.sellsMark:IsShown(), "the pants: no mark for few scans alone (the whole market's)")
local seen = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text then seen[#seen + 1] = fs.text end end
check(table.concat(seen, " | "):find("9 hours of sales, firm at 20", 1, true), "the list says it once")
check(rb.sells.text == CW.UI.ShortCount(15400), "the number kept as it is (got " .. tostring(rb.sells.text) .. ")")
check(rb.sells.boxW + rb.sellsMark.boxW == 36 and rp.sells.boxW == 36, "the mark and the number share SELLS' 36")
for _, fs in ipairs(FONTSTRINGS) do
  if fs:IsVisible() and fs.text and fs.text ~= "" and fs.boxW then
    local wd = fs:GetUnboundedStringWidth()
    if wd > fs.boxW + 0.5 then fails = fails + 1 print(("OVERFLOW %q width %.0f > box %d"):format(fs.text, wd, fs.boxW)) end
    if fs.text:find("%.%.%.$") then fails = fails + 1 print("FAIL: cut: " .. fs.text) end
  end
end
-- the widest SELLS beside the mark
CW.UI.Fit(rb.sells, "15.4k")
check(rb.sells:GetUnboundedStringWidth() <= rb.sells.boxW and rb.sells.text == "15.4k", "15.4k fits beside the mark")
-- the tooltip
rb.scripts.OnEnter(rb)
local tip = table.concat(TIP, "\n")
check(tip:find("Sales estimate, use with care:", 1, true), "the tooltip says to take care (got " .. tip .. ")")
check(tip:find("  63 of 66 came from one 18-minute gap (one buyer or a reseller?).", 1, true), "the burst, a line")
check(tip:find("  Listings went from 18 to 101 while only 3 sold", 1, true), "the pile, a line, capitalised")
rp.scripts.OnEnter(rp)
check(table.concat(TIP, " | "):find("Only 8.6 hours of scans so far.", 1, true), "the pants' tooltip still says it")

-- a figure from Hammerprice's network: Marketwright's evidence isn't about it
Hammerprice.Sources = Hammerprice.Sources or {}
Hammerprice.Sources.Current = function(id) if id == "2996" then return { sold = 40 } end end
asked = {}
CraftwrightMoney:Hide()
CW.UI.ShowMoney()
rb = rowOf(2996)
check(rb and rb.row.evidence == nil and not asked[2996], "a figure from the network: not Marketwright's to judge")
check(rb and not rb.sellsMark:IsShown() and rb.sells.boxW == 36, "no mark, SELLS back to its width")

print(fails == 0 and "SELLS MARK OK" or ("SELLS MARK FAILS " .. fails))
