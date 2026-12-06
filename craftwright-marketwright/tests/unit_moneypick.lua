-- The money list: a click asks how many to make (Craftwright's suggestion filled in, any number typed over it), and
-- MADE BY is hidden while every row is made by the character you're on.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2589] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 1 }
ITEMS[2996] = { name = "Bolt of Linen Cloth", icon = 8, stack = 10, sell = 25 }
RECIPES[2963] = { spell = 2963, name = "Bolt of Linen Cloth", skill = "Tailoring", item = 2996, makes = 1, reagents = { 2589, 2 }, yellow = 25, grey = 35, rank = 1 }
function UnitName() return "Stickler" end
function GetProfessionInfo() return "Tailoring", 1, 150, 300, 0, 0, 197 end
C_SpellBook = { IsSpellKnown = function(spell) return spell == 2963 end }
C_Spell.GetSpellInfo = function(spell) if spell == 2963 then return { castTime = 2000 } end return nil end
local CW = LoadAddon()
CW.DEFAULT_SHARE = 1
local MW = Marketwright
local CHARS = { { guid = "Player-1", name = "Stickler-Forever", rec = { crafting = { professions = { Tailoring = { rank = 150 } }, known = { [2963] = true } } } } }
-- your other characters as Hammerprice last read them: Marketwright still reads that record while it's installed
Hammerprice = Hammerprice or { Inventory = {} }
Hammerprice.Inventory.Characters = function() return CHARS end
local PRICES = { [2996] = { 300, 200, 310 }, [2589] = { 35, 900, 40 } }
MW.Item = function(id) local p = PRICES[id] if p then return p[1], p[2], p[3], SERVER - 600 end return nil, 0, nil, SERVER - 600 end
MW.SoldPerDay = function(id) return id == 2996 and 40 or nil, 20 end
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(16)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local function heads()
  local h = {}
  for _, f in ipairs(ALLFRAMES) do if rawget(f, "key") and rawget(f, "t") then h[f.key] = f end end
  return h
end
local function rowOf(item) for _, f in ipairs(ALLFRAMES) do if rawget(f, "row") and f:IsVisible() and f.row.item == item then return f end end end
local function fitsAll()
  for _, fs in ipairs(FONTSTRINGS) do
    if fs:IsVisible() and fs.text and fs.text ~= "" and fs.boxW then
      local wd = fs:GetUnboundedStringWidth()
      if wd > fs.boxW + 0.5 then fails = fails + 1 print(("OVERFLOW %q width %.0f > box %d"):format(fs.text, wd, fs.boxW)) end
      if fs.text:find("%.%.%.$") then fails = fails + 1 print("FAIL: cut: " .. fs.text) end
    end
  end
end

-- every row yours, on this character: no MADE BY, CRAFT wider
CW.UI.ShowMoney()
local h, rb = heads(), rowOf(2996)
check(rb, "the bolts are on the list")
check(h.who and not h.who:IsShown(), "MADE BY's heading hidden")
check(rb and not rb.who:IsShown(), "and its cells")
check(rb and rb.name.boxW > 128 and h.name.t.boxW == rb.name.boxW, "CRAFT takes the room (got " .. tostring(rb and rb.name.boxW) .. ")")
check(rb and rb.name.boxW + 28 <= 236 - 4 + 0.5, "and stops short of COST")
fitsAll()

-- an alt makes them too: MADE BY back
CHARS[2] = { guid = "Player-2", name = "Altie-Forever", rec = { crafting = { professions = { Tailoring = { rank = 150 } }, known = { [2963] = true } } } }
CraftwrightMoney:Hide()
CW.UI.ShowMoney()
h, rb = heads(), rowOf(2996)
check(rb and #rb.row.who == 2, "two make them (got " .. tostring(rb and #rb.row.who) .. ")")
check(h.who:IsShown() and rb.who:IsShown(), "MADE BY shown again")
check(rb.name.boxW == 128 and h.name.t.boxW == 128, "CRAFT back to its width")
fitsAll()

-- a click: how many, the suggestion filled in
local suggest = CW.Profit.MakeCount(rb.row)
check(suggest > 0, "something to make")
rb.scripts.OnEnter(rb)
local tip = table.concat(TIP, "\n")
check(tip:find("Click to pick how many to make: " .. suggest .. " suggested", 1, true), "the tooltip says a click asks (got " .. tip .. ")")
rb.scripts.OnClick(rb, "LeftButton")
local K = CW.UI.countBox
check(K and K:IsShown(), "the box opens")
check(not (CraftwrightDB.job and CraftwrightDB.job["Stickler-Forever"]), "nothing made yet")
check(K.eb:GetText() == tostring(suggest), "filled in with " .. suggest .. " (got " .. tostring(K.eb:GetText()) .. ")")
check(K.hint.text == "Suggested: " .. suggest, "says what's suggested")
check(K.cost.text:find("^Materials to buy: ") or K.cost.text == "All from your materials.", "what it costs (got " .. tostring(K.cost.text) .. ")")
fitsAll()
K.plus:Click()
check(K.eb:GetText() == tostring(suggest + 5), "+: five more")
K.minus:Click() K.minus:Click()
check(K.eb:GetText() == tostring(suggest - 5), "-: five fewer")
-- typed over: 60, and Enter
K.eb:SetText("60")
K.eb.scripts.OnTextChanged(K.eb, true)
local spend60 = K.cost.text
K.eb.scripts.OnEnterPressed(K.eb)
local job = CraftwrightDB.job and CraftwrightDB.job["Stickler-Forever"]
check(job and job.n == 60 and job.spell == 2963, "making 60 (got " .. tostring(job and job.n) .. ")")
check(not K:IsShown(), "the box closes")
check(spend60:find("Materials to buy: ", 1, true), "60 means buying cloth (got " .. spend60 .. ")")
-- Escape: nothing
CraftwrightDB.job = {}
rb.scripts.OnClick(rb, "LeftButton")
K.eb.scripts.OnEscapePressed(K.eb)
check(not K:IsShown() and not CraftwrightDB.job["Stickler-Forever"], "Escape: closed, nothing made")
-- the Make button
rb.scripts.OnClick(rb, "LeftButton")
K.go:Click()
job = CraftwrightDB.job["Stickler-Forever"]
check(job and job.n == suggest, "Make: the suggestion")
-- the list closing closes it
CraftwrightDB.job = {}
CW.UI.ShowMoney()
rb = rowOf(2996)
rb.scripts.OnClick(rb, "LeftButton")
CraftwrightMoney:Hide()
check(not K:IsShown(), "the list closing closes the box")

print(fails == 0 and "MONEY PICK OK" or ("MONEY PICK FAILS " .. fails))
