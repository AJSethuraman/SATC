-- Resell: a stackable listed well under its usual price, bought to put back up nearer it. The owner, 8 Dec 2026: "we
-- want to be notified if, say, a commodity that has a typical price listed of 50s all of a sudden has 20s stacks and it
-- appears like a flip opportunity", and on what to show: "daily sales and such works, current volume at or below x price
-- and at or above x price, so we can see splits quickly. time to sell is less critical if it's selling quickly".
--
-- The listings decide; history only informs. The owner, 8 Dec 2026: "history is important but should not make
-- decisions for us, we want notifications of good deals not good deals that pass a hundred hurtles". Until then a
-- resell needed its lowest at 70% of usual, 5 days of usual price, 3 sales a day and supply not up on yesterday, and
-- with the Forge's 3 days at most, next to nothing got through.
--
-- How it goes, at the auction house with resell on (off until you turn it on):
--   1. what's checked: every stackable at each full scan, from every listing it read (R.ScanRows); between scans, an
--      item the sweep sees listed cheaper than the last lowest seen of it, by enough that relisting under that lowest
--      would make R.EACH (R.Dropped). A sweep sees only each item's lowest, not the prices behind it, and a full scan
--      comes once in 15 minutes, so each of those is searched next to see what's there now. The owner, 8 Dec 2026, on
--      picking what to search by 85% of what it's been: "i dont really get why it would not just sweep everything".
--   2. any search of a stackable (a resell's, the watch's, or yours): its listings are worked out (R.Plan): the cheap ones under the rest, the price to relist at (under the
--      next seller's), and what that makes after the auction house's cut. Each unit bought makes R.EACH on what it cost
--      or more, and the whole of it your least (1g unless set): it goes on the flips panel under Resell, with the flip
--      sound and a chat line (once an item in R.SAY_EVERY). Sales a day, days of history, hours watched and supply
--      against yesterday are in its tooltip, in yellow when they're thin.
--   3. Buy on the panel gets the game's price for it, and a click pays: never bought dearer than the search found, or
--      for more than relisting makes.
--   4. one on the panel is searched again every R.RECHECK while it's there, so what it shows is what's listed now, and
--      how many sellers are behind what's bought and behind the price it's relisted under (R.Sellers). Shift-click
--      one to ignore the item for a day (R.Ignore): off the panel, not searched, and looked at again when the day's up.
-- The owner, 8 Dec 2026: "the number of sellers would be helpful in the resell", "if a potential flip is ID'd by the
-- scan it should add those to the sweep or something to keep it updated which can provide the # of sellers so it can
-- provide if the wall is just a seller or two", and "maybe we can have an "ignore for a day" thing and it will recheck
-- a day later to see if it is relevant".
-- Vendor flips come first: a resell is what the Buy button does when no vendor flip is waiting.
local MW = Marketwright
local I = MW.I
local F = MW.Flips
local R = { S = { hot = {}, rank = {}, keep = {}, tried = {}, said = {}, rows = {}, low = {} } }
MW.Resell = R
local S = R.S

R.CUT = 0.05            -- the auction house's cut of a sale
R.EACH = 0.10           -- each unit bought makes this share of what it cost, relisted, after the cut
-- In yellow in the tooltip, never a reason to skip one:
R.SELLS = 3             -- sales a day under this
R.HRS = 6               -- hours of the Forge watching under this
R.USUAL_DAYS = 5        -- days behind the usual price under this
R.BURST = 2             -- hours of the week with any sales, this many or fewer: a burst, not steady selling
R.OVER_PAID = 0.10      -- a relist at most this share over the highest it really sold at in the last day
-- supply up on yesterday by more than the Index's move (10%)
-- What's listed, counted in bands of the usual price: at or under 70% (what's bought), then every 10% to 120%;
-- dearer than that isn't counted. Every 10%: the owner chose it over four wider bands, 8 Dec 2026, so the seller you
-- relist under gets a line of its own. The owner, 8 Dec 2026: "ranges should be defined by some math or something for
-- intervals, like some stuff will have way way above market value auctions that we dont reallyt care about".
R.BANDS = { 0.7, 0.8, 0.9, 1.0, 1.1, 1.2 }
R.WARN_SHARE = 50       -- %: a buy spending more of your gold than this says so
R.TRY_EVERY = 120       -- seconds before an item the sweep sent is searched for resell again
R.SAY_EVERY = 30 * 60   -- seconds between an item's chat lines
R.KEEP = 10 * 60        -- seconds a resell stays on the panel after its search
R.RECHECK = 120         -- seconds between searches of a resell on the panel, to keep it as it is now
R.SCAN_KEEP = 5 * 60    -- seconds a full scan's find waits to be searched (a sweep's: F.HOT_KEEP, 30)
R.IGNORE = 24 * 3600    -- seconds an ignored item stays off
R.FEW = 2               -- the price relisted under held by this many sellers or fewer: in yellow
R.NAMES = 4             -- the most sellers the game names at one price

-- Off until turned on; the least a resell must make, the most one buy spends.
F.DEFAULTS.resell = false
F.DEFAULTS.resellMin = 10000
F.DEFAULTS.resellMax = 500000
F.DEFAULTS.resellShare = 25   -- % of your gold one buy may spend; false: no limit. The owner, 8 Dec 2026: "always
                              -- capped is never correct - it needs to be adjustable with a potential warning"

