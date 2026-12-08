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
--   1. a sweep of the house's list sees an item's lowest at or under R.LOOK of what it's been. That only picks what to
--      search (a sweep sees each item's lowest, not what's behind it). It's searched next.
--   2. the search's listings are worked out (R.Plan): the cheap ones under the rest, the price to relist at (under the
--      next seller's), and what that makes after the auction house's cut. Each unit bought makes R.EACH on what it cost
--      or more, and the whole of it your least (1g unless set): it goes on the flips panel under Resell, with the flip
--      sound and a chat line (once an item in R.SAY_EVERY). Sales a day, days of history, hours watched and supply
--      against yesterday are in its tooltip, in yellow when they're thin.
--   3. Buy on the panel gets the game's price for it, and a click pays: never bought dearer than the search found, or
--      for more than relisting makes.
-- Vendor flips come first: a resell is what the Buy button does when no vendor flip is waiting.
local MW = Marketwright
local I = MW.I
local F = MW.Flips
local R = { S = { hot = {}, tried = {}, said = {}, rows = {} } }
MW.Resell = R
local S = R.S

R.CUT = 0.05            -- the auction house's cut of a sale
R.LOOK = 0.85           -- a sweep's lowest at or under this share of what it's been is searched: where to look only
R.EACH = 0.10           -- each unit bought makes this share of what it cost, relisted, after the cut
-- In yellow in the tooltip, never a reason to skip one:
R.SELLS = 3             -- sales a day under this
R.HRS = 6               -- hours of the Forge watching under this
R.USUAL_DAYS = 5        -- days behind the usual price under this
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

-- Whether a sweep's lowest is worth a search: at or under R.LOOK of what it's been. The price it's held to
-- (R.Reference) and what's known of it { usual, days, sold, hrs, supply }, none of which stops it; nil and why not.
function R.Gate(id, low)
  local ref, usual, days = R.Reference(id)
  if not ref then return nil, "usual" end
  if not (low and low > 0 and low <= ref * R.LOOK) then return nil, "price" end
  local sold, hrs
  if MW.ForgeSold then sold, hrs = MW.ForgeSold(id) end   -- both answers: "a and f()" keeps only the first
  return ref, { usual = usual, days = days, sold = sold, hrs = hrs, supply = R.Supply(id) }
end

