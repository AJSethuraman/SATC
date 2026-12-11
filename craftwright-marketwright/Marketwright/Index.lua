-- The market window (/mw market), read like a stock market, from the Forge's figures only: every copy's full scans, not
-- one PC's (the owner, 6 Dec 2026: "always use the info from the forge"). Three screens:
--
--   Sectors  goods by the game's item types: each sector's change since yesterday weighted by gold volume, its supply
--            (days of supply: listed against sales a day), advancers and decliners. Ask chips find confirmed rallies,
--            divergences, short supply and overstock across every sector. Click a sector for its goods, a heading to
--            sort, a good for its card (price, volume, supply, signal, and the spreads it's part of).
--   Chains   crafts as spreads, like a refiner's crack spread: what comes out less what goes in at today's prices,
--            against yesterday's, times what sells a day. Needs Craftwright (its book of recipes). By profession, the
--            way goods go by sector: each one's gold a day, its change, widening and narrowing, and its best. Click a
--            profession for its chains, a chain for what each material costs and its signal.
--            Flags list everything the Darkmoon Faire takes, or a Craftsman's Writ asks for (Flags.lua), that the Forge
--            has a price for: gear and slow sellers too, which aren't goods.
--   Movers   top gainers and losers by gold volume (the change in price times the volume), split by signal, and what
--            is in short supply.
--
-- Signals, from price against yesterday's and supply (how many are listed) against yesterday's:
--   Confirmed     price up more than 3%, supply down more than 10%: demand is behind the rise
--   Diverging     price up, supply flat or up: sellers asking more without buyers chasing it
--   Markdown      price down more than 3%, supply not up: someone listed under the market
--   Oversupplied  price down, supply up more than 10%
--
--   Marketwright.Index.Compute()   { goods, byId, sectors, all, today, chains and profs (nil without Craftwright),
--                                   Good(id) }, or
--                                   nil and why ("forge": no Forge figures; "days": none day by day yet; "guild":
--                                   a guildmate's copy of the figures, which never has them day by day)
--   Marketwright.Index.Show(tab)    the window; tab "sectors", "chains" or "movers" (default the one shown last)

local MW = Marketwright
local X = {}
MW.Index = X

X.MIN_GOLD = 400000      -- a good is listed once 40g of it trades a day at its usual price
X.MOVE = 3               -- %: a price this far off yesterday's has moved
X.SUPPLY_MOVE = 10       -- %: supply this far off yesterday's has moved
X.SHORT = 1 / 12         -- days of supply: under 2 hours is short supply
X.OVER = 1.5             -- over a day and a half is overstocked
X.CAP = 5                -- days of supply counted at most in a sector's figure (one deep pile doesn't swamp it)
X.CHAIN_SOLD = 20        -- a chain counts once its output sells this many a day
X.COOLDOWN = 3600        -- a craft with a cooldown this long or longer goes under Cooldowns
X.MOVER_LISTED = 20      -- a mover has at least this many listed (a move on 3 listed is noise)

-- An item's sector: the game's item type, and for trade goods and consumables the kind within it (Cloth, Potion).
function X.Kind(id)
  local f = (C_Item and C_Item.GetItemInfoInstant) or rawget(_G, "GetItemInfoInstant")
  if not f then return "Other" end
  local ok, _, itemType, subType, _, _, classID = pcall(f, id)
  if not ok or not itemType or itemType == "" then return "Other" end
  if (classID == 7 or classID == 0) and subType and subType ~= "" then return subType end
  return itemType
end

-- Gear, recipes and one-of-a-kind items aren't goods: they don't trade as one market.
function X.NotAGood(id)
  local f = (C_Item and C_Item.GetItemInfoInstant) or rawget(_G, "GetItemInfoInstant")
  if f then
    local ok, _, _, _, equip, _, classID = pcall(f, id)
    if ok and (classID == 2 or classID == 4 or classID == 9 or (equip and equip ~= "" and equip ~= "INVTYPE_NON_EQUIP_IGNORE")) then return true end
  end
  local stack = C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id)
  return stack ~= nil and stack <= 1
end

local function Pct(a, b) if a and b and b > 0 then return 100 * (a / b - 1) end return nil end
X.PctOf = Pct

-- Over (or under) a threshold by more than rounding: 1g to 1g 3s is 3.0000000000000027% in floating point, and
-- "more than 3%" mustn't call exactly 3% a move. Found by the adversarial pass, 6 Dec 2026.
local EPS = 1e-9
local function Over(p, m) return p > m + EPS end
local function Under(p, m) return p < -m - EPS end
X.Over, X.Under = Over, Under

function X.Signal(p, lp)
  if not p then return nil end
  if Over(p, X.MOVE) then return (lp and Under(lp, X.SUPPLY_MOVE)) and "Confirmed" or "Diverging" end
  if Under(p, X.MOVE) then return (lp and Over(lp, X.SUPPLY_MOVE)) and "Oversupplied" or "Markdown" end
  return nil
end

-- What a good's signal says, or why it has none.
function X.Say(g)
  if g.why then return X.SAY[g.why] end
  if not g.p then return "No price yesterday to compare: no signal." end
  return "Within 3% of yesterday: no signal."
end

X.SAY = {
  Confirmed = "Price up, supply down: buyers are taking it faster than it's listed.",
  Diverging = "Price up, supply flat or up: sellers asking more, buyers not chasing.",
  Markdown = "Price down without more supply: someone listed under the market.",
  Oversupplied = "Price down because more is listed than yesterday.",
}

---------------------------------------------------------------------------------------------------------------------
-- The figures

