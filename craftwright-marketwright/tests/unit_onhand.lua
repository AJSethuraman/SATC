-- The money list's On hand: what you hold, turned into money. The crafts to make from it, best return on the
-- materials first, each up to about 3 days of your share of its sales; what's left of their materials sold as it is.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[7001] = { name = "Copper Chain", icon = 6, stack = 20, sell = 5 }
ITEMS[9263] = { name = "Junk Ring", icon = 7, stack = 1, sell = 30 }
ITEMS[3371] = { name = "Empty Vial", icon = 9, stack = 20, sell = 1 }
ITEMS[7002] = { name = "Oiled Chain", icon = 6, stack = 20, sell = 5 }
ITEMS[7003] = { name = "Chain Belt", icon = 6, stack = 1, sell = 5 }
-- all yours: bracers (2 bars), chain (1 bar), a ring that loses against selling its 4 bars, and an oiled chain (a bar
-- and a vial, which a vendor sells)
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 60, rank = 1 }
RECIPES[7100] = { spell = 7100, name = "Copper Chain", skill = "Blacksmithing", item = 7001, makes = 1, reagents = { 2840, 1 }, yellow = 20, grey = 60, rank = 1 }
RECIPES[9203] = { spell = 9203, name = "Junk Ring", skill = "Blacksmithing", item = 9263, makes = 1, reagents = { 2840, 4 }, yellow = 50, grey = 80, rank = 1 }
RECIPES[7101] = { spell = 7101, name = "Oiled Chain", skill = "Blacksmithing", item = 7002, makes = 1, reagents = { 2840, 1, 3371, 1 }, yellow = 20, grey = 60, rank = 1 }
-- a belt of 2 chains: it pays made from bought bars (2 bars, 2c), but the 2 chains sell for more than the belt
RECIPES[7102] = { spell = 7102, name = "Chain Belt", skill = "Blacksmithing", item = 7003, makes = 1, reagents = { 7001, 2 }, yellow = 20, grey = 60, rank = 1 }
VENDOR[3371] = 20
for _, sp in ipairs({ 2663, 7100, 9203, 7101, 7102 }) do KNOWN[sp] = true end

function UnitName() return "Hammer" end
PROF.rank, PROF.max = 60, 75
C_SpellBook = { IsSpellKnown = function(spell) return KNOWN[spell] or false end }
local CW = LoadAddon()
CW.DEFAULT_SHARE = 1
local MW = Marketwright
MW.Sync.On = function() return false end
Hammerprice = Hammerprice or { Inventory = {} }
Hammerprice.Inventory.Characters = function()
  return {
    { guid = "Player-1", name = "Hammer-Forever", rec = { level = 15, crafting = { professions = { Blacksmithing = { rank = 60, max = 75 } },
      known = { [2663] = true, [7100] = true, [9203] = true, [7101] = true, [7102] = true } } } },
  }
end
CHARINFO = { Hammer = { level = 15, max = { Blacksmithing = 75 } } }
-- the market: bars 90c; bracers 50s, 6 a day; chain 3s, 10 a day; the ring 50c; oiled chain 2s, 2 a day
local PRICES = { [2840] = { 90, 500, 100 }, [2853] = { 5000, 30, 5200 }, [7001] = { 300, 200, 310 }, [9263] = { 50, 20, 60 },
                 [7002] = { 200, 40, 210 }, [7003] = { 400, 10, 420 } }
local SOLD = { [2853] = 6, [7001] = 10, [9263] = 10, [7002] = 2, [7003] = 5 }
MW.Item = function(id) local p = PRICES[id] if p then return p[1], p[2], p[3], SERVER - 600 end return nil, 0, nil, SERVER - 600 end
MW.SoldPerDay = function(id) return SOLD[id], 20 end

FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
FireEvent("PLAYER_LOGIN")
Advance(16)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local P = CW.Profit
local function byItem(rows) local t = {} for _, r in ipairs(rows) do t[r.item] = r end return t end
local function near(a, b) return a and b and math.abs(a - b) < 1e-6 end

-- 100 bars and 4 vials in your bags
AddItem(2840, 100)
AddItem(3371, 4)
local plan = P.OnHand("me")
for _, c in ipairs(plan.crafts) do
  print(("  %-14s make %3d  brings %6d  mats %6d  spend %4d  adds %6d"):format(CW.ItemName(c.item), c.onN, c.onBrings, c.onMats, c.onSpend, c.onAdds))
