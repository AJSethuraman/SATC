-- Crafts that make money: every recipe you, your other characters or guildmates know, what one brings in on the
-- auction house less what its materials cost, how many sell a day, and so what a day's sales of it are worth.
-- Who can make what comes from Marketwright (Marketwright.Crafters): it reads your characters' recipes and shares
-- them with guildmates who have Marketwright, with or without Craftwright.
local _, CW = ...
local S = CW.S
local P = {}
CW.Profit = P

local function MW() return rawget(_G, "Marketwright") end
local function Short(name) return (name or ""):gsub("%-.*$", "") end

---------------------------------------------------------------------------------------------------------------------
-- Who can make what

-- Your characters on this realm and side: { name, me, mine, profs = { [skill] = rank }, known = { [spell] = true } }.
-- What Craftwright saw this character learn counts too.
function P.Mine()
  local mw = MW()
  local out = {}
  if mw and mw.Crafters then
    local ok, list = pcall(mw.Crafters.Mine)
    out = ok and list or {}
  end
  local learned = CW.DB().learned and CW.DB().learned[CW.Char()]
  if learned and next(learned) then
    for _, c in ipairs(out) do
      if c.me then
        local all = {}
        for k, v in pairs(c.known) do all[k] = v end
        for k in pairs(learned) do all[k] = true end
        c.known = all
      end
    end
  end
  return out
end

-- Guildmates' characters, as their Marketwright last sent them.
function P.Guild()
  local mw = MW()
  if not (mw and mw.Crafters) then return {} end
  local ok, list = pcall(mw.Crafters.Guild)
  return ok and list or {}
end

-- Everyone in scope: "me" (this character), "mine" (your characters), "guild" (yours and guildmates').
-- The ranks of a profession: the cap each allows, the character level and skill it's trained at.
P.TIERS = { { cap = 75, name = "Apprentice", level = 5, skill = 1 }, { cap = 150, name = "Journeyman", level = 10, skill = 50 },
            { cap = 225, name = "Expert", level = 20, skill = 125 }, { cap = 300, name = "Artisan", level = 35, skill = 200 },
            { cap = 375, name = "Master", level = 50, skill = 300 } }

-- Your characters' levels and skill caps, as each was when last played (this one's as it is now):
-- { [name] = { level, max = { [skill] = cap } } }
function P.Levels()
  local ok, out = pcall(CW.Book.Characters)
  return ok and out or {}
end

-- Why a character can't learn a recipe now, or nil when it can: { skill = needed, have = their skill, rank = the rank
-- to train first (with its level), level = theirs }.
function P.Blocked(c, skill, at, lv)
  local rank = c.profs and c.profs[skill] or 0
  if at <= rank then return nil end
  local e = lv and lv[c.name] or {}
  local cap = e.max and e.max[skill]
  if not cap then
    -- not read: at least the rank their skill is in
    for _, t in ipairs(P.TIERS) do if t.cap >= rank then cap = t.cap break end end
  end
  local out = { skill = at, have = rank, level = e.level, who = (not c.me) and c.name or nil }
  if not (cap and cap >= at) then
    for _, t in ipairs(P.TIERS) do
      if t.cap >= at and not (cap and t.cap <= cap) then out.rank = t break end
    end
  end
  return out
end

-- What a blocked row says: "Needs skill 175 (you're at 150)", "Needs Expert (level 20) and skill 175", or a seller.
function P.BlockedText(b)
  if not b then return nil end
  if b.source then return "Nobody you know of sells it: a drop or a quest" end
  -- another character's or a guildmate's: said by name ("Based Gaymer's at 150")
  local they = b.who and ((b.who:gsub("%-.*$", "")) .. "'s") or "you're"
  if b.rank then
    local lvl = b.rank.level
    local low = b.level and b.level < lvl
    return "Needs " .. b.rank.name .. " (level " .. lvl .. (low and (", " .. they .. " " .. b.level) or "") .. ") and skill " .. b.skill
  end
  return "Needs skill " .. b.skill .. " (" .. they .. " at " .. b.have .. ")"
end

