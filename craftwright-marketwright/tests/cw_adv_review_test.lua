-- Craftwright: adversarial findings. Every test here asserts the CORRECT behavior and currently FAILS.
--   python3 /tmp/adv-cw/run.py /tmp/adv-cw/findings/test_findings.lua
-- One line per test: "FINDING <name>: RED" (fails, as expected today), "GREEN" (passes: fixed, or not a bug after
-- all), or "BROKEN" (the test's own setup didn't hold: not evidence either way).
-- Each test builds its own fresh fake client, so they don't lean on each other.

local out = io.write
local results = {}

-- A fresh world: the harness stubs again, both addons loaded again, chat silenced.
local function fresh()
  for _, g in ipairs({ "Marketwright", "MarketwrightDB", "CraftwrightDB", "C_SpellBook", "C_EquipmentSet", "SLOTS", "SETS",
                       "ContainerFrameCombinedBags", "CASTING", "C_AuctionHouse", "ItemLocation", "LAST_FULL_SCAN", "MAIL_AT",
                       "NO_LEARNER", "CraftwrightArrow", "CraftwrightFrame", "CraftwrightMoney", "TIPITEM", "TIPOWNER" }) do
    _G[g] = nil
  end
  dofile(TEST_ROOT .. "/stubs.lua")
  print = function(...)
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end
    PRINTS[#PRINTS + 1] = table.concat(t, " ")
  end
end

local function finding(name, fn)
  local ok, pass = pcall(fn)
  local word
  if not ok then word = "BROKEN (" .. tostring(pass) .. ")"
  elseif pass then word = "GREEN"
  else word = "RED" end
  results[#results + 1] = "FINDING " .. name .. ": " .. word
end
local function need(c, why) if not c then error("setup: " .. why, 0) end end

local function visibleText()
  local t = {}
  for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then t[#t + 1] = fs.text end end
  return table.concat(t, " | ")
end
local function rowOf(rows, item) for _, r in ipairs(rows) do if r.item == item then return r end end end
local function moneyRowFrame(item)
  for _, f in ipairs(ALLFRAMES) do
    if rawget(f, "row") and f:IsVisible() and f.row.item == item and f.scripts.OnEnter then return f end
  end
end

---------------------------------------------------------------------------------------------------------------------
-- The money-list world (as harness/unit_profit.lua): Stickler, a tailor at 150 (bolts from linen, pants from bolts),
-- his alt Hammerhand (bracers), and a market for all of it.
local CW, MW, P, PRICES, SOLDD, guildSays
local function profitWorld()
  fresh()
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
  function UnitName() return "Stickler" end
  function GetProfessionInfo() return "Tailoring", 1, 150, 300, 0, 0, 197 end
  PROF.name, PROF.rank, PROF.max = "Tailoring", 150, 300
  C_SpellBook = { IsSpellKnown = function(spell) return spell == 2963 or spell == 3914 or spell == 6001 end }
  CW = LoadAddon()
  CW.DEFAULT_SHARE = 1
  MW = Marketwright
  MW.Sync.On = function() return true end
  MW.Sync.Register = function(kind, fn) if kind == "C" then guildSays = fn end end
  MW.Sync.Send = function(kind, key, make) make() end
  MW.Sync.OnHello = function() end
  -- your other characters as Hammerprice last read them: Marketwright still reads that record while it's installed
  Hammerprice = Hammerprice or { Inventory = {} }
  Hammerprice.Inventory.Characters = function()
    return {
      { guid = "Player-1", name = "Stickler-Forever", rec = { crafting = { professions = { Tailoring = { rank = 150 } }, known = { [2963] = true, [3914] = true } } } },
      { guid = "Player-2", name = "Hammerhand", rec = { crafting = { professions = { Blacksmithing = { rank = 60 } }, known = { [2663] = true } } } },
    }
  end
  BOOK.Level.Learners = function() return { { me = true, rank = 150, max = 300, known = { [2963] = true, [3914] = true, [6001] = true } } } end
  -- lowest, listed, typical
  PRICES = { [2853] = { 5000, 30, 5200 }, [2996] = { 300, 200, 310 }, [2840] = { 90, 500, 100 }, [2589] = { 35, 900, 40 },
             [9999] = { 30000, 4, 31000 }, [4343] = { 600, 10, 640 } }
  SOLDD = { [2853] = 6, [2996] = 40, [9999] = 1, [4343] = 3 }
  MW.Item = function(id) local p = PRICES[id] if p then return p[1], p[2], p[3], SERVER - 600 end return nil, 0, nil, SERVER - 600 end
  MW.SoldPerDay = function(id) return SOLDD[id], 20 end
  MW.Status = function() return SERVER - 600, 0, 0, 20, 3 end
  FireEvent("ADDON_LOADED", "Craftwright")
  CraftwrightDB.autoTravel = false
  FireEvent("PLAYER_LOGIN")
  Advance(16)
  P = CW.Profit
end

---------------------------------------------------------------------------------------------------------------------
-- 1. Making something to sell, with a material you craft on the way (pants from bolts you make from your linen): the
-- run of bolts must go through. The "stop at the target / once it's grey" rule is there so LEVELING crafts don't burn
-- materials for no skill; a material made for a job is wanted whatever its colour. Today the run of 6 bolts is
-- stopped after the first one ("Bolt of Linen Cloth is grey now: stopped crafting after 1, to save the materials"),
-- and again after every press, since a 150 tailor's bolts are always grey.
finding("job-material-run-stopped-as-grey", function()
  profitWorld()
  AddItem(2589, 20)
  local pants = rowOf(P.Find("me"), 4343)
  need(pants and pants.makeN == 3 and pants.batch.makes[2996] == 6, "3 pants a day, 6 bolts made on the way")
  CW.StartJob(pants, 3)
  Advance(0.2)
  PROF.open = true FireEvent("TRADE_SKILL_SHOW") Advance(1)
  local a = CW.Action()
  need(a and a.run and a.label == "Craft 6 Bolt of Linen Cloth", "the button crafts the 6 bolts (got " .. tostring(a and a.label) .. ")")
  a.run()
  need(CW.S.crafting and CW.S.crafting.total == 6, "crafting 6")
  CASTING = true
  FireEvent("UNIT_SPELLCAST_START", "player", "g", 2963)
  FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 2963) AddItem(2996, 1) RemoveItem(2589, 2)
  Advance(0.5)
  return CW.S.crafting ~= nil and CW.S.crafting.done == 1
end)

-- 2. The same in leveling: a step that makes its own material (a breastplate's grinding stones, from rough stone you
-- hold) whose recipe is already grey. The plan itself chose to make them, and the button says "Craft 8 Rough Grinding
-- Stone", so the 8 must be made. Today: stopped after 1, "Rough Grinding Stone is grey now".
finding("leveling-material-run-stopped-as-grey", function()
  fresh()
  ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
  ITEMS[2835] = { name = "Rough Stone", icon = 3, stack = 20, sell = 1 }
  ITEMS[3470] = { name = "Rough Grinding Stone", icon = 4, stack = 20, sell = 2 }
  ITEMS[9999] = { name = "Breastplate", icon = 7, stack = 1, sell = 100 }
  RECIPES[3326] = { spell = 3326, name = "Rough Grinding Stone", skill = "Blacksmithing", item = 3470, makes = 1, reagents = { 2835, 2 }, yellow = 45, grey = 65, rank = 25 }
  RECIPES[2667] = { spell = 2667, name = "Breastplate", skill = "Blacksmithing", item = 9999, makes = 1, reagents = { 2840, 2, 3470, 2 }, yellow = 70, grey = 110, rank = 55 }
  MARKET[2840] = 100 MARKET[2835] = 5 MARKET[3470] = 2000 MARKET[9999] = 1
  KNOWN[2667] = true KNOWN[3326] = true
  PROF.rank, PROF.max = 66, 150
  local cw = LoadAddon()
  FireEvent("ADDON_LOADED", "Craftwright")
  CraftwrightDB.autoTravel, CraftwrightDB.autoRefresh, CraftwrightDB.makeOwn = false, false, true
  CraftwrightDB.target = { Blacksmithing = 70 }
  FireEvent("PLAYER_LOGIN") Advance(0.1)
  AddItem(2840, 40) AddItem(2835, 40)
  cw.Replan() Advance(0.1)
  PROF.open = true FireEvent("TRADE_SKILL_SHOW") Advance(1)
  local a = cw.Action()
  need(a and a.run and a.label == "Craft 8 Rough Grinding Stone", "the button crafts the stones (got " .. tostring(a and a.label) .. ")")
  a.run()
  CASTING = true
  FireEvent("UNIT_SPELLCAST_START", "player", "g", 3326)
  FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 3326) AddItem(3470, 1) RemoveItem(2835, 2)
  Advance(0.5)
  return cw.S.crafting ~= nil and cw.S.crafting.done == 1
end)

-- 3. The button under a grey material made for a job says "Counts for skill too". A grey recipe gives no skill
-- (chance 0), so that's a wrong statement on the big button.
finding("grey-material-button-says-counts-for-skill", function()
  profitWorld()
  AddItem(2589, 20)
  local pants = rowOf(P.Find("me"), 4343)
  CW.StartJob(pants, 3)
  Advance(0.2)
  PROF.open = true FireEvent("TRADE_SKILL_SHOW") Advance(1)
  local a = CW.Action()
  need(a and a.label == "Craft 6 Bolt of Linen Cloth", "the bolts' button")
  need(BOOK.Level.Chance(2963, 150) == 0, "bolts give no skill at 150")
  return not (a.sub or ""):find("Counts for skill", 1, true)
end)

-- 4. A repeat craft stops "once your target's reached ... the rest of the run would use materials for nothing". The
-- same is true at your skill CAP when the target is above it (target 150, cap 75): the plan itself only goes to the
-- cap. At 75 of 75 with one craft of the run left, it must stop. Today it keeps crafting.
finding("repeat-craft-not-stopped-at-skill-cap", function()
  fresh()
  ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
  ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
  RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 70, grey = 90, rank = 1 }
  MARKET[2840] = 100 MARKET[2853] = 1
  KNOWN[2663] = true
  local cw = LoadAddon()
  FireEvent("ADDON_LOADED", "Craftwright")
  CraftwrightDB.autoTravel, CraftwrightDB.autoRefresh = false, false
  CraftwrightDB.target = { Blacksmithing = 150 }
  FireEvent("PLAYER_LOGIN") Advance(0.1)
  PROF.rank, PROF.max = 73, 75
  AddItem(2840, 40)
  cw.Replan() Advance(0.1)
  PROF.open = true FireEvent("TRADE_SKILL_SHOW") Advance(1)
  local a = cw.Action()
  need(a and a.run and a.label == "Craft 3 Copper Bracers", "a run of 3 to the cap (got " .. tostring(a and a.label) .. ")")
  a.run()
  local stopped = false
  C_TradeSkillUI.StopRecipeRepeat = function() stopped = true end
  CASTING = true
  PROF.rank = 74
  FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 2663) Advance(0.5)
  need(not stopped and cw.S.crafting, "74: still going")
  PROF.rank = 75   -- the cap: no craft gives skill any more
  FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 2663) Advance(0.5)
  return stopped and cw.S.crafting == nil