end
for _, r in ipairs(plan.rest) do print(("  rest %-12s %d at %s"):format(CW.ItemName(r.item), r.n, tostring(r.each))) end
local C = byItem(plan.crafts)
-- bracers first (each 2 bars, 1s 71c of them, bring 47s 50c), up to 3 days of 6 a day; then the chain, 3 days of 10
check(plan.crafts[1] and plan.crafts[1].item == 2853, "bracers first: the best return on the bars")
check(C[2853] and C[2853].onN == 18, "bracers: 3 days of 6 a day (got " .. tostring(C[2853] and C[2853].onN) .. ")")
check(C[7001] and C[7001].onN == 30, "chain: 3 days of 10 a day (got " .. tostring(C[7001] and C[7001].onN) .. ")")
check(not C[9263], "the ring brings less than its 4 bars would: not made")
local belt = byItem(P.Find("me"))[7003]
check(belt and belt.profit > 0 and belt.profitHeld < 0, "the belt pays from bought bars, not against selling chains")
check(not C[7003], "so it isn't made: the chains sell for more")
-- the oiled chain: a bar and a vial; 4 vials held, a vendor sells more: 3 days of 2 a day, 2 vials bought
check(C[7002] and C[7002].onN == 6, "oiled chain: 3 days of 2 a day (got " .. tostring(C[7002] and C[7002].onN) .. ")")
check(C[7002] and near(C[7002].onSpend, 2 * 20), "2 vials bought from a vendor (got " .. tostring(C[7002] and C[7002].onSpend) .. ")")
-- the figures: brings = n * the lowest less 5%; mats = the bars used at what they'd sell for (90c less 5%)
local bar = 90 * 0.95
check(C[2853] and near(C[2853].onBrings, 18 * 5000 * 0.95) and near(C[2853].onMats, 36 * bar), "bracers: brings and mats")
check(C[2853] and near(C[2853].onAdds, 18 * 5000 * 0.95 - 36 * bar), "bracers: adds")
check(C[7002] and near(C[7002].onMats, 6 * bar + 4 * 20), "oiled chain: the vials held count at what buying them costs")
check(C[7002] and near(C[7002].onAdds, 6 * 200 * 0.95 - (6 * bar + 4 * 20) - 40), "oiled chain: adds, less the vials bought")
-- what's left: 100 - 36 - 30 - 6 = 28 bars, sold as they are; no vials listed (a vendor sells them)
check(#plan.rest == 1 and plan.rest[1].item == 2840 and plan.rest[1].n == 28, "28 bars left (got " .. tostring(plan.rest[1] and plan.rest[1].n) .. ")")
check(near(plan.before, 100 * bar), "selling the bars as they are: 100 of them")
local sum = 0
for _, c in ipairs(plan.crafts) do sum = sum + c.onAdds end
check(near(plan.adds, sum) and near(plan.after, plan.before + sum), "after = before + what the crafts add")

-- fewer bars: bracers take what they need first, the chain gets what's left
RemoveItem(2840, 70)
plan = P.OnHand("me")
C = byItem(plan.crafts)
check(C[2853] and C[2853].onN == 15 and not C[7001], "30 bars: 15 bracers, none left for chain (got " .. tostring(C[2853] and C[2853].onN) .. ")")
check(#plan.rest == 0, "nothing left over")
-- bracers already in your bags count against the 3 days
AddItem(2853, 10)
plan = P.OnHand("me")
C = byItem(plan.crafts)
check(C[2853] and C[2853].onN == 8 and C[7001] and C[7001].onN == 14, "10 bracers held: 8 more, then 14 chain (got "
  .. tostring(C[2853] and C[2853].onN) .. ", " .. tostring(C[7001] and C[7001].onN) .. ")")
RemoveItem(2853, 10)
-- Guild: the guild bank's bars too; You: yours only
MW.Inventory.GuildBank = function() return { [2840] = 40 } end
local mine = P.OnHand("me")
local guild = P.OnHand("guild")
local gC = byItem(guild.crafts)
check(near(guild.before, 70 * bar) and near(mine.before, 30 * bar), "Guild counts the guild bank's 40 bars (got " .. tostring(guild.before) .. ")")
check(gC[2853] and gC[2853].onN == 18 and gC[7001] and gC[7001].onN == 30, "and makes more from them")
-- far over its usual price: a test batch, not 3 days
MW.History.Get = function(id) if id == 2853 then return 1500, nil, nil, 5 end end
plan = P.OnHand("me")
C = byItem(plan.crafts)
check(C[2853] and C[2853].onN == 1, "bracers at 3 times their usual: a few hours' worth (got " .. tostring(C[2853] and C[2853].onN) .. ")")
MW.History.Get = function() return nil end
-- nothing that pays
RemoveItem(2840, 30)
RemoveItem(3371, 4)
plan = P.OnHand("me")
check(#plan.crafts == 0 and #plan.rest == 0, "nothing held: nothing to make")
AddItem(2840, 100)
AddItem(3371, 4)

-- the panel: an On hand toggle beside To learn
CraftwrightDB.moneyScope = "me"
CW.UI.ShowMoney()
local function button(label)
  for _, f in ipairs(ALLFRAMES) do
    if f:IsVisible() and f.scripts.OnClick then
      for _, fs in ipairs(FONTSTRINGS) do if fs.parent == f and fs.text == label then return f end end
    end
  end
end
local btn, learn = button("On hand"), button("To learn")
check(btn, "an On hand button")
learn.scripts.OnClick(learn)
check(CraftwrightDB.moneyLearn, "To learn on")
btn.scripts.OnClick(btn)
check(CraftwrightDB.moneyOnHand and not CraftwrightDB.moneyLearn, "On hand turns To learn off")
btn.scripts.OnClick(btn)
local function visible(item, rest)
  for _, f in ipairs(ALLFRAMES) do
    if rawget(f, "row") and f:IsVisible() and f.row.item == item and (not rest) == (not f.row.rest) then return f end
  end
end
local function texts() local t = {} for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text then t[fs.text] = true end end return t end
check(visible(2853) and not visible(2840, true), "off: the usual list")
btn.scripts.OnClick(btn)
check(CraftwrightDB.moneyOnHand and not CraftwrightDB.moneyLearn, "on")
local seen = texts()
check(seen["MAKE"] and seen["ADDS EACH"] and seen["MATS"] and seen["ADDS"] and not seen["A DAY"] and not seen["COST"], "its columns' words")
local rb = visible(2853)
check(rb and rb.spend.text == "18", "bracers: make 18 (got " .. tostring(rb and rb.spend.text) .. ")")
check(rb and rb.each.text == "46s", "adds 45s 79c each, 46s short (got " .. tostring(rb and rb.each.text) .. ")")
plan = P.OnHand("me")
C = byItem(plan.crafts)
check(rb and rb.day.text == CW.Money(C[2853].onAdds) and rb.dayCost.text == CW.Money(C[2853].onMats), "its adds and mats")
local rest = visible(2840, true)
check(rest and rest.who.text == "Sell as is" and rest.spend.text == "28" and rest.dayCost.text == CW.Money(28 * bar), "28 bars: sell as is")
local order = {}
for _, r in ipairs(CW.UI.MoneyOnScreen()) do order[#order + 1] = r.rest and "rest" or "craft" end
check(table.concat(order, " ") == "craft craft craft rest", "the crafts, then what's left (got " .. table.concat(order, " ") .. ")")
check(seen["Sold as it is: " .. CW.Money(plan.before) .. ". Crafting these first: " .. CW.Money(plan.after) .. "."], "the foot: as is, against crafting first")
local cut = false
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text:find("%.%.%.$") then cut = true print("  cut: " .. fs.text) end end
check(not cut, "nothing cut short")
-- the total's tooltip
local tot
for _, f in ipairs(ALLFRAMES) do if rawget(f, "sum") and f:IsVisible() then tot = f end end
check(tot and tot.name.text:find("^All 3") and tot.day.text == CW.Money(plan.adds), "the total row: all 3, what they add (got " .. tostring(tot and tot.name.text) .. ")")
tot.scripts.OnEnter(tot)
local tip = table.concat(TIP, " | ")
check(tip:find("Selling the materials as they are", 1, true) and tip:find(CW.Money(plan.before), 1, true)
  and tip:find("Crafting adds", 1, true) and tip:find(CW.Money(plan.adds), 1, true), "total tooltip: as is, and what crafting adds (got " .. tip .. ")")
-- a material left over: its tooltip; a left click starts nothing
rest.scripts.OnEnter(rest)
tip = table.concat(TIP, " | ")
check(tip:find("Left after the crafts", 1, true) and tip:find("28", 1, true), "the bars' tooltip (got " .. tip .. ")")
rest.scripts.OnClick(rest, "LeftButton")
check(not CW.Job(), "a click on a material starts nothing")
-- a craft: asks how many, the plan's number first
rb.scripts.OnClick(rb, "LeftButton")
local K = CW.UI.countBox
check(K and K:IsShown() and K.eb:GetText() == "18", "asks how many: 18 (got " .. tostring(K and K.eb:GetText()) .. ")")
check(K and K.hint.text == "From what you hold: 18 crafts", "says why (got " .. tostring(K and K.hint.text) .. ")")
K:Hide()
-- sorting is off here: a heading click changes nothing
local before = CraftwrightDB.moneySort
for _, f in ipairs(ALLFRAMES) do if rawget(f, "key") == "gph" and f.scripts.OnClick then f.scripts.OnClick(f, "LeftButton") end end
check(CraftwrightDB.moneySort == before, "no sorting in On hand")
-- To learn turns it off, and back
learn.scripts.OnClick(learn)
check(CraftwrightDB.moneyLearn and not CraftwrightDB.moneyOnHand, "To learn: On hand off")
learn.scripts.OnClick(learn)
seen = texts()
check(visible(2853) and not visible(2840, true) and seen["COST"] and seen["A DAY"] and not seen["MAKE"], "back to the usual list, its words back")
btn.scripts.OnClick(btn)
check(visible(2840, true), "On hand again")
btn.scripts.OnClick(btn)
check(not CraftwrightDB.moneyOnHand and visible(2853) and not visible(2840, true), "off")

if fails == 0 then print("ONHAND OK") else print("ONHAND FAILS " .. fails) end
