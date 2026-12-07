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

-- a price far over its usual (CW.Profit.Spike): the tooltip says so, the profit turns a warning colour, and the box
-- suggests a test batch (3 hours of sales: 40 a day is 5), not a day's. Bolts sell at 3s, cost 80c (linen at its typical 40c), usually 1s.
local P = CW.Profit
CW.UI.ShowMoney()
rb = rowOf(2996)
local plainColor, plainHint = rb.each.color, K.hint.color
check(P.Spike(rb.row) == nil, "no history: no warning")
check(P.MakeCount(rb.row) == 20, "no warning: a stack's worth beyond what you hold (got " .. P.MakeCount(rb.row) .. ")")
local HIST = { 100, 300, SERVER, 5 }
local realGet = MW.History.Get
MW.History.Get = function(id) if id == 2996 then return unpack(HIST) end return realGet(id) end
local s = P.Spike(rb.row)
check(s and s.times == 3 and s.usual == 100 and math.abs(s.atUsual - 15) < 0.01 and s.test == 5 and s.testUnits == 5,
  "3 times its usual 1s; at 1s each makes 15c; 5 to test (got " .. tostring(s and s.times) .. ", " .. tostring(s and s.test) .. ")")
check(P.MakeCount(rb.row) == 5, "the suggestion: 5 to test (got " .. P.MakeCount(rb.row) .. ")")
CraftwrightMoney:Hide()
CW.UI.ShowMoney()
rb = rowOf(2996)
check(rb.each.color ~= plainColor, "the profit in a warning colour")
rb.scripts.OnEnter(rb)
tip = table.concat(TIP, "\n")
check(tip:find("Lowest is 3 times its usual " .. CW.Money(100) .. " (5 days of prices): it may fall back.", 1, true), "the tooltip warns (got " .. tip .. ")")
check(tip:find("At " .. CW.Money(100) .. ", each makes 15c. Try 5 crafts first: about 3 hours of sales.", 1, true), "and says what falling back means")
rb.scripts.OnClick(rb, "LeftButton")
check(K.eb:GetText() == "5" and K.hint.text == "3 times its usual price: try 5" and K.hint.color ~= plainHint,
  "the box: 5 to test (got " .. tostring(K.eb:GetText()) .. ", " .. tostring(K.hint.text) .. ")")
fitsAll()
K:Hide()
CW.UI.AskCount(rb.row, nil, true)
check(K.eb:GetText() == "5" and K.hint.text == "3 times its usual price: try 5", "for a guildmate too: 5 crafts to test, not a day's 40 (got "
  .. tostring(K.eb:GetText()) .. ")")
fitsAll()
K:Hide()
-- usual 2s: the lowest under twice it, a loss if it falls back worded so
HIST[1] = 200
check(P.Spike(rb.row) == nil, "1.5 times its usual: no warning")
HIST[1], HIST[4] = 100, 2
check(P.Spike(rb.row) == nil, "2 days of prices: too few to say")
HIST[4] = 5
PRICES[2589] = { 120, 900, 125 }   -- linen at 1s 25c: 2s 50c a bolt, more than 1s brings back
CraftwrightMoney:Hide()
CW.UI.ShowMoney()
rb = rowOf(2996)
if rb then
  rb.scripts.OnEnter(rb)
  tip = table.concat(TIP, "\n")
  check(tip:find("At " .. CW.Money(100) .. ", each loses " .. CW.Money(155) .. ".", 1, true), "falling back to 1s: each loses 1s 55c (got " .. tip .. ")")
else
  check(false, "the bolts still on the list at 2s 40c a bolt")
end
check(P.SpikeTimes({ times = 49 / 11 }) == "4.5" and P.SpikeTimes({ times = 12.4 }) == "12" and P.SpikeTimes({ times = 2 }) == "2",
  "times in words: 4.5, 12, 2 (got " .. P.SpikeTimes({ times = 49 / 11 }) .. ", " .. P.SpikeTimes({ times = 12.4 }) .. ")")
