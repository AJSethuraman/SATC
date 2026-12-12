-- Crafts that make money: who can make what (you, your characters, guildmates), and what each is worth a day
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[2589] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 1 }
ITEMS[2996] = { name = "Bolt of Linen Cloth", icon = 8, stack = 10, sell = 25 }
ITEMS[2880] = { name = "Weak Flux", icon = 2, stack = 20, sell = 25 }
ITEMS[9999] = { name = "Breastplate", icon = 7, stack = 1, sell = 100 }
ITEMS[4343] = { name = "Brown Linen Pants", icon = 7, stack = 1, sell = 50 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 60, rank = 1 }
RECIPES[2963] = { spell = 2963, name = "Bolt of Linen Cloth", skill = "Tailoring", item = 2996, makes = 1, reagents = { 2589, 2 }, yellow = 25, grey = 35, rank = 1 }
RECIPES[2667] = { spell = 2667, name = "Breastplate", skill = "Blacksmithing", item = 9999, makes = 1, reagents = { 2840, 12, 2880, 2 }, yellow = 70, grey = 110, rank = 55 }
RECIPES[3914] = { spell = 3914, name = "Brown Linen Pants", skill = "Tailoring", item = 4343, makes = 1, reagents = { 2996, 2 }, yellow = 45, grey = 70, rank = 30 }
VENDOR[2880] = 95
KNOWN[2663] = true