end)

---------------------------------------------------------------------------------------------------------------------
-- The "only with its window open" world (as harness/unit_open.lua): a trip to the auction house is due.
local function travelWorld()
  fresh()
  ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
  ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
  ITEMS[2880] = { name = "Weak Flux", icon = 2, stack = 20, sell = 25 }
  RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2, 2880, 1 }, yellow = 50, grey = 60, rank = 1 }
  MARKET[2840] = 100 MARKET[2853] = 1
  VENDOR[2880] = 10
  KNOWN[2663] = true
  QVENDORS[2880] = { 3365 }
  QMODS.Townsfolk = QMODS.Townsfolk or {}
  QMODS.Townsfolk.townsfolk = { Auctioneer = { 8001 }, Banker = { 8004 } }
  QNPCS[8001] = { name = "Auctioneer Stampi", subName = "Auctioneer", spawns = { [1638] = { { 45.0, 55.0 } } }, friendlyToFaction = "H" }
  QNPCS[3365] = { name = "Karolek", subName = "Trade Goods", spawns = { [1638] = { { 40.0, 60.0 } } }, friendlyToFaction = "H" }
  local cw = LoadAddon()
  FireEvent("ADDON_LOADED", "Craftwright")
  CraftwrightDB.autoTravel = true
  CraftwrightDB.target = { Blacksmithing = 60 }
  FireEvent("PLAYER_LOGIN") Advance(0.1)
  cw.Replan() Advance(0.1)
  cw.UI.Hide() Advance(0.5)
  need(not cw.UI.Shown() and not cw.S.route, "closed, no trip")
  return cw
