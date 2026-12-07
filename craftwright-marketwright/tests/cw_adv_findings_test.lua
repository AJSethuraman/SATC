-- Craftwright: adversarial findings, 6 Dec 2026, fixed in Craftwright 1.0.2. Each one failed against the code as it
-- stood at 7c6f9ece, and passes since the fix; it stays in the suite so the bug can't come back.
--   python run_tests.py cw_adv_findings_test.lua        (from craftwright-marketwright)
-- Finding 7 of that review (listings_counted_two_ways: the money list's time counts one listing for 40 bolts, the
-- on-hand list's one a stack) isn't here: which count is right is the owner's call, so it was left as it is.
-- Each finding prints "FINDING <name>: RED" with a "FAIL: [<name>] ..." line for each check that failed, "GREEN"
-- when it passes (fixed, or not a bug after all), or "BROKEN" when its own setup didn't hold (no evidence either way).
-- Each builds its own fresh fake client, so none leans on another.
local out = io.write
local results = {}

local function fresh()
  for _, g in ipairs({ "Marketwright", "MarketwrightDB", "CraftwrightDB", "C_SpellBook", "C_EquipmentSet", "SLOTS", "SETS",
                       "ContainerFrameCombinedBags", "CASTING", "C_AuctionHouse", "ItemLocation", "LAST_FULL_SCAN", "MAIL_AT",
                       "NO_LEARNER", "CraftwrightArrow", "CraftwrightFrame", "CraftwrightMoney", "TIPITEM", "TIPOWNER",
                       "REAL_BOOK", "UnitLevel" }) do
    _G[g] = nil
  end
  dofile(TEST_ROOT .. "/stubs.lua")
  print = function(...)
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end
    PRINTS[#PRINTS + 1] = table.concat(t, " ")
  end
end

local current, failed
local function check(c, m)
  if not c then
    failed = true
    out("FAIL: [" .. current .. "] " .. m, "\n")
  end
end
local function need(c, why) if not c then error("setup: " .. why, 0) end end
local function finding(name, fn)
  current, failed = name, false
  local ok, err = pcall(fn)
  local word
  if not ok then word = "BROKEN (" .. tostring(err) .. ")"
  elseif failed then word = "RED"
  else word = "GREEN" end
  results[#results + 1] = "FINDING " .. name .. ": " .. word
end

-- A blacksmith at 50 of 75 who knows two recipes: bolts from a copper bar, and a bomb.
local function smith(bombReagents)
  fresh()
  ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
  ITEMS[4359] = { name = "Handful of Copper Bolts", icon = 2, stack = 20, sell = 12 }
  ITEMS[4360] = { name = "Rough Copper Bomb", icon = 3, stack = 20, sell = 60 }
  ITEMS[2589] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 1 }
  RECIPES[3922] = { spell = 3922, name = "Handful of Copper Bolts", skill = "Blacksmithing", item = 4359, makes = 1,
                    reagents = { 2840, 1 }, yellow = 45, grey = 75, rank = 30 }
  RECIPES[3923] = { spell = 3923, name = "Rough Copper Bomb", skill = "Blacksmithing", item = 4360, makes = 2,
                    reagents = bombReagents, yellow = 60, grey = 90, rank = 30 }
  MARKET[2840] = 50 MARKET[2589] = 20
  KNOWN[3922] = true KNOWN[3923] = true
  PROF.rank, PROF.max = 50, 75
  local CW = LoadAddon()
  FireEvent("ADDON_LOADED", "Craftwright")
  CraftwrightDB.autoTravel = false
  CraftwrightDB.autoRefresh = false
  FireEvent("PLAYER_LOGIN") Advance(0.1)
  CraftwrightDB.resale, CraftwrightDB.makeOwn = "vendor", true
  return CW
end

---------------------------------------------------------------------------------------------------------------------
-- 1. A step that needs a raw material twice: once itself, and once inside a material it makes on the way. The real
-- Rough Copper Bomb is this shape (a copper bar, and a handful of bolts made from a copper bar). 6 bombs take 12 bars.
-- With 10 bars in the bags, 2 are short, and the step's own money (CW.PlanMoney) and the route's needs
-- (CW.ForwardNeeds) both say so. The next step (CW.Current), which the big button and the shopping list work from,
-- counts the same 10 bars for the bombs and again for the bolts, and says there is nothing to buy. You craft the 6
-- bolts, are left with 4 bars for 6 bombs, and go back to the auction house.
finding("next_step_counts_the_same_bars_twice", function()
  local CW = smith({ 2840, 1, 4359, 1, 2589, 1 })
  CraftwrightDB.skip.Blacksmithing = { [3922] = true }
  CraftwrightDB.target.Blacksmithing = 60
  AddItem(2840, 10) AddItem(2589, 10)
  CW.Replan() Advance(0.5)
  local plan = CW.S.plan
  local st = plan and plan.steps[1]
  need(st and st.spell == 3923 and st.make and st.make[4359], "the first step is bombs, making their own bolts")
  local n = math.ceil(st.crafts - 1e-9)
  need(n * 2 > 10 and n <= 10, "the bombs and their bolts take more bars than the 10 held (crafts: " .. n .. ")")
  CW.PlanMoney(plan)
  local moneyBuys = 0
  for _, l in ipairs(st.bd.lines) do if l.id == 2840 then moneyBuys = moneyBuys + (l.buy or 0) end end
  need(moneyBuys == n * 2 - 10, "the step's money buys the bars that are short (" .. moneyBuys .. ")")
  local c = CW.Current()
  local buys = 0
  for _, b in ipairs(c.buys) do if b.id == 2840 then buys = buys + b.n end end
  check(buys >= n * 2 - 10, n .. " bombs and " .. n .. " bolts take " .. (n * 2) .. " Copper Bar and you hold 10: the next step"
    .. " must buy " .. (n * 2 - 10) .. " (as its money line does), but it buys " .. buys)
end)

-- 2. Making something to sell, with a material the money list said to make on the way (bombs, bolts made from bars).
-- You already hold every bolt the job needs. The next step knows it: nothing short, "Craft 6". But at the auction
-- house the list (CW.BuildAHList, from CW.ForwardNeeds) and so the big button still want the bars to make those bolts:
-- "Buy 6 Copper Bar", for bolts you have. The step's money charges for them too. A material you hold isn't made
-- again, and nothing is bought to make it.
finding("job_buys_for_a_material_you_already_hold", function()
  local CW = smith({ 4359, 1, 2589, 1 })
  AddItem(4359, 6) AddItem(2589, 6)
  CW.StartJob({ spell = 3923, mats = { { id = 4359, n = 1, from = "make", spell = 3922 }, { id = 2589, n = 1, from = "ah" } } }, 12)
  Advance(1)
  local plan = CW.S.plan
  local st = plan and plan.steps[1]
  need(st and st.job and st.make and math.ceil(st.crafts - 1e-9) == 6, "a job of 6 crafts that makes its bolts")
  local c = CW.Current()
  need(c.batch == 6 and #c.buys == 0 and #c.subs == 0, "the next step: everything is in the bags, craft 6")
  FireEvent("AUCTION_HOUSE_SHOW") Advance(1)
  need(CW.S.ctx.ah, "at the auction house")
  local L = CW.BuildAHList()
  local bars = 0
  for _, r in ipairs(L.rows) do if r.kind == "buy" and r.id == 2840 then bars = bars + r.n end end
  check(bars == 0, "you hold the 6 bolts the 6 bombs take: the auction house list must not buy Copper Bar to make them,"
    .. " but it has a row to buy " .. bars)
  local a = CW.Action()
  check(not tostring(a.label):find("^Buy"), "the big button must not buy for bolts you hold (it says: " .. tostring(a.label) .. ")")
  CW.PlanMoney(plan)
  check(st.bd.buy == 0, "nothing is short, so the step costs nothing to buy (it says " .. CW.Money(st.bd.buy) .. ")")
end)

-- 3. The real book prices a material at what crafting it costs "when one of your characters knows a recipe for it"
-- (Book.lua, Plan.Source, KnownByAnyone). The next step takes that answer as "you craft it" and makes a craft of the
-- material's recipe, whoever knows it. Here only another character of yours knows Bolt of Linen Cloth. This one is
-- told "Craft 10 Bolt of Linen Cloth", "Counts for skill too", and the press asks the game to craft a recipe this
-- character doesn't have. Nothing ever says to buy the bolts. The stand-in book every other test uses never answers
-- "craft", so this path had no test at all.
finding("told_to_craft_another_characters_recipe", function()
  fresh()
  REAL_BOOK = true
  PROF = { name = "Tailoring", rank = 40, max = 75, open = false }
  function GetProfessionInfo() return PROF.name, 136249, PROF.rank, PROF.max, 0, 0, 2948 end
  KNOWN = { [2385] = true }
  C_SpellBook = { IsSpellKnown = function(spell) return KNOWN[spell] or false end }
  function UnitLevel() return 22 end
  ITEMS[2580] = { name = "Linen Bolt Thing", icon = 1, stack = 20, sell = 30 }
  ITEMS[2996] = { name = "Bolt of Linen Cloth", icon = 2, stack = 20, sell = 40 }
  ITEMS[2320] = { name = "Coarse Thread", icon = 3, stack = 20, sell = 3 }
  ITEMS[2589] = { name = "Linen Cloth", icon = 3, stack = 20, sell = 1 }
  local CW = LoadAddon()
  CW.DATA = {
    build = "x", lines = { [197] = "Tailoring", [2948] = "Tailoring" }, icons = { Tailoring = 136249 },
    recipes = { Tailoring = { "2963,2996,1,1,1,25,50,2589:2", "2385,2580,1,1,15,45,65,2996:2;2320:1" } },
    teach = {}, auto = "", cooldowns = {},
  }
  CW.Book.Reset()
  FireEvent("ADDON_LOADED", "Craftwright")
  CraftwrightDB.autoTravel = false
  CraftwrightDB.autoRefresh = false
  FireEvent("PLAYER_LOGIN") Advance(0.1)
  local MW = Marketwright
  local PRICES = { [2996] = { 300, 200, 310 }, [2589] = { 35, 900, 40 }, [2320] = { 10, 100, 10 } }
  MW.Item = function(id) local p = PRICES[id] if p then return p[1], p[2], p[3], SERVER - 600 end return nil, 0, nil, SERVER - 600 end
  MW.Crafters.Mine = function()
    return { { name = "Jesus Macy", me = true, mine = true, profs = { Tailoring = 40 }, known = { [2385] = true } },
             { name = "Altweaver", mine = true, profs = { Tailoring = 150 }, known = { [2963] = true } } }
  end
  CraftwrightDB.resale, CraftwrightDB.makeOwn, CraftwrightDB.learn = "vendor", true, false
  CraftwrightDB.target.Tailoring = 45
  AddItem(2589, 40) AddItem(2320, 20)
  CW.Replan() Advance(0.5)
  local st = CW.S.plan and CW.S.plan.steps[1]
  need(st and st.spell == 2385 and not st.make, "the step is the one recipe this character knows, making nothing on the way")
  need(not CW.Book.MyKnown("Tailoring")[2963], "this character doesn't know the bolt recipe")
  local c = CW.Current()
  local alien
  for _, s in ipairs(c.subs) do if not CW.Book.MyKnown("Tailoring")[s.spell] then alien = s end end
  check(not alien, "the next step must not have this character craft a recipe only another of yours knows (it plans "
    .. tostring(alien and alien.n) .. " crafts of spell " .. tostring(alien and alien.spell) .. ")")
  PROF.open = true BLIZZ_SHOWN = true
  C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionID = 2948, skillLevel = 40, maxSkillLevel = 75 } end
  local a = CW.Action()
  need(not tostring(a.label):find("^Open "), "the profession window is open (button: " .. tostring(a.label) .. ")")
  if a.run then a.run() end
  local asked
  for _, cr in ipairs(CRAFTED) do if cr[1] == 2963 then asked = cr[2] end end
  check(not asked, "the big button must not ask the game for a recipe you don't know (it said \"" .. tostring(a.label)
    .. "\" and asked for " .. tostring(asked) .. ")")
end)

-- 4. Two steps that use the same material, and you hold enough for the first only. The route's money (CW.PlanMoney)
-- gives what you hold to the first step and buys for the second: 20 Linen Cloth. The route's time (CW.Time.Plan, the
-- "Your time" line) asks each step on its own (CW.StepBreakdown with no shared tally), so each step finds the same 20
-- in the bags: no purchase, no trip to the auction house. Both read the same route; they must agree it has a buy.
finding("route_time_leaves_out_what_the_money_buys", function()
  fresh()
  ITEMS[2835] = { name = "Rough Stone", icon = 1, stack = 20, sell = 2 }
  ITEMS[4357] = { name = "Rough Blasting Powder", icon = 2, stack = 20, sell = 4 }
  ITEMS[2589] = { name = "Linen Cloth", icon = 3, stack = 20, sell = 13 }
  ITEMS[4358] = { name = "Rough Dynamite", icon = 4, stack = 20, sell = 30 }
  RECIPES[3919] = { spell = 3919, name = "Rough Dynamite", skill = "Blacksmithing", item = 4358, makes = 2,
                    reagents = { 4357, 1, 2589, 1 }, yellow = 30, grey = 60, rank = 1 }
  MARKET[2835] = 6 MARKET[2589] = 23 MARKET[4357] = 9
  local CW = LoadAddon()
  FireEvent("ADDON_LOADED", "Craftwright")
  CraftwrightDB.autoTravel = false
  CraftwrightDB.autoRefresh = false
  FireEvent("PLAYER_LOGIN") Advance(0.1)
  CraftwrightDB.resale = "vendor"
  CraftwrightDB.times = { buy = { 4, 4, 4 }, trip = { ah = { 60, 60, 60 } } }
  AddItem(2589, 20) AddItem(4357, 40)
  local two = { steps = { { spell = 3919, crafts = 20, learnCost = 0 }, { spell = 3919, crafts = 20, learnCost = 0 } } }
  local mo = CW.PlanMoney(two)
  need(mo.buy == 20 * 23, "the money: the second step buys 20 linen at 23c (got " .. tostring(mo.buy) .. ")")
  local t = CW.Time.Plan(two)
  need(t, "the route's time")
  check(t.buys == 1, "the route buys Linen Cloth at the auction house (" .. CW.Money(mo.buy) .. " of it): its time must count"
    .. " that purchase, but counts " .. tostring(t.buys))
  check(t.tripKinds.ah ~= nil, "and the trip to the auction house for it, which it leaves out")
end)

-- 5. A step needs 40 Linen Cloth and our search just saw 30 listed. The material's own tooltip line says so ("only 30
-- listed: 3s"). The totals don't: the step's "To buy" and "Costs", the route's MATERIALS figure and "Total to spend"
-- all give the 30's price as the price of the step, with nothing marked. None listed at all is marked ("+ unpriced",
-- "cost unknown"); 10 of 40 that can't be bought is the same gap, and the total for it reads as complete.
-- (CW.Build refuses to plan past what's listed, so a leveling route seldom gets here; a job from the money list,
-- a route rounded up to whole crafts, and the spare for chancy steps all can.)
finding("short_listings_total_reads_as_complete", function()
  fresh()
  ITEMS[4357] = { name = "Rough Blasting Powder", icon = 2, stack = 20, sell = 4 }
  ITEMS[2589] = { name = "Linen Cloth", icon = 3, stack = 20, sell = 13 }
  ITEMS[4358] = { name = "Rough Dynamite", icon = 4, stack = 20, sell = 30 }
  RECIPES[3919] = { spell = 3919, name = "Rough Dynamite", skill = "Blacksmithing", item = 4358, makes = 2,
                    reagents = { 4357, 1, 2589, 1 }, yellow = 30, grey = 60, rank = 1 }
  MARKET[2589] = 23 MARKET[4357] = 9
  local CW = LoadAddon()
  FireEvent("ADDON_LOADED", "Craftwright")
  CraftwrightDB.autoTravel = false
  CraftwrightDB.autoRefresh = false
  FireEvent("PLAYER_LOGIN") Advance(0.1)
  CraftwrightDB.resale = "vendor"
  AddItem(4357, 40)
  AHFire("HP_COMMODITY_RESULTS", 2589, { { price = 10, qty = 30 } })
  need(CW.S.books[2589] and CW.S.books[2589].total == 30, "our search saw 30 Linen Cloth listed")
  local one = { steps = { { spell = 3919, crafts = 40, learnCost = 0 } } }
  local mo = CW.PlanMoney(one)
  local line
  for _, l in ipairs(one.steps[1].bd.lines) do if l.id == 2589 then line = l end end
  need(line and line.buy == 40 and line.listed == 30 and line.cost == 300, "the line: 40 to buy, 30 listed, 3s for the 30")
  check(mo.unpriced == 1 and one.steps[1].bd.unpriced, "40 Linen Cloth to buy and 30 listed: the step's total (" .. CW.Money(mo.buy)
    .. ", the 30's price) must be marked as missing a price, as it is when none are listed; it reads as the whole cost")
end)

