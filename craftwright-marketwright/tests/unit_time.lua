-- How long things take: the time model (the game's cast time first, then what you take), the auction house's clicks,
-- trips, a route's total, and on the money list: gold an hour, the time to craft, the turn, the market's flags, and
-- the new columns fitting their boxes.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2589] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 1 }
ITEMS[2996] = { name = "Bolt of Linen Cloth", icon = 8, stack = 10, sell = 25 }
ITEMS[4343] = { name = "Brown Linen Pants", icon = 7, stack = 1, sell = 50 }
RECIPES[2963] = { spell = 2963, name = "Bolt of Linen Cloth", skill = "Tailoring", item = 2996, makes = 1, reagents = { 2589, 2 }, yellow = 25, grey = 35, rank = 1 }
RECIPES[3914] = { spell = 3914, name = "Brown Linen Pants", skill = "Tailoring", item = 4343, makes = 1, reagents = { 2996, 2 }, yellow = 45, grey = 70, rank = 30 }
function UnitName() return "Stickler" end
function GetProfessionInfo() return "Tailoring", 1, 150, 300, 0, 0, 197 end
C_SpellBook = { IsSpellKnown = function(spell) return spell == 2963 or spell == 3914 end }
-- the game's cast times: the bolt 2 seconds; the pants' isn't given
C_Spell.GetSpellInfo = function(spell) if spell == 2963 then return { castTime = 2000 } end return nil end
local CW = LoadAddon()
assert(loadfile(MW_ROOT .. "/Supply.lua"))("Marketwright", {})   -- the looks: Marketwright keeps them
CW.DEFAULT_SHARE = 1
local MW = Marketwright
-- your other characters as Hammerprice last read them: Marketwright still reads that record while it's installed
Hammerprice = Hammerprice or { Inventory = {} }
Hammerprice.Inventory.Characters = function()
  return { { guid = "Player-1", name = "Stickler-Forever", rec = { crafting = { professions = { Tailoring = { rank = 150 } }, known = { [2963] = true, [3914] = true } } } } }
end
local PRICES = { [2996] = { 300, 200, 310 }, [2589] = { 35, 900, 40 }, [4343] = { 2000, 10, 2100 } }
local SOLD = { [2996] = 40, [4343] = 0.5 }
MW.Item = function(id) local p = PRICES[id] if p then return p[1], p[2], p[3], SERVER - 600 end return nil, 0, nil, SERVER - 600 end
MW.SoldPerDay = function(id) return SOLD[id], 20 end
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(16)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local Tm, S = CW.Time, CW.S

-- the game's cast time first
local sec, how = Tm.Craft(2963)
check(sec == 2 and how == "cast", "the bolt: the game's 2 seconds (got " .. tostring(sec) .. " " .. tostring(how) .. ")")
check(Tm.Craft(3914) == nil, "the pants: no cast time, not known")
-- a run of bolts: each cast timed from the one before's start (the moment between casts counts)
S.crafting = { spell = 2963, done = 0, total = 5 }
local t0 = NOW
for _, gap in ipairs({ 0, 2.5, 2.4, 60, 2.6 }) do
  NOW = NOW + gap
  FireEvent("UNIT_SPELLCAST_START", "player", "cast", 2963)
end
sec, how = Tm.Craft(2963)
check(how == "measured" and math.abs(sec - 2.5) < 1e-9, "yours after three: the middle one, 2.5 (got " .. tostring(sec) .. " " .. tostring(how) .. ")")
check(Tm.Count("craft", 2963) == 3, "the minute's pause isn't a craft (got " .. Tm.Count("craft", 2963) .. ")")
-- a new run: its first cast isn't timed from the last run's
S.crafting = { spell = 2963, done = 0, total = 2 }
NOW = NOW + 2
FireEvent("UNIT_SPELLCAST_START", "player", "cast", 2963)
check(Tm.Count("craft", 2963) == 3, "a new run starts its own timing")
-- someone else's cast, or a different spell: nothing
FireEvent("UNIT_SPELLCAST_START", "party1", "cast", 2963)
check(Tm.Count("craft", 2963) == 3, "only your casts")
S.crafting = nil
-- only the last 15 are kept
for i = 1, 20 do Tm.NoteCraft(2963, 3) end
check(Tm.Count("craft", 2963) == Tm.KEEP and Tm.Craft(2963) == 3, "the last 15 kept, the middle of them used")
CraftwrightDB.times.craft[2963] = { 2.5, 2.5, 2.5 }