end

-- 5. "The addon is only active while its window is open: no arrow or travel popping up otherwise." With the window
-- closed, the key binding / "/craft next" must not start a trip. Today it does: the arrow shows, a map waypoint is set,
-- friendly nameplates are switched on, and nothing ever ends it (the once-a-second check only runs with the window
-- open), so it's still there 20 seconds later.
-- (Decided: with the window closed the key opens it, to show what's next, and doesn't act: no trip, no arrow.)
finding("next-key-with-window-closed-starts-a-trip", function()
  local cw = travelWorld()
  CraftwrightDB.autoTravel = false
  Craftwright_Next()
  local opened = cw.UI.Shown()
  Advance(20)
  local arrow = rawget(_G, "CraftwrightArrow")
  return opened and cw.S.route == nil and not (arrow and arrow:IsShown()) and WAYPOINT == nil
end)

-- 6. A trip that's due starts by itself a frame after the once-a-second check (C_Timer.After(0, ...)). If the window
-- is closed in that frame, the trip must not start. Today the deferred start doesn't look at the window again: the
-- arrow comes up with the window closed and stays (30 seconds later it's still there).
finding("trip-starts-after-the-window-was-closed", function()
  local cw = travelWorld()
  cw.UI.Show()
  local a = cw.Action()
  need(a and a.go, "a trip is due")
  cw.EndRoute()
  cw.AutoTravel(a)   -- what the ticker does with the window open
  cw.UI.Hide()       -- Escape, before the next frame
  Advance(30)
  local arrow = rawget(_G, "CraftwrightArrow")
  return cw.S.route == nil and not (arrow and arrow:IsShown())
end)

---------------------------------------------------------------------------------------------------------------------
-- 7. The money list prices pants with their bolts MADE from linen (cost 1s 60c each, a profit). Its chart (right
-- click) draws "materials (red)" from UI.CostFn(row), which prices the bolts as BOUGHT (6s 20c): at the very prices the
-- list used, the chart shows the craft losing money while the list shows it making 4s 10c. The two must agree.
finding("chart-materials-cost-disagrees-with-list", function()
  profitWorld()
  local pants = rowOf(P.Find("me"), 4343)
  need(pants and pants.mats[1].from == "make" and math.abs(pants.cost - 160) < 1, "pants cost 160, bolts made")
  local cost = CW.UI.CostFn(pants)(function(id) local p = PRICES[id] return p and p[1], p and p[3] end)
  return cost ~= nil and math.abs(cost - pants.cost) < 1
end)

-- 8. One route step's tooltip must not give two different answers. In AH mode with the default "Count AH sales at
-- 3/4", nothing owned: the headline says "Earns 1g 68s after selling the crafts on the AH", and the breakdown under
-- it says "Crafts back ... -2g 37s / Net -2g 27s". Nothing in the tooltip says a quarter was taken off. Either the
-- figures agree or the tooltip says why they don't.
finding("step-tooltip-earns-and-net-disagree", function()
  fresh()
  ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
  ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
  RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 70, grey = 90, rank = 1 }
  MARKET[2840] = 100 MARKET[2853] = 5000
  KNOWN[2663] = true
  local cw = LoadAddon()
  cw.DEFAULT_SHARE = 1
  FireEvent("ADDON_LOADED", "Craftwright")
  CraftwrightDB.autoTravel = false
  CraftwrightDB.target = { Blacksmithing = 60 }
  FireEvent("PLAYER_LOGIN") Advance(0.1)
  local mw = Marketwright
  mw.SoldPerDay = function(id) if id == 2853 then return 100, 20 end return nil end
  local item = mw.Item
  mw.Item = function(id) if id == 2853 then return 5000, 300, 5000, cw.Now() - 60 end return item(id) end
  CraftwrightDB.resale, CraftwrightDB.minListed = "ah", 0
  need(CraftwrightDB.ahTrust == 0.75, "the default: AH sales counted at 3/4")
  cw.Replan() Advance(0.1)
  cw.UI.Show() Advance(0.2)
  local tip
  for _, f in ipairs(ALLFRAMES) do
    if rawget(f, "st") and f:IsVisible() and f.scripts.OnEnter and f.scripts.OnClick then f.scripts.OnEnter(f) tip = table.concat(TIP, "\n") break end
  end
  need(tip, "a route row's tooltip")
  -- since Craftwright 0.8.15 the tooltip gives its money once, at the bottom: one Earns or Costs line, and it says
  -- the AH sales were counted at 3/4
  local answers = 0
  for l in (tip .. "\n"):gmatch("([^\n]*)\n") do
    if l:find("^Earns  |") or l:find("^Costs  |") or l:find("^Net  |") or l:find(" after ") then answers = answers + 1 end
  end
  need(answers > 0, "a money answer in the tooltip:\n" .. tip)
  local explains = tip:lower():find("3/4", 1, true) or tip:lower():find("quarter", 1, true)
  return answers == 1 and explains ~= nil
end)