function P.Crafters(scope)
  local out = {}
  for _, c in ipairs(P.Mine()) do
    if scope ~= "me" or c.me then out[#out + 1] = c end
  end
  if scope == "guild" then
    for _, c in ipairs(P.Guild()) do out[#out + 1] = c end
  end
  return out
end

-- Item tooltips: what one costs to craft, under Marketwright's lines (Marketwright.OnTip). The owner, 6 Dec 2026:
-- "would be super cool if the tooltip on this would tell you how much it is to craft too ... just in the AH or
-- inspecting it or something". Materials at what buying them costs (P.BuyPrice, as the crafts list prices them), the
-- cheapest recipe for it, each made; against the lowest listing less the house's 5%, as the crafts list counts profit.
-- known (optional): { [spell] = true }, then only those recipes (the writ list's: the ones someone you know has).
function P.CraftCost(id, known)
  local book = CW.Book and CW.Book.Known
  if not (book and book.Makers and book.Recipe) then return nil, false end
  local spells = book.Makers(id)
  local best
  for _, spell in ipairs(spells) do
    local r = (not known or known[spell]) and book.Recipe(spell)
    local cost = r and r.reagents and #r.reagents > 0 and 0 or nil
    for i = 1, cost and #r.reagents or 0, 2 do
      local each = P.BuyPrice(r.reagents[i])
      if not each then cost = nil break end
      cost = cost + each * r.reagents[i + 1]
    end
    if cost then
      cost = cost / (r.makes or 1)
      if not best or cost < best then best = cost end
    end
  end
  return best, #spells > 0
end

-- Under Marketwright's tooltip: what a vendor sells it for (in yellow when the auction house's lowest is higher: buy
-- it from the vendor), and what crafting it costs.
function P.TipRows(id)
  local mw = MW()
  local M = mw.Money
  local rows = {}
  local v = CW.Vendor(id)
  if v then
    local ok, low, listed = pcall(mw.Item, id)
    local higher = ok and low and (listed or 0) > 0 and low > v
    rows[#rows + 1] = { "Vendor", M(v) .. (higher and ", under the auction house" or ""), higher and "warn" or nil }
  end
  -- what it costs to make and what that leaves: with Shift held, beside what it's made from. The owner, 10 Dec 2026:
  -- "the craft part of the tooltip that shows profit and mat costs should be on that shift key as well"
  if not (IsShiftKeyDown and IsShiftKeyDown()) then return rows[1] and rows or nil end
  local each, made = P.CraftCost(id)
  if not made then return rows[1] and rows or nil end
  -- the profit alone: what it's made from and the materials' total are Marketwright's rows under it (MW.CraftOf). The
  -- owner, 10 Dec 2026, on the cost showing twice: "profit only". None when it can't be worked out.
  if not each then return rows[1] and rows or nil end
  local ok, low, listed = pcall(mw.Item, id)
  if not (ok and low and (listed or 0) > 0) then return rows[1] and rows or nil end
  local gain = math.floor(low * 0.95 - each + 0.5)
  if gain >= 0 then rows[#rows + 1] = { "Craft", "+" .. M(gain) .. " each", "good" }
  else rows[#rows + 1] = { "Craft", M(-gain) .. " short each", "warn" } end
  return rows
end

-- Buying for a guildmate: a craft of theirs, how many crafts, and the materials go on the auction house's shopping list
-- under "For <name>" (CW.BuildAHList), to buy and mail them. The owner, 6 Dec 2026: "i want to plan a list i'll just
-- buy and give it to my friend". Everything is bought (what you hold isn't counted here; the list takes off what you
-- already have), and a material cheaper to make than buy is bought as what it's made from, for them to make.
-- Saved: CraftwrightDB.orders[name][spell] = { crafts, item, buys = { [id] = n } }.
-- What was bought for each, so mailing it away doesn't put it back on the list (the owner, 11 Dec 2026):
-- CraftwrightDB.ordersBought[name][id] = n, kept apart from orders so an older copy reads those as it always did.
function P.DayCrafts(row)
  return math.max(1, math.ceil((row.slice or row.perDay or 1) / math.max(1, row.makes or 1)))
end

-- A price far over its usual: likely to fall back, so a test batch first, not a day's. The owner, 6 Dec 2026, on
-- Gyro-Shot at 49c that had sat at 9 to 10c the day before: "this is the kind of info that would be useful to be able
-- to have the tooltip tell you with deterministic rules". The usual is Marketwright's (History: a 14-day average,
-- a step a day), and only from 3 days or more.
-- nil, or { usual, days, times (the lowest over the usual), atUsual (profit each if it falls back to the usual, less
--           the deposits lost, as P.Hold counts it),
--           test (crafts for P.TEST_HOURS of your share of sales), testUnits (the same, in items) }
P.SPIKE, P.SPIKE_DAYS, P.TEST_HOURS = 2, 3, 3
-- Also when its floor was just bought out and the price is still up (Marketwright's History.Reset): then the usual is
-- what the cheap ones were at, and bought = that buyout, whatever the history says.
function P.Spike(row)
  local mw = MW()
  if not (row and row.item and row.low and mw and mw.History and mw.History.Get) then return nil end
  local okB, bought = pcall(function() return mw.History.Reset and mw.History.Reset(row.item) end)
  bought = okB and bought or nil
  local ok, usual, _, _, days = pcall(mw.History.Get, row.item)
  if not (ok and usual and usual > 0 and (days or 0) >= P.SPIKE_DAYS and row.low >= usual * P.SPIKE) then
    if not bought then return nil end
    usual, days = bought.from, nil
  end
  local s = { usual = usual, days = days, times = row.low / usual, atUsual = usual * 0.95 - (row.cost or 0) - (row.depositLoss or 0), bought = bought }
  local per, makes = row.slice or row.perDay, math.max(1, row.makes or 1)
  if per and per > 0 then
    s.testUnits = math.max(1, math.ceil(per * P.TEST_HOURS / 24))
    s.test = math.max(1, math.ceil(s.testUnits / makes))
  end
  return s
end

-- How many times its usual, in words: "4.5", "3" (to a tenth under 10, whole above).
function P.SpikeTimes(s)
  local tenths = s.times < 10 and math.floor(s.times * 10 + 0.5) or math.floor(s.times + 0.5) * 10
  return tenths % 10 == 0 and string.format("%d", math.floor(tenths / 10)) or string.format("%.1f", tenths / 10)
end

-- The spike as words: "Lowest is 4.5 times its usual 11c".
function P.SpikeText(s)
  return "Lowest is " .. P.SpikeTimes(s) .. " times its usual " .. CW.Money(s.usual)
end

-- For the how-many box, short: "4.5 times its usual price: try 10".
function P.SpikeHint(s, n)
  return P.SpikeTimes(s) .. " times its usual price: try " .. n
end

-- Whether a craft's profit holds if its price falls back: the materials at what they cost now (buying them now fixes
-- that), the craft at the lower of its lowest now and its usual (Marketwright's 14-day average, once it has
-- P.SPIKE_DAYS of prices), less the house's 5% and the deposits lost. nil until it has the days. Returns {
--   usual, days, over (the lowest is over its usual), hold (each makes this at the lower price; under 0: loses),
--   holds (hold > 0), upside (each makes this much more while the price stays over its usual),
--   cheap = { { id, usual, each, under (0.2: 20% under) } } materials P.CHEAP or more under their own usual: only
--     ones bought on the auction house at a price seen lately (one the row makes is priced at what making it costs,
--     and an old price isn't one to buy at now) }.
P.CHEAP = 0.15
function P.Hold(row)
  local mw = MW()
  if not (row and row.item and row.low and row.sell and mw and mw.History and mw.History.Get) then return nil end
  local ok, usual, _, _, days = pcall(mw.History.Get, row.item)
  if not (ok and usual and usual > 0 and (days or 0) >= P.SPIKE_DAYS) then return nil end
  local over = row.low > usual
  local floor = math.min(row.low, usual) * 0.95
  local h = { usual = usual, days = days, over = over or nil }
  h.hold = floor - (row.cost or 0) - (row.depositLoss or 0)
  h.holds = h.hold > 0
  h.upside = over and (row.low - usual) * 0.95 or 0
  h.cheap = {}
  for _, m in ipairs(row.mats or {}) do
    if m.from == "ah" and m.each and not CW.Vendor(m.id) then
      local okM, mu, _, _, md = pcall(mw.History.Get, m.id)
      if okM and mu and mu > 0 and (md or 0) >= P.SPIKE_DAYS and m.each <= mu * (1 - P.CHEAP) then
        h.cheap[#h.cheap + 1] = { id = m.id, usual = mu, each = m.each, under = 1 - m.each / mu }
      end
    end
  end
  return h
end

function P.Order(row, crafts)
  local who = row and row.who and row.who[1]
  if not (who and who.name and row.spell and crafts and crafts > 0) then return nil end
  local DB = CW.DB()
  DB.orders = DB.orders or {}
  local o = DB.orders[who.name] or {}
  DB.orders[who.name] = o
  local total = (o[row.spell] and o[row.spell].crafts or 0) + crafts
  local b = P.Batch(row, total, { scope = "none" })
  o[row.spell] = { crafts = total, item = row.item, buys = b.buys }
  if CW.RebuildAHList and S.ctx and S.ctx.ah then CW.RebuildAHList() end
  return o[row.spell]
end

-- What's still to buy for each guildmate: { { name, crafts = { { item, crafts } }, buys = { [id] = n },
-- bought = { [id] = n } } }, by name. buys is what's left after what was bought for it (bought).
function P.Orders()
  local out = {}
  local DB = CW.DB()
  for name, o in pairs(DB.orders or {}) do
    local e = { name = name, crafts = {}, buys = {}, bought = {} }
    for spell, x in pairs(o) do
      e.crafts[#e.crafts + 1] = { item = x.item, crafts = x.crafts, spell = spell }
      for id, n in pairs(x.buys or {}) do e.buys[id] = (e.buys[id] or 0) + n end
    end
    local got = type(DB.ordersBought) == "table" and DB.ordersBought[name] or {}
    for id, n in pairs(e.buys) do
      local b = math.min(n, tonumber(got[id]) or 0)
      if b > 0 then e.bought[id] = b end
      e.buys[id] = n - b > 0 and n - b or nil
    end
    table.sort(e.crafts, function(a, c) return a.spell < c.spell end)
    if #e.crafts > 0 then out[#out + 1] = e end
  end
  table.sort(out, function(a, c) return a.name < c.name end)
  return out
end

-- Bought for a guildmate's order (a "For <name>" row): n of a material.
function P.OrderBought(name, id, n)
  if not (name and id and n and n > 0) then return end
  local DB = CW.DB()
  DB.ordersBought = DB.ordersBought or {}
  local b = DB.ordersBought[name] or {}
  DB.ordersBought[name] = b
  b[id] = (b[id] or 0) + n
end

function P.OrderClear(name)
  local DB = CW.DB()
  if not DB.orders then return 0 end
  local n = 0
  local function match(who) return not name or who:lower() == name:lower() or Short(who):lower() == name:lower() end
  for who in pairs(DB.orders) do
    if match(who) then DB.orders[who] = nil n = n + 1 end
  end
  for who in pairs(DB.ordersBought or {}) do
    if match(who) then DB.ordersBought[who] = nil end
  end
  if CW.RebuildAHList and S.ctx and S.ctx.ah then CW.RebuildAHList() end
  return n
end

-- The buys as words: "72 Mithril Bar, 144 Solid Stone".
function P.BuysText(buys)
  local list = {}
  for id, n in pairs(buys or {}) do list[#list + 1] = { id = id, n = n } end
  table.sort(list, function(a, c) return a.id < c.id end)
  for i, x in ipairs(list) do list[i] = x.n .. " " .. (CW.ItemName(x.id) or ("item " .. x.id)) end
  return table.concat(list, ", ")
end

function P.Init()
  local mw = MW()
  if mw and mw.OnTip and not P.tipOn then P.tipOn = true mw.OnTip(P.TipRows) end
end

-- A craft finished: Marketwright keeps what its materials cost then (at what buying them would cost: a vendor's
-- price, else the auction house's), so your sales of it show a profit. Nothing when a material has no price.
function P.MadeCost(spell)
  local r = CW.K and CW.K.Known.Recipe(spell)
  if not (r and r.item and r.reagents) then return nil end
  local cost = 0
  for i = 1, #r.reagents, 2 do
    local each = P.BuyPrice(r.reagents[i])
    if not each then return nil end
    cost = cost + each * r.reagents[i + 1]
  end
  return r.item, r.makes or 1, cost / (r.makes or 1)
end
local made = CreateFrame("Frame")
made:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
made:SetScript("OnEvent", function(_, _, unit, _, spell)
  local DB = CW.DB()
  if unit ~= "player" or not DB or DB.off or not CW.ready then return end
  local mw = MW()
  if not (mw and mw.Inventory and mw.Inventory.NoteMade) then return end
  local ok, item, n, each = pcall(P.MadeCost, spell)
  if ok and item and each then pcall(mw.Inventory.NoteMade, item, n, each) end
end)

---------------------------------------------------------------------------------------------------------------------
-- What a craft makes

-- What one of a material costs to buy: the auction house's typical price (the middle of the cheapest listings, what
-- buying a few dozen costs), or a vendor's where one keeps it and that's no more; else its lowest, else Hammerprice's
-- average. Returns price, where from ("vendor", "ah", "old"). Nightcrawlers sell for 36c on the auction house and 1s at
-- a vendor, Mild Spices for 19c and 2c. "old": Hammerprice's average, or an auction house price last seen too long ago
-- to count as today's (CW.LiveUnit's "old", the 3 hours CW.Market holds a craft's own price to): still the price
-- used, so the row keeps a cost, but not called the auction house's.
function P.BuyPrice(id)
  local v = CW.Vendor(id)
  local mw = MW()
  if mw and mw.Item then
    local ok, low, listed, typical, at = pcall(mw.Item, id)
    local ah = ok and low and (listed or 0) > 0 and (typical or low) or nil
    if ah and not (v and v <= ah) then
      -- old and under a vendor's: the vendor's (the owner, 11 Dec 2026), which can always be paid
      if at and select(2, CW.LiveUnit(id)) == "old" then
        if v then return v, "vendor" end
        return ah, "old"
      end
      return ah, "ah"
    end
  end
  if v then return v, "vendor" end
  local u = CW.LiveUnit(id)
  if u then return u, "ah" end
  local avg = CW.Usual(id) or CW.K.Plan.Value(id)
  if avg then return avg, "old" end
  return nil
end

-- What one of a material you hold is worth to you: what selling it back brings (the lowest listing less the house's
-- 5%, or what a vendor pays if that's more); one a vendor sells, what buying it again costs.
function P.Worth(id)
  local v = CW.Vendor(id)
  if v then return v end
  local vendor = CW.SellPrice(id) or 0
  local mw = MW()
  if mw and mw.Item then
    local ok, low, listed = pcall(mw.Item, id)
    if ok and low and (listed or 0) > 0 then return math.max(vendor, low * 0.95) end
  end
  local u = CW.LiveUnit(id)
  if u then return math.max(vendor, u * 0.95) end
  return vendor > 0 and vendor or nil
end

-- Recipes on a cooldown (transmutes, Mooncloth): once a day or so each.
local function Cooldowns()
  local out = {}
  for _, c in pairs(CW.Book.Cooldowns) do
    -- a day or so (transmutes, Mooncloth); a few minutes or hours isn't a daily limit
    for sp, secs in pairs(c.spells or {}) do
      if secs == true or type(secs) ~= "number" or secs >= 20 * 3600 then out[sp] = true end
    end
  end
  return out
end

-- One recipe's figures: nil when it makes nothing, or has no auction house price. makers: { [item] = spell } for
-- materials someone in scope can make: made, when that's cheaper than buying them.
function P.Figures(spell, makers)
  local K = CW.K
  local r = K.Known.Recipe(spell)
  if not (r and r.item) then return nil end
  local m = CW.Market(r.item)
  if not (m and m.lowest) then return nil end
  local makes = r.makes or 1
  local sell = m.lowest * 0.95
  local vendor = CW.SellPrice(r.item) or 0
  local mats, cost, unpriced = {}, 0, false
  local worth = 0   -- the materials, held: what selling them back would bring
  for i = 1, #(r.reagents or {}), 2 do
    local id, n = r.reagents[i], r.reagents[i + 1]
    local each, from = P.BuyPrice(id)
    local ms = makers and makers[id]
    local mr = ms and ms ~= spell and K.Known.Recipe(ms)
    if mr then
      local c = 0
      for j = 1, #(mr.reagents or {}), 2 do
        local e = P.BuyPrice(mr.reagents[j])
        if not e then c = nil break end
        c = c + e * mr.reagents[j + 1]
      end
      c = c and c / (mr.makes or 1)
      if c and (not each or c < each) then each, from = c, "make" end
    end
    mats[#mats + 1] = { id = id, n = n, each = each, from = from, spell = from == "make" and ms or nil,
                        maker = mr and ms or nil, buy = from ~= "make" and each or P.BuyPrice(id) }
    if each then cost = cost + each * n else unpriced = true end
    local w = P.Worth(id) or each
    worth = worth and w and worth + w * n or nil
  end
  local perDay, demandFrom, hours = CW.Demand(r.item)
  local f = {
    spell = spell, item = r.item, skill = r.skill, makes = makes, low = m.lowest, listed = m.listed, lookAt = m.t, sell = sell, vendor = vendor,
    cost = cost / makes, mats = mats, unpriced = unpriced, perDay = perDay, hours = hours,
  }
  -- a material at an old price (P.BuyPrice's "old"): the cost may be out of date
  for _, x in ipairs(mats) do if x.from == "old" then f.stale = true end end
  -- SELLS from Marketwright's scans: whether it rests on thin evidence (Marketwright.SalesEvidence)
  local mwE = MW()
  if perDay and demandFrom == "scans" and mwE and mwE.SalesEvidence then
    local okE, ev = pcall(mwE.SalesEvidence, r.item)
    if okE then f.evidence = ev end
  end
  f.profit = sell - f.cost
  -- from materials you hold: what it brings over selling them back
  f.profitHeld = worth and (sell - worth / makes) or nil
  return f
end

---------------------------------------------------------------------------------------------------------------------
-- How long a row takes you, how long it takes to sell, and how its market is moving (CW.Time, CW.Move)

-- Adds to a row of the list:
--   net: what one costs you, after the materials you hold (what A DAY's SPEND pays for one)
--   hands: seconds of your time for your share of a day's sales: crafting (and the materials made on the way), a
--     purchase for each material bought at the auction house, the listing, and a trip to the auction house. Parts
--     not timed yet are left out (handsLeft says which); handsAbout: some of it isn't measured yet
--   gph: A DAY over those hours; wait: days until what you'd list sells, at your share of the sales
--   move: CW.Move.Of (draining, piling up, the price); turn: sales a day over what's listed on average
-- Listings to put `units` of an item up: one for any number of something that stacks (Marketwright posts them in one,
-- Marketwright/AH.lua Send), one each for things that don't.
function P.Listings(item, units)
  local stack = CW.StackSize and CW.StackSize(item) or 1
  return (stack or 1) > 1 and 1 or math.ceil(units - 1e-9)
end

function P.Timing(f)
  local Tm = CW.Time
  local per = f.slice
  if per and f.cooldown then per = math.min(per, #(f.who or {}) * (f.makes or 1)) end
  -- what one costs you: SPEND over the day's crafts, or the materials' price when that isn't known
  f.net = (per and per > 0 and f.dayCost) and f.dayCost / per or f.cost
  if CW.Move then CW.Move.Note(f.item, f.listed, f.low, f.lookAt) end   -- this look, kept for the next ones
  f.move = CW.Move and CW.Move.Of(f.item, f.perDay) or nil
  local avg = f.move and f.move.avg or f.listed
  f.turn = f.perDay and avg and avg > 0 and f.perDay / avg or nil
  if f.slice and f.slice > 0 then
    local mw = MW()
    local up = (not f.haveUnknown and mw and mw.AH and mw.AH.Listed and mw.AH.Listed(f.item)) or 0
    local want = f.cooldown and (f.makes or 1) or math.max(1, math.ceil(f.slice))
    f.waitUnits = math.max(want, up + (f.makeN or 0))
    f.wait = f.waitUnits / f.slice
  end
  if not (Tm and per and per > 0) then return end
  local makes = math.max(1, f.makes or 1)
  local crafts = math.max(1, math.ceil(per / makes - 1e-9))
  local t = { crafts = crafts }
  local left, about = {}, false
  local each, how = Tm.Craft(f.spell)
  t.craft = each and crafts * each or nil
  if how ~= "measured" then about = true end
  for _, m in ipairs(f.mats or {}) do
    local mr = m.from == "make" and m.spell and CW.K.Known.Recipe(m.spell)
    if mr and t.craft then
      local e2, h2 = Tm.Craft(m.spell)
      if e2 then t.craft = t.craft + math.ceil(m.n * crafts / math.max(1, mr.makes or 1) - 1e-9) * e2 else t.craft = nil end
      if h2 ~= "measured" then about = true end
    end
  end
  if not t.craft then f.hands, f.gph, f.handsParts, f.craftT = nil, nil, t, nil return end
  t.craftMeasured = not about
  f.craftT = t.craft   -- TIME: crafting a day's share
  -- a purchase for each material bought at the auction house (none when what you hold covers the day)
  local buys = 0
  if (f.dayCost or 0) > 0 then
    for _, m in ipairs(f.mats or {}) do if m.from ~= "vendor" and m.from ~= "make" then buys = buys + 1 end end
  end
  t.buys = buys
  local buyEach = Tm.Click("buy")
  if buys > 0 then
    if buyEach then t.buy = buys * buyEach else left[#left + 1] = "buying" end
  end
  t.lists = P.Listings(f.item, per)
  local listEach = Tm.Click("list")
  if listEach then t.list = t.lists * listEach else left[#left + 1] = "listing" end
  local trip = Tm.Trip("ah")
  if trip then t.trip = trip else left[#left + 1] = "the trip to the auction house" end
  f.hands = t.craft + (t.buy or 0) + (t.list or 0) + (t.trip or 0)
  f.handsParts, f.handsLeft = t, #left > 0 and left or nil
  f.handsAbout = (about or #left > 0) or nil
  f.gph = f.day and f.hands > 0 and f.day / (f.hands / 3600) or nil
end

---------------------------------------------------------------------------------------------------------------------
-- What you hold, and what making some costs you

-- How many of a craft to make: a day's sales (one, for a cooldown), less what you have and have up. What your
-- materials make comes first, up to that; buying for more only when buying pays, and then no more than a stack's
-- worth (P.BATCH) beyond what you hold: a whole market's day of something cheap is far more than you'll sell.
P.BATCH = 20
function P.MakeCount(row)
  local mw = MW()
  -- a guildmate's: what's in your bags and up from you isn't theirs
  local up = (not row.haveUnknown and mw and mw.AH and mw.AH.Listed and mw.AH.Listed(row.item)) or 0
  local want = row.cooldown and row.makes or math.max(1, math.ceil(row.slice or row.perDay or 1))
  local n = math.max(0, want - up - (row.haveUnknown and 0 or CW.Count(row.item)))
  local spike = P.Spike(row)
  if spike and spike.testUnits then n = math.min(n, spike.testUnits) end   -- far over its usual: a test batch
  local held = (row.have or 0) * (row.makes or 1)
  if (row.profit or 0) <= 0 then return math.min(n, held), up end
  return math.min(n, held + P.BATCH), up
end

-- What you hold of an item: bags, bank and mailbox; for "Your characters", your other characters' banks and mailboxes
-- too (as Marketwright last read them); for "Guild", the guild bank as well. held: a memo for one look at the list
-- ({ scope = ..., where = { [id] = { you, alts, guild } } }).
local function Holding(held, id)
  local n = held[id]
  if n == nil and held.scope == "none" then
    -- someone else's crafts (a guildmate's): what they hold isn't known, so every material is bought
    held[id] = 0
    held.where = held.where or {}
    held.where[id] = { 0, 0, 0 }
    return 0
  end
  if n == nil then
    local a, b, c = CW.Held(id)
    local you, alts, guild = a + b + c, 0, 0
    local mw = MW()
    local scope = held.scope or "me"
    if scope ~= "me" and mw and mw.Inventory and mw.Inventory.Characters then
      local me = mw.Me and mw.Me()
      local market = (mw.HomeKey or mw.MarketKey) and (mw.HomeKey or mw.MarketKey)()
      for name, r in pairs(mw.Inventory.Characters()) do
        -- your characters in this market only: one on the other side can't hand you anything
        local theirs = r.market or (r.crafting and r.crafting.market)
        if name ~= me and (not theirs or not market or theirs == market) then alts = alts + (r.bank and r.bank[id] or 0) + (r.mail and r.mail[id] or 0) end
      end
    end
    if scope == "guild" and mw and mw.Inventory and mw.Inventory.GuildBank then
      held.gbank = held.gbank or mw.Inventory.GuildBank()
      guild = held.gbank[id] or 0
    end
    n = you + alts + guild
    held[id] = n
    held.where = held.where or {}
    held.where[id] = { you, alts, guild }
  end
  return n
end
P.Holding = Holding

-- Making `crafts` of a row with what you hold: what you'd still pay, for what, and the materials you'd make yourself
-- (a material someone in scope makes: made from the raw materials you hold, or all of it when making is the cheaper
-- way). Returns { spend, buys = { [id] = n }, makes = { [id] = crafts }, missing = what's short that no vendor sells,
-- took = { [id] = n } what it uses of what you hold }.
function P.Batch(row, crafts, held, strict)
  local K = CW.K
  local pool = {}
  held = held or {}
  local out = { spend = 0, buys = {}, makes = {}, missing = 0, took = {} }
  local function have(id) if pool[id] == nil then pool[id] = Holding(held, id) end return pool[id] end
  local function take(id, n)
    local h = have(id)
    local t = math.min(h, n)
    pool[id] = h - t
    if t > 0 then out.took[id] = (out.took[id] or 0) + t end
    return n - t
  end
  local function buy(id, n, each)
    if n <= 0 then return end
    out.buys[id] = (out.buys[id] or 0) + n
    out.spend = out.spend + n * (each or 0)
    if strict or not CW.Vendor(id) then out.missing = out.missing + n end
  end
  for _, m in ipairs(row.mats) do
    local short = take(m.id, m.n * crafts)
    local mr = short > 0 and m.maker and K.Known.Recipe(m.maker)
    if mr then
      local makes = math.max(1, mr.makes or 1)
      local need = math.ceil(short / makes)
      local n = need
      if m.from ~= "make" then
        for j = 1, #mr.reagents, 2 do n = math.min(n, math.floor(have(mr.reagents[j]) / mr.reagents[j + 1])) end
      end
      if n > 0 then
        out.makes[m.id] = (out.makes[m.id] or 0) + n
        for j = 1, #mr.reagents, 2 do
          local rid, q = mr.reagents[j], mr.reagents[j + 1]
          buy(rid, take(rid, q * n), (P.BuyPrice(rid)))
        end
        short = math.max(0, short - n * makes)
      end
    end
    if short > 0 then buy(m.id, short, m.buy or m.each) end
  end
  return out
end

-- How many crafts what you hold makes, buying nothing but what a vendor sells (vials and the like), up to 999. A
-- recipe of nothing but vendor materials: what you hold of those.
function P.Have(row, held)
  local strict = true
  for _, m in ipairs(row.mats or {}) do if not CW.Vendor(m.id) then strict = false end end
  local function ok(k) return P.Batch(row, k, held, strict).missing == 0 end
  if not ok(1) then return 0 end
  local lo, hi = 1, 2
  while hi <= 999 and ok(hi) do lo, hi = hi, hi * 2 end
  if hi > 999 then if ok(999) then return 999 end hi = 999 end
  while hi - lo > 1 do
    local mid = math.floor((lo + hi) / 2)
    if ok(mid) then lo = mid else hi = mid end
  end
  return lo
end

-- Every craft in scope that makes money: { figures..., who = { crafters }, day } best first. A day's worth is what
-- a day's sales of it bring in (sales a day times profit each); for a cooldown, one craft a day for each who has it.
-- person (optional): one crafter's name in scope, only their recipes; a guildmate's are priced buying every material.
-- learn: instead, the recipes the crafters in scope could learn now (their skill is up to it) that none of them
-- knows (yours, your characters', and with the guild in scope a guildmate's, from the recipes their copy sent), each with how it's learned and what that costs (row.learn = { cost, src }, row.payback in days of sales).
function P.Find(scope, minPerDay, person, learn)
  minPerDay = minPerDay or 0.5
  local crafters = P.Crafters(scope)
  local guildmate = false
  if person then
    local only = {}
    for _, c in ipairs(crafters) do if c.name == person then only[#only + 1] = c end end
    if #only > 0 then
      crafters = only
      guildmate = not only[1].mine
    end
  end
  local who = {}
  for _, c in ipairs(crafters) do
    for spell in pairs(c.known) do
      local r = c.profs and CW.K.Known.Recipe(spell)
      if not c.profs or (r and c.profs[r.skill]) then
        who[spell] = who[spell] or {}
        table.insert(who[spell], c)
      end
    end
  end
  local cd = Cooldowns()
  local makers = {}
  for spell in pairs(who) do
    local r = CW.K.Known.Recipe(spell)
    if r and r.item and not cd[spell] then makers[r.item] = spell end
  end
  local learnable, blocked
  if learn then
    -- every recipe of their professions none of them knows (and nothing they know makes already): who can learn it
    -- now, or, when none can, the one nearest to it and what they need (skill, the next rank and its level)
    learnable, blocked = {}, {}
    local learners, near = {}, {}
    local lv = P.Levels()
    -- anyone in scope, a guildmate too: what they could learn is what Craftwright is for when one of the guild runs it
    -- (the owner, 8 Dec 2026: "I want to track to learn for them"). It was your characters only, so a guildmate
    -- picked showed nothing, and their Unsanctified Grenade, unreported and at +1g 30s each, looked known.
    for _, c in ipairs(crafters) do
      for skill in pairs(c.profs or {}) do
        local ok, list = pcall(CW.K.Known.Recipes, skill)
        for _, r in ipairs(ok and list or {}) do
          local sp = r.spell
          if sp and not who[sp] and not (r.item and makers[r.item]) and not cd[sp] then
            local b = P.Blocked(c, skill, CW.K.Level.LearnAt(sp) or r.yellow or 0, lv)
            if not b then
              learners[sp] = learners[sp] or {}
              table.insert(learners[sp], c)
            elseif not near[sp] or b.skill - b.have < near[sp][2].skill - near[sp][2].have then
              near[sp] = { c, b }
            end
          end
        end
      end
    end
    for sp, nb in pairs(near) do
      if not learners[sp] then learners[sp] = { nb[1] } blocked[sp] = nb[2] end
    end
    who = learners
  end
  local rows, byItem, others = {}, {}, {}
  local held = { scope = guildmate and "none" or scope }
  for spell, list in pairs(who) do
    local f = P.Figures(spell, makers)
    local ok = f and not f.unpriced and f.sell > f.vendor and (not f.perDay or f.perDay >= minPerDay)
    if ok and f.profit <= 0 then
      -- buying for it doesn't pay; making it from what you hold might
      ok = (f.profitHeld or 0) > 0 and P.Have(f, held) >= 1
    end
    if ok and learnable then
      -- how it's learned, worked out only for the ones that would make money: none, and it's one you can't get
      if learnable[spell] == nil then learnable[spell] = CW.LearnInfo(spell) or false end
      if not learnable[spell] and not blocked[spell] then blocked[spell] = { source = true } end
    end
    local same = f and byItem[f.item]
    -- (recipes to learn: each row is one recipe, so its learners all learn that one)
    if f and not ok and not same and not learnable then
      -- this recipe doesn't make the list; another for the same thing may: its makers can make that too
      others[f.item] = others[f.item] or {}
      for _, c in ipairs(list) do table.insert(others[f.item], c) end
    end
    if same and (not ok or same.profit >= f.profit) then
      -- another recipe for the same thing, no better: its makers can make it too
      if not learnable then for _, c in ipairs(list) do table.insert(same.who, c) end end
    elseif ok then
      if same then
        if not learnable then for _, c in ipairs(same.who) do table.insert(list, c) end end
        for i, r in ipairs(rows) do if r == same then table.remove(rows, i) break end end
      end
      byItem[f.item] = f
      f.who = list
      f.cooldown = cd[spell] or nil
      rows[#rows + 1] = f
    end
  end
  for _, f in ipairs(rows) do
    for _, c in ipairs(others[f.item] or {}) do table.insert(f.who, c) end
    if learnable then
      f.learn = learnable[f.spell] or { src = {} }
      f.learnCost = learnable[f.spell] and f.learn.cost or nil
      -- one you can't learn now: listed apart (grey), with what it would make if you had it
      f.blocked = blocked[f.spell]
      if f.blocked and not learnable[f.spell] and not f.blocked.source then f.blocked.noSource = true end
    end
  end
  for _, f in ipairs(rows) do
    -- one name once (two recipes for one thing), you first, then your characters, then guildmates
    local seen, list = {}, {}
    for _, c in ipairs(f.who) do if not seen[c.name] then seen[c.name] = true list[#list + 1] = c end end
    table.sort(list, function(a, b)
      if (a.me and 1 or 0) ~= (b.me and 1 or 0) then return a.me end
      if (a.mine and 1 or 0) ~= (b.mine and 1 or 0) then return a.mine end
      return a.name < b.name
    end)
    f.who = list
  end
  for _, f in ipairs(rows) do
    -- what you hold: how many it makes; the profit shown is from those (over selling the materials back) when you
    -- have any, else from buying them
    f.have = P.Have(f, held)
    f.haveUnknown = guildmate or nil
    local fromHeld = f.have >= 1 and f.profitHeld
    f.shown = fromHeld and math.max(fromHeld, f.profit) or f.profit
    f.margin = f.cost and f.cost > 0 and f.shown / f.cost or nil   -- profit each over what its materials cost
    f.fromHeld = fromHeld and fromHeld >= f.profit or nil
    -- your slice of its sales: about 1 in (others selling near the lowest + 1)
    f.share, f.near, f.shareSet, f.shareMine, f.shareMarket = CW.Share(f.item)
    f.slice = f.perDay and f.perDay * f.share or nil
    if f.perDay then
      local n = f.slice
      if f.cooldown then n = math.min(n, #f.who * f.makes) end
      if f.fromHeld then
        local mine = math.min(n, f.have * f.makes)
        f.day = f.shown * mine + math.max(0, f.profit) * (n - mine)
        -- what that day costs in materials: yours are already paid for, the rest bought (none when buying loses)
        f.dayCost = f.profit > 0 and (f.cost or 0) * (n - mine) or 0
      else
        f.day = f.profit * n
        f.dayCost = (f.cost or 0) * n
      end
    end
    f.days = f.perDay and f.perDay > 0 and f.listed / f.perDay or nil
    local n = P.MakeCount(f)
    f.makeN = n
    -- the deposit: given back when one sells, lost each time a listing runs out (24 hours) and goes up again. Making
    -- n at your pace of s a day, each waits about (n / s - 1) / 2 days past the first: that many deposits lost
    local mw = MW()
    local dep = mw and mw.AH and mw.AH.DepositEach and mw.AH.DepositEach(f.item)
    f.deposit = dep
    if dep and dep > 0 and f.slice and f.slice > 0 and n > 0 then
      f.relists = math.max(0, (n / f.slice - 1) / 2)
      f.depositLoss = dep * f.relists
      if f.depositLoss > 0 then
        f.profit = f.profit - f.depositLoss
        if f.profitHeld then f.profitHeld = f.profitHeld - f.depositLoss end
        f.shown = f.shown - f.depositLoss
        f.margin = f.cost and f.cost > 0 and f.shown / f.cost or nil
        if f.perDay then
          local per = f.slice
          if f.cooldown then per = math.min(per, #f.who * f.makes) end
          if f.fromHeld then
            local mine = math.min(per, f.have * f.makes)
            f.day = f.shown * mine + math.max(0, f.profit) * (per - mine)
          else
            f.day = f.profit * per
          end
        end
      end
    end
    P.Timing(f)
    -- learning it first: how many days of sales pay that back
    if f.learn and f.learn.cost then f.payback = (f.day and f.day > 0) and (f.learn.cost / f.day) or nil end
    f.batch = P.Batch(f, math.ceil(n / math.max(1, f.makes)), held)
    f.spend = f.batch.spend
    -- where what you hold is: you, your other characters, the guild bank
    local alts, guild = 0, 0
    for _, m in ipairs(f.mats) do
      local w = held.where and held.where[m.id]
      if w then alts, guild = alts + w[2], guild + w[3] end
    end
    f.fromAlts, f.fromGuild = alts > 0 or nil, guild > 0 or nil
  end
  table.sort(rows, function(a, b)
    local x, y = a.day or -1, b.day or -1
    if x ~= y then return x > y end
    return a.shown > b.shown
  end)
  return rows
end

---------------------------------------------------------------------------------------------------------------------
-- What you hold, turned into money (the money list's On hand)

-- The crafts to make from what you hold in scope (You: bags, bank and mailbox; Your characters: theirs too; Guild: the
-- guild bank as well), buying nothing but what a vendor sells, and what's left of their materials to sell as it is.
-- Only crafts that bring more than selling their materials would. Best return on the materials first (what crafting
-- adds over what they'd sell for), each no more than about P.ONHAND_DAYS of your share of its sales, less what you
-- have up and in your bags (a test batch when it's far over its usual price: P.Spike).
-- Returns {
--   crafts = { row copies with onN (crafts), onBrings (they sell for, after the 5%), onMats (what the materials used
--              would sell for), onSpend (vendor materials bought), onAdds (onBrings - onMats - onSpend), onT (crafting
--              time), onHands (crafting and listing), onGph },
--   rest = { { rest = true, item, n, each, worth } } what's left of those materials (none a vendor sells),
--   before (selling them all as they are), adds (crafting the list first adds this), after = before + adds }.
P.ONHAND_DAYS = 3
function P.OnHand(scope)
  local rows = P.Find(scope)
  local held = { scope = scope }
  local cands = {}
  for _, f in ipairs(rows) do
    if f.perDay and (f.profitHeld or 0) > 0 and (f.have or 0) >= 1 then cands[#cands + 1] = f end
  end
  -- the return on the materials: what crafting adds over what they'd sell for
  local function ret(f)
    local w = f.sell - f.profitHeld
    return w > 0 and f.profitHeld / w or math.huge
  end
  table.sort(cands, function(a, b)
    local x, y = ret(a), ret(b)
    if x ~= y then return x > y end
    return a.profitHeld > b.profitHeld
  end)
  -- every material they use, as you hold it before any is used
  local start, order = {}, {}
  local function note(id)
    if start[id] == nil then start[id] = Holding(held, id) order[#order + 1] = id end
  end
  for _, f in ipairs(cands) do
    for _, m in ipairs(f.mats) do
      note(m.id)
      local mr = m.maker and CW.K.Known.Recipe(m.maker)
      if mr then for j = 1, #(mr.reagents or {}), 2 do note(mr.reagents[j]) end end
    end
  end
  local plan = { crafts = {}, rest = {}, before = 0, adds = 0 }
  local mw = MW()
  local Tm = CW.Time
  for _, f in ipairs(cands) do
    local makes = math.max(1, f.makes or 1)
    local up = (mw and mw.AH and mw.AH.Listed and mw.AH.Listed(f.item)) or 0
    local units = math.ceil((f.slice or f.perDay) * P.ONHAND_DAYS - 1e-9) - up - CW.Count(f.item)
    local spike = P.Spike(f)
    if spike and spike.testUnits then units = math.min(units, spike.testUnits) end
    local k = units > 0 and math.ceil(units / makes) or 0
    if f.cooldown then k = math.min(k, P.ONHAND_DAYS * #(f.who or {})) end
    if k > 0 then k = math.min(k, P.Have(f, held)) end
    if k >= 1 then
      local b = P.Batch(f, k, held)
      local used = 0
      for id, n in pairs(b.took) do
        used = used + n * (P.Worth(id) or 0)
        held[id] = held[id] - n
      end
      local c = {}
      for key, v in pairs(f) do c[key] = v end
      c.onN, c.onBrings, c.onMats, c.onSpend = k, k * makes * f.sell, used, b.spend
      c.onAdds = c.onBrings - used - b.spend
      -- crafting them (and the materials made on the way), then listing them
      local each = Tm and Tm.Craft(f.spell)
      local t = each and k * each or nil
      for id, n in pairs(b.makes) do
        local sp
        for _, m in ipairs(f.mats) do if m.id == id then sp = m.maker end end
        local e2 = t and sp and Tm.Craft(sp)
        t = e2 and t + n * e2 or nil
      end
      c.onT = t
      if t then
        local lists = P.Listings(f.item, k * makes)
        local listEach = Tm.Click("list")
        c.onHands = t + (listEach and lists * listEach or 0)
        c.onGph = c.onHands > 0 and c.onAdds / (c.onHands / 3600) or nil
      end
      plan.crafts[#plan.crafts + 1] = c
      plan.adds = plan.adds + c.onAdds
    end
  end
  for _, id in ipairs(order) do
    if not CW.Vendor(id) then
      local w = P.Worth(id) or 0
      plan.before = plan.before + start[id] * w
      if held[id] > 0 then plan.rest[#plan.rest + 1] = { rest = true, item = id, n = held[id], each = w, worth = held[id] * w } end
    end
  end
  table.sort(plan.rest, function(a, b) return a.worth > b.worth end)
  plan.after = plan.before + plan.adds
  return plan
end