-- One item's figures, worked out once a Compute: nil when the Forge has no price for it.
-- A good's day as the Forge's scans saw it (MW.ForgeScans), not only its last scan and its middle: today's lowest and
-- highest price and when, how many scans, and how long the last price has held. lone: the last scan is the only one at
-- its price and over X.LONE% off the scan before, so it's one scan's reading and the next may undo it. On 7 Dec 2026
-- Vulture Gizzard's last scan said 2g 19s after a day at 3g 50s (the owner: "if the price truly seemed to be 3.5g at
-- one point, spikes, smoothing, etc is the kind of data is potentially useful"). nil without today's scans.
X.LONE = 25   -- % off the scan before, the last scan alone at its price
X.HELD = 10   -- % a scan can be off the last and still be the same price
function X.Path(pts, today)
  if not (pts and today) then return nil end
  local day = {}
  for _, q in ipairs(pts) do if math.floor(q[1] / 86400) == today then day[#day + 1] = q end end
  if #day == 0 then return nil end
  local h = { n = #day, last = day[#day][2], at = day[#day][1], lo = day[1][2], hi = day[1][2], tlo = day[1][1], thi = day[1][1] }
  for _, q in ipairs(day) do
    if q[2] < h.lo then h.lo, h.tlo = q[2], q[1] end
    if q[2] > h.hi then h.hi, h.thi = q[2], q[1] end
  end
  -- back through the scans, yesterday's too, while each is within X.HELD% of the last
  local k = #pts
  while k > 1 and math.abs(pts[k - 1][2] / h.last - 1) * 100 <= X.HELD + EPS do k = k - 1 end
  h.since, h.held = pts[k][1], #pts - k + 1
  if h.held == 1 and #pts >= 2 and math.abs(h.last / pts[#pts - 1][2] - 1) * 100 > X.LONE + EPS then
    h.lone, h.before = true, pts[#pts - 1][2]
  end
  return h
end

-- The card's line for it. searched (Good's g.searched): the price is this PC's search, newer than the Forge's last scan,
-- and the line says so, and what that scan said when it was different. gone (Good's g.gone): this copy's newest full
-- scan, newer than both, had none listed.
function X.PathText(h, searched, gone)
  local M = MW.Money
  if gone then
    local from = gone.from and not MW.IsMe(gone.from) and (tostring(gone.from):gsub("%-.*$", ""))
    return (from and (from .. "'s") or "This PC's") .. " scan " .. MW.Ago(gone.t) .. " had none listed."
  end
  if searched then
    local say = "From this PC's search " .. MW.Ago(searched.t) .. "."
    if searched.by == "scan" then
      local from = searched.from and not MW.IsMe(searched.from) and (tostring(searched.from):gsub("%-.*$", ""))
      say = "From " .. (from and (from .. "'s") or "this PC's") .. " scan " .. MW.Ago(searched.t) .. "."
    end
    local s, v = tonumber(searched.scan), tonumber(searched.now)
    if s and s > 0 and v and v > 0 and searched.scanAt then
      if math.abs(s / v - 1) * 100 > X.HELD + EPS then
        say = say .. " The Forge's last scan, " .. MW.Ago(searched.scanAt) .. ", said " .. M(s) .. "."
      else
        say = say .. " The Forge's last scan agrees."
      end
    end
    return say
  end
  if not h then return nil end
  if h.lone then return "One scan's reading: the scan before said " .. M(h.before) .. "." end
  if h.n == 1 then return "One scan today, " .. MW.Ago(h.at) .. "." end
  if h.lo == h.hi then return "Today " .. M(h.lo) .. " at all " .. h.n .. " scans." end
  local held = (h.held > h.n and "At this price since yesterday.") or (h.held == 1 and "The last scan moved it.")
    or ("The last " .. h.held .. " at this price.")
  return "Today " .. M(h.lo) .. " to " .. M(h.hi) .. " over " .. h.n .. " scans. " .. held
end

local function Good(c, id)
  local g = c.cache[id]
  if g ~= nil then return g or nil end
  g = false
  local e = c.items[id]
  if type(e) == "table" then
    local days, listed = MW.ForgeDays(id)
    local t, y
    for _, d in ipairs(days or {}) do
      if d[1] == c.today then t = d elseif d[1] == c.today - 1 then y = d end
    end
    -- Today is the last scan, as a quote is the last trade: the Forge's typ and listed are the newest scan that had
    -- the item, and when today has a figure for it that scan was today's. Not the middle of today's scans: on 7 Dec
    -- 2026 Vulture Gizzard was 3g 50s with 180 up in the morning and 2g 19s with 756 up at 3:43 pm, the middle said
    -- +62% with supply halved and its card said 756 listed (the owner: "Vulture gizzard does not look like that").
    -- Yesterday stays the middle of yesterday's scans.
    local now = (t and t[2] and tonumber(e.typ)) or (t and t[2]) or tonumber(e.typ) or tonumber(e.low)
    -- the Forge's listed is the newest scan that HAD the item: when none of today's did, that's an old count, and
    -- what's up now isn't known (it may have sold out), so it isn't shown as today's supply
    if not t then listed = nil end
    -- The newest price there is: this PC's own search, when it's newer than the Forge's last scan of the item.
    -- On 8 Dec 2026 Purple Lotus's last scan said 67s 67c for the quarter hour after a buyout, the item page's
    -- search said 30s 39c, and the window went on with +577% (the owner: "how can these disagree so much", "use the
    -- newest"). Supply stays the Forge's: a search may hold only the cheapest listings.
    -- And this copy's newest full scan, the same way (yours, or a guildmate's that came by sync): the Forge's figures
    -- are as old as the last /reload. On 8 Dec 2026 The Big One was 1g 90s in a scan 6 minutes old and the window
    -- went on with the Forge's 2g 98s from an hour before, its spread +5g 2s where it was +2g 86s (the owner:
    -- "today's needs to be basically live"). A full scan has every listing, so supply is its count too. Yesterday
    -- stays the middle of yesterday's scans.
    -- And when that scan didn't have the item at all, it has sold out: 0 listed from that scan (gone), the price the
    -- last one known. Until 11 Dec 2026 it kept the Forge's older count, so what had just sold out wasn't under Short
    -- supply. Only a scan of today's, newer than the Forge's last scan of the item and any search of yours.
    local pts = MW.ForgeScans and MW.ForgeScans(id)
    local scanAt = pts and pts[#pts] and pts[#pts][1]
    local searched, gone
    local lt = t and t[3] and listed or nil     -- today's supply, to set beside yesterday's
    local se = MW.Searched and MW.Searched(id)
    if se and (tonumber(se.v) or 0) > 0 and se.t and (not scanAt or se.t > scanAt) then
      searched = { t = se.t, now = tonumber(se.v) }
    end
    if MW.Scanned then
      local _, sq, sv, st, from = MW.Scanned(id)
      if (tonumber(sv) or 0) > 0 and st and (not scanAt or st > scanAt) and (not searched or st > searched.t) then
        searched = { t = st, now = tonumber(sv), by = "scan", from = from }
        if (tonumber(sq) or 0) > 0 then listed, lt = sq, sq end
      elseif (tonumber(sv) or 0) <= 0 and (tonumber(sq) or 0) <= 0 and st and scanAt and st > scanAt
             and math.floor(st / 86400) == c.today and (not searched or st > searched.t) then
        gone = { t = st, from = from }
        listed, lt = 0, 0
      end
    end
    if searched then
      searched.scan, searched.scanAt = now, scanAt
      now = searched.now
    end
    if now and now > 0 then
      local sold = MW.ForgeSold(id)
      local usual = tonumber(e.usual)
      g = { id = id, now = now, was = y and y[2] or nil, sold = sold, usual = usual, listed = listed,
            lt = lt, ly = y and y[3] or nil, searched = searched, gone = gone }
      g.p = Pct(g.now, g.was)
      g.lp = Pct(g.lt, g.ly)
      g.cover = (listed and sold and sold > 0) and listed / sold or nil
      g.gold = sold and (usual or now) * sold or 0
      g.moved = (g.p and sold) and (g.now - g.was) * sold or nil
      g.why = X.Signal(g.p, g.lp)
      g.sec = X.Kind(id)
      g.path = X.Path(pts, c.today)
    end
  end
  c.cache[id] = g
  return g or nil
end

local function Sector(name) return { name = name, w = 0, wp = 0, wpw = 0, wc = 0, wcw = 0, adv = 0, dec = 0, n = 0 } end
local function AddTo(s, g)
  s.w, s.n = s.w + g.gold, s.n + 1
  if g.p then
    s.wp, s.wpw = s.wp + g.gold * g.p, s.wpw + g.gold
    if Over(g.p, X.MOVE) then s.adv = s.adv + 1 elseif Under(g.p, X.MOVE) then s.dec = s.dec + 1 end
  end
  if g.cover then s.wc, s.wcw = s.wc + g.gold * math.min(g.cover, X.CAP), s.wcw + g.gold end
end
local function Close(s)
  s.chg = s.wpw > 0 and s.wp / s.wpw or nil
  s.cover = s.wcw > 0 and s.wc / s.wcw or nil
end

-- Crafts as spreads, from Craftwright's book of recipes; nil without Craftwright.
function X.Chains(c)
  local CW = rawget(_G, "Craftwright")
  local K = type(CW) == "table" and CW.Book and CW.Book.Known
  if not (K and K.Skills and K.Recipes) then return nil end
  local cds = {}
  for _, cd in pairs(CW.Book.Cooldowns or {}) do
    if type(cd) == "table" then for sp, secs in pairs(cd.spells or {}) do cds[sp] = secs end end
  end
  local function Vendor(id)
    if not CW.Vendor then return nil end
    local ok, v = pcall(CW.Vendor, id)
    return ok and tonumber(v) and v > 0 and v or nil
  end
  local best = {}
  for _, skill in ipairs(K.Skills() or {}) do
    for _, r in ipairs(K.Recipes(skill) or {}) do
      local o = r.item and (r.makes or 0) > 0 and Good(c, r.item)
      if o and o.sold and o.sold >= X.CHAIN_SOLD and #(r.reagents or {}) > 0 then
        local mats, cin, cy = {}, 0, 0
        for i = 1, #r.reagents, 2 do
          local mid, n = r.reagents[i], r.reagents[i + 1]
          -- the cheaper of a vendor that keeps it and the auction house (Nightcrawlers: 36c listed, 1s at a vendor)
          local v, g = Vendor(mid), Good(c, mid)
          local now, was = g and g.now, g and g.was
          if v and not (now and now < v) then now, was = v, v
          else was, v = (v and was) and math.min(was, v) or was, nil end
          if not now then mats = nil break end
          cin = cin + now * n
          cy = (cy and was) and cy + was * n or nil
          mats[#mats + 1] = { id = mid, n = n, now = now, was = was, vendor = v and true or nil }
        end
        if mats then
          local oout = o.now * r.makes
          local gy = (cy and o.was) and (o.was * r.makes - cy) or nil
          local ch = { id = r.item, spell = r.spell, skill = skill, made = r.makes, mats = mats, cin = cin, oout = oout,
                       gap = oout - cin, gy = gy, sold = o.sold, listed = o.listed, cover = o.cover }
          ch.change = gy and ch.gap - gy or nil
          ch.aday = ch.gap * o.sold / r.makes
          if (cds[r.spell] or 0) >= X.COOLDOWN then ch.cd = cds[r.spell] end
          -- two recipes for one item: keep the one that earns more for each one made (crafts make different numbers)
          local b = best[r.item]
          if not b or ch.gap / ch.made > b.gap / b.made then best[r.item] = ch end
        end
      end
    end
  end
  local out = {}
  for _, ch in pairs(best) do out[#out + 1] = ch end
  table.sort(out, function(a, b) if a.aday ~= b.aday then return a.aday > b.aday end return a.id < b.id end)
  return out
end

-- What an item is used in: every recipe in the game that takes it (Craftwright's book, not only what you know), one
-- row per item made, each with that item's figures. The owner, 7 Dec 2026, of Mithril Bar up 2-3s over a few days:
-- "how can we sort of efficiently see output prices and such that might be pushing it up". use: how many one craft
-- takes; pull: how many its sales use a day (sold a day times use, over how many a craft makes), a ranking rather than
-- a count, since sales include resellers' buyouts and crafters use what they gathered themselves. nil without
-- Craftwright.
function X.UsedIndex()
  local CW = rawget(_G, "Craftwright")
  local K = type(CW) == "table" and CW.Book and CW.Book.Known
  if not (K and K.Skills and K.Recipes) then return nil end
  local idx = {}
  for _, skill in ipairs(K.Skills() or {}) do
    for _, r in ipairs(K.Recipes(skill) or {}) do
      if r.item and (r.makes or 0) > 0 then
        local rg = r.reagents or {}
        for i = 1, #rg, 2 do
          local mid, n = rg[i], rg[i + 1]
          if mid and n and mid ~= r.item then
            local l = idx[mid] or {}
            idx[mid] = l
            local seen = false
            for _, u in ipairs(l) do if u.r.item == r.item then seen = true break end end
            if not seen then l[#l + 1] = { r = r, skill = skill, n = n } end
          end
        end
      end
    end
  end
  return idx
end

function X.UsedIn(c, id)
  if c.usedIndex == nil then c.usedIndex = X.UsedIndex() or false end
  if not c.usedIndex then return nil end
  local out = {}
  for _, u in ipairs(c.usedIndex[id] or {}) do
    local r = u.r
    local e = { id = r.item, skill = u.skill, use = u.n, makes = r.makes }
    local o = Good(c, r.item)
    if o then
      e.now, e.p, e.lp, e.listed, e.sold, e.why = o.now, o.p, o.lp, o.listed, o.sold, o.why
      if o.sold then e.pull = o.sold * u.n / r.makes end
    end
    out[#out + 1] = e
  end
  return out
end

-- Chains by profession, the way goods go by sector: what each profession's positive spreads make a day across the
-- market (w), that against yesterday's (chg, %), how many are widening and narrowing (as the asks count them), and its
-- best. Cooldowns are left out: they're under Cooldowns, and a transmute's gold a day isn't anyone's to take. The
-- owner, 7 Dec 2026: "We should have a view for crafts. Like sectors would be engineering, leather working, etc".
function X.Professions(chains)
  local by, out = {}, {}
  for _, ch in ipairs(chains or {}) do
    if not ch.cd and ch.skill then
      local p = by[ch.skill]
      if not p then
        p = { name = ch.skill, n = 0, pos = 0, w = 0, wt = 0, wy = 0, wid = 0, nar = 0 }
        by[ch.skill] = p
        out[#out + 1] = p
      end
      p.n = p.n + 1
      if ch.gap > 0 then
        p.pos = p.pos + 1
        p.w = p.w + ch.aday
        if not p.best or ch.aday > p.best.aday then p.best = ch end
      end
      -- against yesterday: only the chains with a spread yesterday, each counted what it made (a loss counts nothing)
      if ch.gy then
        local now, was = math.max(ch.aday, 0), math.max(ch.gy * ch.sold / ch.made, 0)
        p.wt = p.wt + now
        p.wy = p.wy + was
        -- the craft that moved it most, either way: what its Gold/day vs yday is mostly made of
        if now ~= was and (not p.mover or math.abs(now - was) > math.abs(p.moved)) then p.mover, p.moved = ch, now - was end
      end
      if ch.gap > 0 and ch.change and ch.change > 0 then p.wid = p.wid + 1 end
      if ch.gy and ch.gy > 0 and ch.change and ch.change < 0 then p.nar = p.nar + 1 end
    end
  end
  for _, p in ipairs(out) do p.chg = p.wy > 0 and 100 * (p.wt / p.wy - 1) or nil end
  table.sort(out, function(a, b) if a.w ~= b.w then return a.w > b.w end return a.name < b.name end)
  return out
end

function X.Compute()
  local items = MW.ForgeItems()
  if not items then return nil, "forge" end
  local c = { items = items, cache = {} }
  for id in pairs(items) do
    local d = MW.ForgeDays(id)
    if d then
      local last = d[#d][1]
      if not c.today or last > c.today then c.today = last end
    end
  end
  if not c.today then
    -- a guildmate's copy of the figures (MW.Record: sales and usual prices only) never has them day by day
    local f = MarketwrightDB and type(MarketwrightDB.forge) == "table" and MarketwrightDB.forge[MW.MarketKey()]
    return nil, (type(f) == "table" and f.items == items) and "guild" or "days"
  end
  c.goods, c.byId = {}, {}
  local secs = {}
  c.all = Sector("All goods")
  for id in pairs(items) do
    local g = Good(c, id)
    if g and g.sold and g.listed and g.gold >= X.MIN_GOLD and not X.NotAGood(id) then
      c.goods[#c.goods + 1] = g
      c.byId[id] = g
      local s = secs[g.sec] or Sector(g.sec)
      secs[g.sec] = s
      AddTo(s, g)
      AddTo(c.all, g)
    end
  end
  table.sort(c.goods, function(a, b) if a.gold ~= b.gold then return a.gold > b.gold end return a.id < b.id end)
  -- each flag's list (MW.Flags): every item it has that the Forge prices, whatever it trades or is
  c.flagged = {}
  if MW.Flags then
    for id in pairs(items) do
      for _, f in ipairs(MW.Flags.Of(id)) do
        local g = Good(c, id)
        if g then
          c.flagged[f.key] = c.flagged[f.key] or {}
          table.insert(c.flagged[f.key], g)
          c.byId[id] = c.byId[id] or g
        end
      end
    end
  end
  c.sectors = {}
  for _, s in pairs(secs) do Close(s) c.sectors[#c.sectors + 1] = s end
  Close(c.all)
  table.sort(c.sectors, function(a, b)
    if (a.name == "Other") ~= (b.name == "Other") then return b.name == "Other" end
    if a.w ~= b.w then return a.w > b.w end
    return a.name < b.name
  end)
  c.chains = X.Chains(c)
  c.profs = c.chains and X.Professions(c.chains)
  c.chainOf = {}
  for _, ch in ipairs(c.chains or {}) do c.chainOf[ch.id] = ch end
  c.Good = function(id) return Good(c, id) end
  return c
end

-- A chain's verdict: words and a tone key.
function X.Verdict(ch)
  if ch.cd then return "Every " .. math.floor(ch.cd / 3600 + 0.5) .. "h", "blue" end
  if ch.gap < 0 then return "Negative spread", "bad" end
  if ch.cover and ch.cover < 0.25 then return "Short supply", "good" end
  if ch.gy and ch.change and ch.gap > ch.gy * 1.3 and ch.change > 500 then return "Spread widening", "good" end
  if ch.gy and ch.gap < ch.gy * 0.7 then return "Spread narrowing", "warn" end
  return "Steady", "dim"
end

---------------------------------------------------------------------------------------------------------------------
-- Words

local function Round(x) return math.floor(x + 0.5) end

function X.PctText(p)
  if not p then return "-" end
  local r = Round(p)
  return (r > 0 and "+" or "") .. r .. "%"
end

-- a sector's change, to a tenth: "+1.4%"
function X.Chg(p)
  if not p then return "-" end
  local r = Round(p * 10) / 10
  local s = (r == math.floor(r)) and string.format("%d", r) or string.format("%.1f", r)
  return (r > 0 and "+" or "") .. s .. "%"
end

function X.Many(n)
  if not n then return "-" end
  if n >= 10000 then return Round(n / 1000) .. "k" end
  if n >= 1000 then return string.format("%.1fk", n / 1000) end
  return tostring(Round(n))
end

-- days of supply in words: "<1h", "14h", "2.5d"
function X.Span(d)
  if not d then return "-" end
  local h = d * 24
  if h < 1 then return "<1h" end
  if h < 48 then return Round(h) .. "h" end
  return string.format("%.1fd", d)
end

function X.Signed(c)
  if not c then return "-" end
  local r = Round(c)
  if r == 0 then return "0c" end
  return (r > 0 and "+" or "-") .. MW.Money(math.abs(r))
end

function X.Gold(c) return c and (MW.Commas(Round(c / 10000)) .. "g") or "-" end

-- An item's name, or nil until the game has it: never "Item 1234" (the owner, 6 Dec 2026: "item #s are
-- unacceptable"). One the game hasn't loaded is asked for, and the window drawn again when it comes.
X.waiting = {}
function X.ItemName(id)
  local F = MW.Flips
  local name
  if F and F.ItemName then
    name = F.ItemName(id)
    if name == "Item " .. id or name == "?" then name = nil end
  else
    name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
    if not name and GetItemInfo then name = GetItemInfo(id) end
    if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  end
  if not name then X.waiting[id] = true end
  return name
end
local ItemName = X.ItemName
-- a flag's icon before the name (MW.Flags.Mark): the Darkmoon Faire takes it, a writ asks for it
local function Marked(id) return (MW.Flags and MW.Flags.Mark(id) or "") .. (ItemName(id) or "") end

---------------------------------------------------------------------------------------------------------------------
-- The window

local Kit = MW.Kit
local T = Kit.T
local Text, Fit, Tex = Kit.Text, Kit.Fit, Kit.Tex
local Ink = Kit.Ink
local W, P, GAP = 640, 12, 6
local IW = W - 2 * P
local ROW, ROW2 = 16, 28
local wf

local function Hex(c) return string.format("|cff%02x%02x%02x", Round(c[1] * 255), Round(c[2] * 255), Round(c[3] * 255)) end
local function Paint(s, c) return Hex(c) .. s .. "|r" end
local function Tone(p) if not p then return T.dim end if p > 2 then return T.good elseif p < -2 then return T.bad end return T.dim end
local function CoverTone(d) if not d then return T.dim end if d < X.SHORT then return T.warn elseif d > X.OVER then return T.blue end return T.dim end
local SIGNAL_TONE = { Confirmed = "good", Diverging = "warn", Markdown = "bad", Oversupplied = "blue" }
local function ToneOf(key) return T[key] or T.dim end

-- state: the tab, and on each tab what's asked, picked and sorted
X.tab = "sectors"
X.USED_ROWS = 6   -- rows of a card's "what it's used in"; the rest scroll
X.st = {
  sectors = { q = nil, sector = nil, sort = "gold", dir = -1, off = 0 },
  chains = { q = nil, prof = nil, sort = "aday", dir = -1, off = 0, profs = { off = 0 } },
  movers = { side = "up", why = nil, sort = "moved", dir = -1, off = 0 },
  used = { sort = "pull", dir = -1, off = 0 },   -- a good's card: what it's used in
}

local function Draw() if X.Draw then X.Draw() end end

-- a chevron, for the sorted heading: points down (highest first) or up
local function Chevron(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(8, 8)
  f.a = Tex(f, "ARTWORK", T.accent) f.a:SetSize(5, 1.5)
  f.b = Tex(f, "ARTWORK", T.accent) f.b:SetSize(5, 1.5)
  function f:Point(down)
    self.a:ClearAllPoints() self.b:ClearAllPoints()
    self.a:SetPoint("CENTER", -1.6, 0) self.b:SetPoint("CENTER", 1.6, 0)
    if self.a.SetRotation then
      self.a:SetRotation(math.rad(down and -45 or 45))
      self.b:SetRotation(math.rad(down and 45 or -45))
    end
    self.down = down
  end
  f:Point(true)
  return f
end

-- an item's page (Charts.lua), beside the window
local function OpenPage(id) if MW.Charts then MW.Charts.Show(id, { anchor = wf }) end end

-- A table: cols { key, label, w (nil: what's left), align, sort (the field sorted by; nil: not sortable), first
-- (its first direction: 1 lowest first), badge (drawn as a coloured tag), tip (what it is, on the heading) }. Rows are buttons; each cell has a top
-- line and, with two lines, a smaller one under it.
local function Table(parent, cols, n, rowH, st, tw)
  local IW = tw or IW   -- its width: the panel's, or narrower inside a card
  local t = CreateFrame("Frame", nil, parent)
  t.cols, t.n, t.rowH, t.st = cols, n, rowH, st
  local fixed = 0
  for _, c in ipairs(cols) do if c.w then fixed = fixed + c.w end end
  local x = 0
  for _, c in ipairs(cols) do
    c.w = c.w or (IW - fixed - GAP * (#cols - 1))
    c.x = x
    x = x + c.w + GAP
  end
  t.heads = {}
  for _, c in ipairs(cols) do
    local h = CreateFrame("Button", nil, t)
    h:SetSize(c.w, 14)
    h:SetPoint("TOPLEFT", c.x, 0)
    h.text = Text(h, "GameFontNormalSmall", c.w - (c.sort and 10 or 0), c.align or "LEFT", T.faint)
    h.text:SetPoint(c.align == "RIGHT" and "RIGHT" or "LEFT", c.align == "RIGHT" and -10 or 0, 0)
    Fit(h.text, c.label:upper())
    h.col = c
    if c.sort then
      h.mark = Chevron(h)
      h.mark:SetPoint("RIGHT", c.align == "RIGHT" and 0 or (Kit.Width(h.text, c.label:upper()) - c.w + 10), 0)
      h:SetScript("OnClick", function(self)
        local s = t.st
        if s.sort == self.col.sort then s.dir = -s.dir else s.sort, s.dir = self.col.sort, self.col.first or -1 end
        s.off = 0
        Draw()
      end)
      Kit.Tip(h, c.label, c.tip and { c.tip, "Click to sort by it; again to turn it round." } or { "Click to sort by it; again to turn it round." })
    elseif c.tip then
      Kit.Tip(h, c.label, { c.tip })
    end
    t.heads[#t.heads + 1] = h
  end
  t.rows = {}
  for i = 1, n do
    local r = CreateFrame("Button", nil, t)
    r:SetSize(IW, rowH - 1)
    r:SetPoint("TOPLEFT", 0, -16 - (i - 1) * rowH)
    r.line = Tex(r, "BACKGROUND", T.line) r.line:SetHeight(1) r.line:SetPoint("TOPLEFT") r.line:SetPoint("TOPRIGHT")
    r.hi = Kit.Fill(r, "HIGHLIGHT", T.white, 0.05)
    r.on = Kit.Fill(r, "BACKGROUND", T.accent, 0.12)
    r.tint = Kit.Fill(r, "BACKGROUND", T.good, 0.10)
    r.cells = {}
    for _, c in ipairs(cols) do
      local cell = {}
      if c.badge then
        cell.bg = Tex(r, "ARTWORK", T.dim, 0.18)
        cell.bg:SetSize(c.w, 14)
        cell.bg:SetPoint("TOPLEFT", c.x, rowH > ROW and -2 or -1)
      end
      cell.a = Text(r, "GameFontHighlightSmall", c.w, c.badge and "CENTER" or (c.align or "LEFT"), T.text)
      cell.a:SetPoint("TOPLEFT", c.x, rowH > ROW and -3 or -2)
      if rowH > ROW then
        cell.b = Text(r, "GameFontHighlightSmall", c.w, c.badge and "CENTER" or (c.align or "LEFT"), T.faint)
        cell.b:SetPoint("TOPLEFT", c.x, -15)
      end
      r.cells[c.key] = cell
    end
    -- right-click a row that's an item: its page, as anywhere else (the owner, 10 Dec 2026: "i want to be able to right
    -- click mw market in items and open it in the standard mw panel")
    if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    r:SetScript("OnClick", function(self, button)
      if button == "RightButton" then
        if self.entry and self.entry.id then GameTooltip:Hide() OpenPage(self.entry.id) end
        return
      end
      if self.pick then self.pick() end
    end)
    r:SetScript("OnEnter", function(self)
      if not self.tip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      for k, l in ipairs(self.tip) do
        if k == 1 then GameTooltip:SetText(l, 1, 1, 1) else
          local tc = type(l) == "table" and l[2] or T.dim
          GameTooltip:AddLine(type(l) == "table" and l[1] or l, tc[1], tc[2], tc[3], true)
        end
      end
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    t.rows[i] = r
  end
  t:SetSize(IW, 16 + n * rowH)
  if t.EnableMouseWheel then t:EnableMouseWheel(true) end
  t:SetScript("OnMouseWheel", function(_, delta)
    local s = t.st
    local most = math.max(0, (t.total or 0) - t.n)
    s.off = math.max(0, math.min(most, (s.off or 0) - delta * 3))
    Draw()
  end)
  -- fill: list of entries, each { cells = { key = { a, aColor, b, bColor, tone (badge) } }, pick, tip, on, id (an
  -- item: right-click opens its page) }
  function t:Fill(list)
    self.total = #list
    local s = self.st
    s.off = math.max(0, math.min(s.off or 0, math.max(0, #list - self.n)))
    for _, h in ipairs(self.heads) do
      local on = h.col.sort and s.sort == h.col.sort
      Ink(h.text, on and T.accent or T.faint)
      if h.mark then h.mark:SetShown(on and true or false) h.mark:Point(s.dir < 0) end
    end
    for i, r in ipairs(self.rows) do
      local e = list[i + s.off]
      if e then
        for _, c in ipairs(self.cols) do
          local cell, v = r.cells[c.key], e.cells[c.key] or {}
          Fit(cell.a, v[1] or "")
          Ink(cell.a, v[2] or (c.badge and ToneOf(v.tone)) or T.text)
          if cell.b then
            local b3 = v[3]
            if type(b3) == "function" then b3 = b3(cell.b, c.w) end
            Fit(cell.b, b3 or "") Ink(cell.b, v[4] or T.faint)
          end
          if cell.bg then
            cell.bg:SetShown(v[1] ~= nil and v[1] ~= "")
            Kit.Paint(cell.bg, ToneOf(v.tone), 0.18)
          end
        end
        r.pick, r.tip, r.entry = e.pick, e.tip, e
        r.on:SetShown(e.on and true or false)
        r.tint:SetShown(e.tint and true or false)
        r:Show()
      else
        r.pick, r.tip, r.entry = nil, nil, nil
        r:Hide()
      end
    end
  end
  return t
end

-- A row of chips: a small label, then a button each; one can be on.
local function Chips(parent, label)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(IW, 20)
  f.label = Text(f, "GameFontNormalSmall", 60, "LEFT", T.faint)
  f.label:SetPoint("LEFT", 0, 0)
  Fit(f.label, label:upper())
  f.x = Kit.Width(f.label, label:upper()) + 8
  f.list = {}
  function f:Add(key, text, onClick, tip)
    local w = Kit.Width(self.label, text) + 22
    local b = Kit.Button(self, w, 20, text)
    b:SetPoint("LEFT", self.x, 0)
    self.x = self.x + w + 5
    b.key = key
    b:SetScript("OnClick", function() onClick(key) end)
    if tip then Kit.Tip(b, text, { tip }) end
    self.list[#self.list + 1] = b
    return b
  end
  function f:Set(on) for _, b in ipairs(self.list) do b:SetOn(b.key == on) end end
  return f
end

local function Head(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(IW, 32)
  f.title = Text(f, "GameFontNormal", IW - 180, "LEFT", T.text)
  f.title:SetPoint("TOPLEFT", 0, 0)
  f.count = Text(f, "GameFontHighlightSmall", 176, "RIGHT", T.faint)
  f.count:SetPoint("TOPRIGHT", 0, -1)
  f.say = Text(f, "GameFontHighlightSmall", IW, "LEFT", T.dim)
  f.say:SetPoint("TOPLEFT", 0, -16)
  function f:Set(title, count, say) Fit(self.title, title) Fit(self.count, count) Fit(self.say, say) end
  return f
end

local function Foot(parent, n)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(IW, n * 13)
  f.lines = {}
  for i = 1, n do
    local l = Text(f, "GameFontHighlightSmall", IW, "LEFT", T.faint)
    l:SetPoint("TOPLEFT", 0, -(i - 1) * 13)
    f.lines[i] = l
  end
  function f:Set(...)
    local ls = { ... }
    for i, l in ipairs(self.lines) do Fit(l, ls[i] or "") end
  end
  return f
end

-- Lays blocks out down a panel, skipping hidden ones: { frame, gap after }. Returns the height used.
local function Flow(panel, blocks)
  local y = -10
  for _, b in ipairs(blocks) do
    local f = b[1]
    if f:IsShown() then
      f:ClearAllPoints()
      f:SetPoint("TOPLEFT", panel, "TOPLEFT", P, y)
      y = y - f:GetHeight() - (b[2] or 8)
    end
  end
  return -y + 4
end

local function Count(shown, total, what)
  if total == 0 then return "none" end
  if total <= shown then return total .. " " .. what end
  return shown .. " of " .. total .. ", scroll for more"
end

local function SortList(list, key, dir, nameOf)
  table.sort(list, function(a, b)
    local x, y = a[key], b[key]
    if key == "name" then x, y = nameOf(a) or "", nameOf(b) or "" end
    if key == "why" then x, y = a.why or "~", b.why or "~" end
    if x == nil and y == nil then return a.id < b.id end
    if x == nil then return false end
    if y == nil then return true end
    if x == y then return a.id < b.id end
    if type(x) == "string" then if dir > 0 then return x < y end return x > y end
    if dir > 0 then return x < y end
    return x > y
  end)
  return list
end

local function Named(list)
  local out = {}
  for _, g in ipairs(list) do if ItemName(g.id) then out[#out + 1] = g end end
  return out
end


local function Mats(ch)
  local t = {}
  for _, m in ipairs(ch.mats) do t[#t + 1] = (m.n > 1 and (m.n .. " ") or "") .. (ItemName(m.id) or "?") end
  return table.concat(t, ", ")
end

-- The materials in a width: the dearest first, as many as fit, then how many more (never cut part way through a
-- name). The full list is in the tooltip and on the chain's card.
local function MatsIn(ch)
  return function(fs, w)
    local all = Mats(ch)
    if Kit.Width(fs, all) <= w then return all end
    local ms = {}
    for _, m in ipairs(ch.mats) do ms[#ms + 1] = m end
    table.sort(ms, function(a, b) return a.now * a.n > b.now * b.n end)
    for k = #ms - 1, 1, -1 do
      local t = {}
      for i = 1, k do t[i] = (ms[i].n > 1 and (ms[i].n .. " ") or "") .. (ItemName(ms[i].id) or "?") end
      local s = table.concat(t, ", ") .. " + " .. (#ms - k) .. " more"
      if Kit.Width(fs, s) <= w then return s end
    end
    return #ms .. " materials"
  end
end

-- A chain's tooltip: its sum worked through, each figure with what it is.
function X.ChainTip(c, title)
  local M = MW.Money
  local ms = {}
  for _, m in ipairs(c.mats or {}) do
    ms[#ms + 1] = (m.n ~= 1 and (X.Many(m.n) .. " ") or "") .. (ItemName(m.id) or "?") .. " at " .. M(Round(m.now))
      .. (m.vendor and " from a vendor" or "")
  end
  local each = c.made and c.made > 0 and c.oout / c.made
  local out = {
    title or ItemName(c.id) or "",
    "In " .. M(Round(c.cin)) .. ": " .. table.concat(ms, ", ") .. ".",
    "Out " .. M(Round(c.oout)) .. ": " .. ((c.made or 1) ~= 1 and (X.Many(c.made) .. " made at " .. M(Round(each)) .. " each") or "what it sells for") .. ".",
    "Spread " .. X.Signed(c.gap) .. ": out less in, each craft, before the auction house's 5% cut.",
  }
  if c.gy then out[#out + 1] = "Yesterday " .. X.Signed(c.gy) .. ", so " .. X.Signed(c.change) .. " vs yday." end
  out[#out + 1] = "Vol " .. X.Many(c.sold) .. " sell a day" .. (c.cover and ("; what's listed lasts " .. X.Span(c.cover)) or "") .. "."
  out[#out + 1] = "Gold a day " .. X.Signed(c.aday) .. ": the spread times what sells a day, across the market, not yours alone."
  out[#out + 1] = { "Click for what each material costs. Right-click for its page.", T.accent }
  return out
end

local function MadeName(ch)
  local name = ItemName(ch.id)
  if not name then return nil end
  local made = ch.made > 1 and (Round(ch.made) .. " ") or ""
  return made .. name
end

---------------------------------------------------------------------------------------------------------------------
-- Sectors

local SEC_ASK = {
  { "confirmed", "Confirmed rallies", "Price up, supply down. The rises with demand behind them, by gold volume.",
    function(g) return g.why == "Confirmed" end, "moved", -1 },
  { "diverging", "Divergences", "Price up, supply flat or up. Sellers asking more, buyers not chasing. These tend to fade.",
    function(g) return g.why == "Diverging" end, "moved", -1 },
  { "short", "Short supply", "Under 2 hours of supply at the current volume. List some and they go.",
    function(g) return g.cover and g.cover < X.SHORT end, "cover", 1 },
  { "over", "Overstocked", "Over a day and a half of supply at the current volume. Hard to sell more of these.",
    function(g) return g.cover and g.cover > X.OVER end, "cover", -1 },
}
local function AskOf(list, key) for _, a in ipairs(list) do if a[1] == key then return a end end end
local function FlagOf(key)
  if not (MW.Flags and key) then return nil end
  for _, f in ipairs(MW.Flags.list) do if "flag:" .. f.key == key then return f end end
end

local function BuildSectors(p)
  local st = X.st.sectors
  p.chips = Chips(p, "Ask")
  for _, a in ipairs(SEC_ASK) do
    p.chips:Add(a[1], a[2], function(k)
      if st.q == k then st.q, st.sort, st.dir = nil, "gold", -1 else st.q, st.sort, st.dir = k, a[5], a[6] end
      st.item, st.off = nil, 0
      Draw()
    end, a[3])
  end
  -- a list per flag: the Darkmoon Faire's, the writs'
  p.flagChips = Chips(p, "Lists")
  for _, f in ipairs(MW.Flags and MW.Flags.list or {}) do
    p.flagChips:Add("flag:" .. f.key, f.name, function(k)
      if st.q == k then st.q, st.sort, st.dir = nil, "gold", -1 else st.q, st.sort, st.dir = k, "gold", -1 end
      st.item, st.off = nil, 0
      Draw()
    end, "Everything on it the Forge has a price for.")
  end
  p.secs = Table(p, {
    { key = "name", label = "Sector", w = 120 },
    { key = "chg", label = "Change", w = 56, align = "RIGHT" },
    { key = "gold", label = "Gold vol", w = 76, align = "RIGHT" },
    { key = "supply", label = "Supply", w = 104 },
    { key = "adv", label = "Adv / Dec" },
  }, 10, ROW, { off = 0 })
  -- the supply and breadth bars, drawn beside their words
  for _, r in ipairs(p.secs.rows) do
    local cs = p.secs.cols[4]
    r.cells.supply.a:ClearAllPoints()
    r.cells.supply.a:SetPoint("TOPLEFT", cs.x + 54, -2)
    r.cells.supply.a:SetWidth(cs.w - 54)
    r.cells.supply.a.boxW = cs.w - 54
    r.covBack = Tex(r, "ARTWORK", T.line) r.covBack:SetSize(48, 6) r.covBack:SetPoint("LEFT", cs.x, 0)
    r.covBar = Tex(r, "OVERLAY", T.dim) r.covBar:SetSize(1, 6) r.covBar:SetPoint("LEFT", cs.x, 0)
    r.covMid = Tex(r, "OVERLAY", T.faint) r.covMid:SetSize(1, 10) r.covMid:SetPoint("LEFT", cs.x + 24, 0)
    local ca = p.secs.cols[5]
    r.cells.adv.a:ClearAllPoints()
    r.cells.adv.a:SetPoint("TOPLEFT", ca.x + 50, -2)
    r.cells.adv.a:SetWidth(ca.w - 50)
    r.cells.adv.a.boxW = ca.w - 50
    r.advBack = Tex(r, "ARTWORK", T.line) r.advBack:SetSize(44, 6) r.advBack:SetPoint("LEFT", ca.x, 0)
    r.advUp = Tex(r, "OVERLAY", T.good) r.advUp:SetSize(1, 6) r.advUp:SetPoint("LEFT", ca.x, 0)
    r.advDown = Tex(r, "OVERLAY", T.bad) r.advDown:SetSize(1, 6) r.advDown:SetPoint("RIGHT", r, "LEFT", ca.x + 44, 0)
  end
  p.head = Head(p)
  -- a good's card
  local cd = CreateFrame("Frame", nil, p)
  cd:SetSize(IW, 142)
  Kit.Fill(cd, "BACKGROUND", T.white, 0.03)
  Kit.Border(cd, T.line)
  cd.name = Text(cd, "GameFontNormal", IW - 140, "LEFT", T.text)
  cd.name:SetPoint("TOPLEFT", 8, -7)
  cd.page = Kit.Link(cd, 80, "Its page", "RIGHT")
  cd.page:SetPoint("TOPRIGHT", -32, -7)
  cd.page:SetScript("OnClick", function() if st.item then OpenPage(st.item) end end)
  cd.close = Kit.Glyph(cd, "close")
  cd.close:SetPoint("TOPRIGHT", -4, -3)
  cd.close.tip = "Close"
  cd.close:SetScript("OnClick", function() st.item = nil Draw() end)
  cd.stats = {}
  local sw = (IW - 16) / 3
  for i, label in ipairs({ "Price", "Volume a day", "Supply" }) do
    local s = {}
    s.label = Text(cd, "GameFontNormalSmall", sw - 6, "LEFT", T.faint)
    s.label:SetPoint("TOPLEFT", 8 + (i - 1) * sw, -26)
    Fit(s.label, label:upper())
    s.value = Text(cd, "GameFontHighlight", sw - 6, "LEFT", T.text)
    s.value:SetPoint("TOPLEFT", 8 + (i - 1) * sw, -39)
    s.sub = Text(cd, "GameFontHighlightSmall", sw - 6, "LEFT", T.faint)
    s.sub:SetPoint("TOPLEFT", 8 + (i - 1) * sw, -54)
    cd.stats[i] = s
  end
  -- today's path: its range over the scans, or that the price is one scan's reading (X.Path)
  cd.path = Text(cd, "GameFontHighlightSmall", IW - 16, "LEFT", T.dim)
  cd.path:SetPoint("TOPLEFT", 8, -70)
  cd.badgeBg = Tex(cd, "ARTWORK", T.dim, 0.18)
  cd.badgeBg:SetSize(86, 14)
  cd.badgeBg:SetPoint("TOPLEFT", 8, -86)
  cd.badge = Text(cd, "GameFontHighlightSmall", 86, "CENTER", T.dim)
  cd.badge:SetPoint("TOPLEFT", 8, -87)
  cd.say = Text(cd, "GameFontHighlightSmall", IW - 120, "LEFT", T.dim)
  cd.say:SetPoint("TOPLEFT", 100, -87)
  cd.spreadsHead = Text(cd, "GameFontNormalSmall", IW - 16, "LEFT", T.faint)
  cd.spreadsHead:SetPoint("TOPLEFT", 8, -106)
  Fit(cd.spreadsHead, "ITS SPREAD")
  cd.spreads = {}
  for i = 1, 1 do
    local b = CreateFrame("Button", nil, cd)
    b:SetSize(IW - 16, 13)
    b:SetPoint("TOPLEFT", 8, -119 - (i - 1) * 13)
    b.hi = Kit.Fill(b, "HIGHLIGHT", T.white, 0.05)
    b.what = Text(b, "GameFontHighlightSmall", IW - 16 - 250, "LEFT", T.text)
    b.what:SetPoint("LEFT", 0, 0)
    b.gap = Text(b, "GameFontHighlightSmall", 70, "RIGHT", T.text)
    b.gap:SetPoint("LEFT", IW - 16 - 244, 0)
    b.sold = Text(b, "GameFontHighlightSmall", 60, "RIGHT", T.faint)
    b.sold:SetPoint("LEFT", IW - 16 - 170, 0)
    b.v = Text(b, "GameFontHighlightSmall", 104, "RIGHT", T.dim)
    b.v:SetPoint("RIGHT", 0, 0)
    b:SetScript("OnClick", function(self)
      if not self.ch then return end
      local cs = X.st.chains
      cs.picked, cs.q, cs.off = self.ch.id, nil, 0
      if self.ch.cd then cs.q = "cd" else cs.prof = self.ch.skill end   -- the list it's in, under its card
      X.Show("chains")
    end)
    Kit.Tip(b, "Open this chain", { "On the Chains screen: what each material costs and its signal." })
    cd.spreads[i] = b
  end
  -- what it's used in (X.UsedIn): every craft that takes it, each sortable by any heading
  cd.usedHead = Text(cd, "GameFontNormalSmall", IW - 196, "LEFT", T.faint)
  Fit(cd.usedHead, "WHAT IT'S USED IN")
  cd.usedCount = Text(cd, "GameFontHighlightSmall", 176, "RIGHT", T.faint)
  cd.usedSay = Text(cd, "GameFontHighlightSmall", IW - 16, "LEFT", T.dim)
  cd.used = Table(cd, {
    { key = "name", label = "Craft", sort = "name", first = 1 },
    { key = "use", label = "Each", w = 44, align = "RIGHT", sort = "use" },
    { key = "p", label = "Price", w = 96, align = "RIGHT", sort = "p" },
    { key = "lp", label = "Listed", w = 54, align = "RIGHT", sort = "lp" },
    { key = "pull", label = "Used a day", w = 84, align = "RIGHT", sort = "pull" },
    { key = "why", label = "Signal", w = 86, badge = true, sort = "why", first = 1 },
  }, X.USED_ROWS, ROW, X.st.used, IW - 16)
  p.card = cd
  p.goods = Table(p, {
    { key = "name", label = "Good", sort = "name", first = 1 },
    { key = "now", label = "Last", w = 64, align = "RIGHT", sort = "now",
      tip = "The newest price: the Forge's last full scan, or this PC's own search when it's newer." },
    { key = "p", label = "Chg", w = 46, align = "RIGHT", sort = "p" },
    { key = "sold", label = "Volume", w = 54, align = "RIGHT", sort = "sold" },
    { key = "cover", label = "Supply", w = 84, align = "RIGHT", sort = "cover", first = 1 },
    { key = "why", label = "Signal", w = 92, badge = true, sort = "why", first = 1 },
  }, 10, ROW, st)
  p.foot = Foot(p, 4)
end

-- listed against yesterday: falling is buyers taking it (good), rising is more for sale (warn)
local function ListedTone(lp)
  if not lp then return T.faint end
  if lp < -2 then return T.good elseif lp > 2 then return T.warn end
  return T.dim
end

local function CardOf(p, d, g)
  local cd = p.card
  local name = ItemName(g.id) or ""
  Fit(cd.name, name .. "  " .. Paint(g.sec, T.faint))
  local s = cd.stats
  Fit(s[1].value, MW.Money(g.now) .. " " .. Paint(X.PctText(g.p), Tone(g.p)))
  Fit(s[1].sub, "yesterday " .. (g.was and MW.Money(g.was) or "-"))
  Fit(cd.path, X.PathText(g.path, g.searched, g.gone) or ((MW.ForgeScans and MW.ForgeScans(g.id)) and "No scan today has it." or "The Forge hasn't sent each scan's price yet."))
  Ink(cd.path, (g.path and g.path.lone and not g.searched) and T.warn or T.dim)
  -- a flagged item that isn't a good may have no sales figure, or no scan today: "-", as its row says, not 0
  Fit(s[2].value, g.sold and MW.Commas(Round(g.sold)) or "-")
  Fit(s[2].sub, g.sold and (X.Gold(g.gold) .. " of it") or "no sales figure yet")
  Fit(s[3].value, Paint((g.listed and MW.Commas(g.listed) or "-") .. " · " .. X.Span(g.cover), CoverTone(g.cover)))
  Fit(s[3].sub, "yesterday " .. (g.ly and MW.Commas(g.ly) or "-"))
  local tone = ToneOf(SIGNAL_TONE[g.why])
  Fit(cd.badge, g.why or "No signal")
  Ink(cd.badge, tone)
  Kit.Paint(cd.badgeBg, tone, 0.18)
  Fit(cd.say, X.Say(g))
  -- its own spread, when it's crafted: Crafting it yourself, which opens its chain
  local ch = d.chainOf and d.chainOf[g.id]
  local b = cd.spreads[1]
  local y = -106
  if ch then
    b.ch = ch
    Fit(b.what, "Crafting it yourself")
    Fit(b.gap, Paint(X.Signed(ch.gap), ch.gap < 0 and T.bad or T.good))
    Fit(b.sold, X.Many(ch.sold) .. " a day")
    local v, vt = X.Verdict(ch)
    Fit(b.v, v)
    Ink(b.v, ToneOf(vt))
    b:Show()
    cd.spreadsHead:ClearAllPoints() cd.spreadsHead:SetPoint("TOPLEFT", 8, y)
    b:ClearAllPoints() b:SetPoint("TOPLEFT", 8, y - 13)
    y = y - 32
  else
    b.ch = nil
    b:Hide()
  end
  cd.spreadsHead:SetShown(ch and true or false)
  -- what it's used in
  local st = X.st.used
  if st.of ~= g.id then st.of, st.off = g.id, 0 end
  local list = X.UsedIn(d, g.id)
  -- a craft the game hasn't named yet is left out till it has (ItemName asks, and the window is drawn again): the
  -- book is every recipe, so plenty aren't loaded, and a row is never "item 1234"
  if list then
    local named = {}
    for _, e in ipairs(list) do if ItemName(e.id) then named[#named + 1] = e end end
    list = named
  end
  local any = list and #list > 0
  cd.usedHead:SetShown(any and true or false) cd.usedCount:SetShown(any and true or false)
  cd.usedSay:SetShown(any and true or false) cd.used:SetShown(any and true or false)
  if not any then
    cd:SetHeight(-y + 2)
    return
  end
  list = SortList(list, st.sort, st.dir, function(e) return ItemName(e.id) end)
  local up = {}
  for _, e in ipairs(list) do if e.why == "Confirmed" then up[#up + 1] = e end end
  local names = {}
  for k = 1, math.min(2, #up) do names[k] = ItemName(up[k].id) or "?" end
  local say
  if #up == 0 then say = "None of what it's used in is up with its supply falling."
  else
    say = #up .. " of the " .. #list .. " " .. (#up == 1 and "is" or "are") .. " up with supply falling: "
      .. table.concat(names, ", ") .. (#up > 2 and (" and " .. (#up - 2) .. " more") or "")
  end
  cd.usedHead:ClearAllPoints() cd.usedHead:SetPoint("TOPLEFT", 8, y)
  cd.usedCount:ClearAllPoints() cd.usedCount:SetPoint("TOPRIGHT", -8, y - 1)
  Fit(cd.usedCount, Count(math.min(#list, cd.used.n), #list, #list == 1 and "craft" or "crafts"))
  cd.usedSay:ClearAllPoints() cd.usedSay:SetPoint("TOPLEFT", 8, y - 14)
  Fit(cd.usedSay, say)
  Ink(cd.usedSay, #up > 0 and T.good or T.dim)
  cd.used:ClearAllPoints() cd.used:SetPoint("TOPLEFT", 8, y - 32)
  local entries = {}
  for _, e in ipairs(list) do
    local name = ItemName(e.id) or ""
    local good = d.byId[e.id]
    entries[#entries + 1] = {
      cells = { name = { name .. "  " .. Paint(e.skill or "", T.faint) },
                use = { X.Many(e.use), T.dim },
                p = { e.now and (MW.Money(e.now) .. " " .. Paint(X.PctText(e.p), Tone(e.p))) or "-", e.now and T.text or T.faint },
                lp = { X.PctText(e.lp), ListedTone(e.lp) },
                pull = { e.pull and X.Many(e.pull) or "-", e.pull and T.text or T.faint },
                why = { e.why or "-", tone = SIGNAL_TONE[e.why] } },
      tint = e.why == "Confirmed",
      id = e.id,
      pick = function() if good then X.st.sectors.item = e.id Draw() else OpenPage(e.id) end end,
      tip = { name, (e.skill or "") .. ": " .. X.Many(e.use) .. " " .. (ItemName(g.id) or "") .. " a craft"
                .. (e.makes ~= 1 and (", makes " .. X.Many(e.makes)) or "") .. ".",
              e.sold and (X.Many(e.sold) .. " sold a day uses est. " .. X.Many(e.pull) .. ". A ranking, not a count: sales include resellers, and crafters use what they gathered.")
                or "The Forge has no sales for it.",
              e.why and X.Say(e) or "No signal.",
              { good and "Click for its card. Right-click for its page." or "Click for its page.", T.accent } },
    }
  end
  cd.used:Fill(entries)
  cd:SetHeight(-(y - 32) + cd.used:GetHeight() + 6)
end

local function DrawSectors(p, d)
  local st = X.st.sectors
  if st.sector and not AskOf(SEC_ASK, st.q) and not FlagOf(st.q) then
    local found = false
    for _, s in ipairs(d.sectors) do if s.name == st.sector then found = true end end
    if not found then st.sector = nil end
  end
  if not st.q and not st.sector then st.sector = d.sectors[1] and d.sectors[1].name end
  p.chips:Set(st.q)
  p.flagChips:Set(st.q)
  local rows = {}
  for _, s in ipairs(d.sectors) do
    rows[#rows + 1] = {
      cells = { name = { s.name }, chg = { X.Chg(s.chg), Tone(s.chg) }, gold = { X.Gold(s.w), T.dim },
                supply = { X.Span(s.cover), CoverTone(s.cover) }, adv = { s.adv .. " / " .. s.dec, T.faint } },
      on = not st.q and st.sector == s.name, s = s,
      pick = function() st.q, st.sector, st.sort, st.dir, st.item, st.off = nil, s.name, "gold", -1, nil, 0 Draw() end,
      tip = { s.name, s.n .. (s.n == 1 and " good, " or " goods, ") .. X.Gold(s.w) .. " trading a day.",
              "Change " .. X.Chg(s.chg) .. " since yesterday, weighted by gold volume.",
              "Supply: " .. X.Span(s.cover) .. " at the current volume (the bar's line is 12 hours).",
              s.adv .. " up and " .. s.dec .. " down by more than 3%.", { "Click for its goods.", T.accent } },
    }
  end
  p.secs:Fill(rows)
  for _, r in ipairs(p.secs.rows) do
    local s = r.entry and r.entry.s
    if s then
      local cov = s.cover or 0
      r.covBar:SetWidth(math.max(1, math.min(48, cov * 48)))
      Kit.Paint(r.covBar, CoverTone(s.cover))
      local tot = math.max(1, s.adv + s.dec)
      r.advUp:SetWidth(math.max(0.01, 44 * s.adv / tot)) r.advUp:SetShown(s.adv > 0)
      r.advDown:SetWidth(math.max(0.01, 44 * s.dec / tot)) r.advDown:SetShown(s.dec > 0)
    end
  end
  local a = AskOf(SEC_ASK, st.q)
  local fl = FlagOf(st.q)
  local list = {}
  if fl then
    for _, g in ipairs(d.flagged and d.flagged[fl.key] or {}) do list[#list + 1] = g end
  else
    for _, g in ipairs(d.goods) do
      if a and a[4](g) or (not a and g.sec == st.sector) then list[#list + 1] = g end
    end
  end
  list = SortList(Named(list), st.sort, st.dir, function(g) return ItemName(g.id) end)
  p.head:Set(fl and fl.name or a and a[2] or (st.sector or ""), Count(math.min(#list, p.goods.n), #list, #list == 1 and "item" or "items"),
    fl and ((fl.Head and fl.Head() or "") .. " Highest gold volume first.")
    or a and a[3] or "Highest gold volume first. Click a heading to sort.")
  local entries = {}
  for _, g in ipairs(list) do
    entries[#entries + 1] = {
      cells = { name = { Marked(g.id) .. ((a or fl) and ("  " .. Paint(g.sec, T.faint)) or "") },
                now = { MW.Money(g.now), (g.path and g.path.lone and not g.searched) and T.warn or T.dim }, p = { X.PctText(g.p), Tone(g.p) }, sold = { X.Many(g.sold), T.dim },
                cover = { X.Many(g.listed) .. " · " .. X.Span(g.cover), CoverTone(g.cover) },
                why = { g.why or "-", tone = SIGNAL_TONE[g.why] } },
      on = st.item == g.id,
      id = g.id,
      pick = function() st.item = st.item ~= g.id and g.id or nil Draw() end,
      tip = { ItemName(g.id) or "", X.Say(g), { "Click for its card. Right-click for its page.", T.accent } },
    }
  end
  p.goods:Fill(entries)
  local g = st.item and d.byId[st.item]
  if not g then st.item = nil end
  p.card:SetShown(g and true or false)
  if g then CardOf(p, d, g) end
  p.foot:Set("Click a sector for its goods, a heading to sort, a good for its card.",
    "Change: since yesterday, by gold volume. Volume: sold a day. Adv / Dec: over 3% either way.",
    "Supply: listed, and how long that lasts at the current volume. The bar's line is 12 hours.",
    X.Source(d))
  return Flow(p, { { p.chips, 4 }, { p.flagChips, 10 }, { p.secs, 10 }, { p.head, 4 }, { p.card, 8 }, { p.goods, 10 },
    { p.foot, 0 } })
end

---------------------------------------------------------------------------------------------------------------------
-- Chains

local CH_ASK = {
  { "best", "Best spreads", "Positive spread, under 6 hours of supply: the market wants more. Most gold a day first.",
    function(c) return not c.cd and c.gap > 0 and c.cover and c.cover < 0.25 end, "aday", -1 },
  { "widen", "Widening", "Spreads wider than yesterday. Open one to see which price moved.",
    function(c) return not c.cd and c.gap > 0 and c.change and c.change > 0 end, "change", -1 },
  { "narrow", "Narrowing", "Spreads narrower than yesterday. Sell what you've made before it narrows more.",
    function(c) return not c.cd and c.gy and c.gy > 0 and c.change and c.change < 0 end, "change", 1 },
  { "lose", "Negative", "Costs more to make than it sells for. Sell the materials instead.",
    function(c) return not c.cd and c.gap < 0 end, "aday", 1 },
  { "cd", "Cooldowns", "Crafts you can only do every so often.", function(c) return c.cd ~= nil end, "gap", -1 },
}

local function BuildChains(p)
  local st = X.st.chains
  p.chips = Chips(p, "Ask")
  for _, a in ipairs(CH_ASK) do
    p.chips:Add(a[1], a[2], function(k)
      if st.q == k then st.q, st.sort, st.dir = nil, "aday", -1 else st.q, st.sort, st.dir = k, a[5], a[6] end
      st.picked, st.off = nil, 0
      Draw()
    end, a[3])
  end
  -- the professions, like the sectors: click one for its chains
  p.profs = Table(p, {
    { key = "name", label = "Profession", w = 110 },
    -- named for what it is (the owner, 7 Dec 2026: "so what is CHG in like chains ... on its own not sure what it means")
    { key = "chg", label = "Gold/day vs yday", w = 104, align = "RIGHT",
      tip = "What its profitable crafts make a day at today's prices, against the same crafts at yesterday's. Hover a profession for the craft that moved it most." },
    { key = "gold", label = "Gold a day", w = 76, align = "RIGHT" },
    { key = "wn", label = "Wid / Nar", w = 64 },
    { key = "best", label = "Best" },
  }, 6, ROW, st.profs)
  p.head = Head(p)
  -- a chain's card
  local cd = CreateFrame("Frame", nil, p)
  cd:SetSize(IW, 200)
  Kit.Fill(cd, "BACKGROUND", T.white, 0.03)
  Kit.Border(cd, T.line)
  cd.title = Text(cd, "GameFontNormal", IW - 160, "LEFT", T.text)
  cd.title:SetPoint("TOPLEFT", 8, -7)
  cd.vBg = Tex(cd, "ARTWORK", T.dim, 0.18) cd.vBg:SetSize(104, 14) cd.vBg:SetPoint("TOPRIGHT", -32, -5)
  cd.v = Text(cd, "GameFontHighlightSmall", 104, "CENTER", T.dim) cd.v:SetPoint("TOPRIGHT", -32, -6)
  cd.close = Kit.Glyph(cd, "close")
  cd.close:SetPoint("TOPRIGHT", -4, -3)
  cd.close.tip = "Close"
  cd.close:SetScript("OnClick", function() st.picked = nil Draw() end)
  local cw = IW - 16
  local MC = { { "name", "Goes in", cw - 64 - 52 - 104 - 70 - 4 * GAP, "LEFT" }, { "each", "Each", 64, "RIGHT" },
               { "chg", "Chg", 52, "RIGHT" }, { "why", "Signal", 104, "CENTER" }, { "cost", "Cost", 70, "RIGHT" } }
  local x = 0
  for _, c in ipairs(MC) do c.x = x x = x + c[3] + GAP end
  cd.mc = MC
  cd.heads = {}
  for _, c in ipairs(MC) do
    local h = Text(cd, "GameFontNormalSmall", c[3], c[4], T.faint)
    h:SetPoint("TOPLEFT", 8 + c.x, -26)
    Fit(h, c[2]:upper())
  end
  local function Line(y)
    local b = CreateFrame("Button", nil, cd)
    b:SetSize(cw, 14)
    b:SetPoint("TOPLEFT", 8, y)
    b.hi = Kit.Fill(b, "HIGHLIGHT", T.white, 0.05)
    b.cells = {}
    for _, c in ipairs(MC) do
      if c[1] == "why" then b.bg = Tex(b, "ARTWORK", T.dim, 0.18) b.bg:SetSize(c[3], 13) b.bg:SetPoint("LEFT", c.x, 0) end
      local t = Text(b, "GameFontHighlightSmall", c[3], c[4], T.text)
      t:SetPoint("LEFT", c.x, 0)
      b.cells[c[1]] = t
    end
    b:SetScript("OnClick", function(self) if self.id then OpenPage(self.id) end end)
    b:SetScript("OnEnter", function(self)
      if not self.id then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(ItemName(self.id) or "", 1, 1, 1)
      if self.say then GameTooltip:AddLine(self.say, T.dim[1], T.dim[2], T.dim[3], true) end
      GameTooltip:AddLine("Click for its page.", T.accent[1], T.accent[2], T.accent[3])
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
  end
  cd.mats = {}
  for i = 1, 8 do cd.mats[i] = Line(0) end
  cd.out = Line(0)
  cd.sep = Tex(cd, "ARTWORK", T.line) cd.sep:SetHeight(1)
  cd.spreadL = Text(cd, "GameFontHighlight", cw - 120, "LEFT", T.text)
  cd.spreadR = Text(cd, "GameFontHighlight", 116, "RIGHT", T.text)
  cd.bars = {}
  for i, label in ipairs({ "Volume", "Supply" }) do
    local b = {}
    b.label = Text(cd, "GameFontNormalSmall", 70, "LEFT", T.faint)
    Fit(b.label, label:upper())
    b.back = Tex(cd, "ARTWORK", T.line) b.back:SetSize(cw - 150, 6)
    b.bar = Tex(cd, "OVERLAY", i == 1 and T.accent or T.blue) b.bar:SetSize(1, 6)
    b.n = Text(cd, "GameFontHighlightSmall", 70, "RIGHT", T.text)
    cd.bars[i] = b
  end
  cd.notes = {}
  for i = 1, 3 do cd.notes[i] = Text(cd, "GameFontHighlightSmall", cw, "LEFT", T.dim) end
  p.card = cd
  p.list = Table(p, {
    -- each heading says what it is (the owner, 7 Dec 2026: "the tooltip does not really help in the sense that what is
    -- in out spread etc")
    { key = "out", label = "Chain", sort = "name", first = 1, tip = "What's made, and under it what goes into one craft." },
    { key = "cin", label = "In", w = 48, align = "RIGHT", sort = "cin", tip = "What one craft's materials cost at today's prices." },
    { key = "oout", label = "Out", w = 48, align = "RIGHT", sort = "oout", tip = "What one craft makes, at today's price." },
    { key = "gap", label = "Spread", w = 70, align = "RIGHT", sort = "gap",
      tip = "Out less In: what one craft earns, before the auction house's 5% cut. Under it, yesterday's." },
    { key = "change", label = "vs yday", w = 58, align = "RIGHT", sort = "change",
      tip = "Spread per craft against yesterday's prices: what it sells for less what goes in." },
    { key = "vol", label = "Vol", w = 60, align = "RIGHT", sort = "sold",
      tip = "How many of it sell a day, and under it how long what's listed lasts at that rate." },
    { key = "aday", label = "Gold a day", w = 96, badge = true, sort = "aday",
      tip = "The spread times what sells a day: what the whole market makes on it, not you alone. The tag is its verdict." },
  }, 8, ROW2, st)
  p.foot = Foot(p, 4)
end

local function ChainCard(p, d, ch)
  local cd = p.card
  local cw = IW - 16
  Fit(cd.title, MadeName(ch) or "")
  local v, vt = X.Verdict(ch)
  Fit(cd.v, v) Ink(cd.v, ToneOf(vt)) Kit.Paint(cd.vBg, ToneOf(vt), 0.18)
  local y = -40
  local notes = {}
  for i, b in ipairs(cd.mats) do
    local m = ch.mats[i]
    if m then
      local g = not m.vendor and d.Good(m.id) or nil
      local p_ = m.vendor and 0 or Pct(m.now, m.was)
      local why = m.vendor and "Vendor" or (g and g.why) or "No signal"
      b.id, b.say = m.id, g and g.why and X.SAY[g.why] or nil
      Fit(b.cells.name, (m.n > 1 and (m.n .. " ") or "") .. (ItemName(m.id) or "?"))
      Fit(b.cells.each, MW.Money(m.now)) Ink(b.cells.each, T.dim)
      Fit(b.cells.chg, m.vendor and "-" or X.PctText(p_)) Ink(b.cells.chg, Tone(p_))
      local tone = ToneOf(SIGNAL_TONE[g and g.why])
      Fit(b.cells.why, why) Ink(b.cells.why, tone) Kit.Paint(b.bg, tone, 0.18)
      Fit(b.cells.cost, MW.Money(m.now * m.n)) Ink(b.cells.cost, T.blue)
      b:ClearAllPoints() b:SetPoint("TOPLEFT", 8, y) y = y - 15
      b:Show()
      local nm = ItemName(m.id)
      if g and g.why == "Confirmed" and nm then notes[#notes + 1] = nm .. " is in a confirmed rally (" .. X.PctText(g.p) .. ", supply down), so this costs more to make." end
      if g and g.why == "Diverging" and nm then notes[#notes + 1] = nm .. " is " .. X.PctText(g.p) .. " but diverging: supply is up too. It may come back down." end
    else
      b.id = nil
      b:Hide()
    end
  end
  if #ch.mats > #cd.mats then
    table.insert(notes, 1, (#ch.mats - #cd.mats) .. " more material" .. (#ch.mats - #cd.mats == 1 and "" or "s") .. " not listed here, counted in the cost.")
  end
  local og = d.Good(ch.id)
  local ob = cd.out
  ob.id, ob.say = ch.id, og and og.why and X.SAY[og.why] or nil
  local op = og and og.p
  Fit(ob.cells.name, "Comes out: " .. (MadeName(ch) or ""))
  Fit(ob.cells.each, MW.Money(ch.oout / ch.made)) Ink(ob.cells.each, T.dim)
  Fit(ob.cells.chg, X.PctText(op)) Ink(ob.cells.chg, Tone(op))
  local otone = ToneOf(SIGNAL_TONE[og and og.why])
  Fit(ob.cells.why, og and og.why or "No signal") Ink(ob.cells.why, otone) Kit.Paint(ob.bg, otone, 0.18)
  Fit(ob.cells.cost, MW.Money(ch.oout)) Ink(ob.cells.cost, T.accent)
  ob:ClearAllPoints() ob:SetPoint("TOPLEFT", 8, y - 2) y = y - 18
  cd.sep:ClearAllPoints() cd.sep:SetPoint("TOPLEFT", 8, y) cd.sep:SetWidth(cw)
  y = y - 4
  cd.spreadL:ClearAllPoints() cd.spreadL:SetPoint("TOPLEFT", 8, y)
  Fit(cd.spreadL, "Spread a craft  " .. Paint("yesterday " .. X.Signed(ch.gy), T.faint))
  cd.spreadR:ClearAllPoints() cd.spreadR:SetPoint("TOPRIGHT", -8, y)
  Fit(cd.spreadR, X.Signed(ch.gap)) Ink(cd.spreadR, ch.gap < 0 and T.bad or T.good)
  y = y - 20
  local top = math.max(ch.sold or 0, ch.listed or 0, 1)
  for i, b in ipairs(cd.bars) do
    local n = i == 1 and ch.sold or ch.listed
    b.label:ClearAllPoints() b.label:SetPoint("TOPLEFT", 8, y)
    b.back:ClearAllPoints() b.back:SetPoint("TOPLEFT", 80, y - 3)
    b.bar:ClearAllPoints() b.bar:SetPoint("TOPLEFT", 80, y - 3)
    b.bar:SetWidth(math.max(1, (cw - 150) * (n or 0) / top))
    b.n:ClearAllPoints() b.n:SetPoint("TOPRIGHT", -8, y)
    Fit(b.n, n and (MW.Commas(Round(n)) .. (i == 1 and " a day" or " listed")) or "-")
    y = y - 14
  end
  if ch.cover and ch.cover < 0.25 then notes[#notes + 1] = "Only " .. X.Span(ch.cover) .. " of supply against a volume of " .. MW.Commas(Round(ch.sold)) .. " a day." end
  if ch.cover and ch.cover > X.OVER then notes[#notes + 1] = X.Span(ch.cover) .. " of supply already listed. Making more adds to the overstock." end
  if og and og.why and ItemName(ch.id) then notes[#notes + 1] = ItemName(ch.id) .. ": " .. X.SAY[og.why] end
  y = y - 2
  for i, t in ipairs(cd.notes) do
    if notes[i] then
      t:ClearAllPoints() t:SetPoint("TOPLEFT", 8, y) y = y - 13
      Fit(t, notes[i])
      t:Show()
    else
      t:Hide()
    end
  end
  cd:SetHeight(-y + 6)
end

local function DrawChains(p, d)
  local st = X.st.chains
  if not d.chains then
    p.chips:Hide() p.profs:Hide() p.list:Hide() p.card:Hide()
    p.head:Set("Needs Craftwright", "", "Chains come from Craftwright's book of recipes. Turn it on to see them.")
    p.foot:Set(X.Source(d))
    return Flow(p, { { p.head, 8 }, { p.foot, 0 } })
  end
  p.chips:Show() p.profs:Show() p.list:Show()
  local profs = d.profs or {}
  if st.prof and not AskOf(CH_ASK, st.q) then
    local found = false
    for _, pr in ipairs(profs) do if pr.name == st.prof then found = true end end
    if not found then st.prof = nil end
  end
  if not st.q and not st.prof then st.prof = profs[1] and profs[1].name end
  p.chips:Set(st.q)
  local rows = {}
  for _, pr in ipairs(profs) do
    local best = pr.best and MadeName(pr.best)
    rows[#rows + 1] = {
      cells = { name = { pr.name }, chg = { X.Chg(pr.chg), Tone(pr.chg) }, gold = { X.Gold(pr.w), T.dim },
                wn = { pr.wid .. " / " .. pr.nar, T.faint }, best = { best or "-", best and T.dim or T.faint } },
      on = not st.q and st.prof == pr.name,
      pick = function() st.q, st.prof, st.sort, st.dir, st.picked, st.off = nil, pr.name, "aday", -1, nil, 0 Draw() end,
      tip = { pr.name, pr.n .. (pr.n == 1 and " chain, " or " chains, ") .. pr.pos .. " with a positive spread: " .. X.Gold(pr.w) .. " a day across the market.",
              "Gold a day " .. X.Chg(pr.chg) .. " against the same crafts at yesterday's prices.",
              pr.mover and ("Moved most by " .. (MadeName(pr.mover) or "?") .. ": " .. (pr.moved < 0 and "-" or "+") .. (math.abs(pr.moved) >= 10000 and X.Gold(math.abs(pr.moved)) or MW.Money(Round(math.abs(pr.moved)))) .. " a day.") or "Nothing moved since yesterday.",
              pr.wid .. " widening and " .. pr.nar .. " narrowing since yesterday.",
              best and ("Best: " .. best .. ", " .. X.Signed(pr.best.aday) .. " a day.") or "None with a positive spread.",
              { "Click for its chains.", T.accent } },
    }
  end
  p.profs:Fill(rows)
  local a = AskOf(CH_ASK, st.q)
  local list = {}
  for _, c in ipairs(d.chains) do
    if (a and a[4](c)) or (not a and not c.cd and c.skill == st.prof) then
      if MadeName(c) then list[#list + 1] = c end
    end
  end
  list = SortList(list, st.sort, st.dir, function(c) return ItemName(c.id) end)
  p.head:Set(a and a[2] or (st.prof or "Every chain"), Count(math.min(#list, p.list.n), #list, #list == 1 and "chain" or "chains"),
    a and a[3] or "Most gold a day first: the spread times the volume.")
  local entries = {}
  for _, c in ipairs(list) do
    local v, vt = X.Verdict(c)
    entries[#entries + 1] = {
      cells = { out = { MadeName(c) .. (a and c.skill and ("  " .. Paint(c.skill, T.faint)) or ""), T.text, MatsIn(c) },
                cin = { MW.Money(c.cin), T.blue }, oout = { MW.Money(c.oout), T.accent },
                gap = { X.Signed(c.gap), c.gap < 0 and T.bad or (c.change and c.change > 0) and T.good or T.text, "yday " .. X.Signed(c.gy) },
                change = { X.Signed(c.change), Tone(c.change) },
                vol = { X.Many(c.sold) .. " a day", T.dim, X.Span(c.cover) .. " supply", CoverTone(c.cover) },
                aday = { v, nil, X.Signed(c.aday) .. " a day", tone = vt } },
      on = st.picked == c.id,
      id = c.id,
      pick = function() st.picked = st.picked ~= c.id and c.id or nil Draw() end,
      tip = X.ChainTip(c, MadeName(c)),
    }
  end
  p.list:Fill(entries)
  local ch = st.picked and d.chainOf[st.picked]
  if not ch then st.picked = nil end
  p.card:SetShown(ch and true or false)
  if ch then ChainCard(p, d, ch) end
  p.foot:Set("Click a profession for its chains, a chain for what each material costs, a heading to sort.",
    "Spread: what comes out less what goes in at today's prices, before the auction house's cut.",
    "vs yday: the spread per craft against yesterday's. Gold a day: the spread times the volume.",
    X.Source(d))
  return Flow(p, { { p.chips, 10 }, { p.profs, 10 }, { p.head, 4 }, { p.card, 8 }, { p.list, 10 }, { p.foot, 0 } })
end

---------------------------------------------------------------------------------------------------------------------
-- Movers

local function BuildMovers(p)
  local st = X.st.movers
  p.sides = Chips(p, "Show")
  p.sides:Add("up", "Top gainers", function() st.side, st.sort, st.dir, st.why, st.off = "up", "moved", -1, nil, 0 Draw() end)
  p.sides:Add("down", "Top losers", function() st.side, st.sort, st.dir, st.why, st.off = "down", "moved", 1, nil, 0 Draw() end)
  p.whys = Chips(p, "Signal")
  p.whyB = {}
  for i = 1, 3 do
    p.whyB[i] = p.whys:Add(i, ({ "All", "Confirmed", "Oversupplied" })[i], function(k)
      local W_ = st.side == "up" and { "Confirmed", "Diverging" } or { "Markdown", "Oversupplied" }
      st.why, st.off = k > 1 and W_[k - 1] or nil, 0
      Draw()
    end)
  end
  p.head = Head(p)
  p.list = Table(p, {
    { key = "name", label = "Good", sort = "name", first = 1 },
    { key = "p", label = "Chg", w = 96, align = "RIGHT", sort = "p" },
    { key = "lp", label = "Supply", w = 88, align = "RIGHT", sort = "lp" },
    { key = "sold", label = "Volume", w = 52, align = "RIGHT", sort = "sold" },
    { key = "moved", label = "Gold vol", w = 64, align = "RIGHT", sort = "moved" },
    { key = "why", label = "Signal", w = 92, badge = true, sort = "why", first = 1 },
  }, 8, ROW2, st)
  local box = CreateFrame("Frame", nil, p)
  box:SetSize(IW, 20 + 6 * 15)
  Kit.Fill(box, "BACKGROUND", T.white, 0.03)
  Kit.Border(box, T.line)
  box.top = Tex(box, "ARTWORK", T.warn) box.top:SetHeight(2) box.top:SetPoint("TOPLEFT") box.top:SetPoint("TOPRIGHT")
  box.head = Text(box, "GameFontNormalSmall", IW - 16, "LEFT", T.faint)
  box.head:SetPoint("TOPLEFT", 8, -7)
  Fit(box.head, "SHORT SUPPLY: UNDER 2 HOURS")
  box.rows = {}
  for i = 1, 6 do
    local b = CreateFrame("Button", nil, box)
    b:SetSize(IW - 16, 14)
    b:SetPoint("TOPLEFT", 8, -22 - (i - 1) * 15)
    b.hi = Kit.Fill(b, "HIGHLIGHT", T.white, 0.05)
    b.name = Text(b, "GameFontHighlightSmall", IW - 16 - 220, "LEFT", T.text)
    b.name:SetPoint("LEFT", 0, 0)
    b.what = Text(b, "GameFontHighlightSmall", 216, "RIGHT", T.warn)
    b.what:SetPoint("RIGHT", 0, 0)
    b:SetScript("OnClick", function(self) if self.id then OpenPage(self.id) end end)
    Kit.Tip(b, "Short supply", { "Listed against what sells a day: list some and they go. Click for its page." })
    box.rows[i] = b
  end
  p.box = box
  p.foot = Foot(p, 4)
end

local function DrawMovers(p, d)
  local st = X.st.movers
  p.sides:Set(st.side)
  local W_ = st.side == "up" and { "Confirmed", "Diverging" } or { "Markdown", "Oversupplied" }
  if st.why and st.why ~= W_[1] and st.why ~= W_[2] then st.why = nil end
  for i, b in ipairs(p.whyB) do
    b:SetLabel(i == 1 and "All" or W_[i - 1])
    b:SetOn((i == 1 and not st.why) or (i > 1 and st.why == W_[i - 1]))
  end
  local list = {}
  for _, g in ipairs(d.goods) do
    if g.moved and (g.listed or 0) >= X.MOVER_LISTED and (st.side == "up" and g.moved > 0 or st.side == "down" and g.moved < 0)
       and (not st.why or g.why == st.why) then
      list[#list + 1] = g
    end
  end
  list = SortList(Named(list), st.sort, st.dir, function(g) return ItemName(g.id) end)
  local title = (st.side == "up" and "Top gainers" or "Top losers") .. (st.why and (": " .. st.why:lower()) or "")
  local say = st.why and X.SAY[st.why] or (st.side == "up" and "Up since yesterday, by gold volume. Pick a signal to split confirmed rallies from divergences."
    or "Down since yesterday, by gold volume. Pick a signal to split markdowns from oversupply.")
  p.head:Set(title, Count(math.min(#list, p.list.n), #list, #list == 1 and "good" or "goods"), say)
  local entries = {}
  for _, g in ipairs(list) do
    local lTone = not g.lp and T.dim or Under(g.lp, X.SUPPLY_MOVE) and T.good or Over(g.lp, X.SUPPLY_MOVE) and T.blue or T.faint
    entries[#entries + 1] = {
      cells = { name = { Marked(g.id), T.text, g.sec .. " · " .. X.Many(g.sold) .. " a day" },
                p = { MW.Money(g.now) .. " " .. Paint(X.PctText(g.p), Tone(g.p)), T.text, "yday " .. (g.was and MW.Money(g.was) or "-") },
                lp = { X.Many(g.listed) .. " " .. Paint(X.PctText(g.lp), lTone), T.text, "yday " .. X.Many(g.ly) },
                sold = { X.Many(g.sold), T.dim },
                -- under 1g in silver and copper: whole gold said "+0g"
                moved = { math.abs(g.moved) >= 10000 and ((g.moved > 0 and "+" or "-") .. X.Gold(math.abs(g.moved))) or X.Signed(g.moved), Tone(g.p) },
                why = { g.why or "No signal", tone = SIGNAL_TONE[g.why] } },
      id = g.id,
      pick = function() OpenPage(g.id) end,
      tip = { ItemName(g.id) or "", X.Say(g),
              "Gold vol: " .. MW.Money(math.abs(g.now - g.was)) .. " a unit times " .. X.Many(g.sold) .. " sold a day.",
              { "Click for its page.", T.accent } },
    }
  end
  p.list:Fill(entries)
  local thin = {}
  for _, g in ipairs(d.goods) do if g.cover and g.cover < X.SHORT and ItemName(g.id) then thin[#thin + 1] = g end end
  table.sort(thin, function(a, b) if a.cover ~= b.cover then return a.cover < b.cover end return a.id < b.id end)
  for i, b in ipairs(p.box.rows) do
    local g = thin[i]
    if g then
      b.id = g.id
      Fit(b.name, ItemName(g.id) .. "  " .. Paint(MW.Money(g.now), T.faint))
      Fit(b.what, MW.Commas(g.listed) .. " up, " .. MW.Commas(Round(g.sold)) .. " sell a day")
      b:Show()
    else
      b.id = nil
      b:Hide()
    end
  end
  p.box:SetHeight(22 + math.max(1, math.min(#thin, 6)) * 15 + 4)
  p.box:SetShown(#thin > 0)
  p.foot:Set("Gold vol: the change in price times the volume, so a small move on something busy",
    "outranks a big one on something nobody buys. Supply: listed now, against yesterday.",
    "Click a heading to sort, a good for its page.",
    X.Source(d))
  return Flow(p, { { p.sides, 6 }, { p.whys, 10 }, { p.head, 4 }, { p.list, 10 }, { p.box, 10 }, { p.foot, 0 } })
end

---------------------------------------------------------------------------------------------------------------------

-- where the figures are from: "From the Forge: 100 scans over 2 days, 3 hours ago."
function X.Source(d)
  local br = MW.Brain
  local f = MarketwrightDB and type(MarketwrightDB.forge) == "table" and MarketwrightDB.forge[MW.MarketKey()]
  local at = (br and tonumber(br.at)) or (f and tonumber(f.at))
  local what = (br and tonumber(br.scans)) and (br.scans .. " scans" .. ((tonumber(br.days) or 0) > 0 and (" over " .. br.days .. (br.days == 1 and " day" or " days")) or "")) or "every copy's scans"
  -- over 3 days old: its age first, in yellow (the owner, 11 Dec 2026: kept in use, but say how old)
  local old = MW.ForgeOld and MW.ForgeOld()
  if old then return Paint("Forge: " .. old .. ".", T.warn) .. " From " .. what .. ". Days run on UTC." end
  return "From the Forge: " .. what .. (at and (", " .. MW.Ago(at)) or "") .. ". Days run on UTC."
end

local TABS = { { "sectors", "Sectors" }, { "chains", "Chains" }, { "movers", "Movers" } }

local function Build()
  wf = Kit.Window("MarketwrightMarket", W, 400, "Market")
  -- a place on screen: Kit.Window gives none, and a frame with none isn't drawn (6 Dec 2026: "/mw market" did nothing)
  wf:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -60, -60)   -- to the right, so an item's page has room beside it
  Kit.ScaleGrip(wf, "market")   -- its corner: bigger or smaller, kept for next time
  wf.tabs = {}
  local x = -34
  for i = #TABS, 1, -1 do
    local key, label = TABS[i][1], TABS[i][2]
    local b = Kit.Button(wf.head, 64, 20, label)
    b:SetPoint("RIGHT", x, 0)
    x = x - 68
    b:SetScript("OnClick", function() X.tab = key Draw() end)
    wf.tabs[key] = b
  end
  wf.panels = {}
  for _, k in ipairs({ "sectors", "chains", "movers" }) do
    local p = CreateFrame("Frame", nil, wf)
    p:SetPoint("TOPLEFT", 0, -34)
    p:SetSize(W, 100)
    wf.panels[k] = p
  end
  BuildSectors(wf.panels.sectors)
  BuildChains(wf.panels.chains)
  BuildMovers(wf.panels.movers)
  wf.empty = Text(wf, "GameFontHighlightSmall", IW, "LEFT", T.dim)
  wf.empty:SetPoint("TOPLEFT", P, -48)
  wf.empty2 = Text(wf, "GameFontHighlightSmall", IW, "LEFT", T.faint)
  wf.empty2:SetPoint("TOPLEFT", P, -64)
end

function X.Draw()
  if not wf then return end
  local d = X.last
  for key, b in pairs(wf.tabs) do b:SetOn(key == X.tab) end
  for key, p in pairs(wf.panels) do p:SetShown(d ~= nil and key == X.tab) end
  wf.empty:SetShown(d == nil) wf.empty2:SetShown(d == nil)
  if not d then
    if X.why == "guild" then
      Fit(wf.empty, "The market window works on the Forge PC only.")
      Fit(wf.empty2, "This copy gets the Forge's sales figures, not its day-by-day prices.")
    elseif X.why == "days" then
      Fit(wf.empty, "The Forge hasn't sent its day-by-day figures yet.")
      Fit(wf.empty2, "They come with its next answer: /reload once it has sent one.")
    else
      Fit(wf.empty, "No figures from the Forge yet.")
      Fit(wf.empty2, "The market is read from the Forge: every copy's scans, not this PC's alone.")
    end
    wf:SetHeight(96)
    return
  end
  local p = wf.panels[X.tab]
  local h
  if X.tab == "chains" then h = DrawChains(p, d) elseif X.tab == "movers" then h = DrawMovers(p, d) else h = DrawSectors(p, d) end
  p:SetHeight(h)
  wf:SetHeight(34 + h)
end

function X.Show(tab)
  if not wf then Build() end
  if tab then X.tab = tab end
  local ok, d, why = pcall(X.Compute)
  if not ok then MW.Log("market error: %s", tostring(d)) d, why = nil, "error" end
  X.last, X.why = d, why
  X.Draw()
  wf:Show()
  wf:Raise()
end

function X.Shown() return wf and wf:IsShown() or false end

-- A newer price has come while the window is open (a full scan, yours or a guildmate's, or a search of your own):
-- worked out again and drawn, where it is, a moment later and at most every X.REFRESH seconds. Until 8 Dec 2026 it
-- was worked out only when opened: The Big One was searched with the window up and its row kept the price from an
-- hour before. Not for Marketwright's own searches in the background: working the window out takes about a sixth of
-- a second on 7,000 items, and those come every few seconds; their prices are in at the next scan or search of yours.
X.REFRESH = 5
local refreshAt, refreshing = nil, false
function X.Refresh()
  if refreshing or not X.Shown() then return end
  refreshing = true
  local wait = math.max(0.5, (refreshAt or -math.huge) + X.REFRESH - GetTime())
  local function go()
    refreshing = false
    if not X.Shown() then return end
    refreshAt = GetTime()
    local ok, d, why = pcall(X.Compute)
    if not ok then MW.Log("market error: %s", tostring(d)) return end
    X.last, X.why = d, why
    X.Draw()
  end
  if C_Timer and C_Timer.After then C_Timer.After(wait, go) else go() end
end
local seenScan
if MW.OnUpdate then
  MW.OnUpdate(function()
    local _, _, _, at = MW.Scanned(0)
    if at ~= seenScan then seenScan = at X.Refresh() end
  end)
end
if MW.OnLook then
  MW.OnLook(function(_, how)
    -- yours: Marketwright's own wait while you browse or search (AH.UserQuiet), so a search then is one you made
    if how == "search" and MW.AH and MW.AH.UserQuiet and MW.AH.UserQuiet() then X.Refresh() end
  end, "market")
end
function X.Frame() return wf end

-- a name the window was waiting on has come: drawn again, once for a burst of them
local redraw = false
local ev = CreateFrame("Frame")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:SetScript("OnEvent", function(_, _, id)
  if not (id and X.waiting[id]) then return end
  X.waiting[id] = nil
  if redraw or not X.Shown() then return end
  redraw = true
  local function again() redraw = false if X.Shown() then X.Draw() end end
  if C_Timer and C_Timer.After then C_Timer.After(0.3, again) else again() end
end)