---------------------------------------------------------------------------------------------------------------------
-- 9. One guildmate's crafts "are priced buying every material, since what they hold isn't known here". By the same
-- rule, how many HE should make can't depend on what's in MY bags. Today Bobsmith's "make 6 bracers (costs about
-- 12s)" becomes "make 1 (2s)" when I happen to carry 5 bracers.
finding("guildmate-make-count-uses-my-bags", function()
  profitWorld()
  guildSays("Bob", MW.MarketKey() .. "\t1\nBobsmith\tBlacksmithing=120\t2663,2667")
  local before = rowOf(P.Find("guild", nil, "Bobsmith"), 2853)
  need(before and before.haveUnknown and before.makeN == 6, "Bobsmith: 6 bracers a day")
  AddItem(2853, 5)
  local after = rowOf(P.Find("guild", nil, "Bobsmith"), 2853)
  return after and after.makeN == before.makeN and after.spend == before.spend
end)

-- 10. The profession filter is remembered. Pick "Blacksmithing" under "Your characters", then press "You" (a tailor):
-- the panel says "0 crafts make money" and "Nothing here makes money at today's prices." while your bolts and pants
-- do, and the picker's own list doesn't even offer Blacksmithing to un-pick. The crafter picker next to it handles
-- exactly this ("one crafter, if picked and in scope"); the profession picker must too.
finding("profession-filter-left-from-another-scope-hides-everything", function()
  profitWorld()
  need(rowOf(P.Find("me"), 2996), "your bolts make money")
  CraftwrightDB.moneyScope, CraftwrightDB.moneySkill = "me", "Blacksmithing"
  CW.UI.ShowMoney()
  local text = visibleText()
  return not text:find("Nothing here makes money", 1, true) and text:find("Bolt of Linen Cloth", 1, true) ~= nil
end)