-- the auction house's clicks: not known until timed
check(Tm.Click("buy") == nil and Tm.Click("list") == nil, "buying and listing: not timed yet")
NOW = NOW + 100
for _, gap in ipairs({ 0, 5, 6, 4 }) do NOW = NOW + gap CW.AHDone("buy", 2589, 10) end
check(Tm.Click("buy") == 5, "a purchase: 5 seconds, the middle of 5, 6 and 4 (got " .. tostring(Tm.Click("buy")) .. ")")
NOW = NOW + 120
CW.AHDone("buy", 2589, 10)
check(Tm.Count("buy") == 3, "two minutes between purchases isn't one click's time")
FireEvent("AUCTION_HOUSE_CLOSED")
NOW = NOW + 3
CW.AHDone("buy", 2589, 10)
check(Tm.Count("buy") == 3, "the house closed between: not timed")
for _, gap in ipairs({ 0, 3, 3, 3 }) do NOW = NOW + gap CW.AHDone("list", 2996, 20) end
check(Tm.Click("list") == 3, "a listing: 3 seconds")
CraftwrightDB.times.list = {}

-- trips: from the button to the window opening, against the straight line
CW.RouteVector = function() return 140 end   -- 140 yards: 20 seconds running
sec, how = Tm.Trip("ah", 140)
check(sec == 20 and how == "straight", "before any trip: the straight line at running speed (got " .. tostring(sec) .. ")")
check(Tm.Trip("ah") == nil, "no distance, no trips: not known")
for _, took in ipairs({ 30, 28, 32 }) do
  CW.GoTo({ name = "Auctioneer", uiMap = 1453, x = 0.5, y = 0.5 }, "ah")
  NOW = NOW + took
  S.ctx.ah = true
  CW.EndRoute()
  S.ctx.ah = false
end
-- stopped by hand: not a trip
CW.GoTo({ name = "Auctioneer", uiMap = 1453, x = 0.5, y = 0.5 }, "ah")
NOW = NOW + 5
CW.EndRoute(true)
check(Tm.Count("trip", "ah") == 3, "three trips that got there (got " .. Tm.Count("trip", "ah") .. ")")
sec, how = Tm.Trip("ah", 70)
check(how == "measured" and math.abs(sec - 15) < 1e-9, "70 yards: 10 seconds straight, half as long again as you go (got " .. tostring(sec) .. ")")
check(Tm.Trip("ah") == 30, "with no distance: your trips there, 30 seconds")
check(Tm.Trip("bank") == nil, "the bank: never timed")

-- a route's time: crafting, a purchase for each material bought at the AH, a trip to each kind of place
CW.StepBreakdown = (function(real) return function(st)
  if st.fake then return { lines = { { id = 2589, buy = 20, kind = "recent" }, { id = 2840, buy = 0, kind = "recent" } } } end
  return real(st)
end end)(CW.StepBreakdown)
local plan = { steps = { { spell = 2963, crafts = 10, fake = true }, { spell = 2963, crafts = 4.2, fake = true } } }
local pt = Tm.Plan(plan)
check(pt.craft == 15 * 2.5, "crafting: 15 crafts at 2.5 (got " .. tostring(pt.craft) .. ")")
check(pt.buys == 1 and pt.buy == 5, "one material to buy: one purchase, 5 seconds")
check(pt.tripKinds.ah == 30 and pt.trips == 30, "one trip to the auction house: 30 seconds")
check(pt.total == 37.5 + 5 + 30 and not pt.about, "all yours: 72.5 seconds, no \"about\" (got " .. tostring(pt.total) .. ")")
check(Tm.PlanText(pt) == "1 min", "said as a minute (got " .. tostring(Tm.PlanText(pt)) .. ")")
CraftwrightDB.times.craft[2963] = nil
pt = Tm.Plan(plan)
check(pt.about and Tm.PlanText(pt) == "est. 1 min", "the game's cast time, 15 x 2 + 5 + 30 seconds: about (got " .. tostring(Tm.PlanText(pt)) .. ")")
pt = Tm.Plan({ steps = { { spell = 3914, crafts = 5, fake = true } } })
check(pt.unknown.craft and pt.craft == 0, "no cast time: crafting left out, and said so")
CraftwrightDB.times.craft[2963] = { 2.5, 2.5, 2.5 }