MW.History.Get = realGet
-- no history to speak of, but its floor was just bought out (Marketwright's History.Reset): the same warning, saying so
MW.History.Reset = function(id) if id == 2996 then return { t = SERVER - 120, from = 100, to = 300, gone = 500, before = 600 } end end
s = P.Spike(rb.row)
check(s and s.bought and s.usual == 100 and s.times == 3 and s.test == 5, "bought out: the cheap ones' price is the usual (got "
  .. tostring(s and s.usual) .. ")")
CraftwrightMoney:Hide()
CW.UI.ShowMoney()
rb = rowOf(2996)
rb.scripts.OnEnter(rb)
tip = table.concat(TIP, " / ")
check(tip:find("Bought out 2m ago: 500 at " .. CW.Money(100) .. ", now " .. CW.Money(300) .. ". It may fall back.", 1, true),
  "the tooltip says it was bought out (got " .. tip .. ")")
MW.History.Reset = function() return nil end
check(P.Spike(rb.row) == nil, "not bought out, no history: nothing")

-- whether the profit holds if the price falls back (CW.Profit.Hold): the materials at today's price, the bolt at the
-- lower of its lowest (3s) and its usual
local USUAL = { [2996] = { 200, 5 } }
MW.History.Get = function(id) local u = USUAL[id] if u then return u[1], nil, SERVER, u[2] end return realGet(id) end
local function money(lin)
  PRICES[2589] = lin
  CraftwrightMoney:Hide()
  CW.UI.ShowMoney()
  rb = rowOf(2996)
  rb.scripts.OnEnter(rb)
  return table.concat(TIP, " / ")
end
-- linen at 40c: bolts cost 80c; usual 2s: at 2s each still makes 1s 90c less 80c
tip = money({ 35, 900, 40 })
local h = P.Hold(rb.row)
check(h and h.over and h.holds and math.abs(h.hold - 110) < 0.01 and math.abs(h.upside - 95) < 0.01,
  "over its usual 2s: holds at 1s 10c, 95c of it the price being up (got " .. tostring(h and h.hold) .. ")")
check(tip:find("Holds if the price falls back: at its usual " .. CW.Money(200) .. ", each still makes " .. CW.Money(110) .. ".", 1, true)
  and tip:find(CW.Money(95) .. " of each is the price being over its usual.", 1, true), "the tooltip says it holds (got " .. tip .. ")")
check(rb.each.color == plainColor, "holds: the profit's usual colour")
-- linen at 80c: bolts cost 1s 60c; usual 1s 60c: at that, each loses 8c (1s 52c back)
USUAL[2996] = { 160, 5 }
tip = money({ 75, 900, 80 })
h = P.Hold(rb.row)
check(h and h.over and not h.holds and math.abs(h.hold + 8) < 0.01 and not P.Spike(rb.row), "under twice its usual: no spike, but it doesn't hold")
check(tip:find("Only while the price stays up: at its usual " .. CW.Money(160) .. ", each loses 8c.", 1, true), "the tooltip says so (got " .. tip .. ")")
check(rb.each.color ~= plainColor, "the profit in the warning colour")
-- usual 4s: 3s is under it, the profit doesn't lean on a high price; linen 20% under its own usual 1s
USUAL[2996], USUAL[2589] = { 400, 5 }, { 100, 5 }
tip = money({ 75, 900, 80 })
h = P.Hold(rb.row)
check(h and math.abs(h.hold - (300 * 0.95 - 160)) < 0.01, "under its usual: what it makes at today's 3s (got " .. tostring(h and h.hold) .. ")")
check(h and not h.over and h.holds and #h.cheap == 1 and h.cheap[1].id == 2589 and math.abs(h.cheap[1].under - 0.2) < 1e-6, "under its usual; linen 20% under its own")
check(tip:find("Under its usual " .. CW.Money(400) .. " now: the profit doesn't lean on a high price.", 1, true)
  and tip:find("Linen Cloth is 20% under its usual " .. CW.Money(100) .. ": buying now locks that in.", 1, true), "the tooltip says both (got " .. tip .. ")")
check(rb.each.color == plainColor, "under its usual: the usual colour")
-- far over its usual: the spike's lines say it, once
USUAL[2996], USUAL[2589] = { 100, 5 }, nil
tip = money({ 35, 900, 40 })
check(P.Spike(rb.row) and P.Hold(rb.row).over and not tip:find("Holds if the price falls back", 1, true) and not tip:find("Only while", 1, true)
  and tip:find("At " .. CW.Money(100) .. ", each makes 15c.", 1, true), "a spike: its own lines, not the hold's too (got " .. tip .. ")")
USUAL[2996], USUAL[2589] = { 400, 5 }, { 100, 5 }
money({ 75, 900, 80 })
-- linen only 10% under: not said; 2 days of prices: too few to say anything
USUAL[2589] = { 88, 5 }
check(#P.Hold(rb.row).cheap == 0, "10% under: not worth saying")
USUAL[2996] = { 400, 2 }
check(P.Hold(rb.row) == nil, "2 days of prices: nothing")
MW.History.Get = realGet

print(fails == 0 and "MONEY PICK OK" or ("MONEY PICK FAILS " .. fails))