function R.On()
  local d = F.DB()
  return d ~= nil and d.resell == true and MW.On() or false
end

local function AHOpen() return MW.S.ahOpen and true or false end
local function Money(c) return F.Money(c) end

---------------------------------------------------------------------------------------------------------------------
-- The figures

-- What an item has been selling for, held low: the lowest of its usual price (from any days) and the Forge's middle
-- price of its last two days; the usual price by itself (nil without one); and how many days that usual is from.
-- nil when neither is known.
function R.Reference(id)
  local H = MW.History
  local usual, days
  if H and H.Get then
    local u, _, _, d = H.Get(id)
    if u and u > 0 then usual, days = u, d or 0 end
  end
  local ref = usual
  local ds = MW.ForgeDays and MW.ForgeDays(id)
  if ds and ds[1] then
    local last = ds[#ds][1]
    for i = #ds, 1, -1 do
      local d = ds[i]
      if d[1] < last - 1 then break end
      if d[2] and d[2] > 0 and (not ref or d[2] < ref) then ref = d[2] end
    end
  end
  if not ref then return nil end
  return ref, usual, days
end

-- How many more are listed on the Forge's last day than the day before, in % (down: under 0); nil when it can't
-- tell.
function R.Supply(id)
  local ds = MW.ForgeDays and MW.ForgeDays(id)
  if not (ds and #ds >= 2) then return nil end
  local t, y = ds[#ds], ds[#ds - 1]
  if t[1] ~= y[1] + 1 or not (t[3] and y[3] and y[3] > 0) then return nil end
  return math.floor((t[3] - y[3]) * 100 / y[3] + 0.5)
end

-- Supply up on yesterday by more than the Index's move (10%): maybe a markdown that stays, shown in yellow.
function R.SupplyUp(move)
  return move ~= nil and move > (MW.Index and MW.Index.SUPPLY_MOVE or 10)
end

-- Whether one bought for `cost` and sold for `net` (after the cut) makes R.EACH on it. A hair of slack for the float:
-- 25s 90c x 1.1 is 2849.0000000000005 in floating point, and 28s 49c is exactly 10% over it.
function R.Makes(cost, net)
  return cost * (1 + R.EACH) <= net + 1e-6
end

-- The middle of what's listed, by units, others' only: what a plan is held to when nothing else is known of an item.
function R.Middle(ls)
  local units, n = {}, 0
  for _, l in ipairs(ls or {}) do
    local p, q = tonumber(l.price), tonumber(l.qty)
    if not l.own and p and p > 0 and q and q > 0 then units[#units + 1] = { p, q } n = n + q end
  end
  if n == 0 then return nil end
  table.sort(units, function(a, b) return a[1] < b[1] end)
  local half = 0
  for _, u in ipairs(units) do
    half = half + u[2]
    if half * 2 >= n then return u[1] end
  end
end

-- What a plan of these listings is held to: what it's been (R.Reference), else the middle of what's listed now.
function R.RefFor(id, ls)
  return (R.Reference(id)) or R.Middle(ls)
end

-- Of the Forge's hours this week (MW.ForgeHours), how many had any sales, and how many it watched closely
-- (MW.ForgeWatched: an hour with any seconds read as they went, the item's searches among them; else MW.ForgeCover:
-- an hour marked 2, scans close together; without either, all of them). An hour with only a long gap between scans
-- is not one it watched: the Forge puts none of that gap's sales in the hours (9 Dec 2026). nil without the hours. Sales a day from one hour's burst read as
-- steady: the Aquadynamic Fish Lens's 21 a day, 8 Dec 2026, were 10 sales in one hour of the week.
function R.SaleHours(id)
  if not MW.ForgeHours then return nil end
  local t0, counts = MW.ForgeHours(id)
  if not (t0 and counts) then return nil end
  local ct0, marks
  if MW.ForgeCover then ct0, marks = MW.ForgeCover() end
  local wt0, secs
  if MW.ForgeWatched then wt0, secs = MW.ForgeWatched(id) end
  local sold, watched = 0, 0
  for k, c in ipairs(counts) do
    local seen = true
    if secs and wt0 then
      seen = (secs[k + (t0 - wt0) / 3600] or 0) > 0
    elseif marks and ct0 then
      seen = marks[k + (t0 - ct0) / 3600] == 2
    end
    if seen then
      watched = watched + 1
      if c > 0 then sold = sold + 1 end
    end
  end
  return sold, watched
end

-- What's known of an item, for its tooltip: { usual, days, sold, hrs, supply, saleHours, watchedHours }. None of it
-- stops a resell. The usual is the price the plan works from (R.Reference's, held low by the last 2 days), nil with no
-- history behind it. Until 8 Dec 2026 it was the history's alone, a 14-day average that moves a seventh of the way a
-- day: Heavy Kodo Stew at 65s, 50s, 33s, 25s a day and 20s now read "Usual 54s 51c". The owner: "there is no way a
-- typical price on this can be 54s ... even if it was obviously it is not now".
-- paid: the highest price it really sold at in the last day (MW.ForgePaid), for you to weigh the relist against.
-- For a few hours on 9 Dec 2026 it capped the relist and stopped a plan without it. The owner: "it does not need to
-- be a flip for that day, the point of the sales data is to give this kind of info so a human can make a decision".
-- Since 10 Dec 2026 it caps the relist again, with room over it (R.OVER_PAID), and only when the Forge has it: 211
-- Explosive Sheep at 16s to relist at 22s 04c, when the most paid that day was 19s 99c. The owner: "most someone paid
-- today is maybe aggressive, but maybe within a small margin". See R.Opts.
function R.Known(id)
  local ref, usual, days = R.Reference(id)
  usual = usual and ref
  local sold, hrs
  if MW.ForgeSold then sold, hrs = MW.ForgeSold(id) end   -- both answers: "a and f()" keeps only the first
  local sh, wh = R.SaleHours(id)
  return { usual = usual, days = days, sold = sold, hrs = hrs, supply = R.Supply(id), saleHours = sh, watchedHours = wh,
           paid = MW.ForgePaid and MW.ForgePaid(id) or nil, paidAt = MW.ForgeAt and MW.ForgeAt() or nil }
end

-- Listed at `low` where the lowest was `was`: cheap enough that one bought and relisted a step under `was` would make
-- R.EACH after the cut. What sends an item the sweep sees to be searched, worked out like the plan, not from history.
function R.Dropped(low, was)
  if not (low and was and low > 0 and low < was) then return false end
  return R.Makes(low, math.floor((was - 1) * (1 - R.CUT)))
end

---------------------------------------------------------------------------------------------------------------------
-- The plan

-- Who's behind the listings priced lo to hi each (both in), yours left out: how many sellers are named, and whether
-- that's all of them. Not all when a price came without names (they come a moment after the listings, if at all),
-- with fewer names than the game says sell there, or with R.NAMES of them and no count from the game (it names no
-- more). nil with nothing listed there. Only ever a count: no name leaves here.
function R.Sellers(ls, lo, hi)
  local seen, n, all, rows = {}, 0, true, 0
  for _, l in ipairs(ls or {}) do
    local p, q = tonumber(l.price), tonumber(l.qty)
    if not l.own and p and q and q > 0 and p >= lo and p <= hi then
      rows = rows + 1
      local k = 0
      for name in tostring(l.owners or ""):gmatch("[^/]+") do
        k = k + 1
        if not seen[name] then seen[name] = true n = n + 1 end
      end
      local total = tonumber(l.sellers)
      if k == 0 or (total and total > k) or (not total and k >= R.NAMES) then all = false end
    end
  end
  if rows == 0 then return nil end
  return n, all
end

-- A count of sellers in words: "1 seller", "3 sellers", "2 or more sellers" when some weren't named, nil when none were.
function R.SellersText(n, all)
  if not n or n <= 0 then return nil end
  if not all then return n .. " or more sellers" end
  return n == 1 and "1 seller" or (n .. " sellers")
end

-- What's listed { price each, qty, own }, in bands of ref (R.BANDS): { { hi, qty } }, each band the units at or under
-- hi and over the band before. Your own listings aren't counted, nor anything over the last band.
function R.Bands(ls, ref)
  local bands = {}
  for i, share in ipairs(R.BANDS) do bands[i] = { hi = math.floor(ref * share), qty = 0 } end
  for _, l in ipairs(ls or {}) do
    local p, q = tonumber(l.price), tonumber(l.qty)
    if not l.own and p and p > 0 and q and q > 0 then
      for _, b in ipairs(bands) do
        if p <= b.hi then b.qty = b.qty + q break end
      end
    end
  end
  return bands
end

-- What to buy from a search's listings { price each, qty, own }, against what it's been, ref. o: { step (the smallest
-- price move, 1 or 100), budget (the most to spend), min (the least it must make), cut, vendor (what a vendor that
-- keeps it in stock charges: nothing is bought over it, nor relisted at it or over), paid (the highest it really sold
-- at in the last day: nothing is bought or relisted over it and R.OVER_PAID), most (the most units to buy: what sells
-- in a day. The cheap ones left at the last price bought from sell before yours, so with them it's no more than
-- that either: until 11 Dec 2026 it took 138 of 1,108 bananas and relisted them over the other 970) }. A vendor's
-- price is never a
-- price to relist under: it isn't a listing. Until 8 Dec 2026 it was, when nobody was listed over what's bought, and
-- showed 340 Gyrochronatom at 8s 55c to relist at 29s 99c, a copper under a vendor's 30s. The owner: "the price
-- isn't even an AH price, there is no reason to even consider 30s".
-- The owner, 8 Dec 2026: "why would we pull salt for instance from the AH when the vendor will almost always have the
-- best price".
-- The listings decide: bought cheapest first, relisted a step under the next seller, and every unit bought makes
-- R.EACH on what it cost or more after the cut. With nobody left to relist under up to R.BANDS' top (120% of ref;
-- dearer than that is parked, not a price), there's no plan: the price would be history's guess. Until 8 Dec 2026 it
-- relisted at ref then, and showed 96 Aquadynamic Fish Lens at 1s, one seller's 126 and nobody else's, to relist at
-- the Forge's 5s 90c from three days before; 10 sold all week, in one hour. The owner: "this does not seem truly
-- flippable". so it never buys up a seller just to relist a step over them. Of the ways to buy,
-- the one that makes most. No share of ref says what's cheap: the owner's ladder 20s, 21s, 22s, 23s, 35s, 41s... of a
-- 50s usual buys the 50 to 35s and relists at 40s 99c for +7g 37s, which a floor at 85% of ref threw out until 8 Dec
-- 2026. Your own listings are neither bought nor undercut.
-- Returns { n, cost, top (the dearest price paid), relist, net (each, after the cut), worth, profit, wall (the next
-- seller's price), wallQty (how many are listed at it), ahead (cheap ones the budget left, cheaper than yours),
-- ladder { price, qty }, ref, bands = { { hi, qty } a band of R.BANDS: listed at or under hi and over the band before },
-- sellers, sellersAll (R.Sellers of what's bought), wallSellers, wallAll (of the price relisted under) }, or nil and why
-- ("usual", "none", "slow" when the day's sales are what held it, or "small" with the plan).
function R.Plan(ls, ref, o)
  o = o or {}
  local cut, step = o.cut or R.CUT, math.max(1, o.step or 1)
  if not (ref and ref > 0) then return nil, "usual" end
  local by, levels = {}, {}
  for _, l in ipairs(ls or {}) do
    local p, q = tonumber(l.price), tonumber(l.qty)
    if not l.own and p and p > 0 and q and q > 0 then
      local lv = by[p]
      if not lv then lv = { price = p, qty = 0 } by[p] = lv levels[#levels + 1] = lv end
      lv.qty = lv.qty + q
    end
  end
  table.sort(levels, function(a, b) return a.price < b.price end)
  local budget = o.budget or math.huge
  local best, n, cost, ladder = nil, 0, 0, {}
  local top = ref * R.BANDS[#R.BANDS]
  local vendor = (o.vendor or 0) > 0 and o.vendor or nil
  if vendor and vendor < top then top = vendor end
  local paid = (o.paid or 0) > 0 and math.floor(o.paid * (1 + R.OVER_PAID)) or nil
  if paid and paid < top then top = paid end
  local most = o.most and math.max(0, math.floor(o.most)) or math.huge
  local slow = most <= 0 and levels[1] ~= nil and levels[1].price <= top   -- the day's sales held back a cheap one
  for k, lv in ipairs(levels) do
    if lv.price > top then break end   -- nothing dearer makes R.EACH, relisted at top or under: stop looking
    local take = math.min(lv.qty, most - n)
    if cost + take * lv.price > budget then take = math.floor((budget - cost) / lv.price) end
    if take <= 0 then break end
    n, cost = n + take, cost + take * lv.price
    ladder[#ladder + 1] = { price = lv.price, qty = take }
    local nextLv = levels[k + 1]
    local wall = nextLv and nextLv.price <= top and nextLv.price or nil
    local relist = wall and math.floor((wall - step) / step) * step or 0
    local net = math.floor(relist * (1 - cut))
    local profit = n * net - cost
    -- yours sell after the cheap ones left at this price: all of them within a day's sales, or it's no plan
    local held = n + lv.qty - take > most
    if held and wall and profit > 0 and R.Makes(lv.price, net) then slow = true end
    if not held and wall and profit > 0 and R.Makes(lv.price, net) and (not best or profit > best.profit) then
      local copy = {}
      for i, x in ipairs(ladder) do copy[i] = { price = x.price, qty = x.qty } end
      best = { n = n, cost = cost, top = lv.price, relist = relist, net = net, worth = n * net, profit = profit,
               wall = wall, wallQty = nextLv and nextLv.qty, ahead = lv.qty - take,
               ladder = copy }
    end
    if take < lv.qty then break end
  end
  if not best then return nil, slow and "slow" or "none" end
  best.ref = ref
  best.bands = R.Bands(levels, ref)
  best.sellers, best.sellersAll = R.Sellers(ls, 0, best.top)
  best.wallSellers, best.wallAll = R.Sellers(ls, best.wall, best.wall)
  if best.profit < (o.min or 0) then return nil, "small", best end
  return best
end

-- The least a resell must make, after the cut.
function R.Least()
  local d = F.DB() or {}
  return d.resellMin or F.DEFAULTS.resellMin
end

-- The share of your gold one buy may spend, in %: the setting, or the default; false when there's no limit.
function R.Share()
  local d = F.DB() or {}
  if d.resellShare == false then return false end
  local v = tonumber(d.resellShare)
  if not v or v <= 0 then return F.DEFAULTS.resellShare end
  return math.min(100, v)
end

-- Typed in settings: "25%", "25", "off" (or 100: no limit) -> the share; anything else -> nil.
function R.ParseShare(text)
  local t = (text or ""):lower():gsub("%s", "")
  if t == "off" or t == "none" then return false end
  local n = tonumber((t:gsub("%%$", "")))
  if not n or n <= 0 then return nil end
  n = math.floor(n + 0.5)
  if n >= 100 then return false end
  return n
end

-- The share in words, for settings: "25%", or "Off" with no limit.
function R.ShareText(v)
  if v == nil then v = R.Share() end
  return v and (v .. "%") or "Off"
end

-- Whether a share setting can put over R.WARN_SHARE of your gold into one buy.
function R.ShareRisky(v)
  if v == nil then v = R.Share() end
  return v == false or v > R.WARN_SHARE
end

-- What a buy of `pay` is of your gold, when it's over R.WARN_SHARE: " 64% of your gold." Else "".
function R.SpendNote(pay)
  local money = GetMoney and GetMoney() or 0
  if not (money > 0 and pay and pay * 100 > money * R.WARN_SHARE) then return "" end
  return " " .. math.floor(pay * 100 / money + 0.5) .. "% of your gold."
end

-- The plan's settings now: the price step, the most to spend (the share of your gold, and your own most), the least,
-- and from the Forge, when it has them: the most it really sold at in the last day, and how many sell in a day (once
-- it's watched R.HRS hours or more: fewer is too few to hold a buy to), less what you bought of it to resell in the
-- last day (R.Bought): until 11 Dec 2026 each buy was held to a day's sales on its own, and a day's sales could be
-- bought again as soon as the row left the panel. The
-- owner, 10 Dec 2026, of 211 Explosive Sheep to relist at 22s 04c (the most paid that day 19s 99c) and 1,108 Tel'Abim
-- Bananas (138 sell a day): "would clearly not be worth scalping, based on demand and sales today".
function R.Opts(id)
  local d = F.DB() or {}
  local step = 1
  if MW.AH and MW.AH.Step then
    local ok, st = pcall(MW.AH.Step, id, true)
    if ok and st then step = st end
  end
  local money = GetMoney and GetMoney() or 0
  local share = R.Share()
  local budget = share and math.floor(money * share / 100) or money
  if d.resellMax then budget = math.min(budget, d.resellMax) end
  local sold, hrs
  if MW.ForgeSold then sold, hrs = MW.ForgeSold(id) end
  if not (sold and (hrs or 0) >= R.HRS) then sold = nil end
  if sold then
    local since = I.Now() - 86400
    for _, b in ipairs(type(d.resellBought) == "table" and d.resellBought or {}) do
      if type(b) == "table" and b.id == id and (tonumber(b.t) or 0) > since then sold = sold - (tonumber(b.n) or 0) end
    end
    if sold < 0 then sold = 0 end
  end
  return { step = step, budget = budget, min = R.Least(), vendor = R.Vendor(id),
           paid = MW.ForgePaid and MW.ForgePaid(id) or nil, most = sold }
end

-- What a vendor that keeps it in stock charges for one: a merchant you opened (MW.Vendor), else as Craftwright knows
-- it (its CW.Vendor: the game's own price for a supply), or nil.
function R.Vendor(id)
  local mine = MW.Vendor and MW.Vendor.Price(id)   -- a merchant you opened, with no limit
  if mine then return mine end
  local cw = rawget(_G, "Craftwright")
  if not (type(cw) == "table" and cw.Vendor) then return nil end
  local ok, v = pcall(cw.Vendor, id)
  return ok and tonumber(v) and v > 0 and v or nil
end

---------------------------------------------------------------------------------------------------------------------
-- Finding them

-- An item ignored for a day (R.Ignore): when that ends (the clock's time), or nil when it isn't or the day's up.
function R.Ignored(id)
  local d = F.DB()
  local t = d and d.resellOff and d.resellOff[id]
  if not t or I.Now() >= t then return nil end
  return t
end

-- To be searched: the item, unless it's ignored, waiting already, was searched under R.TRY_EVERY ago, or is ready to
-- buy. rank: which of those sent together goes first (the most it'd make). keep: seconds it waits (F.HOT_KEEP).
local function Want(id, now, rank, keep)
  if R.Ignored(id) then return end
  if S.hot[id] or now - (S.tried[id] or -1e9) < R.TRY_EVERY then return end
  local row = R.Row(id)
  if row and F.FlipIsReady(row) then return end
  S.hot[id], S.rank[id], S.keep[id] = now, rank or 0, keep
end

-- The auction house's list (a sweep, or you browsing): a stackable listed cheaper than the last lowest seen of it, by
-- enough to be worth it (R.Dropped), goes to be searched. The first look at an item only notes its lowest.
function R.Looked(ids)
  if not (AHOpen() and R.On()) then return end
  local now = GetTime()
  for id, e in pairs(ids or {}) do
    if e.b and e.b > 0 and (e.q or 0) > 0 then
      local was = S.low[id]
      S.low[id] = e.b
      if R.Dropped(e.b, was) and (F.StackSize(id) or 1) > 1 then Want(id, now) end
    end
  end
end

-- A full scan's listings, every item: { [id] = { count, buyout, timeLeft, owner, ... } } as the scan reads them.
-- Each stackable's lowest is noted for R.Looked, and each its listings make a resell of goes to be searched, the
-- most profitable first: { id, ... }. Run in the scan's own steps (yield: a pause for the next frame).
function R.ScanRows(rows, yield)
  if not R.On() then return nil end
  local found, n = {}, 0
  local mine = {}
  for id, r in pairs(rows or {}) do
    n = n + 1
    if yield and n % 200 == 0 then yield() end
    if (F.StackSize(id) or 1) > 1 then
      local ls, low = {}, nil
      for i = 1, #r, 4 do
        local cnt, buy, owner = r[i], r[i + 1], r[i + 3]
        if cnt and cnt > 0 and buy and buy > 0 then
          local own = false
          if type(owner) == "string" and owner ~= "" then
            if mine[owner] == nil then mine[owner] = MW.IsMe and MW.IsMe(owner) or false end
            own = mine[owner]
          end
          local each = math.floor(buy / cnt + 0.5)
          ls[#ls + 1] = { price = each, qty = cnt, own = own }
          if not own and (not low or each < low) then low = each end
        end
      end
      if low then S.low[id] = low end
      local ref = not R.Ignored(id) and R.RefFor(id, ls)
      local p = ref and R.Plan(ls, ref, R.Opts(id))
      if p then found[#found + 1] = { id = id, profit = p.profit } end
    end
  end
  table.sort(found, function(a, b) return a.profit > b.profit end)
  local out = {}
  for i, f in ipairs(found) do out[i] = f.id end
  return out
end

-- A full scan read: what its listings make a resell of, searched to see they're still there. Each waits R.SCAN_KEEP
-- for its turn: at a sweep's 30 seconds, a scan that found more than the searches of half a minute lost the rest.
function R.Scanned(ids)
  if not (AHOpen() and R.On()) then return end
  local now = GetTime()
  for i, id in ipairs(ids or {}) do Want(id, now, #ids - i + 1, R.SCAN_KEEP) end
end

-- The find waiting longest, the most profitable of those sent together (none older than its keep: R.SCAN_KEEP from a
-- full scan, F.HOT_KEEP from a sweep), or nil.
function R.HotNext()
  if not R.On() then return nil end
  local best, at
  for id, t in pairs(S.hot) do
    if GetTime() - t > (S.keep[id] or F.HOT_KEEP) then S.hot[id], S.rank[id], S.keep[id] = nil, nil, nil
    elseif not at or t < at or (t == at and (S.rank[id] or 0) > (S.rank[best] or 0)) then best, at = id, t end
  end
  return best
end

-- A resell on the panel not looked at for R.RECHECK (by a search of ours or yours): the one waiting longest, to be
-- searched again, or nil. So the panel shows what's listed now, not what was there when it was found, and the names
-- of its sellers come in (the game gives more of them a second time). Not one bought, gone or ignored: those are the
-- next full scan's to find again. An ignored item whose day is up goes to be searched, to see if it's still one.
-- Behind every find: the flips loop takes one of these only with nothing else waiting, and nothing waits for them.
function R.DueNext()
  if not (R.On() and AHOpen()) then return nil end
  local now = GetTime()
  local d = F.DB()
  for id, t in pairs(d and d.resellOff or {}) do
    if I.Now() >= t then
      d.resellOff[id] = nil
      Want(id, now, 0, R.SCAN_KEEP)
    end
  end
  local best, at
  for _, r in ipairs(S.rows) do
    if r.plan and not (r.done or r.gone) then
      local t = math.max(S.tried[r.id] or -1e9, r.seen or -1e9)
      if now - t >= R.RECHECK and (not at or t < at) then best, at = r.id, t end
    end
  end
  return best
end

-- Searched for resell now: off the waiting list, and not again for R.TRY_EVERY.
function R.Searching(id)
  S.hot[id], S.rank[id], S.keep[id] = nil, nil, nil
  S.tried[id] = GetTime()
end

function R.Row(id)
  for _, r in ipairs(S.rows) do if r.id == id then return r end end
  return nil
end

-- A row's check or search came back: the plan worked out again on what's listed now. Returns true when it's worth
-- buying.
local function Apply(row, ls, ref)
  local plan, why = R.Plan(ls, ref, R.Opts(row.id))
  row.at, row.seen = I.Now(), GetTime()
  if not plan then
    row.gone, row.live, row.plan, row.why = true, nil, nil, why
    row.n, row.cost, row.profit = 0, 0, 0
    if F.S.flipReady == row then F.S.flipReady = nil end
    return false
  end
  row.gone, row.why, row.plan = nil, nil, plan
  row.sell, row.n, row.cost, row.profit, row.t, row.src = plan.net, plan.n, plan.cost, plan.profit, I.Now(), "live"
  local ladder = {}
  for i, x in ipairs(plan.ladder) do ladder[i] = { price = x.price, qty = x.qty } end
  row.live = { at = GetTime(), kind = "commodity", n = plan.n, cost = plan.cost, ladder = ladder, auctions = {} }
  row.noDirect = true
  return true
end

-- A search of one item came back (a resell's, the watch's, or yours): on the panel when its listings make a resell,
-- with the flip sound and a chat line. Only stackables: a stack bought at once is what's planned.
function R.Found(id, ls, kind)
  if not (R.On() and AHOpen()) or kind ~= "commodity" then return end
  if R.Ignored(id) then return end
  local low
  for _, l in ipairs(ls or {}) do
    if not l.own and (l.price or 0) > 0 and (not low or l.price < low) then low = l.price end
  end
  if low then S.low[id] = low end
  local row = R.Row(id)
  local ref = R.RefFor(id, ls)
  -- none to buy, and none on the panel: nothing to show
  if not row and not (ref and R.Plan(ls, ref, R.Opts(id))) then return end
  if row and row.done then return end
  local was = row and F.FlipIsReady(row)
  if not row then
    row = { kind = "resell", id = id }
    table.insert(S.rows, 1, row)
  end
  row.known = R.Known(id)
  if not (ref and Apply(row, ls, ref)) then F.Changed() return end
  if not was then R.Alert(row) end
  -- vendor flips first: a resell is the one a press buys only when no vendor flip is
  local fr = F.S.flipReady
  if not (fr and fr ~= row and fr.kind ~= "resell" and F.FlipIsReady(fr)) then
    if not (fr and fr ~= row and F.FlipIsReady(fr) and (fr.profit or 0) >= row.profit) then F.S.flipReady = row end
  end
  F.Changed()
end

-- A press's check of a resell came back. go: get the game's price straight away (it's paid by a click).
function R.Live(row, kind, ls, go, quiet)
  if R.Ignored(row.id) then return end   -- ignored while its check was out
  local ref = row.plan and row.plan.ref or R.RefFor(row.id, ls)
  if kind ~= "commodity" or not Apply(row, ls, ref) then
    row.gone, row.live = true, nil
    if F.S.flipReady == row then F.S.flipReady = nil end
    if not quiet then F.Msg((row.why == "slow" and "More than sell in a day now: " or "None cheap enough now: ") .. F.ItemName(row.id), "bad") end
    F.Changed()
    return
  end
  F.S.flipReady = row
  local d = F.DB()
  if go and not (d and d.startByClick) then F.FlipDo(row) end
  F.Changed()
end

-- The flip sound, and a line in chat once an item in R.SAY_EVERY.
function R.Alert(row)
  F.FlipPing(row)
  local now = I.Now()
  if now - (S.said[row.id] or -1e9) < R.SAY_EVERY then return end
  S.said[row.id] = now
  local p = row.plan
  F.Say(R.ChatLine(row.id, p, row.known and row.known.usual))
end

function R.ChatLine(id, p, usual)
  return "resell: " .. p.n .. " " .. F.ItemName(id) .. " at " .. Money(p.top)
    .. (usual and (", usually " .. Money(usual)) or "")
    .. ". Relist at " .. Money(p.relist) .. " for +" .. Money(p.profit) .. "."
end

-- The panel's rows: ready ones first, then the most profit; none older than R.KEEP unless ready to buy.
function R.Rows()
  if not (R.On() and AHOpen()) then return {} end
  local now = I.Now()
  for i = #S.rows, 1, -1 do
    local r = S.rows[i]
    if now - (r.at or 0) > R.KEEP and not F.FlipIsReady(r) and r ~= F.S.flipReady then table.remove(S.rows, i) end
  end
  table.sort(S.rows, function(a, b)
    local ra, rb = F.FlipIsReady(a), F.FlipIsReady(b)
    if ra ~= rb then return ra end
    if (a.done or a.gone) ~= (b.done or b.gone) then return not (a.done or a.gone) end
    if (a.profit or 0) ~= (b.profit or 0) then return (a.profit or 0) > (b.profit or 0) end
    return a.id < b.id
  end)
  return S.rows
end

-- The one ready to buy that makes most, or nil.
function R.Best()
  if not R.On() then return nil end
  local best
  for _, r in ipairs(S.rows) do
    if F.FlipIsReady(r) and (not best or (r.profit or 0) > (best.profit or 0)) then best = r end
  end
  return best
end

-- What a press goes to when none is ready: the first not bought or gone, to check (nil: none).
function R.Next()
  local best = R.Best()
  if best then return best end
  for _, r in ipairs(R.Rows()) do if not (r.done or r.gone) then return r end end
  return nil
end

-- The row's tooltip: a label and a figure a line. { { left, right, tone } }
function R.TipLines(row)
  local p = row.plan
  local out = {}
  local function add(l, r, tone) out[#out + 1] = { l, r, tone } end
  if p then
    -- what it's been selling for, and how sure that is: in yellow when thin, never a reason it isn't shown
    local k = row.known or {}
    local usual = k.usual or p.ref
    if k.usual then add("Usual", Money(usual)) else add("Usual", "not known", "warn") end
    if k.days then add("History", k.days .. (k.days == 1 and " day" or " days"), k.days < R.USUAL_DAYS and "warn" or nil) end
    if k.sold then add("Sells a day", tostring(math.floor(k.sold + 0.5)), k.sold < R.SELLS and "warn" or nil)
    else add("Sells a day", "not known", "warn") end
    if k.saleHours then
      add("Hours with sales", k.saleHours .. " of " .. k.watchedHours, k.saleHours <= R.BURST and "warn" or nil)
    end
    if k.hrs then add("Watched", math.floor(k.hrs + 0.5) .. " h", k.hrs < R.HRS and "warn" or nil) end
    if k.supply then
      add("Listed vs yesterday", (k.supply > 0 and "+" or "") .. k.supply .. "%", R.SupplyUp(k.supply) and "warn" or nil)
    end
    -- what's listed, in bands of that price
    for i, b in ipairs(p.bands or {}) do
      local lo = p.bands[i - 1]
      -- the band you buy from in green, the one with the seller you relist under in yellow
      local wall = p.wall and p.wall <= b.hi and (not lo or p.wall > lo.hi)
      add(lo and (Money(lo.hi) .. " to " .. Money(b.hi)) or (Money(b.hi) .. " and under"), tostring(b.qty),
        i == 1 and "good" or (wall and "warn" or nil))
    end
    -- the buy, and whether it's worth it
    add("Buy " .. p.n, Money(p.cost))
    add("From", R.SellersText(p.sellers, p.sellersAll) or "sellers not known")
    add("Relist at", Money(p.relist), p.relist > usual and "warn" or nil)
    -- what it really sold at in the last day: in yellow when the relist is over it, or when it isn't known
    -- from Forge figures over a day old (a guildmate's copy may be 3 days old): their age, in yellow, not "last day"
    local paidOld = k.paid and k.paidAt and I.Now() - k.paidAt > 86400
    if paidOld then add("Sold up to", Money(k.paid) .. ", " .. MW.Ago(k.paidAt), "warn")
    elseif k.paid then add("Sold up to", Money(k.paid) .. ", last day", p.relist > k.paid and "warn" or nil)
    else add("Sold up to", "not known", "warn") end
    -- the price it's relisted under: how many are there, and whose. One seller or two aren't a market's price: they
    -- can list under you again, or be gone by the time yours sell
    if p.wallQty then
      add("Next up at " .. Money(p.wall), p.wallQty .. ", " .. (R.SellersText(p.wallSellers, p.wallAll) or "sellers not known"),
        p.wallAll and (p.wallSellers or 0) > 0 and p.wallSellers <= R.FEW and "warn" or nil)
    end
    add("Profit", "+" .. Money(p.profit), "good")
    if p.cost > 0 then add("Return", math.floor(p.profit * 100 / p.cost + 0.5) .. "%") end
    if (p.ahead or 0) > 0 then add("Cheaper than yours", tostring(p.ahead), "warn") end
    if k.sold and k.sold > 0 then
      local days = (p.n + (p.ahead or 0)) / k.sold
      add("Days to sell", days < 10 and ("%.1f"):format(days) or tostring(math.floor(days + 0.5)))
    end
  end
  if row.done then add("Bought", tostring(row.got or 0), "good")
  elseif row.gone then add("Gone", row.why == "slow" and "more than sell in a day" or "none cheap enough") end
  return out
end

-- A resell bought: kept with what it cost and the price to relist at (the last 200).
function R.Bought(row, n, paid)
  local d = F.DB()
  if not d then return end
  d.resellBought = d.resellBought or {}
  local b = d.resellBought
  b[#b + 1] = { t = I.Now(), id = row.id, n = n, paid = paid, relist = row.plan and row.plan.relist or nil }
  while #b > 200 do table.remove(b, 1) end
end

-- Ignore an item for a day (Shift-click its row): off the panel, not searched, nothing said of it, and whatever was
-- under way for it stopped. When the day's up it's searched again (R.DueNext). Kept through a /reload.
function R.Ignore(id)
  local d = F.DB()
  if not (d and id) then return false end
  d.resellOff = d.resellOff or {}
  d.resellOff[id] = I.Now() + R.IGNORE
  S.hot[id], S.rank[id], S.keep[id] = nil, nil, nil
  local q = F.S.quote
  if q and q.flip and q.flip.resell and q.flip.row and q.flip.row.id == id then F.CancelPurchase() end
  local w = F.S.flipWant
  if w and w.row and w.row.kind == "resell" and w.row.id == id then F.S.flipWant = nil end
  for i = #S.rows, 1, -1 do
    local r = S.rows[i]
    if r.id == id then
      if F.S.flipReady == r then F.S.flipReady = nil end
      table.remove(S.rows, i)
    end
  end
  F.Say("resell: " .. F.ItemName(id) .. " ignored for a day. /mw resell ignored")
  F.Changed()
  return true
end

-- What's ignored now, the soonest back first: { { id, left (seconds) } }.
function R.IgnoredList()
  local d = F.DB()
  local out = {}
  for id in pairs(d and d.resellOff or {}) do
    local t = R.Ignored(id)
    if t then out[#out + 1] = { id = id, left = t - I.Now() } end
  end
  table.sort(out, function(a, b) if a.left ~= b.left then return a.left < b.left end return a.id < b.id end)
  return out
end

-- None ignored any more: each is looked at again at the next full scan, sweep or search of it.
function R.IgnoreClear()
  local d = F.DB()
  if d then d.resellOff = nil end
  F.Changed()
end

-- Off with the auction house closed.
function R.Clear()
  S.hot, S.rank, S.keep, S.rows = {}, {}, {}, {}
end

-- /mw resell on, /mw resell off. Off: what's under way for a resell stops.
function R.SetOn(on)
  local d = F.DB()
  if not d then return end
  d.resell = on and true or false
  if not on then
    local q = F.S.quote
    if q and q.flip and q.flip.resell then F.CancelPurchase() end
    if F.S.flipReady and F.S.flipReady.kind == "resell" then F.S.flipReady = nil end
    R.Clear()
  end
  F.Changed()
end

function R.Words()
  local d = F.DB() or {}
  local most = d.resellMax == false and "" or (Money(d.resellMax or F.DEFAULTS.resellMax) .. " and ")
  local share = R.Share()
  return "at least +" .. Money(d.resellMin or F.DEFAULTS.resellMin) .. ", at most " .. most
    .. (share and (share .. "% of your gold") or "all your gold") .. " a buy"
end

function R.Slash(msg)
  local arg = strtrim(((msg or ""):gsub("^resell", "")))
  if not F.DB() then return end
  if arg == "on" or arg == "off" then R.SetOn(arg == "on") end
  if arg == "ignored clear" then R.IgnoreClear() end
  if arg == "ignored" or arg == "ignored clear" then
    local parts = {}
    for _, x in ipairs(R.IgnoredList()) do
      local h = math.ceil(x.left / 3600)
      parts[#parts + 1] = F.ItemName(x.id) .. " (" .. ("%d"):format(h) .. " h left)"
    end
    F.Say("resell: " .. (#parts == 0 and "none ignored. Shift-click a resell to ignore it for a day."
      or ("ignoring " .. table.concat(parts, ", ") .. ". /mw resell ignored clear brings them back.")))
    return
  end
  -- short lines, one fact each; how it works is on the setting's tooltip
  F.Say("resell: " .. (R.On() and ("on, " .. R.Words()) or "off") .. ".")
  F.Say("Shift-click a resell to ignore it for a day.")
  F.Say("/mw resell on, off, ignored")
end

if MW.OnLook then
  MW.OnLook(function(ids, kind) if kind == "browse" then R.Looked(ids) end end, "resell")
end

return R