-- what your time is worth: off, the cheaper recipe; set, crafting time counts at that rate
local w = { points = 0.5 }
check(math.abs(Tm.WayCost({ spell = 2963 }, w, 36) - 2.5 / 0.5 * 36 * 10000 / 3600) < 1e-6, "5 seconds a point at 36g an hour: 500c")
check(Tm.WayCost({ spell = 3914 }, w, 36) == 0, "no time known: nothing added")

-- the words
check(Tm.Text(45) == "45 sec" and Tm.Text(720) == "12 min" and Tm.Text(4800) == "1 hr 20 min" and Tm.Text(3600) == "1 hr", "times in words")
check(Tm.Short(45) == "45s" and Tm.Short(720) == "12m" and Tm.Short(4800) == "1h20" and Tm.Short(3900) == "1h05" and Tm.Short(50400) == "14h", "times in a cell")
check(CW.UI.ProfitText(125000, 0.4) == "12.5g (40%)" and CW.UI.ProfitText(-500, nil) == "-5s", "profit and margin")
check(CW.UI.ProfitText(12340000, 14.5) == "1234g (1450%)", "a big one in whole gold")
check(CW.UI.TurnText(12.4) == "12" and CW.UI.TurnText(1.44) == "1.4" and CW.UI.TurnText(0.354) == "0.35" and CW.UI.TurnText(0.001) == "<.01", "the turn")
check(CW.UI.WaitText(0.75) == "18h" and CW.UI.WaitText(2.5) == "2.5d" and CW.UI.WaitText(12.3) == "12d" and CW.UI.WaitText(400) == "99d+", "the wait")

-- the market moving: Iron Strut's afternoon, 2,528 listed, then 920 half an hour on, then 428 (looks half an hour
-- apart: Marketwright.Supply keeps one look in SU.GAP and the newest)
local Mv = CW.Move
local t = SERVER - 3600
Mv.Note(7777, 2528, 900, t) Mv.Note(7777, 920, 950, t + 1800) Mv.Note(7777, 428, 990, t + 3600)
Mv.Note(7777, 428, 990, t + 3600)   -- the same look again: once
local mv = Mv.Of(7777, 3000)
check(mv.looks == 3, "three looks kept")
check(mv.flag == "drain" and mv.gone == 2100, "being bought out: 2,100 gone in an hour (got " .. tostring(mv.flag) .. ")")
check(math.abs(mv.avg - (2528 + 920 + 428) / 3) < 1e-9, "listed on average")
-- slow and piling up: 100, then 130 two hours on, 10 sell a day
Mv.Note(7778, 100, 500, t - 7200) Mv.Note(7778, 130, 470, t)
mv = Mv.Of(7778, 10)
check(mv.flag == "pile" and mv.rise == 30, "piling up: 30 more, 13 days' sales waiting (got " .. tostring(mv.flag) .. ")")
check(mv.price == "down" and mv.priceWas == 500, "the lowest is down from 500")
-- a few more, not piling: still fewer than 3 days' sales
mv = Mv.Of(7778, 100)
check(mv.flag == nil, "130 up with 100 a day: no flag")
-- one look: no flags, the turn from it
mv = Mv.Of(7779)
check(mv == nil, "never looked at: nothing")
-- old looks go
Mv.Note(7780, 5, 100, t - 4 * 86400)
Marketwright.Supply.Prune(SERVER)
check(Marketwright.Supply.Of(7780) == nil and CraftwrightDB.supply == nil, "a look 4 days old is dropped, kept by Marketwright")