-- this character: Stickler, a tailor, whose spellbook knows the bolt and the pants
function UnitName() return "Stickler" end
function GetProfessionInfo() return "Tailoring", 1, 150, 300, 0, 0, 197 end
C_SpellBook = { IsSpellKnown = function(spell) return spell == 2963 or spell == 3914 end }
local CW = LoadAddon()
CW.DEFAULT_SHARE = 1   -- these check the rest with the whole market's sales; the share has its own test
local MW = Marketwright
-- the guild channel, as Craftwright uses it
local handler, sent, hello = nil, {}, nil
local function lastC() for i = #sent, 1, -1 do if sent[i].kind == "C" then return sent[i] end end end
MW.Sync.On = function() return true end
MW.Sync.Register = function(kind, fn) if kind == "C" then handler = fn end end
MW.Sync.Send = function(kind, key, make) sent[#sent + 1] = { kind = kind, key = key, text = make() } end
local hellos = {}
MW.Sync.OnHello = function(fn) hellos[#hellos + 1] = fn end
hello = function(who) for _, fn in ipairs(hellos) do fn(who) end end
-- your characters, as Hammerprice read them
-- your other characters as Hammerprice last read them: Marketwright still reads that record while it's installed
Hammerprice = Hammerprice or { Inventory = {} }
Hammerprice.Inventory.Characters = function()
  return {
    { guid = "Player-1", name = "Stickler-Forever", rec = { crafting = { professions = { Tailoring = { rank = 150 } }, known = { [2963] = true, [3914] = true } } } },
    { guid = "Player-2", name = "Hammerhand", rec = { crafting = { professions = { Blacksmithing = { rank = 60 } }, known = { [2663] = true } } } },
    { guid = "Player-3", name = "Bankalt", rec = { crafting = {} } },
  }
end
-- the market
local now = SERVER
local PRICES = { [2853] = { 5000, 30, 5200 }, [2996] = { 300, 200, 310 }, [2840] = { 90, 500, 100 }, [2589] = { 35, 900, 40 },
                 [9999] = { 30000, 4, 31000 }, [4343] = { 600, 10, 640 } }
local SOLD = { [2853] = 6, [2996] = 40, [9999] = 1, [4343] = 0.2 }
MW.Item = function(id) local p = PRICES[id] if p then return p[1], p[2], p[3], SERVER - 600 end return nil, 0, nil, SERVER - 600 end
MW.SoldPerDay = function(id) return SOLD[id], 20 end

FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(16)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local P = CW.Profit

-- who can make what
local mine = P.Mine()
check(#mine == 2 and mine[1].name == "Stickler" and mine[2].name == "Hammerhand", "your two crafters, a bank alt left out")
check(sent[1] and sent[1].kind == "C", "sent to the guild after logging in")
local rec = sent[1] and sent[1].text or ""
check(rec:find("Stickler\tTailoring=150\t2963,3914", 1, true), "Stickler's line (got " .. rec .. ")")
check(rec:find("Hammerhand\tBlacksmithing=60\t2663", 1, true), "Hammerhand's line")
check(MW.Crafters.Send(false) == false, "unchanged: not sent again")
local me = MW.Crafters.Mine()[1]
check(me and me.me and me.profs.Tailoring == 150 and me.known[2963] and me.known[3914], "read from the spellbook, no window")

-- profits: bracers 4750 - 200 = 4550 each, 6 a day; bolts 285 - 80 = 205 each, 40 a day; pants 570 - 2 bolts:
-- bought, 620 (a loss), made from linen, 160 (but under 1 sells a day)
local rows = P.Find("mine")
for _, r in ipairs(rows) do print(("  %-22s each %5d  a day %6s  who %s"):format(CW.ItemName(r.item), math.floor(r.profit), tostring(r.day and math.floor(r.day)), r.who[1].name)) end
check(#rows == 2, "two that make money (got " .. #rows .. ")")
local pants
for _, r in ipairs(rows) do if r.item == 4343 then pants = r end end
check(pants == nil, "pants: under 1 a day sell")
SOLD[4343] = 3
rows = P.Find("mine")
for _, r in ipairs(rows) do if r.item == 4343 then pants = r end end
check(pants and pants.mats[1].from == "make" and math.abs(pants.cost - 160) < 1, "pants: bolts made from linen, 160 (got " .. tostring(pants and pants.cost) .. ")")
SOLD[4343] = 0.2
rows = P.Find("mine")
check(rows[1] and rows[1].item == 2853 and math.abs(rows[1].profit - 4550) < 1 and math.abs(rows[1].day - 27300) < 1, "bracers first: 4550 each, 27300 a day")
check(rows[2] and rows[2].item == 2996 and math.abs(rows[2].profit - 205) < 1 and rows[2].who[1].name == "Stickler", "then bolts, by you")
check(rows[1] and rows[1].mats[1].from == "ah" and rows[1].mats[1].each == 100, "materials at their typical price")
check(rows[1] and math.abs(rows[1].days - 5) < 0.01, "30 listed at 6 a day: 5 days of them up")
rows = P.Find("me")
check(#rows == 1 and rows[1].item == 2996, "just you: the bolts")

-- a guildmate's Craftwright sends who can make what
handler("Bob", MW.MarketKey() .. "\t1\nBobsmith\tBlacksmithing=120\t2663,2667\nStickler\tTailoring=1\t2963")
rows = P.Find("guild")
local bp
for _, r in ipairs(rows) do if r.item == 9999 then bp = r end end
check(bp and bp.who[1].name == "Bobsmith" and not bp.who[1].mine, "the breastplate: Bobsmith can make it")
local br
for _, r in ipairs(rows) do if r.item == 2853 then br = r end end
check(br and #br.who == 2 and br.who[1].name == "Hammerhand" and br.who[2].name == "Bobsmith", "bracers: yours first, then Bobsmith")
-- one guildmate's crafts, to advise them: theirs only, every material bought
AddItem(2840, 40)   -- bars of yours: not Bobsmith's
local bob = P.Find("guild", nil, "Bobsmith")
local items = {}
for _, r in ipairs(bob) do items[#items + 1] = r.item check(r.haveUnknown and r.have == 0 and not r.fromHeld, "Bobsmith's: what he holds isn't known") end
table.sort(items)
check(table.concat(items, ",") == "2853,9999", "Bobsmith: the bracers and the breastplate (got " .. table.concat(items, ",") .. ")")
-- buying for Bobsmith (P.Order): his breastplate's materials go on your auction house list, under his name
local bpB
for _, r in ipairs(bob) do if r.item == 9999 then bpB = r end end
check(P.DayCrafts(bpB) == 1, "a day's sales of breastplates: one craft (1 a day)")
local o = P.Order(bpB, 3)
check(o and o.crafts == 3 and o.buys[2840] == 36 and o.buys[2880] == 6, "3 breastplates: 36 bars and 6 flux, all bought")
o = P.Order(bpB, 2)
check(o.crafts == 5 and o.buys[2840] == 60 and o.buys[2880] == 10, "2 more: 5 in all, 60 bars and 10 flux")
local orders = P.Orders()
check(#orders == 1 and orders[1].name == "Bobsmith" and orders[1].buys[2840] == 60, "the list for Bobsmith")
check(P.BuysText(orders[1].buys) == "60 Copper Bar, 10 Weak Flux", "in words (got " .. P.BuysText(orders[1].buys) .. ")")
local L = CW.BuildAHList()
local forBob = {}
for _, r in ipairs(L.rows) do if r.head == "For Bobsmith" then forBob[#forBob + 1] = r end end
check(#forBob == 1 and forBob[1].kind == "buy" and forBob[1].id == 2840 and forBob[1].n == 20,
  "the auction house list: 60 bars less your 40, and no flux (a vendor sells it) (got " .. #forBob .. " rows, "
  .. tostring(forBob[1] and forBob[1].n) .. ")")
local said = {}
local realSay = CW.Say
CW.Say = function(t) said[#said + 1] = t end
SlashCmdList.CRAFTWRIGHT("for")
check(said[1] and said[1]:find("for Bobsmith (5 Breastplate crafts): 60 Copper Bar, 10 Weak Flux.", 1, true), "/craft for (got " .. tostring(said[1]) .. ")")
said = {}
SlashCmdList.CRAFTWRIGHT("for clear bobsmith")
check(#P.Orders() == 0 and said[1]:find("cleared", 1, true), "/craft for clear <name>")
said = {}
SlashCmdList.CRAFTWRIGHT("for")
check(said[1] and said[1]:find("nothing bought for guildmates", 1, true), "/craft for, nothing on it")
CW.Say = realSay
-- from the crafts list: the count box asks in crafts, for him, and Add puts it on his list
CW.UI.AskCount(bpB, nil, true)
local K = CW.UI.countBox
check(K and K.title.text == "How many crafts for Bobsmith?" and K.eb:GetText() == "1", "asked in crafts, for Bobsmith (got "
  .. tostring(K and K.title.text) .. ", " .. tostring(K and K.eb:GetText()) .. ")")
K.eb:SetText("4")
K.Go()
check(#P.Orders() == 1 and P.Orders()[1].crafts[1].crafts == 4, "Add: 4 on his list")
CW.UI.AskCount(bpB, nil, false)
check(K.title.text == "How many to make?" and not K.forWho, "your own: as before")
K:Hide()
P.OrderClear()
local mineBr
for _, r in ipairs(P.Find("guild")) do if r.item == 2853 then mineBr = r end end
check(mineBr and mineBr.have == 20, "everyone: your 40 bars make 20 bracers (got " .. tostring(mineBr and mineBr.have) .. ")")
check(#P.Find("guild", nil, "Nobody") == #P.Find("guild"), "a name not in scope: everyone")
RemoveItem(2840, 40)
check(#P.Guild() == 1, "a name of yours in their list isn't taken as theirs")
-- from another realm or side: ignored
handler("Eve", "Other-Realm-Alliance\t1\nEvesmith\tBlacksmithing=300\t2667")
check(#P.Guild() == 1, "another auction house's crafters left out")
-- a guildmate logs in: yours go to them
sent = {}
hello("Carol") Advance(6)
check(lastC(), "sent again for a guildmate who just logged in")
-- the panel: rows, words that fit
local function overflow(tag)
  for _, fs in ipairs(FONTSTRINGS) do
    if fs:IsVisible() and fs.text and fs.text ~= "" and fs.boxW then
      local w = fs:GetUnboundedStringWidth()
      if w > fs.boxW + 0.5 then fails = fails + 1 print(("OVERFLOW [%s] %q width %.0f > box %d"):format(tag, fs.text, w, fs.boxW)) end
    end
  end
end
CraftwrightDB.moneyScope = "guild"
CW.UI.ShowMoney()
check(CW.UI.MoneyShown(), "the panel opens")
local shown = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text then shown[#shown + 1] = fs.text end end
local all = table.concat(shown, " | ")
check(all:find("Copper Bracers", 1, true) and all:find("Breastplate", 1, true), "rows shown (got " .. all .. ")")
overflow("money")
SlashCmdList.CRAFTWRIGHT("money")
overflow("money again")
-- the crafter picker: Bobsmith picked, his crafts only, and the words fit
CraftwrightDB.moneyScope = "guild"
CW.UI.ShowMoney()
CW.UI.WhoMenu()
local pickBob
for _, f in ipairs(ALLFRAMES) do if rawget(f, "t") and f.t.text == "Bobsmith" and f.scripts.OnClick then pickBob = f end end
check(pickBob, "the picker lists Bobsmith")
if pickBob then pickBob:Click() end
check(CraftwrightDB.moneyWho == "Bobsmith", "picked")
local seen = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text then seen[#seen + 1] = fs.text end end
local seenTxt = table.concat(seen, "|")
check(seenTxt:find("for Bobsmith", 1, true) and seenTxt:find("Bobsmith's crafts, every material bought", 1, true), "says whose (got " .. seenTxt:sub(1, 400) .. ")")
check(not seenTxt:find("Bolt of Linen Cloth", 1, true), "not your bolts")
overflow("one crafter")
CW.UI.WhoMenu()
local pickAll
for _, f in ipairs(ALLFRAMES) do if rawget(f, "t") and f.t.text == "Everyone" and f.scripts.OnClick and f:IsVisible() then pickAll = f end end
if pickAll then pickAll:Click() end
check(CraftwrightDB.moneyWho == nil, "Everyone again")
CraftwrightDB.moneyScope = "mine"
-- what you hold: linen makes bolts, bolts make pants
SOLD[4343] = 3
AddItem(2589, 20)
rows = P.Find("me")
local boltR, pantsR
for _, r in ipairs(rows) do if r.item == 2996 then boltR = r elseif r.item == 4343 then pantsR = r end end
check(boltR and boltR.have == 10, "20 linen: 10 bolts (got " .. tostring(boltR and boltR.have) .. ")")
check(pantsR and pantsR.have == 5, "and 5 pants, the bolts made on the way (got " .. tostring(pantsR and pantsR.have) .. ")")
check(pantsR and pantsR.makeN == 3 and pantsR.spend == 0 and pantsR.batch.makes[2996] == 6, "a day's 3 pants cost nothing more: 6 bolts from your linen")
-- bolts cheaper to buy than to make: still made from the linen you hold, the rest bought
PRICES[2996] = { 60, 200, 70 }
rows = P.Find("me")
for _, r in ipairs(rows) do if r.item == 4343 then pantsR = r end end
check(pantsR and pantsR.mats[1].from == "ah" and pantsR.batch.makes[2996] == 6 and pantsR.spend == 0, "from your linen first, even when bolts are cheap")
CW.StartJob(pantsR, 3)
check(CW.Job() and CW.Job().make and CW.Job().make[2996], "the job makes the bolts from your linen")
CW.StopJob()
PRICES[2996] = { 300, 200, 310 }
-- sorting by what it costs you: click the header
CW.UI.ShowMoney()
local head
for _, f in ipairs(ALLFRAMES) do if rawget(f, "key") == "spend" and rawget(f, "t") then head = f end end
check(head, "a COST header")
if head then head:Click() end
check(CraftwrightDB.moneySort == "spend" and CraftwrightDB.moneyDesc == false, "sorted by cost, cheapest first")
if head then head:Click() end
check(CraftwrightDB.moneyDesc == true, "click again: dearest first")
overflow("sorted")
-- two sorts: A DAY in quarters, each by COST
local dayHead, profitHead
for _, f in ipairs(ALLFRAMES) do
  if rawget(f, "key") == "day" and rawget(f, "t") then dayHead = f elseif rawget(f, "key") == "each" and rawget(f, "t") then profitHead = f end
end
check(dayHead and profitHead, "A DAY and PROFIT headers")
dayHead:Click()
check(CraftwrightDB.moneySort == "day" and CraftwrightDB.moneyThen == nil, "by a day")
SHIFT = true head:Click() SHIFT = false
check(CraftwrightDB.moneySort == "day" and CraftwrightDB.moneyThen == "spend" and CraftwrightDB.moneyThenDesc == false, "shift-click COST: then by cost, cheapest first")
local how
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text:find("^By A DAY") then how = fs.text end end
check(how == "By A DAY in quarters (orange), each quarter by COST (blue). Click a heading to sort by one.", "says how it's sorted (got " .. tostring(how) .. ")")
overflow("two sorts")
SHIFT = true head:Click() SHIFT = false
check(CraftwrightDB.moneyThenDesc == true, "shift-click again: dearest first")
profitHead.scripts.OnClick(profitHead, "RightButton")
check(CraftwrightDB.moneySort == "margin" and CraftwrightDB.moneyThen == nil, "PROFIT right-clicked: by the margin, one sort again")
profitHead:Click()
check(CraftwrightDB.moneySort == "each" and CraftwrightDB.moneyDesc == true, "PROFIT clicked: by profit, most first")
-- the order itself: 9 rows, quarters of 3 by a day, each quarter cheapest first; no figure: last
local R = {}
-- (COST is what one costs you after what you hold: the row's net)
for i = 1, 9 do R[i] = { name = "r" .. i, day = 1000 - i * 100, net = (i % 3 == 1) and 500 or ((i % 3 == 2) and 100 or 300) } end
R[10] = { name = "r10", net = 1 }
local order, tiers = CW.UI.MoneyOrder(R, "day", true, "spend", false)
local names = {}
for i, r in ipairs(order) do names[i] = r.name .. "/" .. tiers[i] end
check(table.concat(names, " ") == "r2/1 r3/1 r1/1 r5/2 r6/2 r4/2 r8/3 r9/3 r7/3 r10/4", "quarters by a day, cheapest first in each (got " .. table.concat(names, " ") .. ")")
order = CW.UI.MoneyOrder(R, "day", true)
check(order[1].name == "r1" and order[10].name == "r10", "one sort: by a day")
-- margin: profit each over its cost
for _, r in ipairs(P.Find("me")) do
  if r.cost and r.cost > 0 then check(math.abs(r.margin - r.shown / r.cost) < 1e-9, "margin = profit / cost") break end
end
RemoveItem(2589, 20)
SOLD[4343] = 0.2
-- buying for it doesn't pay, but you hold the materials: shown, the profit over selling them back
PRICES[2996] = { 300, 200, 310 }
PRICES[2589] = { 120, 900, 170 }            -- linen: dear to buy a lot of (170), but yours sells back for 114
AddItem(2589, 30)
rows = P.Find("me")
local bolt2
for _, r in ipairs(rows) do if r.item == 2996 then bolt2 = r end end
check(bolt2 and bolt2.profit < 0 and bolt2.fromHeld and bolt2.shown > 0, "bolts: a loss bought, a gain from your linen (got " .. tostring(bolt2 and bolt2.shown) .. ")")
check(bolt2 and P.MakeCount(bolt2) == 15, "makes what your linen makes, buys nothing (got " .. tostring(bolt2 and P.MakeCount(bolt2)) .. ")")
-- left over from leveling: the footer says what's what, and fits
CW.Paid()[2589] = 30
CW.UI.ShowMoney()
local footTxt
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text:find("^Left from leveling") then footTxt = fs.text end end
check(footTxt and footTxt:find("30 items"), "the footer counts what's left (got " .. tostring(footTxt) .. ")")
overflow("leftovers footer")
CW.Paid()[2589] = nil
RemoveItem(2589, 30)
PRICES[2589] = { 35, 900, 40 }
-- buying pays: no more than a stack beyond what you hold
rows = P.Find("me")
for _, r in ipairs(rows) do if r.item == 2996 then bolt2 = r end end
check(bolt2 and P.MakeCount(bolt2) == P.BATCH, "40 sell a day, none held: a stack's worth, 20 (got " .. tostring(bolt2 and P.MakeCount(bolt2)) .. ")")
-- one profession at a time
CraftwrightDB.moneyScope = "mine"
CW.UI.ShowMoney()
CW.UI.ProfMenu()
local pick
for _, f in ipairs(ALLFRAMES) do if rawget(f, "t") and f.t.text == "Blacksmithing" and f.scripts.OnClick then pick = f end end
check(pick, "the picker lists Blacksmithing")
if pick then pick:Click() end
check(CraftwrightDB.moneySkill == "Blacksmithing", "picked")
local namesShown = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text then namesShown[#namesShown + 1] = fs.text end end
local txt = table.concat(namesShown, "|")
check(txt:find("Copper Bracers", 1, true) and not txt:find("Bolt of Linen Cloth", 1, true), "only Blacksmithing's crafts")
overflow("one profession")
CraftwrightDB.moneySkill = nil
-- this character under another name in Hammerprice's record: one of you, not "you +1"
local hpChars = Hammerprice.Inventory.Characters
Hammerprice.Inventory.Characters = function()
  local l = hpChars()
  l[#l + 1] = { guid = UnitGUID("player"), name = "Stickler Longname", rec = { crafting = { professions = { Tailoring = { rank = 150 } }, known = { [2963] = true } } } }
  return l
end
local meCount = 0
for _, c in ipairs(P.Crafters("me")) do if c.me then meCount = meCount + 1 end end
check(meCount == 1, "you once (got " .. meCount .. ")")
Hammerprice.Inventory.Characters = hpChars
-- make a day's worth of what you can make: the bolts, 40 a day
local boltRow
for _, r in ipairs(P.Find("me")) do if r.item == 2996 then boltRow = r end end
CW.StartJob(boltRow, 40)
check(CW.Job() and CW.Job().n == 40, "making 40 bolts")
print(fails == 0 and "PROFIT OK" or (fails .. " PROFIT FAILURES"))
-- deposits: 30c each, given back on a sale, lost each time a listing runs out; making 20 at 6 a day of yours
do
  local fails2 = 0
  local mw = Marketwright
  local real = mw.AH.DepositEach
  mw.AH.DepositEach = function(id) if id == 2853 then return 30 end return nil end
  local row
  for _, r in ipairs(CW.Profit.Find("mine")) do if r.item == 2853 then row = r end end
  if not (row and row.deposit == 30) then fails2 = fails2 + 1 print("FAIL: the deposit read (got " .. tostring(row and row.deposit) .. ")") end
  if row and row.slice and row.makeN > 0 then
    local relists = math.max(0, (row.makeN / row.slice - 1) / 2)
    if math.abs((row.depositLoss or 0) - 30 * relists) > 1e-6 then fails2 = fails2 + 1 print("FAIL: deposits lost = 30 x relists (got " .. tostring(row.depositLoss) .. ")") end
  end
  mw.AH.DepositEach = real
  print(fails2 == 0 and "DEPOSIT OK" or ("DEPOSIT FAILS " .. fails2))
end