---------------------------------------------------------------------------------------------------------------------
-- The plan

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
-- price move, 1 or 100), budget (the most to spend), min (the least it must make), cut }.
-- The listings decide: bought cheapest first, relisted a step under the next seller (or at ref when nobody's left up
-- to R.BANDS' top, 120% of ref: dearer than that is parked, not a price), and every unit bought makes R.EACH on what
-- it cost or more after the cut, so it never buys up a seller just to relist a step over them. Of the ways to buy,
-- the one that makes most. No share of ref says what's cheap: the owner's ladder 20s, 21s, 22s, 23s, 35s, 41s... of a
-- 50s usual buys the 50 to 35s and relists at 40s 99c for +7g 37s, which a floor at 85% of ref threw out until 8 Dec
-- 2026. Your own listings are neither bought nor undercut.
-- Returns { n, cost, top (the dearest price paid), relist, net (each, after the cut), worth, profit, wall (the next
-- seller's price, nil if none to 120% of ref), ahead (cheap ones the budget left, cheaper than yours), ladder { price, qty },
-- ref, bands = { { hi, qty } a band of R.BANDS: listed at or under hi and over the band before } }, or nil and why
-- ("usual", "none", or "small" with the plan).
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
  for k, lv in ipairs(levels) do
    if lv.price > top then break end   -- nothing dearer makes R.EACH, relisted at top or under: stop looking
    local take = lv.qty
    if cost + take * lv.price > budget then take = math.floor((budget - cost) / lv.price) end
    if take <= 0 then break end
    n, cost = n + take, cost + take * lv.price
    ladder[#ladder + 1] = { price = lv.price, qty = take }
    local nextLv = levels[k + 1]
    local wall = nextLv and nextLv.price <= top and nextLv.price or nil
    local relist = math.floor((wall and (wall - step) or ref) / step) * step
    local net = math.floor(relist * (1 - cut))
    local profit = n * net - cost
    if profit > 0 and lv.price * (1 + R.EACH) <= net and (not best or profit > best.profit) then
      local copy = {}
      for i, x in ipairs(ladder) do copy[i] = { price = x.price, qty = x.qty } end
      best = { n = n, cost = cost, top = lv.price, relist = relist, net = net, worth = n * net, profit = profit,
               wall = wall, ahead = lv.qty - take, ladder = copy }
    end
    if take < lv.qty then break end
  end
  if not best then return nil, "none" end
  best.ref = ref
  best.bands = R.Bands(levels, ref)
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

-- The share in words, for settings and chat: "25%" or "all your gold".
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

-- The plan's settings now: the price step, the most to spend (the share of your gold, and your own most), the least.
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
  return { step = step, budget = budget, min = R.Least() }
end

---------------------------------------------------------------------------------------------------------------------
-- Finding them

-- The auction house's list (a sweep, or you browsing): stackables far under their usual price go to be searched.
function R.Looked(ids)
  if not (AHOpen() and R.On()) then return end
  local now = GetTime()
  for id, e in pairs(ids or {}) do
    if e.b and (e.q or 0) > 0 and not S.hot[id] and now - (S.tried[id] or -1e9) >= R.TRY_EVERY
       and (F.StackSize(id) or 1) > 1 then
      local row = R.Row(id)
      if not (row and F.FlipIsReady(row)) and R.Gate(id, e.b) then S.hot[id] = now end
    end
  end
end

-- The sweep's find waiting longest (none older than F.HOT_KEEP), or nil.
function R.HotNext()
  if not R.On() then return nil end
  local best, at
  for id, t in pairs(S.hot) do
    if GetTime() - t > F.HOT_KEEP then S.hot[id] = nil
    elseif not at or t < at then best, at = id, t end
  end
  return best
end

-- Searched for resell now: off the waiting list, and not again for R.TRY_EVERY.
function R.Searching(id)
  S.hot[id] = nil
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
  row.at = I.Now()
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

-- A search of one item came back (a resell's, the watch's, or yours): on the panel when it's a resell, with the flip
-- sound and a chat line. Only stackables: a stack bought at once is what's planned.
function R.Found(id, ls, kind)
  if not (R.On() and AHOpen()) or kind ~= "commodity" then return end
  local low
  for _, l in ipairs(ls or {}) do
    if not l.own and (l.price or 0) > 0 and (not low or l.price < low) then low = l.price end
  end
  local row = R.Row(id)
  local ref, known = R.Gate(id, low)
  if not ref then
    if row and not row.done then Apply(row, ls, row.plan and row.plan.ref or R.Reference(id)) F.Changed() end
    return
  end
  local was = row and F.FlipIsReady(row)
  if not row then
    row = { kind = "resell", id = id }
    table.insert(S.rows, 1, row)
  end
  row.known, row.done = known, nil
  if not Apply(row, ls, ref) then F.Changed() return end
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
  local ref = row.plan and row.plan.ref or R.Reference(row.id)
  if kind ~= "commodity" or not Apply(row, ls, ref) then
    row.gone, row.live = true, nil
    if F.S.flipReady == row then F.S.flipReady = nil end
    if not quiet then F.Msg("None cheap enough now: " .. F.ItemName(row.id), "bad") end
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
  F.Say(R.ChatLine(row.id, p))
end

function R.ChatLine(id, p)
  return "resell: " .. p.n .. " " .. F.ItemName(id) .. " at " .. Money(p.top) .. ", usually " .. Money(p.ref)
    .. ". Relist at " .. Money(p.relist) .. " for +" .. Money(p.profit) .. "."
end

-- The panel's rows: ready ones first, then the most profit; none older than R.KEEP unless bought.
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
    add("Usual", Money(usual))
    if p.ref < usual then add("Last 2 days", Money(p.ref), "warn") end
    if k.days then add("History", k.days .. (k.days == 1 and " day" or " days"), k.days < R.USUAL_DAYS and "warn" or nil) end
    if k.sold then add("Sells a day", tostring(math.floor(k.sold + 0.5)), k.sold < R.SELLS and "warn" or nil)
    else add("Sells a day", "not known", "warn") end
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
    add("Relist at", Money(p.relist), p.relist > usual and "warn" or nil)
    add("Profit", "+" .. Money(p.profit), "good")
    if p.cost > 0 then add("Return", math.floor(p.profit * 100 / p.cost + 0.5) .. "%") end
    if (p.ahead or 0) > 0 then add("Cheaper than yours", tostring(p.ahead), "warn") end
    if k.sold and k.sold > 0 then
      local days = (p.n + (p.ahead or 0)) / k.sold
      add("Days to sell", days < 10 and ("%.1f"):format(days) or tostring(math.floor(days + 0.5)))
    end
  end
  if row.done then add("Bought", tostring(row.got or 0), "good")
  elseif row.gone then add("Gone", "none cheap enough") end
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

-- Off with the auction house closed.
function R.Clear()
  S.hot, S.rows = {}, {}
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
  F.Say("resell: " .. (R.On() and ("on, " .. R.Words()) or "off") .. ". Stackables listed cheap under the rest, "
    .. "bought to list again under the next seller. /mw resell on, off")
end

if MW.OnLook then
  MW.OnLook(function(ids, kind) if kind == "browse" then R.Looked(ids) end end, "resell")
end

return R