-- the money list: each row's time, gold an hour, the wait, the turn. The pants' looks before: piling up
PRICES[4343] = { 4000, 6, 4100 }
Mv.Note(4343, 2, 4300, SERVER - 20000)
CraftwrightDB.times.buy = { 5, 5, 5 }
CraftwrightDB.times.list = { 4, 4, 4 }
local rows = CW.Profit.Find("me")
local bolt
for _, r in ipairs(rows) do if r.item == 2996 then bolt = r end end
check(bolt, "bolts make money")
if bolt then
  local h = bolt.handsParts
  -- 40 sell a day: 40 crafts at 2.5s = 100s, a purchase of linen 5s, one listing (they stack) 4s, the trip 30s
  check(h.crafts == 40 and h.craft == 100 and h.buy == 5 and h.list == 4 and h.trip == 30, "the parts: 100 + 5 + 4 + 30 (got "
    .. tostring(h.craft) .. " " .. tostring(h.buy) .. " " .. tostring(h.list) .. " " .. tostring(h.trip) .. ")")
  check(bolt.hands == 139 and not bolt.handsAbout and not bolt.handsLeft, "139 seconds, all yours")
  check(math.abs(bolt.gph - bolt.day / (139 / 3600)) < 1e-6, "gold an hour: a day over 139 seconds")
  check(bolt.wait and math.abs(bolt.wait - bolt.waitUnits / bolt.slice) < 1e-9 and bolt.waitUnits >= 40, "the wait: what you'd list over your day's share")
  check(bolt.turn and math.abs(bolt.turn - 40 / bolt.move.avg) < 1e-9, "the turn: sales over listed on average")
  check(bolt.net and math.abs(bolt.net - bolt.dayCost / bolt.slice) < 1e-9, "cost each: SPEND over the day's crafts")
end
-- the listing not timed yet: left out, and said so
CraftwrightDB.times.list = {}
rows = CW.Profit.Find("me")
for _, r in ipairs(rows) do if r.item == 2996 then bolt = r end end
check(bolt.hands == 135 and bolt.handsAbout and bolt.handsLeft and bolt.handsLeft[1] == "listing", "listing not timed: 135, about, says so")

-- on screen: the columns, the total's time, the flag, nothing cut or spilling over
CraftwrightDB.times.list = { 4, 4, 4 }
CW.UI.ShowMoney()
local function visible(item) for _, f in ipairs(ALLFRAMES) do if rawget(f, "row") and f:IsVisible() and f.row.item == item then return f end end end
local rb, rp = visible(2996), visible(4343)
check(rb and rp, "both rows on screen")
if rb then
  check(rb.each.text:find("%(%d+%%%)$"), "PROFIT carries the margin (got " .. tostring(rb.each.text) .. ")")
  check(rb.gph.text ~= "?" and rb.turn.text ~= "?", "gold an hour and the turn shown")
  check(rb.time.text == "2m", "TIME: 40 crafts at 2.5s, 100 seconds (got " .. tostring(rb.time.text) .. ")")
  check(not rawget(rb, "wait"), "WAIT is gone")
  check(rb.spend.text ~= "?", "cost each shown")
  check(not rb.flag:IsShown(), "bolts: no flag")
end
if rp then
  local m = rp.row.move
  if not (m and m.flag) then print("  pants move: " .. tostring(m and m.looks) .. " " .. tostring(m and m.rise) .. " " .. tostring(m and m.riseSpan) .. " perDay " .. tostring(rp.row.perDay) .. " listed " .. tostring(m and m.listed)) end
  check(rp.row.move and rp.row.move.flag == "pile" and rp.flag:IsShown(), "the pants: piling up, marked (got "
    .. tostring(m and m.flag) .. ", shown " .. tostring(rp.flag:IsShown()) .. ", rise " .. tostring(m and m.rise) .. ", looks " .. tostring(m and m.looks) .. ")")
  check(rp.gph.text == "?", "the pants: no cast time, no gold an hour")
  check(rp.time.text == "?", "the pants: no cast time, no time")