-- 6. A recipe the game says makes 1 to 2 a craft counts as its middle, 1.5 (CW.WithGame: "a range counts as its
-- middle"). Every finished craft then adds 1.5 to what you've made. A job of 7 takes 5 crafts; the bags hold 7
-- (1, 2, 1, 2, 1), and Craftwright says "Made 7.5 Rough Copper Bomb". Nobody makes half of one: the number said
-- (and the job's "N of 7 made" on the button) is a whole number.
finding("made_seven_and_a_half", function()
  fresh()
  ITEMS[2589] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 1 }
  ITEMS[4360] = { name = "Rough Copper Bomb", icon = 3, stack = 20, sell = 60 }
  RECIPES[3923] = { spell = 3923, name = "Rough Copper Bomb", skill = "Blacksmithing", item = 4360, makes = 1,
                    reagents = { 2589, 1 }, yellow = 60, grey = 90, rank = 30 }
  MARKET[2589] = 20
  KNOWN[3923] = true
  PROF.rank, PROF.max = 50, 75
  C_TradeSkillUI.GetRecipeSchematic = function(spell)
    if spell ~= 3923 then return nil end
    return { quantityMin = 1, quantityMax = 2, reagentSlotSchematics = { { reagents = { { itemID = 2589 } }, quantityRequired = 1 } } }
  end
  local CW = LoadAddon()
  FireEvent("ADDON_LOADED", "Craftwright")
  CraftwrightDB.autoTravel = false
  CraftwrightDB.autoRefresh = false
  FireEvent("PLAYER_LOGIN") Advance(0.1)
  CraftwrightDB.resale = "vendor"
  need(CW.K.Known.Recipe(3923).makes == 1.5, "the game's 1 to 2 counts as 1.5")
  AddItem(2589, 20)
  CW.StartJob({ spell = 3923, mats = { { id = 2589, n = 1, from = "ah" } } }, 7)
  Advance(1)
  local c = CW.Current()
  need(c and c.need == 5, "7 at 1.5 a craft: 5 crafts")
  for i = 1, 5 do
    AddItem(4360, i % 2 == 0 and 2 or 1) RemoveItem(2589, 1)
    FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", nil, 3923)
  end
  need(CountBags(4360) == 7, "7 bombs in the bags")
  Advance(2)
  local said = CW.S.msg and CW.S.msg.text or ""
  need(said:find("^Made "), "the job says what it made (got: " .. said .. ")")
  local n = said:match("^Made ([%d%.]+)")
  check(n and not n:find(".", 1, true), "5 crafts put 7 in the bags: the message must give a whole number, but says \"" .. said .. "\"")
end)

-- The pure text helpers, loaded once.
local function plain()
  fresh()
  ITEMS[2589] = { name = "Linen Cloth", icon = 3, stack = 20, sell = 13 }
  ITEMS[4358] = { name = "Rough Dynamite", icon = 4, stack = 20, sell = 30 }
  RECIPES[3919] = { spell = 3919, name = "Rough Dynamite", skill = "Blacksmithing", item = 4358, makes = 2,
                    reagents = { 2589, 1 }, yellow = 30, grey = 60, rank = 1 }
  MARKET[2589] = 23
  local CW = LoadAddon()
  FireEvent("ADDON_LOADED", "Craftwright")
  CraftwrightDB.autoTravel = false
  CraftwrightDB.autoRefresh = false
  FireEvent("PLAYER_LOGIN") Advance(0.1)
  return CW
end

-- 8. UI.ShortMoney, the narrow cells' money ("12.5g", "13s", "90c"): 99s 50c to 99s 99c reads "100s". It picks the
-- unit before it rounds: under 1g it's silver, and 99.5 silver rounds to 100. A hundred silver is "1g", which is what
-- 1g itself gives one copper later.
finding("a_hundred_silver", function()
  local CW = plain()
  need(CW.UI.ShortMoney(10000) == "1g" and CW.UI.ShortMoney(9949) == "99s", "either side of the edge reads right")
  check(CW.UI.ShortMoney(9950) == "1g", "99s 50c in a narrow cell is \"1g\" (got \"" .. CW.UI.ShortMoney(9950) .. "\")")
  check(CW.UI.ShortMoney(9999) == "1g", "99s 99c too (got \"" .. CW.UI.ShortMoney(9999) .. "\")")
end)

-- 9. The PROFIT cell (UI.ProfitText). A loss under half a copper is nothing, and CW.Money already says "0c" for it
-- (an earlier finding, fixed there). This cell has its own copy of the sign rule and still says "-0c". Costs here are
-- fractions (a typical price, a share of a craft that makes several), so a profit of -0.4c is ordinary.
finding("profit_minus_nothing", function()
  local CW = plain()
  need(CW.Money(-0.4) == "0c", "CW.Money has it right")
  check(CW.UI.ProfitText(-0.4) == "0c", "a loss of 0.4c reads \"0c\" (got \"" .. CW.UI.ProfitText(-0.4) .. "\")")
end)

-- 10. One craft is "1 craft". A step's tooltip (UI.Breakdown) heads its materials "Materials for 1 crafts" whenever
-- the step is a single craft: the last point of a route, or a job of one. (An earlier finding fixed "1 days".)
finding("one_crafts", function()
  local CW = plain()
  TIP = {}
  GameTooltip:SetOwner()
  CW.UI.Breakdown({ spell = 3919, crafts = 1, learnCost = 0 })
  local head
  for _, l in ipairs(TIP) do if l:find("^Materials for") then head = l end end
  need(head, "the tooltip's materials heading")
  check(head == "Materials for 1 craft", "one craft, said as one (got \"" .. head .. "\")")
end)

-- 11. UI.ShortCount, a count in a narrow cell ("9999", "15.4k", "154k", "1.5m"): 999,500 to 999,999 reads "1000k",
-- five characters where every other value is four or fewer. The same edge as 8: the unit is picked before rounding.
finding("a_thousand_k", function()
  local CW = plain()
  need(CW.UI.ShortCount(999499) == "999k" and CW.UI.ShortCount(1100000) == "1.1m", "either side of the edge reads right")
  check(#CW.UI.ShortCount(999500) <= 4, "999,500 in a narrow cell is \"1m\", four characters at most (got \""
    .. CW.UI.ShortCount(999500) .. "\")")
end)

-- 12. UI.WaitText, the WAIT cell: "days until it sells: 18h, 2.5d, 12d, 99d+". 99.5 to 99.99 days reads "100d",
-- past the cap the cell was given. Same edge again.
finding("a_hundred_days", function()
  local CW = plain()
  need(CW.UI.WaitText(99.4) == "99d" and CW.UI.WaitText(100) == "99d+", "either side of the edge reads right")
  check(CW.UI.WaitText(99.6) == "99d+", "99.6 days is over the cell's cap: \"99d+\" (got \"" .. CW.UI.WaitText(99.6) .. "\")")
end)

for _, line in ipairs(results) do out(line, "\n") end