-- 11. MADE BY shows the first crafter and "+N" for the rest. When the name is long the whole thing is cut with "..."
-- and the count goes with it: "Hammerhand +2" (three crafters) shows as "Hammerhand...". The count is the number in
-- that cell; it must survive (cut the name, keep the "+2").
finding("made-by-count-cut-off-by-long-name", function()
  profitWorld()
  guildSays("Bob", MW.MarketKey() .. "\t1\nWwwwwwwwwwww\tBlacksmithing=120\t2663,2667\nBobsmith\tBlacksmithing=120\t2663,2667")
  CraftwrightDB.moneyScope = "guild"
  CW.UI.ShowMoney()
  local f = moneyRowFrame(2853)
  need(f and #f.row.who == 3, "bracers: three crafters")
  return (f.who.text or ""):find("+2", 1, true) ~= nil
end)

-- 12. Hammerprice's cooldown table gives each spell's seconds, and not all are a day: Transmute: Elemental Fire
-- (spell 25146) is 600 seconds, 22430 is 2 hours (see Hammerprice/Data/Cooldowns.lua). The money list treats every
-- one as "one craft a day each": 40 sell a day, yet it says make 1 and counts a day's sales as one craft. A 10 minute
-- cooldown is not a daily one.
finding("ten-minute-cooldown-counted-as-one-a-day", function()
  profitWorld()
  local plain = rowOf(P.Find("me"), 2996)
  need(plain and plain.makeN == 20, "no cooldown: a stack of 20")
  BOOK.Cooldowns = { c310 = { name = "Transmute", skill = "Tailoring", item = 2996, spells = { [2963] = 600 } } }
  local cd = rowOf(P.Find("me"), 2996)
  need(cd, "still listed")
  return cd.makeN > 1 and cd.day > cd.profit * cd.makes * 1.5
end)

-- 13. "Your characters" counts materials on your other characters, to "take them first". A character on the other
-- side (or another realm) can't hand you anything, and Marketwright's own Crafters.Mine() leaves it out. Its bank
-- must not count. Today 40 linen in an Alliance alt's bank shows a Horde tailor "materials for 20 crafts, some on
-- your other characters: take them first".
finding("other-faction-alt-bank-counted-as-held", function()
  profitWorld()
  need(MW.MarketKey() == "Forever-Horde", "this character's market")
  MarketwrightDB.chars["Allyalt"] = { bank = { [2589] = 40 }, mail = {},
    crafting = { market = "Forever-Alliance", profs = { Tailoring = 10 }, known = {} } }
  local bolts = rowOf(P.Find("mine"), 2996)
  need(bolts, "bolts listed")
  return bolts.have == 0 and not bolts.fromAlts
end)

-- 14. Two recipes for one item, one that pays and one that can't be priced: who the row says it's "made by" must not
-- depend on the order the crafters happen to come in. Today the same two crafters give "Stickler, Altweaver" one way
-- round and "Stickler" the other (the unpriced recipe's crafter is only added if the good recipe was seen first).
finding("made-by-depends-on-crafter-order", function()
  profitWorld()
  ITEMS[5000] = { name = "Mystery Dust", icon = 1, stack = 20, sell = 1 }
  RECIPES[7001] = { spell = 7001, name = "Bolt A", skill = "Tailoring", item = 2996, makes = 1, reagents = { 2589, 2 }, yellow = 25, grey = 35, rank = 1 }
  RECIPES[7002] = { spell = 7002, name = "Bolt B", skill = "Tailoring", item = 2996, makes = 1, reagents = { 5000, 1 }, yellow = 25, grey = 35, rank = 1 }
  local me = { name = "Stickler", me = true, mine = true, profs = { Tailoring = 150 }, known = { [7001] = true } }
  local alt = { name = "Altweaver", mine = true, profs = { Tailoring = 150 }, known = { [7002] = true } }
  local function who(list)
    P.Crafters = function() return list end
    local r = rowOf(P.Find("mine"), 2996)
    local names = {}
    for _, c in ipairs(r and r.who or {}) do names[#names + 1] = c.name end
    return table.concat(names, ",")
  end
  local a, b = who({ me, alt }), who({ alt, me })
  need(a ~= "" and b ~= "", "the bolts row both ways")
  return a == b
end)

-- 15. A recipe that makes several a craft (100 of Hammerprice's recipes do): asked to make 6 of something that comes
-- 5 a craft, two crafts make 10. The message then says "Made 6 ...". The number said must be the number made.
finding("made-count-wrong-for-multi-output-recipe", function()
  profitWorld()
  ITEMS[6000] = { name = "Linen Bandage Pack", icon = 1, stack = 20, sell = 1 }
  RECIPES[6001] = { spell = 6001, name = "Linen Bandage Pack", skill = "Tailoring", item = 6000, makes = 5, reagents = { 2589, 2 }, yellow = 25, grey = 35, rank = 1 }
  PRICES[6000] = { 100, 50, 100 } SOLDD[6000] = 6
  MarketwrightDB.chars[MW.Me()].crafting.known[6001] = true
  AddItem(2589, 20)
  local r = rowOf(P.Find("me"), 6000)
  need(r and r.makeN == 6, "6 a day")
  CW.StartJob(r, r.makeN) Advance(0.3)
  PROF.open = true FireEvent("TRADE_SKILL_SHOW") Advance(1)
  local a = CW.Action()
  need(a and a.run and a.label == "Craft 2 Linen Bandage Pack", "two crafts (got " .. tostring(a and a.label) .. ")")
  a.run()
  for _ = 1, 2 do FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 6001) AddItem(6000, 5) RemoveItem(2589, 2) end
  Advance(1.5)
  local msg = CW.S.msg and CW.S.msg.text or ""
  need(msg:find("^Made %d+"), "a 'Made N' message (got " .. msg .. ")")
  return tonumber(msg:match("^Made (%d+)")) == CountBags(6000)
end)

---------------------------------------------------------------------------------------------------------------------
-- 16. Money never reads "-0c": a loss under half a copper is nothing. CW.Money(-0.4) gives "-0c" today (fractions come
-- from typical prices and per-item costs of multi-output recipes).
finding("money-minus-zero", function()
  profitWorld()
  return CW.Money(-0.4) == "0c" and CW.Money(-0.5) == "-1c"
end)

-- 17. 48 bolts up at 40 sold a day is 1.2 days: the tooltip says "about 1 days of sales". One day is "1 day".
finding("tooltip-says-1-days", function()
  profitWorld()
  PRICES[2996][2] = 48
  CraftwrightDB.moneyScope = "me"
  CW.UI.ShowMoney()
  local f = moneyRowFrame(2996)
  need(f and f.row.days and f.row.days > 1 and f.row.days < 1.5, "1.2 days of bolts up")
  f.scripts.OnEnter(f)
  local tip = table.concat(TIP, "\n")
  need(tip:find("up now", 1, true), "the line is there")
  return not tip:find("1 days", 1, true)
end)

-- 18. The crafter picker's list is left hanging open when you press "You": the picker's own button goes away (there's
-- nobody to pick in that scope) but its drop-down stays on screen with nothing above it, and a click in it sets a
-- filter you can't see. It must close with its button.
finding("crafter-menu-stays-open-when-its-button-goes", function()
  profitWorld()
  guildSays("Bob", MW.MarketKey() .. "\t1\nBobsmith\tBlacksmithing=120\t2663,2667")
  CraftwrightDB.moneyScope = "guild"
  CW.UI.ShowMoney()
  CW.UI.WhoMenu()
  local function menuOpen()
    for _, f in ipairs(ALLFRAMES) do
      if rawget(f, "t") and f.t.text == "Bobsmith" and f.scripts.OnClick and f:IsVisible() then return true end
    end
    return false
  end
  need(menuOpen(), "the menu opens")
  local you
  for _, f in ipairs(ALLFRAMES) do if rawget(f, "scope") == "me" then you = f end end
  need(you, "the You button")
  you:Click()
  return not menuOpen()
end)

-- 19. The picked crafter leaves scope (Bobsmith picked under Guild, then "Your characters"): the button rightly says
-- "Everyone" and everyone's crafts show. The drop-down must then mark "Everyone" as the one that's on, as it does when
-- nobody is picked. Today no entry is marked.
finding("crafter-menu-marks-nobody-when-pick-left-scope", function()
  profitWorld()
  guildSays("Bob", MW.MarketKey() .. "\t1\nBobsmith\tBlacksmithing=120\t2663,2667")
  local function everyoneColor()
    CW.UI.WhoMenu()
    local c
    for _, f in ipairs(ALLFRAMES) do
      if rawget(f, "t") and f.t.text == "Everyone" and f.scripts.OnClick and f:IsVisible() and rawget(f, "SetLabel") == nil then c = f.t.color end
    end
    CW.UI.WhoMenu()
    return c
  end
  CraftwrightDB.moneyScope, CraftwrightDB.moneyWho = "mine", nil
  CW.UI.ShowMoney()
  local on = everyoneColor()
  need(on, "the Everyone entry, marked")
  CraftwrightDB.moneyScope, CraftwrightDB.moneyWho = "guild", "Bobsmith"
  CW.UI.ShowMoney()
  CraftwrightDB.moneyScope = "mine"
  CW.UI.ShowMoney()
  need(visibleText():find("3 crafts make money", 1, true), "everyone's crafts show")
  return everyoneColor() == on
end)

---------------------------------------------------------------------------------------------------------------------
-- 20. Gear sets: the game names an item's sets as one string, "A, B". A set whose own name has a comma ("Tank, AoE")
-- is split into two names that match no set, so the item gets the glow but not its set's icon, though the set is
-- known (/craft sets check lists it). An item in one known set shows that set's icon.
finding("gear-set-name-with-a-comma-loses-its-icon", function()
  fresh()
  ITEMS[19019] = { name = "Thunderfury", icon = 1, stack = 1, sell = 1 }
  ITEMS[16866] = { name = "Helm of Might", icon = 1, stack = 1, sell = 1 }
  SETS = { [1] = { "Tank, AoE", 132347, { 19019 } }, [2] = { "PvP", 132349, { 16866 } } }
  C_EquipmentSet = {
    GetEquipmentSetIDs = function() local t = {} for id in pairs(SETS) do t[#t + 1] = id end table.sort(t) return t end,
    GetEquipmentSetInfo = function(id) local s = SETS[id] if s then return s[1], s[2], id end end,
    GetItemIDs = function(id) local t = {} for i, x in ipairs(SETS[id][3]) do t[i] = x end return t end,
  }
  SLOTS = { [1] = 19019, [2] = 16866 }
  C_Container.GetContainerItemID = function(bag, slot) return bag == 0 and SLOTS[slot] or nil end
  C_Container.GetContainerItemEquipmentSetInfo = function(bag, slot)
    local id = bag == 0 and SLOTS[slot]
    if not id then return false, "" end
    local names = {}
    for _, sid in ipairs(C_EquipmentSet.GetEquipmentSetIDs()) do
      for _, x in ipairs(SETS[sid][3]) do if x == id then names[#names + 1] = SETS[sid][1] end end
    end
    return #names > 0, table.concat(names, ", ")
  end
  local bags = CreateFrame("Frame", "ContainerFrameCombinedBags", UIParent)
  local buttons = {}
  for slot = 1, 4 do
    local b = CreateFrame("Button", nil, bags)
    b:SetSize(37, 37)
    b.GetBagID = function() return 0 end
    b.GetID = function() return slot end
    buttons[slot] = b
  end
  function bags:EnumerateValidItems() local i = 0 return function() i = i + 1 if buttons[i] then return i, buttons[i] end end end
  LoadAddon()
  FireEvent("ADDON_LOADED", "Craftwright")
  CraftwrightDB.autoTravel = false
  FireEvent("PLAYER_LOGIN") Advance(0.5)
  local function icons(i)
    local m = rawget(buttons[i], "cwSet")
    local n = 0
    for _, t in ipairs(m and m.icons or {}) do if t.tex:IsShown() then n = n + 1 end end
    return n, m and m.glow:IsShown() or false
  end
  local n2, g2 = icons(2)
  need(n2 == 1 and g2, "the plain-named set: glow and its icon")
  local n1, g1 = icons(1)
  need(g1, "the comma-named set's item glows")
  return n1 == 1
end)

for _, line in ipairs(results) do out(line, "\n") end