end
local heads = {}
for _, f in ipairs(ALLFRAMES) do if rawget(f, "key") and rawget(f, "t") and f:IsVisible() then heads[f.key] = f.t.text end end
check(heads.turn == "TURN" and heads.time == "TIME" and not heads.wait and heads.gph == "G/HR" and heads.spend == "COST" and heads.each == "PROFIT",
  "the headings")
check(not heads.have and not heads.up and not heads.margin, "HAVE, UP and MARGIN are gone")
local seen = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text then seen[#seen + 1] = fs.text end end
local total
for _, x in ipairs(seen) do if x:find("^All %d+, a day") then total = x end end
check(total and total:find("of your time$"), "the total says your time (got " .. tostring(total) .. ")")
for _, fs in ipairs(FONTSTRINGS) do
  if fs:IsVisible() and fs.text and fs.text ~= "" and fs.boxW then
    local wd = fs:GetUnboundedStringWidth()
    if wd > fs.boxW + 0.5 then fails = fails + 1 print(("OVERFLOW %q width %.0f > box %d"):format(fs.text, wd, fs.boxW)) end
    if fs.text:find("%.%.%.$") then fails = fails + 1 print("FAIL: cut: " .. fs.text) end
  end
end
-- the widest the cells get: still in their boxes
local probe = rb or rp
if probe then
  for key, text in pairs({ each = CW.UI.ProfitText(-12340000, 99.99), spend = CW.UI.ShortMoney(9990000), gph = CW.UI.ShortMoney(9990000),
                           turn = CW.UI.TurnText(0.355), time = CW.Time.Short(9 * 3600 + 59 * 60), sells = "15.4k" }) do
    local fs = probe[key]
    CW.UI.Fit(fs, text)
    check(fs:GetUnboundedStringWidth() <= fs.boxW + 0.5 and fs.text == text, key .. ": " .. text .. " fits")
  end
end
-- a sort saved by the version before: UP is the turn now, HAVE a day, WAIT the time
CraftwrightDB.moneySort, CraftwrightDB.moneyThen = "up", "have"
CW.UI.RenderMoney()
check(CraftwrightDB.moneySort == "turn" and CraftwrightDB.moneyThen == "day", "old sorts carried over (got "
  .. tostring(CraftwrightDB.moneySort) .. ", " .. tostring(CraftwrightDB.moneyThen) .. ")")
CraftwrightDB.moneySort, CraftwrightDB.moneyThen = "wait", nil
CW.UI.RenderMoney()
check(CraftwrightDB.moneySort == "time", "the wait's sort is the time's now")
local order0 = CW.UI.MoneyOnScreen()
check(order0[1] and order0[1].item == 2996, "by time, least first, unknown last")
-- sorted by gold an hour, the pants (unknown) last
local gh
for _, f in ipairs(ALLFRAMES) do if rawget(f, "key") == "gph" and rawget(f, "t") then gh = f end end
gh:Click()
local order = CW.UI.MoneyOnScreen()
check(CraftwrightDB.moneySort == "gph" and order[1] and order[1].item == 2996, "by gold an hour, most first, unknown last")

-- the route: its time on the main window's total
CW.SetProfession("Tailoring")
Advance(2)
local p = S.plan
if p and p.steps and #p.steps > 0 then
  local tt = Tm.PlanCached(p)
  check(tt and tt.total > 0, "the route has a time")
  local line
  for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text:find("^Total to spend") or (fs.text or ""):find("^You make") then line = fs.text end end
  check(line and line:find("min") or line and line:find("sec"), "the total line has the time (got " .. tostring(line) .. ")")
end

-- the setting: off by default; set, saved
check(CraftwrightDB.timeRate == nil, "my time is worth: off by default")

print(fails == 0 and "TIME OK" or ("TIME FAILS " .. fails))
