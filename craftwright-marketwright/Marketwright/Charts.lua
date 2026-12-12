-- An item's page, decision first: three cards (sell, craft or buy, flip or cheap now), where the price sits with what's
-- listed piled along it, how many sell each day this week and each 3 hours of the last 2 days (the Forge's counts when
-- it has them), how fast it sells and yours, and its price; its days as a table and its words under Table; and your own
-- sales this week. Open one: right-click an item in the auction house window (Blizzard's or Hammerprice's),
-- Ctrl+right-click an item anywhere else (bags, chat links, other windows), or /mw price <item link or name>.
--
--   Marketwright.Charts.Show(id, opts, mode)   mode: "week" (the page, its price by day), "days" (the page, its price
--                                          over the last 3 days), "table", or "writ" (an item a writ wants and the
--                                          writ side by side, on either's page); none: the one shown last. opts, all
--                                          optional: line1 (the line under the title); ids (other items cost needs
--                                          prices of); cost(price), materials cost each from price(id) -> lowest,
--                                          typical at that point; anchor (a frame to sit under)
--   Marketwright.Charts.ShowMySales(anchor)
--   Marketwright.Charts.Panel(id, opts)    the figures an item's page shows, worked out
--   Marketwright.Charts.Week(id, opts), Blocks(id, opts), MyWeek()   the figures behind them
--   Marketwright.Charts.Find(text)         an item id from a link, an id, or a name
--   Marketwright.Charts.Shown()

local MW = Marketwright
local I = MW.I
local C = {}
MW.Charts = C

C.WEEK = 7
C.BLOCK = 6 * 3600   -- the 3-day view: 12 blocks of 6 hours, from 12a, 6a, 12p, 6p your time
C.BLOCKS = 12
C.BLOCK3 = 3 * 3600  -- sold each 3 hours: the last 2 days, 16 blocks from 12a, 3a, 6a ... your time
C.BLOCKS3 = 16

local waiting = {}   -- items the page shown has no name from the game for yet; drawn again when one comes (below)
local function ItemName(id)
  local name
  if C_Item and C_Item.GetItemNameByID then name = C_Item.GetItemNameByID(id) end
  if not name and GetItemInfo then name = GetItemInfo(id) end
  -- not loaded yet this session (the owner's page said "Item 11590", 10 Dec 2026): the name Marketwright kept, and
  -- the game asked for it
  if not name and id then
    waiting[id] = true
    local d = MW.Flips and MW.Flips.DB and MW.Flips.DB()
    name = d and d.names and d.names[id]
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  end
  return name
end
C.ItemName = ItemName

-- An item from a link ("item:123"), an id, or a name (exact first, then the first that contains it).
function C.Find(text)
  text = tostring(text or "")
  local id = tonumber(text:match("item:(%d+)")) or tonumber(text:match("^%s*(%d+)%s*$"))
  if id then return id end
  local q = text:lower():gsub("^%s+", ""):gsub("%s+$", "")
  if q == "" then return nil end
  if C_Item and C_Item.GetItemInfoInstant then
    local ok, found = pcall(C_Item.GetItemInfoInstant, text)
    if ok and found then return found end
  end
  local m = I.Market()
  local ids, seen = {}, {}
  for iid in pairs(I.Items()) do ids[#ids + 1] = iid seen[iid] = true end
  for iid in pairs(m and m.hist or {}) do if not seen[iid] then ids[#ids + 1] = iid end end
  table.sort(ids)
  local part
  for _, iid in ipairs(ids) do
    local name = ItemName(iid)
    if name then
      local low = name:lower()
      if low == q then return iid end
      if not part and low:find(q, 1, true) then part = iid end
    end
  end
  return part
end

-- Your sales of an item from the auction house's mail, these days.
local function MySales(id, fromDay, toDay)
  local inv = MW.Inventory
  if not (inv and inv.Sales) then return {} end
  local name = ItemName(id)
  local out = {}
  for _, sale in ipairs(inv.Sales(fromDay, toDay)) do
    if sale.id == id or (name and sale.name == name) then out[#out + 1] = sale end
  end
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- The figures

-- An item's week: { days = { { day, sold (a day's worth, from the hours scanned), counted, hours, low, typical, cost,
-- mine (how many of yours sold), net (what they brought) } }, sold, hours, mine, net }.
function C.Week(id, opts)
  opts = opts or {}
  local today = MW.Today()
  local mine = {}
  for _, sale in ipairs(MySales(id, today - C.WEEK + 1, today)) do
    local d = I.DayOf(sale.t)
    local e = mine[d] or { n = 0, net = 0 }
    e.n, e.net = e.n + (sale.n or 1), e.net + (sale.net or 0)
    mine[d] = e
  end
  local out = { days = {}, sold = 0, hours = 0, mine = 0, net = 0 }
  for d = today - C.WEEK + 1, today do
    local counted, weighed, hours = MW.SalesDay(id, d)
    local low, typ = MW.PriceOn(id, d)
    local cost
    if low and opts.cost then cost = opts.cost(function(x) return MW.PriceOn(x, d) end) end
    local e = {
      day = d, counted = counted, hours = hours, sold = (hours >= 1 and weighed > 0) and counted / weighed * 24 or nil,
      low = low, typical = typ, cost = cost,
      mine = mine[d] and mine[d].n or 0, net = mine[d] and mine[d].net or 0,
    }
    out.days[#out.days + 1] = e
    out.sold, out.hours = out.sold + counted, out.hours + hours
    out.mine, out.net = out.mine + e.mine, out.net + e.net
  end
  return out
end

-- An item's prices from `from` on: at each scan kept through the day (Marketwright keeps the newest of each 3 hours,
-- 80 hours) and each search of it. { { t, low, typical, cost } }, oldest first; low nil: not listed in that scan.
-- Materials' prices carry over from the scan before when a search is newer.
function C.Points(id, from, opts)
  local m = I.Market()
  local ids = { id }
  for _, x in ipairs(opts and opts.ids or {}) do if x ~= id then ids[#ids + 1] = x end end
  local events = {}
  for _, e in pairs(m and m.intra or {}) do events[#events + 1] = { t = e.t, snap = e } end
  for _, l in ipairs(m and m.looks and m.looks[id] or {}) do events[#events + 1] = { t = l[1], look = l } end
  table.sort(events, function(a, b) return a.t < b.t end)
  local cur = {}
  local function price(x) local p = cur[x] if p then return p[1], p[2] end end
  local out = {}
  for _, ev in ipairs(events) do
    if ev.snap then
      local text = I.Unpack(ev.snap.enc, ev.snap.data)
      text = text and ("\n" .. text .. "\n") or "\n"
      for _, x in ipairs(ids) do
        local key = "\n" .. x .. ","
        local at = text:find(key, 1, true)
        local low, typ
        if at then low, typ = text:match("^(%d+),(%d+)", at + #key) end
        cur[x] = low and { tonumber(low), tonumber(typ) } or nil
      end
    else
      cur[id] = { ev.look[2], ev.look[3] or ev.look[2] }
    end
    if ev.t >= from then
      local p = cur[id]
      out[#out + 1] = { t = ev.t, low = p and p[1], typical = p and p[2],
                        cost = p and opts and opts.cost and opts.cost(price) or nil }
    end
  end
  return out
end

-- The stretches between two scans (yours and guildmates', kept a week) that end after `from`: { a, b, sold }.
local spanCache = {}
local function Spans(from)
  local m = I.Market()
  local out, live = {}, {}
  for pid, pr in pairs(m and m.pairs or {}) do
    if pr.a and pr.b and pr.b > from and pr.b > pr.a then
      local key = pid .. "@" .. pr.a .. "-" .. pr.b
      live[key] = true
      local sold = spanCache[key]
      if not sold then
        local text = I.Unpack(pr.enc, pr.data)
        sold = text and I.SoldFromText(text) or {}
        spanCache[key] = sold
      end
      out[#out + 1] = { a = pr.a, b = pr.b, sold = sold }
    elseif pr.a and pr.b then
      live[pid .. "@" .. pr.a .. "-" .. pr.b] = true
    end
  end
  -- a pair no longer kept (they go after a week): its sales forgotten too, or a long session only grew this
  for key in pairs(spanCache) do if not live[key] then spanCache[key] = nil end end
  return out
end

-- Where the block holding t starts: 12a, 6a, 12p or 6p your time (size: seconds a block, C.BLOCK unless given).
local function BlockStart(t, size)
  local bh = (size or C.BLOCK) / 3600
  local h, mi, se = tonumber(date("%H", t)), tonumber(date("%M", t)), tonumber(date("%S", t))
  local c = t - ((h % bh) * 3600 + mi * 60 + se)
  -- on the days the clock goes back or ahead, the hour on it is off by one from the time gone: put it right
  local ch = tonumber(date("%H", c))
  if ch % bh ~= 0 then
    for _, shift in ipairs({ 3600, -3600 }) do
      local c2 = c + shift
      if c2 <= t and tonumber(date("%H", c2)) % bh == 0 and date("%M%S", c2) == "0000" then return c2 end
    end
  end
  return c
end
C.BlockStart = BlockStart

-- An item's last 3 days in 6-hour blocks (opts.block, opts.blocks: another size and count): { start, now, size, blocks = { { t, hours (how long; the last one: so far),
-- sold (about how many, nil: no scans then), mine, cover (hours seen) } }, prices = C.Points, sold, mine, net }. Sold
-- in a block: the rate from the stretches that cover it (averaged where they overlap), over the whole block.
-- opts.noPrices: without prices (C.Points unpacks every scan kept through the day), for a caller after the blocks only.
function C.Blocks(id, opts)
  local now = I.Now()
  local size, count = opts and opts.block or C.BLOCK, opts and opts.blocks or C.BLOCKS
  local starts = { BlockStart(now, size) }
  for k = 2, count do starts[k] = BlockStart(starts[k - 1] - 1, size) end   -- back a block at a time (clock changes too)
  local list = {}
  for k = count, 1, -1 do list[#list + 1] = starts[k] end
  local start = list[1]
  local out = { start = start, now = now, size = size, blocks = {}, sold = 0, mine = 0, net = 0 }
  for k, t0 in ipairs(list) do
    local t1 = list[k + 1] or now
    out.blocks[k] = { t = t0, hours = (t1 - t0) / 3600, mine = 0 }
  end
  local d0 = I.DayOf(start)
  for _, sale in ipairs(MySales(id, d0, d0 + 4)) do
    if sale.t >= start and sale.t <= now then
      local k = #list
      while k > 1 and sale.t < list[k] do k = k - 1 end
      local b = out.blocks[k]
      b.mine = b.mine + (sale.n or 1)
      out.mine, out.net = out.mine + (sale.n or 1), out.net + (sale.net or 0)
    end
  end
  local spans = Spans(start)
  for k, b in ipairs(out.blocks) do
    local h0, h1 = b.t, list[k + 1] or now
    local sum, cover = 0, 0
    for _, sp in ipairs(spans) do
      local a, z = math.max(sp.a, h0), math.min(sp.b, h1)
      if z > a then
        local rate = (sp.sold[id] or 0) / ((sp.b - sp.a) / 3600)
        sum, cover = sum + rate * (z - a) / 3600, cover + (z - a) / 3600
      end
    end
    b.cover = cover
    if cover > 0 then
      b.sold = sum / cover * b.hours
      out.sold = out.sold + b.sold
    end
  end
  if not (opts and opts.noPrices) then out.prices = C.Points(id, start, opts) end
  return out
end

-- All your sales this week: { days = { { day, net, n } }, items = { { name, id, n, net } } (most gold first), net, n }.
function C.MyWeek()
  local inv = MW.Inventory
  if not (inv and inv.Sales) then return nil end
  local today = MW.Today()
  local byDay, byItem = {}, {}
  -- what each sale cost you: matched against what you bought or made, oldest first, across every character of yours
  -- (one makes, another sells) and the month the mail keeps
  local costs = inv.SaleCosts and inv.SaleCosts(inv.Sales(today - 29, today, true, true)) or {}
  local out = { days = {}, items = {}, net = 0, n = 0, profit = 0, costed = 0, costedNet = 0 }
  for _, sale in ipairs(inv.Sales(today - C.WEEK + 1, today, false, true)) do
    local d = I.DayOf(sale.t)
    local e = byDay[d] or { net = 0, n = 0 }
    e.net, e.n = e.net + (sale.net or 0), e.n + (sale.n or 1)
    byDay[d] = e
    -- an item sold to a vendor (a vendor flip): a line of its own
    -- saved as "item 1234" before the game had its name (a sale to a vendor): its name now
    local name = sale.name
    if sale.id and type(name) == "string" and name:match("^item %d+$") then name = ItemName(sale.id) or name end
    local k = sale.vendor and (name .. "|vendor") or name
    local it = byItem[k]
    if not it then it = { name = name, id = sale.id, n = 0, net = 0, costed = 0, vendor = sale.vendor } byItem[k] = it end
    it.n, it.net = it.n + (sale.n or 1), it.net + (sale.net or 0)
    out.net, out.n = out.net + (sale.net or 0), out.n + (sale.n or 1)
    local c = sale.cost and { cost = sale.cost, n = sale.n or 1 } or costs[sale]
    if c then
      -- the units that had a cost: their share of the sale, less what they cost
      local part = (sale.net or 0) * c.n / (sale.n or 1)
      it.profit, it.costed = (it.profit or 0) + part - c.cost, it.costed + c.n
      out.profit, out.costed, out.costedNet = out.profit + part - c.cost, out.costed + c.n, out.costedNet + part
    end
  end
  for d = today - C.WEEK + 1, today do
    local e = byDay[d] or { net = 0, n = 0 }
    out.days[#out.days + 1] = { day = d, net = e.net, n = e.n }
  end
  for _, it in pairs(byItem) do out.items[#out.items + 1] = it end
  table.sort(out.items, function(a, b) return a.net > b.net end)
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- The window. Flat and dark like Craftwright's; every piece of text in a fixed box, cut to fit.

-- the shared look (Kit.lua): its colours and pieces, repainted when the theme changes
local Kit = MW.Kit
local T = Kit.T
C.T = T
local Tex, Fill, Border, Text, Width, Fit = Kit.Tex, Kit.Fill, Kit.Border, Kit.Text, Kit.Width, Kit.Fit
local Color = Kit.Ink
C.Fit = Fit
local SmallButton = Kit.Button

local function CloseButton(parent)
  local b = Kit.Glyph(parent, "close")
  b.tip = "Close"
  return b
end

local P = 12
local CH_W, CH_H = 560, 392
local CIW = CH_W - 2 * P
local BAR_H = 96   -- Your sales' bars
local LABEL_ROW = 13  -- the 3 days: the second line of labels under a graph (the days), this far under the first
local FAINT_A = 0.45 -- a pale bar's strength: today's, still filling, and a day only partly watched
local GUT = 44     -- the graphs' left edge: room for the price scale (both graphs, so their days line up)
local cf
local shownId, shownOpts, chartMode   -- the item shown and how ("week", "days", "table"); nil id: your sales
local shownMode   -- the view on screen now (chartMode is the one the next page opens on)
local quiet       -- drawing the open page again for a name that came: not brought to the front

local function DayName(day) return date("!%a", day * 86400) end
local function HourName(t) return (date("%I%p", t):gsub("^0", ""):gsub("M$", ""):lower()) end
local function Num(x) return x >= 10 and tostring(math.floor(x + 0.5)) or tostring(math.floor(x * 10 + 0.5) / 10) end
-- A count for a bar: "840", "2.1k", "28k" (whole numbers in both Lua versions: no "2.0k").
local function Short(n)
  if n >= 10000 then return string.format("%dk", math.floor(n / 1000 + 0.5)) end
  if n >= 1000 then
    local t = math.floor(n / 100 + 0.5)
    return t % 10 == 0 and string.format("%dk", math.floor(t / 10)) or string.format("%.1fk", t / 10)
  end
  return string.format("%d", math.floor(n + 0.5))
end
C.Short = Short

-- A chart area: bars (n columns), dots and lines; labels under it. What's drawn starts x0 in and takes the rest.
local function MakeChart(parent, y, h, x0)
  local c = CreateFrame("Frame", nil, parent)
  c:SetPoint("TOPLEFT", P, y)
  c:SetSize(CIW, h)
  Fill(c, "BACKGROUND", T.panel, 0.6)
  c.h, c.x0 = h, x0 or 0
  c.w = CIW - c.x0
  c.bars, c.mine, c.vals, c.labels, c.dots, c.lines, c.marks, c.scale, c.grid = {}, {}, {}, {}, {}, {}, {}, {}, {}
  c.days = {}   -- faint lines where a day starts (C.Midnights)
  return c
end

local function Labels(c, list)   -- list: { { x (0-1 across what's drawn), text, width, row (2: the line under) } }
  for i, l in ipairs(list) do
    local fs = c.labels[i]
    if not fs then fs = Text(c, "GameFontHighlightSmall", 60, "CENTER", T.dim) c.labels[i] = fs end
    fs:SetWidth(l[3] or 56)
    fs.boxW = l[3] or 56
    fs:ClearAllPoints()
    fs:SetPoint("TOP", c, "BOTTOMLEFT", c.x0 + l[1] * c.w, l[4] == 2 and -LABEL_ROW - 2 or -2)
    Fit(fs, l[2])
    fs:Show()
  end
  for i = #list + 1, #c.labels do c.labels[i]:Hide() end
end

-- A dashed line in a frame of its own, as WoW draws no dashes: straight up (vertical) or across, `len` long and
-- `thick` wide, a dash every dash+gap (1 and 2: dotted). Placed by its BOTTOMLEFT; hide the frame to hide it all.
-- The midnights, the price line's vendor and typical, and the price graph's list-at and craft cost.
local function Dashed(parent, vertical)
  local f = CreateFrame("Frame", nil, parent)
  f.bits = {}
  function f.Set(len, color, a, thick, dash, gap)
    thick, dash, gap = thick or 1, dash or 4, gap or 3
    f:SetSize(vertical and thick or len, vertical and len or thick)
    f.color, f.style = color, (dash <= 1 and "dot" or "dash")
    local n, pos = 0, 0
    while pos < len do
      n = n + 1
      local t = f.bits[n] or Tex(f, "ARTWORK", color)
      f.bits[n] = t
      Kit.Paint(t, color, a)
      t:ClearAllPoints()
      local d = math.min(dash, len - pos)
      if vertical then t:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, pos) t:SetSize(thick, d)
      else t:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", pos, 0) t:SetSize(d, thick) end
      t:Show()
      pos = pos + dash + gap
    end
    for k = n + 1, #f.bits do f.bits[k]:Hide() end
    f.n = n
  end
  return f
end
C.Dashed = Dashed

-- A round number to rule a bar graph at: the biggest 1, 2 or 5 of a power of ten no more than 90% of its tallest bar.
function C.Round(max)
  if not max or max < 1 then return nil end
  local p = 10 ^ math.floor(math.log10 and math.log10(max * 0.9) or (math.log(max * 0.9) / math.log(10)))
  for _, m in ipairs({ 5, 2, 1 }) do if m * p <= max * 0.9 and m * p >= 1 then return m * p end end
  return nil
end

-- One line across a bar graph at a round number, its count at the right end over it (C.Round): how tall the bars are
-- without a number on every one. After SetBars.
local function BarScale(c)
  local v = C.Round(c.max)
  local fs = c.scale[1] or Text(c, "GameFontHighlightSmall", 40, "RIGHT", T.faint)
  local g = c.grid[1] or Tex(c, "BORDER", T.line)
  c.scale[1], c.grid[1] = fs, g
  if not v then fs:Hide() g:Hide() return end
  local yy = (c.h - 16) * v / c.max
  g:ClearAllPoints() g:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", c.x0, yy) g:SetSize(c.w, 1)
  Kit.Paint(g, T.line) g:Show()
  fs:ClearAllPoints() fs:SetPoint("BOTTOMRIGHT", c, "BOTTOMLEFT", c.x0 + c.w - 2, yy + 1)
  Fit(fs, Short(v)) fs:Show()
  c.rule = v
end

-- Bars: n values (nil: none), labels over them (or none), and a part of each in green (mine). faint[i]: a bar
-- drawn pale, its count too (a block scans saw too little of to go on).
local function SetBars(c, values, labels, mine, n, faint)
  n = n or #values
  local colw = c.w / n
  local max = 0
  for i = 1, n do max = math.max(max, values[i] or 0, mine and mine[i] or 0) end
  local room = c.h - (labels and 16 or 4)
  local gap = math.max(1, math.floor(colw * 0.15))
  for i = 1, math.max(n, #c.bars) do
    local b = c.bars[i] or Tex(c, "ARTWORK", T.accentD)
    local m = c.mine[i] or Tex(c, "OVERLAY", T.good)
    local t = c.vals[i] or Text(c, "GameFontHighlightSmall", 54, "CENTER", T.text)
    c.bars[i], c.mine[i], c.vals[i] = b, m, t
    b:ClearAllPoints() m:ClearAllPoints() t:ClearAllPoints()
    local x = c.x0 + (i - 1) * colw
    local v = i <= n and values[i] or nil
    local pale = faint and faint[i] and true or false
    b.pale = pale
    Kit.Paint(b, T.accentD, pale and FAINT_A or 1)
    if v and v > 0 and max > 0 then
      local hh = math.max(1, room * v / max)
      b:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", x + gap, 0)
      b:SetSize(colw - 2 * gap, hh)
      b:Show()
      t:SetPoint("BOTTOM", c, "BOTTOMLEFT", x + colw / 2, hh + 2)
    else
      b:Hide()
      t:SetPoint("BOTTOM", c, "BOTTOMLEFT", x + colw / 2, 2)
    end
    local mv = i <= n and mine and mine[i] or 0
    if mv > 0 and max > 0 then
      m:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", x + gap, 0)
      m:SetSize(colw - 2 * gap, math.max(1, room * mv / max))
      m:Show()
    else
      m:Hide()
    end
    if labels and i <= n then
      t:SetWidth(math.min(54, colw - 2))
      t.boxW = math.min(54, colw - 2)
      Fit(t, labels[i] or "")
      Color(t, (v and not pale) and T.text or T.faint)
      t:Show()
    else
      t:Hide()
    end
  end
  for i = 1, #c.dots do c.dots[i]:Hide() end
  for i = 1, #c.lines do if c.lines[i] then c.lines[i]:Hide() end end
  for i = 1, #c.marks do c.marks[i]:Hide() end
  for i = 1, #c.scale do c.scale[i]:Hide() c.grid[i]:Hide() end
  for _, e in ipairs(c.refs or {}) do e.line:Hide() e.fs:Hide() end
  c.max, c.rule = max, nil
end

-- Lines: { { points = { { x (0-1), value } }, color } }; a dot at each point, joined to the one before (a point with no
-- value breaks the line). The price at the top and bottom of what's drawn, on the left with a faint line across;
-- `mark` = { series, every (each point; else the newest), w }: that line's prices written over its dots. `refs` =
-- { { v, color } }: a dashed line straight across at each price (what you'd list at, what it costs to craft), its
-- price in its colour at the left; the scale stretches to take them in. The first line's newest dot drawn bigger: now.
local function SetLines(c, series, mark, refs)
  local lo, hi
  for _, sr in ipairs(series) do
    for _, pt in ipairs(sr[1]) do
      if pt[2] then lo, hi = math.min(lo or pt[2], pt[2]), math.max(hi or pt[2], pt[2]) end
    end
  end
  local pricesLo, pricesHi = lo, hi
  if lo then
    for _, r in ipairs(refs or {}) do lo, hi = math.min(lo, r[1]), math.max(hi, r[1]) end
  end
  for i = 1, #c.bars do c.bars[i]:Hide() c.mine[i]:Hide() c.vals[i]:Hide() end
  local nd, nl, nm, ns = 0, 0, 0, 0
  c.dataLo, c.dataHi = lo, hi   -- the prices themselves (the scale below is widened when they're all one)
  local function Mark(x, yy, v)
    nm = nm + 1
    local t = c.marks[nm] or Text(c, "GameFontHighlightSmall", 54, "CENTER", T.text)
    c.marks[nm] = t
    local w = math.min(54, mark.w or 54)
    t:SetWidth(w)
    t.boxW = w
    t:ClearAllPoints()
    t:SetPoint("BOTTOM", c, "BOTTOMLEFT", x, yy + 3)
    Fit(t, (c.fmt or MW.Money)(v))
    t:Show()
  end
  if lo then
    local dataLo, dataHi = pricesLo, pricesHi
    if hi - lo < 1 then hi, lo = hi + 1, math.max(0, lo - 1) end
    local room = c.h - 22   -- room over the top dot for its price
    local function y(v) return 6 + room * (v - lo) / (hi - lo) end
    -- the lines across: list at, craft cost; their prices at the left, where the scale gives way to them
    c.refs = c.refs or {}
    local taken = {}
    for i, r in ipairs(refs or {}) do
      local e = c.refs[i]
      if not e then e = { line = Dashed(c, false), fs = Text(c, "GameFontHighlightSmall", GUT - 4, "RIGHT", r[2]) } c.refs[i] = e end
      e.line:ClearAllPoints() e.line:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", c.x0, y(r[1]))
      e.line.Set(c.w, r[2], 0.85, 1, 5, 4)
      e.line.v = r[1]
      e.line:Show()
      e.fs:ClearAllPoints() e.fs:SetPoint("RIGHT", c, "BOTTOMLEFT", c.x0 - 4, y(r[1]))
      e.fs.color = r[2] Kit.Ink(e.fs, r[2])
      Fit(e.fs, (c.fmt or MW.Money)(math.floor(r[1] + 0.5)))
      e.fs:Show()
      taken[#taken + 1] = y(r[1])
    end
    for i = #(refs or {}) + 1, #c.refs do c.refs[i].line:Hide() c.refs[i].fs:Hide() end
    local function Clear(yy)
      for _, ty in ipairs(taken) do if math.abs(ty - yy) < 11 then return false end end
      return true
    end
    -- the scale: the highest price drawn and the lowest (one, when they're the same)
    for _, v in ipairs(math.floor(dataHi + 0.5) == math.floor(dataLo + 0.5) and { dataLo } or { dataHi, dataLo }) do
      if Clear(y(v)) then
      ns = ns + 1
      local fs = c.scale[ns] or Text(c, "GameFontHighlightSmall", GUT - 4, "RIGHT", T.dim)
      local g = c.grid[ns] or Tex(c, "BORDER", T.line)
      c.scale[ns], c.grid[ns] = fs, g
      fs:ClearAllPoints()
      fs:SetPoint("RIGHT", c, "BOTTOMLEFT", c.x0 - 4, y(v))
      Fit(fs, (c.fmt or MW.Money)(v))
      fs:Show()
      g:ClearAllPoints()
      g:SetPoint("LEFT", c, "BOTTOMLEFT", c.x0, y(v))
      g:SetSize(c.w, 1)
      Kit.Paint(g, T.line)   -- the hairline's own faintness: 0.8 made it solid white in game
      g:Show()
      end
    end
    for si, sr in ipairs(series) do
      local px, py, lx, ly, lv
      for _, pt in ipairs(sr[1]) do
        if pt[2] then
          local x, yy = c.x0 + pt[1] * c.w, y(pt[2])
          nd = nd + 1
          local d = c.dots[nd] or Tex(c, "OVERLAY", sr[2])
          c.dots[nd] = d
          Kit.Paint(d, sr[2], 1)
          d:ClearAllPoints()
          d:SetPoint("CENTER", c, "BOTTOMLEFT", x, yy)
          d:SetSize(5, 5)
          d:Show()
          if px and c.CreateLine then
            nl = nl + 1
            local l = c.lines[nl] or c:CreateLine(nil, "ARTWORK")
            c.lines[nl] = l
            if l then
              Kit.Paint(l, sr[2], 0.9)
              l:SetThickness(2)
              l:SetStartPoint("BOTTOMLEFT", c, px, py)
              l:SetEndPoint("BOTTOMLEFT", c, x, yy)
              l:Show()
            end
          end
          if mark and si == mark.series and mark.every then Mark(x, yy, pt[2]) end
          px, py, lx, ly, lv = x, yy, x, yy, pt[2]
        else
          px, py = nil, nil
        end
      end
      if mark and si == mark.series and not mark.every and lv then Mark(lx, ly, lv) end
      if si == 1 and nd > 0 and lv then c.dots[nd]:SetSize(8, 8) c.now = c.dots[nd] end
    end
  end
  for i = nd + 1, #c.dots do c.dots[i]:Hide() end
  for i = nl + 1, #c.lines do if c.lines[i] then c.lines[i]:Hide() end end
  for i = nm + 1, #c.marks do c.marks[i]:Hide() end
  for i = ns + 1, #c.scale do c.scale[i]:Hide() c.grid[i]:Hide() end
  if not lo then for _, e in ipairs(c.refs or {}) do e.line:Hide() e.fs:Hide() end end
  c.lo, c.hi = lo, hi
end

local function Build()
  cf = CreateFrame("Frame", "MarketwrightCharts", UIParent)
  cf:SetSize(CH_W, CH_H)
  cf:SetFrameStrata("HIGH")
  cf:SetToplevel(true)
  cf:SetClampedToScreen(true)
  cf:SetMovable(true)
  cf:EnableMouse(true)
  cf:Hide()
  Fill(cf, "BACKGROUND", T.bg)
  Border(cf, T.line)
  if UISpecialFrames then table.insert(UISpecialFrames, "MarketwrightCharts") end
  local head = CreateFrame("Frame", nil, cf)
  head:SetPoint("TOPLEFT") head:SetPoint("TOPRIGHT")
  head:SetHeight(32)
  Fill(head, "BACKGROUND", T.head)
  Kit.Accent(head)
  head:EnableMouse(true)
  head:RegisterForDrag("LeftButton")
  head:SetScript("OnDragStart", function() cf:StartMoving() end)
  head:SetScript("OnDragStop", function() cf:StopMovingOrSizing() end)
  cf.title = Text(head, "GameFontHighlight", CH_W - 208, "LEFT", T.text)
  cf.title:SetPoint("LEFT", P, 0)
  local close = CloseButton(head)
  close:SetPoint("RIGHT", -6, 0)
  close:SetScript("OnClick", function() cf:Hide() end)
  -- an item's lower half: its week as graphs, its last 3 days as graphs, or its days as a table
  cf.tableBtn = SmallButton(head, 44, 18, "Table")
  cf.tableBtn:SetPoint("RIGHT", close, "LEFT", -6, 0)
  cf.tableBtn:SetScript("OnClick", function() if shownId then C.Show(shownId, shownOpts, "table") end end)
  cf.dayBtn = SmallButton(head, 50, 18, "3 days")
  cf.dayBtn:SetPoint("RIGHT", cf.tableBtn, "LEFT", -4, 0)
  cf.dayBtn:SetScript("OnClick", function() if shownId then C.Show(shownId, shownOpts, "days") end end)
  cf.weekBtn = SmallButton(head, 44, 18, "Week")
  cf.weekBtn:SetPoint("RIGHT", cf.dayBtn, "LEFT", -4, 0)
  cf.weekBtn:SetScript("OnClick", function() if shownId then C.Show(shownId, shownOpts, "week") end end)
  -- an item a writ wants, and the writ: the two side by side (C.ShowWrit). The owner, 10 Dec 2026: "i want this to be
  -- a view that breaks out as a tab ... and it should be on the item and writ".
  cf.writBtn = SmallButton(head, 40, 18, "Writ")
  cf.writBtn:SetPoint("RIGHT", cf.weekBtn, "LEFT", -4, 0)
  cf.writBtn:SetScript("OnClick", function() if shownId then C.Show(shownId, shownOpts, "writ") end end)
  cf.writBtn:Hide()
  cf.line1 = Text(cf, "GameFontHighlightSmall", CIW, "LEFT", T.dim)
  cf.line1:SetPoint("TOPLEFT", P, -42)
  cf.t1 = Text(cf, "GameFontNormalSmall", CIW, "LEFT", T.faint)
  cf.t1:SetPoint("TOPLEFT", P, -62)
  cf.c1 = MakeChart(cf, -78, BAR_H)
  cf.t2 = Text(cf, "GameFontNormalSmall", CIW, "LEFT", T.faint)
  cf.t2:SetPoint("TOPLEFT", P, -198)
  cf.list = {}
  for i = 1, 6 do
    local n = Text(cf, "GameFontHighlightSmall", 250, "LEFT", T.text)
    n:SetPoint("TOPLEFT", P, -214 - (i - 1) * 16)
    local v = Text(cf, "GameFontHighlightSmall", CIW - 256, "RIGHT", T.good)
    v:SetPoint("TOPRIGHT", -P, -214 - (i - 1) * 16)
    cf.list[i] = { n, v }
  end
  cf.sum = Text(cf, "GameFontHighlightSmall", CIW, "LEFT", T.text)
  cf.sum:SetPoint("TOPLEFT", P, -336)
  cf.note = Text(cf, "GameFontHighlightSmall", CIW, "LEFT", T.faint)
  cf.note:SetPoint("TOPLEFT", P, -354)
  -- an item's table view: a heading and its words a line, then its days' table (C.ShowTable); Week and 3 days are the
  -- decision page (C.ShowPage), its own frame
  cf.pl, cf.pv = {}, {}
  cf.th = {}
  for k, c in ipairs(C.TCOL) do
    local h = Text(cf, "GameFontNormalSmall", c[3], c[4], T.faint)
    Fit(h, c[5])
    cf.th[k] = h
  end
  cf.tr = {}
  for r = 1, C.WEEK do
    cf.tr[r] = {}
    for k, c in ipairs(C.TCOL) do cf.tr[r][k] = Text(cf, "GameFontHighlightSmall", c[3], c[4], k == 1 and T.dim or T.text) end
  end
end

-- Where a window w by h goes beside another (l, b, r, t), on a screen sw by sh, all in screen pixels: right of it,
-- else left, else under, else over; with room for none, the side with the most, overlapping the least. Its left and
-- top.
C.GAP = 6
function C.Spot(l, b, r, t, w, h, sw, sh)
  local g = C.GAP
  local function top(y) return math.max(h, math.min(sh, y)) end
  local function left(x) return math.max(0, math.min(sw - w, x)) end
  if r + g + w <= sw then return r + g, top(t) end
  if l - g - w >= 0 then return l - g - w, top(t) end
  if b - g - h >= 0 then return left(l), b - g end
  if t + g + h <= sh then return left(l), t + g + h end
  if sw - r >= l then return sw - w, top(t) end
  return 0, top(t)
end

-- Where it opens: beside the window that asked, else beside the auction house window, else in the middle. Put there,
-- not attached to it: moving one doesn't drag the other, and they don't open on top of each other (the owner, 6 Dec
-- 2026, of the Market window and an item's page: "i dont want windows to be straight up linked"). Once open, it stays
-- where you put it.
local function Rect(f)
  if not (f and f.IsVisible and f:IsVisible() and f.GetLeft and f:GetLeft() and f:GetTop()) then return nil end
  local s = f:GetEffectiveScale()
  return f:GetLeft() * s, f:GetBottom() * s, f:GetRight() * s, f:GetTop() * s
end
local function Place(anchor)
  if cf:IsShown() then return end
  cf:ClearAllPoints()
  local l, b, r, t = Rect(anchor)
  if not l then
    for _, ah in ipairs({ _G.HammerpriceFrame, _G.AuctionHouseFrame, _G.AuctionFrame }) do
      l, b, r, t = Rect(ah)
      if l then break end
    end
  end
  local us = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
  local sw, sh = UIParent.GetWidth and UIParent:GetWidth(), UIParent.GetHeight and UIParent:GetHeight()
  if l and sw and sh and sw > 0 and sh > 0 then
    local s = cf:GetEffectiveScale()
    local x, y = C.Spot(l, b, r, t, cf:GetWidth() * s, cf:GetHeight() * s, sw * us, sh * us)
    cf:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s, y / s)
    return
  end
  cf:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
end

local Midnights   -- below

local function DayLabels(c, days)
  local list = {}
  for i, d in ipairs(days) do list[i] = { (i - 0.5) / #days, DayName(d.day), 54 } end
  Labels(c, list)
  Midnights(c, {}, #days)
end

-- Under each 6-hour block its hour (12a, 6a, 12p, 6p), and under those each day's name across that day's blocks, with
-- a faint line up the graph where a day starts. Until 6 Dec 2026 the day's name stood in for 12a, so "Sun 23" read as
-- Sunday's sales when it was midnight to 6am's (the owner: "the sun has 23, but sat has none?").
function C.BlockDays(blocks)
  local days = {}
  for k, b in ipairs(blocks) do
    local name = date("%a", b.t)
    local d = days[#days]
    if d and d.name == name then d.last = k else days[#days + 1] = { name = name, first = k, last = k } end
  end
  return days
end

-- Dashed and dim, as the mockup has them: they were solid white at 0.9 of the hairline's colour, brighter than the
-- bars (the owner, 6 Dec 2026: "the in game just looks so much worse").
function Midnights(c, ks, n)
  for i, k in ipairs(ks) do
    local l = c.days[i] or Dashed(c, true)
    c.days[i] = l
    l:ClearAllPoints()
    l:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", c.x0 + (k - 1) / n * c.w, 0)
    l.Set(c.h, T.line, 0.22, 1, 3, 3)
    l:Show()
  end
  for i = #ks + 1, #c.days do c.days[i]:Hide() end
end

-- An hour under every 6 hours only (12a, 6a, 12p, 6p: 3-hour blocks would put one under each bar, crowded), and
-- `now` under the last when it's given.
local function BlockLabels(c, blocks, now)
  local list, n, starts = {}, #blocks, {}
  for k, b in ipairs(blocks) do
    if now and k == n then
      list[#list + 1] = { (k - 0.5) / n, now, 44 }
    elseif (tonumber(date("%H", b.t)) or 0) % 6 == 0 then
      list[#list + 1] = { (k - 0.5) / n, HourName(b.t), 32 }
    end
  end
  for _, d in ipairs(C.BlockDays(blocks)) do
    local span = d.last - d.first + 1
    list[#list + 1] = { (d.first - 1 + span / 2) / n, d.name, math.max(32, span * c.w / n - 4), 2 }
    if d.first > 1 then starts[#starts + 1] = d.first end
  end
  Labels(c, list)
  Midnights(c, starts, n)
end

-- A key: a heading, then a coloured square and its words for each line or bar, one after another. items: { { colour,
-- words } }; none hides it.
local function Legend(head, pool, y, title, items)
  head:ClearAllPoints()
  head:SetPoint("TOPLEFT", P, y)
  Fit(head, title)
  local x = math.ceil(Width(head, title)) + 12
  local n = 0
  for _, it in ipairs(items) do
    n = n + 1
    local e = pool[n]
    if not e then e = { sq = Tex(cf, "ARTWORK", it[1]), fs = Text(cf, "GameFontHighlightSmall", 100, "LEFT", T.dim) } pool[n] = e end
    Kit.Paint(e.sq, it[1], 1)
    e.sq:ClearAllPoints()
    e.sq:SetPoint("TOPLEFT", P + x, y - 2)
    e.sq:SetSize(8, 8)
    e.sq:Show()
    local w = math.ceil(Width(e.fs, it[2])) + 2
    e.fs:SetWidth(w)
    e.fs.boxW = w
    e.fs:ClearAllPoints()
    e.fs:SetPoint("TOPLEFT", P + x + 11, y)
    Fit(e.fs, it[2])
    e.fs:Show()
    x = x + 11 + w + 10
  end
  for k = n + 1, #pool do pool[k].sq:Hide() pool[k].fs:Hide() end
end

---------------------------------------------------------------------------------------------------------------------
-- An item's page: the figures, worked out (C.Panel), then said in words (C.Show).

C.CHEAP, C.HIGH = 0.85, 1.15   -- the lowest now against its usual lowest: 15% or more under is cheap, 15% over high
C.CUT = 0.05                    -- the auction house's cut of a sale
C.SHARE = 0.25                  -- your share of its sales when the scan didn't say who else sells it
-- the days' table: key, x, width, justify, heading
C.TCOL = { { "day", 0, 64, "LEFT", "DAY" }, { "sold", 66, 50, "RIGHT", "SOLD" }, { "low", 120, 72, "RIGHT", "LOWEST" },
           { "typ", 196, 72, "RIGHT", "TYPICAL" }, { "cost", 272, 68, "RIGHT", "MATERIALS" }, { "mine", 344, 52, "RIGHT", "YOURS" } }
local LW = 72                   -- the headings' column on an item's page; the words take the rest
local VW = CIW - LW - 4

local function Median(list)
  table.sort(list)
  local n = #list
  if n % 2 == 1 then return list[(n + 1) / 2] end
  return (list[n / 2] + list[n / 2 + 1]) / 2
end

-- "40 minutes", "15 hours", "3 days".
function C.Span(hours)
  if hours < 1 then local m = math.max(1, math.floor(hours * 60 + 0.5)) return m .. (m == 1 and " minute" or " minutes") end
  if hours < 48 then local h = math.floor(hours + 0.5) return h .. (h == 1 and " hour" or " hours") end
  return math.floor(hours / 24 + 0.5) .. " days"
end

-- Your listings of an item in the latest full scan, and what others had up cheaper: { t (the scan's time), named
-- (the scan says who sells), myEach (your cheapest, each; nil: none of yours in it), cheaper (others' listings under
-- it), cheaperUnits }. nil with no scan kept.
-- An item's listings in the latest full scan: { t, named (the scan says who sells), lots = { { n, each, mine } } }, or
-- nil with no scan kept. The last one asked for is kept.
local lotCache = {}
local function ScanLots(id)
  local m = I.Market()
  local pv = m and m.prev
  if not (pv and pv.t) then return nil end
  local key = pv.t .. ":" .. id
  if lotCache.key == key then return lotCache.v end
  local out = { t = pv.t, named = false, lots = {} }
  local text = I.Unpack(pv.enc, pv.data)
  if text then
    for _, pat in ipairs({ "\n" .. id .. ",(%d+),(%d+),%d*,%d,([^\n]*)", "\n" .. id .. "[:%-][%d:%-]*,(%d+),(%d+),%d*,%d,([^\n]*)" }) do
      for ns, bs, os in text:gmatch(pat) do
        local n, buyout = tonumber(ns), tonumber(bs)
        local owner = os:gsub("[%s\r]+$", ""):gsub("%-.*$", "")
        if owner ~= "" then out.named = true end
        if n > 0 and buyout > 0 then out.lots[#out.lots + 1] = { n = n, each = buyout / n, mine = owner ~= "" and MW.IsMe(owner) } end
      end
    end
  end
  lotCache = { key = key, v = out }
  return out
end

local ownCache = {}
function C.Ours(id)
  local sc = ScanLots(id)
  if not sc then return nil end
  local key = sc.t .. ":" .. id
  if ownCache.key == key then return ownCache.v end
  local out = { t = sc.t, named = sc.named }
  local lots = sc.lots
  for _, l in ipairs(lots) do if l.mine and (not out.myEach or l.each < out.myEach) then out.myEach = l.each end end
  if out.myEach then
    out.cheaper, out.cheaperUnits = 0, 0
    for _, l in ipairs(lots) do
      if l.each < out.myEach * (1 - 1e-9) then out.cheaper, out.cheaperUnits = out.cheaper + 1, out.cheaperUnits + l.n end
    end
  end
  ownCache = { key = key, v = out }
  return out
end

-- What's listed of an item now, the newest seen: this session's own search of it (MW.Flips keeps the last), or the
-- latest full scan. { t, from ("search" or "scan"), lots = { { n, each, mine } } }, or nil with neither.
function C.Listed(id)
  local sc = ScanLots(id)
  local F = MW.Flips
  local b = F and F.S and F.S.books and F.S.books[id]
  if b and b.t and (not sc or b.t >= sc.t) then
    local lots = {}
    for _, l in ipairs(b.list or {}) do
      if (l.price or 0) > 0 and (l.qty or 0) > 0 then lots[#lots + 1] = { n = l.qty, each = l.price, mine = l.own and true or false } end
    end
    if #lots > 0 then return { t = b.t, from = "search", lots = lots } end
  end
  if sc and #sc.lots > 0 then return { t = sc.t, from = "scan", lots = sc.lots } end
  return nil
end

C.LADDER_BANDS = 12   -- bars on the graph of what's listed at each price
C.LADDER_TOP = 0.9    -- the graph runs to the price under which this share of what's listed sits (the rest: "higher")
-- Listings into price bands, cheapest first: { lo, hi, bands = { { from, to, n, mine } }, total, middle (half of
-- what's listed is at this or cheaper, by count, not by listing), over (how many are dearer than hi), top (the
-- dearest) }. A few parked at many times the price would squash the rest into one bar, so the graph stops at the
-- price under which C.LADDER_TOP of what's listed sits, and says how many are dearer.
function C.Ladder(lots)
  local list = {}
  for _, l in ipairs(lots or {}) do if (l.n or 0) > 0 and (l.each or 0) > 0 then list[#list + 1] = l end end
  if #list == 0 then return nil end
  table.sort(list, function(a, b) return a.each < b.each end)
  local total = 0
  for _, l in ipairs(list) do total = total + l.n end
  local function at(share)
    local run = 0
    for _, l in ipairs(list) do
      run = run + l.n
      if run >= total * share then return l.each end
    end
    return list[#list].each
  end
  local lo, top = list[1].each, list[#list].each
  local hi = at(C.LADDER_TOP)
  if hi <= lo then hi = math.min(top, lo * 1.5) end
  local out = { lo = lo, hi = hi, total = total, middle = at(0.5), over = 0, top = top, bands = {} }
  local n = hi > lo and C.LADDER_BANDS or 1
  local w = (hi - lo) / n
  for k = 1, n do out.bands[k] = { from = lo + (k - 1) * w, to = lo + k * w, n = 0, mine = 0 } end
  for _, l in ipairs(list) do
    if l.each > hi * (1 + 1e-9) then
      out.over = out.over + l.n
    else
      local k = w > 0 and math.min(n, math.floor((l.each - lo) / w) + 1) or 1
      local b = out.bands[k]
      b.n = b.n + l.n
      if l.mine then b.mine = b.mine + l.n end
    end
  end
  return out
end

-- Everything an item's page says, as figures:
--   low, listed, typical, at, near (MW.Item); usual (its usual lowest: the middle of the days' lowest before today,
--   2 days or more: today left out so today's price doesn't bend its own yardstick, the owner's pick of 11 Dec 2026),
--   usualDays (the days before today with a lowest),
--   verdict ("cheap", "about usual", "high"; nil without a usual), rangeLo, rangeHi, rangeDays;
--   per, hours (MW.SoldPerDay), through (hours for what's up to sell through);
--   mine (how many of yours are up), mineAt, ours (C.Ours, when you have some up);
--   sellAt (one step under the lowest; the lowest when it's yours), sellNotUnder ("match": the lowest is one step,
--   the least a listing can be, so sellAt is the lowest; "over": the lowest is under one step), share, sellUnits,
--   sellHours, vendor;
--   buy = { { basis ("vendor", "resell", "craft"), under, now (the lowest is under it now) } };
--   caveat (MW.SalesEvidence's line); week (C.Week); days (the days with anything scanned, newest first).
function C.Panel(id, opts)
  opts = opts or {}
  local p = { id = id }
  local low, listed, typ, at, near = MW.Item(id)
  p.low, p.listed, p.typical, p.at, p.near = low, listed or 0, typ, at, near
  local week = C.Week(id, opts)
  p.week = week
  local lows, lo, hi, days = {}, nil, nil, 0
  local today = MW.Today()
  for _, d in ipairs(week.days) do
    if d.low then
      days = days + 1
      if d.day ~= today then lows[#lows + 1] = d.low end
      lo, hi = math.min(lo or d.low, d.low), math.max(hi or d.low, d.low)
    end
  end
  p.rangeDays, p.usualDays = days, #lows
  if low then lo, hi = math.min(lo or low, low), math.max(hi or low, low) end
  p.rangeLo, p.rangeHi = lo, hi
  if #lows >= 2 then p.usual = Median(lows) end
  if low and p.usual and p.usual > 0 then
    local r = low / p.usual
    p.verdict = (r <= C.CHEAP and "cheap") or (r >= C.HIGH and "high") or "about usual"
    p.off = r - 1
  end
  p.per, p.hours = MW.SoldPerDay(id)
  if p.per and p.per > 0 and p.listed > 0 then p.through = p.listed / p.per * 24 end
  -- yours
  local n, nAt = 0, nil
  if MW.AH and MW.AH.Listed then n, nAt = MW.AH.Listed(id) end
  p.mine, p.mineAt = n or 0, nAt
  if p.mine > 0 then p.ours = C.Ours(id) end
  -- selling
  local stack = (C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id)) or 1
  p.share = near and 1 / (near + 1) or C.SHARE
  if low then
    local step = 100
    if MW.AH and MW.AH.Step then
      local ok, st = pcall(MW.AH.Step, id, stack > 1)
      if ok and st then step = st end
    end
    local mineLowest = p.ours and p.ours.myEach and p.ours.myEach <= low * (1 + 1e-9)
    p.sellAt = mineLowest and low or math.max(step, math.floor((low - step) / step) * step)
    p.sellIsMine = mineLowest or nil
    if not mineLowest and p.sellAt >= low then p.sellNotUnder = p.sellAt > low and "over" or "match" end
  end
  p.sellUnits = p.mine > 0 and p.mine or stack
  if p.per and p.per > 0 then p.sellHours = p.sellUnits / (p.per * p.share) * 24 end
  -- buying: to flip to a vendor, to resell at its usual lowest, and against crafting it
  local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  p.vendor = info and select(11, info(id)) or nil
  p.buy = {}
  if (p.vendor or 0) > 0 then p.buy[#p.buy + 1] = { basis = "vendor", under = p.vendor } end
  if p.usual then p.buy[#p.buy + 1] = { basis = "resell", under = math.floor(p.usual * (1 - C.CUT)) } end
  if opts.cost then
    local ok, c = pcall(opts.cost, function(x) local l, _, v = MW.Item(x) return l, v end)
    if ok and c and c > 0 then p.buy[#p.buy + 1] = { basis = "craft", under = c } end
  end
  for _, b in ipairs(p.buy) do b.now = low and low < b.under or false end
  -- a caveat on the sales figure
  local ev = rawget(MW, "SalesEvidence")
  if type(ev) == "function" then
    local ok, e = pcall(ev, id)
    if ok and type(e) == "table" and type(e.line) == "string" and e.line ~= "" then p.caveat = e.line end
  end
  p.days = {}
  for i = #week.days, 1, -1 do
    local d = week.days[i]
    if d.low or d.sold or (d.mine or 0) > 0 then p.days[#p.days + 1] = d end
  end
  return p
end

-- What follows "List at X" when X isn't under the lowest (it said "0c under the lowest", "-40c under the lowest").
local function NotUnder(p)
  return p.sellNotUnder == "over" and "Can't list lower." or "Matches the lowest."
end

-- The page's words: { { heading (on a section's first line), text, colour } }, a section at a time.
function C.PageLines(p, opts)
  local out = {}
  local function add(head, text, c) out[#out + 1] = { head, text, c or T.text } end
  local M, C2 = MW.Money, MW.Commas
  -- price now: the lowest and what it means, then typical and its range, each its own line
  if p.low then
    local v = "Lowest " .. M(p.low)
    if p.verdict == "cheap" then v = v .. ": cheap, " .. math.floor(-p.off * 100 + 0.5) .. "% under its usual lowest " .. M(p.usual)
    elseif p.verdict == "high" then v = v .. ": high, " .. math.floor(p.off * 100 + 0.5) .. "% over its usual lowest " .. M(p.usual)
    elseif p.verdict then v = v .. ": at its usual lowest " .. M(p.usual) end
    add("PRICE NOW", v .. ".")
    if not p.verdict then add(nil, "Too few days scanned to call it cheap or not.", T.dim) end
    if p.typical and p.typical ~= p.low then add(nil, "Typical " .. M(p.typical) .. ", the middle of the cheapest 15%.", T.dim) end
  elseif p.at then
    local usual = MW.History and MW.History.Get(p.id)
    add("PRICE NOW", "None listed." .. (usual and (" Usually " .. M(usual) .. ".") or ""))
  else
    add("PRICE NOW", "Not scanned yet.")
  end
  if p.rangeDays > 0 and p.rangeLo and p.rangeHi > p.rangeLo then
    add(nil, "Ran " .. M(p.rangeLo) .. " to " .. M(p.rangeHi) .. " over " .. p.rangeDays .. (p.rangeDays == 1 and " day." or " days."), T.dim)
  end
  -- supply
  if p.per then
    add("SUPPLY", C2(p.listed) .. " listed, est. " .. Num(p.per) .. " sell a day"
      .. (p.through and (": est. " .. C.Span(p.through) .. " to sell out") or "") .. ".")
  else
    local h = math.floor((p.hours or 0) + 0.5)
    add("SUPPLY", C2(p.listed) .. " listed. " .. (h >= 1 and ("Too few hours scanned to count sales (" .. h .. " so far).")
      or "No scans yet to count sales from."))
  end
  -- yours
  if p.mine == 0 then
    add("YOURS", "None listed.", T.dim)
  else
    local o, v = p.ours, nil
    if o and o.myEach then
      v = " at " .. M(o.myEach) .. (o.cheaper == 0 and ", the cheapest" or ("; " .. o.cheaper .. " cheaper " .. (o.cheaper == 1 and "listing" or "listings")
        .. " (" .. C2(o.cheaperUnits) .. (o.cheaperUnits == 1 and " item)" or " items)"))) .. ", as of " .. MW.Ago(o.t) .. "."
    elseif o and p.mineAt and p.mineAt > o.t then v = ". The last scan was before you listed them."
    elseif o and not o.named then v = ". The last scan didn't record sellers."
    else v = ". Not in the last scan." end
    add("YOURS", C2(p.mine) .. " listed" .. v)
  end
  -- selling
  if p.sellAt then
    add("TO SELL", p.sellIsMine and ("Keep " .. M(p.sellAt) .. ". Yours is the lowest.")
      or (p.sellNotUnder and ("List at " .. M(p.sellAt) .. ". " .. NotUnder(p)))
      or ("List at " .. M(p.sellAt) .. ", " .. M(p.low - p.sellAt) .. " under the lowest."))
    if p.sellHours then
      local n = math.floor(1 / p.share + 0.5)
      local what = (p.mine > 1 and ("Your " .. C2(p.sellUnits))) or (p.mine == 1 and "Yours")
        or (p.sellUnits > 1 and ("A stack of " .. p.sellUnits)) or "One"
      local why
      if p.near == 0 then why = "; no one else is near the lowest."
      elseif p.near then why = " at 1 in " .. n .. " sales (" .. p.near .. (p.near == 1 and " other" or " others") .. " near the lowest)."
      else why = " at an assumed 1 in " .. n .. " sales." end
      add(nil, what .. ": est. " .. C.Span(p.sellHours) .. " to sell" .. why, T.dim)
    end
    if (p.vendor or 0) > 0 and p.sellAt * (1 - C.CUT) < p.vendor then
      add(nil, "A vendor pays " .. M(p.vendor) .. ", more than this nets after the 5% cut.", T.warn)
    end
  else
    add("TO SELL", "Nothing listed to price against.", T.dim)
  end
  -- buying: what to buy under, and whether the lowest is under it now
  if #p.buy == 0 then add("TO BUY", "Nothing to judge by yet: no vendor price, too few days scanned.", T.dim) end
  for k, b in ipairs(p.buy) do
    local v
    if b.basis == "vendor" then v = "Flip under " .. M(b.under) .. " (vendor price)"
    elseif b.basis == "resell" then v = "Resell under " .. M(b.under) .. " (usual lowest " .. M(p.usual) .. " less the 5% cut)"
    else v = "Buy instead of crafting under " .. M(b.under) .. " (materials)" end
    v = v .. (p.low and ((b.now and ": buy now, lowest " or ": not now, lowest ") .. M(p.low) .. ".") or ".")
    add(k == 1 and "TO BUY" or nil, v, b.now and T.good or T.dim)
  end
  if p.caveat then add("CAUTION", p.caveat, T.warn) end
  return out
end

-- A line of words cut into lines that fit `w` (at fs's font), at the spaces.
function C.Wrap(fs, text, w)
  local lines, cur = {}, ""
  for word in text:gmatch("%S+") do
    local try = cur == "" and word or (cur .. " " .. word)
    if cur ~= "" and Width(fs, try) > w then lines[#lines + 1] = cur cur = word else cur = try end
  end
  if cur ~= "" then lines[#lines + 1] = cur end
  return lines
end

-- Shows or hides an item's days' table.
function C.TableShown(on)
  if not cf then return end
  if not on then
    for _, h in ipairs(cf.th) do h:Hide() end
    for _, r in ipairs(cf.tr) do for _, fs in ipairs(r) do fs:Hide() end end
  end
end

-- Shows or hides the item page's pieces and Your sales' (the bars and the list).
function C.PageShown(on)
  if not cf then return end
  for _, x in ipairs({ cf.c1, cf.t1, cf.t2, cf.sum }) do x:SetShown(not on) end
  for _, b in ipairs({ cf.weekBtn, cf.dayBtn, cf.tableBtn }) do b:SetShown(on) end
  if not on then cf.writBtn:Hide() C.WritHidden() end
  if on then
    for _, l in ipairs(cf.list) do l[1]:Hide() l[2]:Hide() end
  else
    for _, fs in ipairs(cf.pl) do fs:Hide() end
    for _, fs in ipairs(cf.pv) do fs:Hide() end
    C.TableShown(false)
    C.PageHidden()
    cf.note:Show()
    cf.note:ClearAllPoints()
    cf.note:SetPoint("TOPLEFT", P, -354)
    cf.line1:Show()
    cf:SetHeight(CH_H)
  end
end

-- An item's days as a table from y down, newest first. The y under it, and the note to end on.
function C.ShowTable(p, opts, y)
  local hasCost = opts.cost ~= nil
  for k, c in ipairs(C.TCOL) do
    local h = cf.th[k]
    h:ClearAllPoints() h:SetPoint("TOPLEFT", P + c[2], y)
    h:SetShown(#p.days > 0 and (c[1] ~= "cost" or hasCost))
  end
  if #p.days > 0 then y = y - 15 end
  for r = 1, C.WEEK do
    local d = p.days[r]
    for k, c in ipairs(C.TCOL) do
      local fs = cf.tr[r][k]
      if d and (c[1] ~= "cost" or hasCost) then
        local v
        if c[1] == "day" then v = date("!%a %b ", d.day * 86400) .. tonumber(date("!%d", d.day * 86400))
        elseif c[1] == "sold" then v = d.sold and Num(d.sold) or "-"
        elseif c[1] == "low" then v = d.low and MW.Money(d.low) or "-"
        elseif c[1] == "typ" then v = d.typical and MW.Money(d.typical) or "-"
        elseif c[1] == "cost" then v = d.cost and MW.Money(d.cost) or "-"
        else v = (d.mine or 0) > 0 and tostring(d.mine) or "" end
        fs:ClearAllPoints() fs:SetPoint("TOPLEFT", P + c[2], y)
        Fit(fs, v)
        fs:Show()
      else
        fs:Hide()
      end
    end
    if d then y = y - 15 end
  end
  return y, #p.days > 0 and "SOLD: estimated from the hours scanned. YOURS: what you sold."
    or "No days scanned yet. Fills in as you and your guild scan."
end

---------------------------------------------------------------------------------------------------------------------
-- The decision page (Week and 3 days): what to do first, in three cards, then where the price sits, how many sell each
-- day and each 3 hours, how fast it sells and yours, and its price. The owner, 6 Dec 2026, of the redesign they'd
-- approved and the graph bolted onto the old page instead: "look at the literal shit you made here - why in the fuck
-- did you not do it". The design: the "Marketwright item page redesign" canvas, its Main board.

C.PAGE_GAP = 8
local CARD_H, CARD2_H = 80, 90
local LINE_H = 128      -- where the price sits
local DAYS_H, THREE_H = 92, 92
local PRICE_H = 104
local SUPPLY_H = 64     -- how many are listed, under the price
local PILES = 60        -- columns of listings piled along the price line
local pg                -- the page's own frame: hidden as one with the table's view

-- The sales each local day this week and each 3 hours of the last 2 days from the Forge's hourly counts
-- (MW.ForgeHours: t0, counts a UTC hour each, oldest first, and the hours it has watched), or nil without them.
-- A day or block it never watched: sold nil, so the page leaves it blank, not "0" (6 Dec 2026: Monday to Friday read
-- 0 when the Forge had watched 21 hours); one it watched part of: part, drawn pale. Watching is taken as the last
-- `hrs` hours of the counts, so a gap in it makes the start look later than it was: a day left blank, never a 0 made up.
--
-- With the Forge's record of how each hour was watched (MW.ForgeCover), that's used instead: only hours with scans
-- close together count; a day or block with nothing but long gaps between scans is `guess` (the page says "?": the
-- Forge sees few of a long gap's sales, and drew them as 0), one nobody scanned is blank, and one partly read is part.
-- The owner, 8 Dec 2026: "these times that show literally 0 sales are probably just wrong".
--
-- With the seconds of each hour it read as they went and how busy each hour of the day is (MW.ForgeWatched,
-- MW.ForgeBusy), a day or block is the whole of it, worked out from the part that was watched: what sold in the
-- watched seconds, over the share of the day's (or block's) usual sales those seconds hold. The owner, 8 Dec 2026, of
-- Mageweave Cloth's Monday at 2k beside Sunday's 19k: "how does this have 2k sales monday? that would be a giant
-- fluctuation". Monday was 46 minutes of scans close together and Sunday 6.6 hours: the bars were what sold while
-- watching, not what sold that day. Each then has `watched` and `span` (seconds watched of the seconds it covers: a
-- whole day or block, or as far as the Forge's hours go in the one still filling). Watched for under a quarter of
-- it (C.WATCH_SHARE), or under C.WATCH_MIN seconds: `guess`, the page's "?", not a figure from too little.
C.WATCH_SHARE = 0.25
C.WATCH_MIN = 900
-- An hour that sold more than this share of what was listed that day (the Forge's d, a UTC day's middle) went all at
-- once: in the day's and block's figures; in the ladder (C.Pace) beside the day's pace in its own colour, as counted,
-- not worked out to a day. 9 Dec 2026, Black Diamond: two hours of about 2,000 each in a market of 4,000 made
-- Wednesday's pace 24k a day. The owner: "one bar multiple colors".
C.LUMP = 1 / 3
C.PACE_W = CIW - 250   -- the ladder's longest bar: room after it for its figures and the hours watched
local function WholeSeries(t0, counts, ct0, marks, wt0, secs, busy, now, listedOn)
  local today = I.DayOf(now)
  local days = {}
  for d = today - C.WEEK + 1, today do days[#days + 1] = { day = d } end
  local dayW = 0   -- a whole day's hours, each weighed by how busy it usually is: what a day's pace is worked out to
  for h = 1, 24 do dayW = dayW + (busy[h] or 1) end
  local starts = { BlockStart(now, C.BLOCK3) }
  for k = 2, C.BLOCKS3 do starts[k] = BlockStart(starts[k - 1] - 1, C.BLOCK3) end
  local blocks = {}
  for k = C.BLOCKS3, 1, -1 do blocks[#blocks + 1] = { t = starts[k] } end
  local function add(x, el, wh, s, n, mark, lump)
    x.span, x.full = (x.span or 0) + el, (x.full or 0) + el * wh
    x.watched, x.w = (x.watched or 0) + s, (x.w or 0) + s * wh
    if s > 0 then x.n = (x.n or 0) + n end     -- a count with no watched seconds beside it is not one to scale up
    if s > 0 and not lump then x.pn, x.pw = (x.pn or 0) + n, (x.pw or 0) + s * wh end   -- the pace's, lumps left out
    if s > 0 and lump then x.ln = (x.ln or 0) + n end                                   -- what went all at once
    if mark == 1 then x.gap = true end
  end
  -- every hour of the week's days as far as the Forge's hours go: the ones before its first hour too, as not watched
  local stop = math.min(now, t0 + #counts * 3600)
  local t = t0 - 24 * 3600
  while t < stop do
    local el = math.min(3600, stop - t)
    local wh = busy[math.floor(t / 3600) % 24 + 1] or 1
    local k = (t - t0) / 3600 + 1
    local n = tonumber(counts[k]) or 0
    local s = math.max(0, math.min(el, tonumber(secs[(t - wt0) / 3600 + 1]) or 0))
    local mark = marks[(t - ct0) / 3600 + 1] or 0
    local d = days[I.DayOf(t) - (today - C.WEEK + 1) + 1]
    local listed = listedOn[math.floor(t / 86400)]
    if d then add(d, el, wh, s, n, mark, listed and n > listed * C.LUMP) end
    if t >= blocks[1].t then
      local b = #blocks
      while b > 1 and t < blocks[b].t do b = b - 1 end
      add(blocks[b], el, wh, s, n, mark)
    end
    t = t + 3600
  end
  for _, list in ipairs({ days, blocks }) do
    for _, x in ipairs(list) do
      local w = x.watched or 0
      if w > 0 and w >= C.WATCH_MIN and w >= (x.span or 0) * C.WATCH_SHARE and x.w > 0 then
        x.sold = (x.n or 0) * x.full / x.w
      elseif w > 0 or x.gap then
        x.guess = true
      end
    end
  end
  return { days = days, blocks = blocks, from = -math.huge, whole = true, dayW = dayW }
end

-- Each day's pace, for the page's ladder: what sold while the Forge watched it closely, as a whole day's worth (the
-- hours weighed by how busy they usually are, so a quiet night watched isn't read as a slow day), one row for each day
-- watched C.WATCH_MIN or more, oldest first, its lumps (C.LUMP) apart: `lumps`, as counted. Today's is a day's worth too, not so far. thin: under C.WATCH_SHARE of
-- the day (of today, so far) watched, drawn pale. nil without the Forge's watched seconds. The owner, 9 Dec 2026, of
-- Advanced Target Dummy's "About 660 a day" leaning on a Sunday at 27 an hour beside weekdays at 6 to 11: "ladder it
-- with some sideways bar graphs. not a ton of info but enough to see if demand has been slipping or rising".
function C.Pace(fs)
  if not (fs and fs.whole and fs.dayW) then return nil end
  local rows = {}
  for i, d in ipairs(fs.days) do
    local w = d.watched or 0
    if w >= C.WATCH_MIN and ((d.pw or 0) > 0 or (d.ln or 0) > 0) then
      rows[#rows + 1] = { day = d.day, today = i == #fs.days, watched = w, lumps = d.ln or 0,
                          pace = (d.pw or 0) > 0 and (d.pn or 0) * fs.dayW * 3600 / d.pw or 0,
                          thin = w < (d.span or 0) * C.WATCH_SHARE }
    end
  end
  return #rows > 0 and rows or nil
end

function C.ForgeSeries(id, now)
  local t0, counts, hrs = nil, nil, nil
  if MW.ForgeHours then t0, counts, hrs = MW.ForgeHours(id) end
  if not (t0 and type(counts) == "table" and #counts > 0) then return nil end
  local ct0, marks = nil, nil
  if MW.ForgeCover then ct0, marks = MW.ForgeCover() end
  if marks and MW.ForgeWatched and MW.ForgeBusy then
    local wt0, secs = MW.ForgeWatched(id)
    local busy = MW.ForgeBusy()
    local listedOn = {}   -- what was listed each UTC day, the Forge's middle: what makes an hour a lump
    for _, d in ipairs(MW.ForgeDays and MW.ForgeDays(id) or {}) do
      if d[1] and (d[3] or 0) > 0 then listedOn[d[1]] = d[3] end
    end
    if wt0 and secs and busy then return WholeSeries(t0, counts, ct0, marks, wt0, secs, busy, now or I.Now(), listedOn) end
  end
  local from = t0
  hrs = tonumber(hrs)
  if marks then from = -math.huge
  elseif hrs and hrs < #counts then from = t0 + (#counts - math.floor(hrs + 0.5)) * 3600 end
  now = now or I.Now()
  local today = I.DayOf(now)
  local days = {}
  for d = today - C.WEEK + 1, today do days[#days + 1] = { day = d, sold = 0 } end
  local starts = { BlockStart(now, C.BLOCK3) }
  for k = 2, C.BLOCKS3 do starts[k] = BlockStart(starts[k - 1] - 1, C.BLOCK3) end
  local blocks = {}
  for k = C.BLOCKS3, 1, -1 do blocks[#blocks + 1] = { t = starts[k], sold = 0 } end
  for i, n in ipairs(counts) do
    local t = t0 + (i - 1) * 3600
    local mark = 2
    if marks then mark = marks[(t - ct0) / 3600 + 1] or 0 end
    if t <= now and t >= from and mark > 0 then
      n = tonumber(n) or 0
      local di = I.DayOf(t) - (today - C.WEEK + 1) + 1
      local k
      if t >= blocks[1].t then
        k = #blocks
        while k > 1 and t < blocks[k].t do k = k - 1 end
      end
      if mark == 2 then
        if days[di] then days[di].sold, days[di].seen = days[di].sold + n, (days[di].seen or 0) + 1 end
        if k then blocks[k].sold, blocks[k].seen = blocks[k].sold + n, (blocks[k].seen or 0) + 1 end
      else
        if days[di] then days[di].gap = true end
        if k then blocks[k].gap = true end
      end
    end
  end
  -- whole days hold 23 to 25 hours (the clocks changing); today and the block now are still filling, pale anyway
  for _, d in ipairs(days) do
    if not d.seen then d.sold, d.guess = nil, d.gap elseif d.seen < 23 then d.part = true end
  end
  for _, b in ipairs(blocks) do
    if not b.seen then b.sold, b.guess = nil, b.gap elseif b.seen < 3 then b.part = true end
  end
  return { days = days, blocks = blocks, from = from }
end

-- The page's figures beyond C.Panel: the three cards, the price line's marks, the sales series and what they're from.
-- Each card: { label, value, sub, color (its bar), valueColor }.
function C.Decide(p, opts)
  local M = MW.Money
  local out = {}
  -- SELL
  if p.sellAt then
    local sub = p.sellIsMine and "Yours is the lowest." or (p.sellNotUnder and NotUnder(p))
      or (M(p.low - p.sellAt) .. " under the lowest.")
    if p.sellHours then
      local what = p.sellUnits > 1 and ("A stack of " .. p.sellUnits) or "One"
      if p.mine > 1 then what = "Your " .. MW.Commas(p.sellUnits) elseif p.mine == 1 then what = "Yours" end
      sub = sub .. " " .. what .. ": est. " .. C.Span(p.sellHours) .. " to sell."
    end
    if (p.vendor or 0) > 0 and p.sellAt * (1 - C.CUT) < p.vendor then
      out[1] = { "SELL", "Vendor it", "A vendor pays " .. M(p.vendor) .. ", more than listing nets.", T.warn, T.warn }
    else
      out[1] = { "SELL", (p.sellIsMine and "Keep " or "List at ") .. M(p.sellAt), sub, T.accent }
    end
  else
    out[1] = { "SELL", "No price yet", p.at and "Nothing listed to price against." or "Not scanned yet.", T.line, T.faint }
  end
  -- bought out a moment ago (MW.History.Reset): card 3 says so, and card 2 doesn't say buy
  local bought = MW.History and MW.History.Reset and MW.History.Reset(p.id)
  p.bought = bought
  -- CRAFT OR BUY, when Craftwright says what the materials cost; else whether to buy to resell
  local craft
  for _, b in ipairs(p.buy) do if b.basis == "craft" then craft = b.under end end
  p.craft = craft
  if craft and p.low then
    if craft < p.low then
      local gain = p.sellAt and (p.sellAt * (1 - C.CUT) - craft)
      out[2] = { "CRAFT OR BUY", "Craft it", M(math.floor(craft + 0.5)) .. " in materials. Buying costs " .. M(p.low) .. "."
        .. (gain and gain > 0 and (" +" .. M(math.floor(gain + 0.5)) .. " each after the cut.") or ""), T.blue }
    else
      out[2] = { "CRAFT OR BUY", "Buy it", "Buying costs " .. M(p.low) .. ", under the " .. M(math.floor(craft + 0.5)) .. " in materials.", T.blue }
    end
  elseif craft then
    out[2] = { "CRAFT OR BUY", "Craft it", M(math.floor(craft + 0.5)) .. " in materials. None listed to buy.", T.blue }
  else
    local under = p.usual and math.floor(p.usual * (1 - C.CUT)) or nil
    if not under then
      out[2] = { "BUY TO RESELL", "Can't tell yet", "Needs 2 days before today. You have " .. (p.usualDays or p.rangeDays) .. ".", T.line, T.faint }
    elseif p.low and p.low < under and bought then
      -- card 3 says bought out: not "Buy now" beside it (the owner's pick, 11 Dec 2026)
      out[2] = { "BUY TO RESELL", "Not now", "Bought out " .. MW.Ago(bought.t) .. ". The price may not hold.", T.line, T.faint }
    elseif p.low and p.low < under then
      out[2] = { "BUY TO RESELL", "Buy now", "Lowest " .. M(p.low) .. ", under its usual lowest " .. M(p.usual) .. " less the cut.", T.good, T.good }
    else
      out[2] = { "BUY TO RESELL", "Not now", "Resells under " .. M(under) .. ": its usual lowest " .. M(p.usual) .. " less the cut.", T.line, T.faint }
    end
  end
  -- FLIP when a vendor pays more than the lowest; else whether it's cheap now (bought out, said first)
  if (p.vendor or 0) > 0 and p.low and p.low < p.vendor then
    out[3] = { "FLIP", "Flip it", "A vendor pays " .. M(p.vendor) .. ". The lowest is " .. M(p.low) .. ".", T.good, T.good }
  elseif bought then
    out[3] = { "CHEAP NOW?", "Bought out", MW.Commas(bought.gone) .. " at " .. M(bought.from) .. " gone " .. MW.Ago(bought.t) .. ". It may fall back.", T.warn, T.warn }
  elseif p.verdict == "cheap" then
    out[3] = { "CHEAP NOW?", "Cheap", math.floor(-p.off * 100 + 0.5) .. "% under its usual lowest " .. M(p.usual) .. ".", T.good, T.good }
  elseif p.verdict == "high" then
    out[3] = { "CHEAP NOW?", "High", math.floor(p.off * 100 + 0.5) .. "% over its usual lowest " .. M(p.usual) .. ".", T.warn, T.warn }
  elseif p.verdict then
    out[3] = { "CHEAP NOW?", "Usual", "Its usual lowest is " .. M(p.usual) .. ".", T.line }
  elseif (p.vendor or 0) > 0 and p.low then
    out[3] = { "FLIP", "Not now", "A vendor pays " .. M(p.vendor) .. ". The lowest is " .. M(p.low) .. ".", T.line, T.faint }
  else
    out[3] = { "CHEAP NOW?", "Can't tell yet", "Needs 2 days before today. You have " .. (p.usualDays or p.rangeDays) .. ".", T.line, T.faint }
  end
  return out
end

-- Where the price sits: every mark on one line from nothing up, and what's listed piled at each price.
-- { hi (the line's end), marks = { { v, label, color, above, style ("dash", "dot"; nil solid) } }, piles = { n each of PILES }, wall = { n, at },
--   over = { n, top } (listed past the line's end), margin (each, after the cut) }; nil with nothing to place.
function C.PriceLine(p, lots)
  local marks = {}
  local function add(v, label, color, above, style) if v and v > 0 then marks[#marks + 1] = { v = v, label = label, color = color, above = above, style = style } end end
  local M = MW.Money
  -- no vendor mark: the owner, 7 Dec 2026, "in 'where the price sits' i think the vendor line is not that useful".
  -- The cards still say when a vendor pays more (SELL, FLIP)
  add(p.craft, M(math.floor((p.craft or 0) + 0.5)) .. " to craft", T.blue)
  if p.sellAt and not p.sellIsMine and not p.sellNotUnder then add(p.sellAt, "list " .. M(p.sellAt), T.accent, true) end
  add(p.low, M(p.low or 0) .. " lowest", T.text)
  if p.typical and p.low and p.typical > p.low * 1.1 then add(p.typical, M(p.typical) .. " typical", T.dim, nil, "dot") end
  if #marks == 0 then return nil end
  local lad = lots and C.Ladder(lots)
  local hi = 0
  for _, m in ipairs(marks) do hi = math.max(hi, m.v) end
  if lad then hi = math.max(hi, lad.hi) end
  hi = hi * 1.08
  local out = { hi = hi, marks = marks, piles = {}, over = { n = 0, top = 0 } }
  for k = 1, PILES do out.piles[k] = 0 end
  for _, l in ipairs(lots or {}) do
    if (l.n or 0) > 0 and (l.each or 0) > 0 then
      if l.each > hi then
        out.over.n, out.over.top = out.over.n + l.n, math.max(out.over.top, l.each)
      else
        local k = math.max(1, math.min(PILES, math.floor(l.each / hi * PILES) + 1))
        out.piles[k] = out.piles[k] + l.n
        if not out.wall or out.piles[k] > out.wall.n then out.wall = { n = out.piles[k], k = k, at = l.each } end
      end
    end
  end
  -- the wall's price: the cheapest listing in its pile
  if out.wall then
    for _, l in ipairs(lots) do
      local k = math.max(1, math.min(PILES, math.floor((l.each or 0) / hi * PILES) + 1))
      if k == out.wall.k and l.each and l.each < out.wall.at then out.wall.at = l.each end
    end
  end
  if p.craft and p.sellAt and p.sellAt * (1 - C.CUT) > p.craft then out.margin = p.sellAt * (1 - C.CUT) - p.craft end
  return out
end

local function Head(parent)
  local h = { l = Text(parent, "GameFontNormalSmall", 300, "LEFT", T.faint), r = Text(parent, "GameFontHighlightSmall", CIW - 304, "RIGHT", T.faint) }
  function h.At(y, left, right)
    h.l:ClearAllPoints() h.l:SetPoint("TOPLEFT", P, y) Fit(h.l, left) h.l:Show()
    h.r:ClearAllPoints() h.r:SetPoint("TOPRIGHT", -P, y) Fit(h.r, right or "") h.r:SetShown(right ~= nil)
  end
  return h
end

local function Card(parent, w, h)
  local c = CreateFrame("Frame", nil, parent)
  c:SetSize(w, h)
  Fill(c, "BACKGROUND", T.panel)
  Border(c, T.line)
  c.bar = Tex(c, "ARTWORK", T.accent)
  c.bar:SetPoint("TOPLEFT") c.bar:SetPoint("TOPRIGHT") c.bar:SetHeight(3)
  c.lab = Text(c, "GameFontNormalSmall", w - 16, "LEFT", T.faint)
  c.lab:SetPoint("TOPLEFT", 8, -9)
  c.val = Text(c, "GameFontHighlightLarge", w - 16, "LEFT", T.text)
  c.val:SetPoint("TOPLEFT", 8, -24)
  c.sub = {}
  for i = 1, 3 do
    c.sub[i] = Text(c, "GameFontHighlightSmall", w - 16, "LEFT", T.dim)
    c.sub[i]:SetPoint("TOPLEFT", 8, -46 - (i - 1) * 12)
  end
  c.most = 3   -- lines of sub at most; the last takes the rest, cut to fit
  function c.Set(label, value, sub, bar, valColor)
    bar = bar or T.line
    Kit.Paint(c.bar, bar, bar ~= T.line and 1 or nil)   -- a neutral card's bar is a hairline, not solid white
    Fit(c.lab, label)
    c.val.color = valColor or T.text
    Kit.FitShrink(c.val, value, { "GameFontHighlightLarge", "GameFontHighlightMedium", "GameFontHighlight" })
    local lines = C.Wrap(c.sub[1], sub or "", w - 16)
    for i = 1, 3 do
      local text = i <= c.most and lines[i] or nil
      if i == c.most and lines[i + 1] then text = table.concat(lines, " ", i) end
      Fit(c.sub[i], text or "")
      c.sub[i]:SetShown(text ~= nil)
    end
  end
  return c
end

-- A dashed-looking empty box with a line of words in the middle, where a graph has nothing to draw yet: no empty axes.
local function Empty(parent, w, h)
  local e = CreateFrame("Frame", nil, parent)
  e:SetSize(w, h)
  Fill(e, "BACKGROUND", T.panel, 0.35)
  Border(e, T.line)
  e.a = Text(e, "GameFontHighlight", w - 20, "CENTER", T.dim)
  e.a:SetPoint("CENTER", 0, 8)
  e.b = Text(e, "GameFontHighlightSmall", w - 20, "CENTER", T.faint)
  e.b:SetPoint("CENTER", 0, -10)
  function e.Set(a, b) Fit(e.a, a) Fit(e.b, b or "") end
  return e
end

local function BuildPage()
  pg = CreateFrame("Frame", nil, cf)
  pg:SetPoint("TOPLEFT")
  pg:SetSize(CH_W, 10)
  local cw = math.floor((CIW - 2 * C.PAGE_GAP) / 3)
  pg.cards = {}
  for i = 1, 3 do pg.cards[i] = Card(pg, cw, CARD_H) end
  pg.warn = { Text(pg, "GameFontHighlightSmall", CIW, "LEFT", T.warn), Text(pg, "GameFontHighlightSmall", CIW, "LEFT", T.warn) }
  pg.h1, pg.h2, pg.h3, pg.h4, pg.h5, pg.h6 = Head(pg), Head(pg), Head(pg), Head(pg), Head(pg), Head(pg)
  pg.paceRows, pg.paceKey = {}, {}
  -- the price line
  local ln = CreateFrame("Frame", nil, pg)
  ln:SetSize(CIW, LINE_H)
  Fill(ln, "BACKGROUND", T.panel, 0.6)
  ln.axis = Tex(ln, "BORDER", T.line)
  ln.piles = {}
  for k = 1, PILES do ln.piles[k] = Tex(ln, "ARTWORK", T.accentD) end
  ln.marks, ln.band = {}, Tex(ln, "ARTWORK", T.blue)
  ln.bandText = Text(ln, "GameFontHighlightSmall", 160, "CENTER", T.blue)
  ln.wallText = Text(ln, "GameFontHighlightSmall", 200, "LEFT", T.accent)
  ln.over = Text(ln, "GameFontHighlightSmall", 260, "RIGHT", T.faint)
  pg.line = ln
  -- the sales bars and the price graph
  pg.days = MakeChart(pg, 0, DAYS_H, 0)
  pg.three = MakeChart(pg, 0, THREE_H, 0)
  pg.price = MakeChart(pg, 0, PRICE_H, GUT)
  pg.supply = MakeChart(pg, 0, SUPPLY_H, GUT)
  pg.supply.fmt = function(v) return Short(math.floor(v + 0.5)) end
  pg.daysEmpty, pg.threeEmpty, pg.priceEmpty = Empty(pg, CIW, DAYS_H), Empty(pg, CIW, THREE_H), Empty(pg, CIW, PRICE_H)
  pg.key = {}
  -- how fast it sells, and yours
  local hw = math.floor((CIW - C.PAGE_GAP) / 2)
  pg.fast, pg.yours = Card(pg, hw, CARD2_H), Card(pg, hw, CARD2_H)
  local f = pg.fast
  f.most = 1   -- one line of words, then the bar under it: two lines ran into it (6 Dec 2026)
  f.track = Tex(f, "ARTWORK", T.line)
  f.track:SetPoint("BOTTOMLEFT", 8, 22) f.track:SetSize(hw - 16, 6)
  f.fill = Tex(f, "OVERLAY", T.accent)
  f.fill:SetPoint("BOTTOMLEFT", 8, 22)
  f.left = Text(f, "GameFontHighlightSmall", (hw - 16) / 2, "LEFT", T.faint)
  f.left:SetPoint("BOTTOMLEFT", 8, 7)
  f.right = Text(f, "GameFontHighlightSmall", (hw - 16) / 2, "RIGHT", T.faint)
  f.right:SetPoint("BOTTOMRIGHT", -8, 7)
  pg.foot = Text(pg, "GameFontHighlightSmall", CIW, "LEFT", T.faint)
  pg.footLine = Tex(pg, "BORDER", T.line)
end

-- Draws the price line from its figures (C.PriceLine).
local function DrawLine(ln, L)
  local w, h = CIW - 24, LINE_H
  local x0, base = 12, 40          -- the line runs 12 in from each side, 40 up from the bottom
  local function X(v) return x0 + math.min(1, v / L.hi) * w end
  ln.axis:ClearAllPoints() ln.axis:SetPoint("BOTTOMLEFT", x0, base) ln.axis:SetSize(w, 1) ln.axis:Show()
  local most = 0
  for _, n in ipairs(L.piles) do most = math.max(most, n) end
  local room = h - base - 30
  for k, n in ipairs(L.piles) do
    local t = ln.piles[k]
    t:ClearAllPoints()
    if n > 0 and most > 0 then
      t:SetPoint("BOTTOMLEFT", x0 + (k - 1) * w / PILES + 1, base + 1)
      t:SetSize(math.max(2, w / PILES - 2), math.max(3, room * n / most))
      -- the wall in the accent, the small piles darker and dimmer so it stands out from them
      if k == (L.wall and L.wall.k) then Kit.Paint(t, T.accent, 1) else Kit.Paint(t, T.accentD, 0.6) end
      t:Show()
    else
      t:Hide()
    end
  end
  if L.wall and L.wall.n > 0 then
    -- beside the wall's top, right of it (left of it near the end), as close as the mockup has it
    local text = C.Short(L.wall.n) .. " at " .. MW.Money(L.wall.at) .. ": the wall"
    local tw = math.min(200, math.ceil(Width(ln.wallText, text)) + 4)
    ln.wallText:SetWidth(tw) ln.wallText.boxW = tw
    local right = x0 + L.wall.k * w / PILES + 3
    local top = base + 1 + room
    ln.wallText:ClearAllPoints()
    if right + tw > x0 + w then ln.wallText:SetJustifyH("RIGHT") ln.wallText:SetPoint("TOPRIGHT", ln, "BOTTOMLEFT", right - w / PILES - 6, top)
    else ln.wallText:SetJustifyH("LEFT") ln.wallText:SetPoint("TOPLEFT", ln, "BOTTOMLEFT", right, top) end
    Fit(ln.wallText, text)
    ln.wallText:Show()
  else
    ln.wallText:Hide()
  end
  -- the marks: a line up from the axis and its words under it, a second row when they'd touch; "list" over the top
  table.sort(L.marks, function(a, b) return a.v < b.v end)
  local rows = { -1000, -1000 }
  local n = 0
  for _, m in ipairs(L.marks) do
    n = n + 1
    local e = ln.marks[n]
    if not e then e = { line = Tex(ln, "OVERLAY", T.text), dash = Dashed(ln, true), fs = Text(ln, "GameFontHighlightSmall", 110, "CENTER", T.text) } ln.marks[n] = e end
    local x = X(m.v)
    local len = h - base - 14 + 6
    if m.style then
      e.line:Hide()
      e.dash:ClearAllPoints()
      e.dash:SetPoint("BOTTOMLEFT", ln, "BOTTOMLEFT", x - 1, base - 6)
      if m.style == "dot" then e.dash.Set(len, m.color, 0.9, 2, 1, 3) else e.dash.Set(len, m.color, 0.9, 2, 5, 4) end
      e.dash:Show()
    else
      e.dash:Hide()
      Kit.Paint(e.line, m.color, 0.9)
      e.line:ClearAllPoints()
      e.line:SetPoint("BOTTOM", ln, "BOTTOMLEFT", x, base - 6)
      e.line:SetSize(2, len)
      e.line:Show()
    end
    local tw = math.min(110, math.ceil(Width(e.fs, m.label)) + 4)
    e.fs:SetWidth(tw) e.fs.boxW = tw
    e.fs.color = m.color
    Kit.Ink(e.fs, m.color)
    e.fs:ClearAllPoints()
    local cx = math.max(x0 + tw / 2, math.min(x0 + w - tw / 2, x))
    if m.above then
      e.fs:SetPoint("BOTTOM", ln, "BOTTOMLEFT", cx, h - 13)
    else
      local row = (cx - tw / 2 >= rows[1] + 4) and 1 or 2
      rows[row] = cx + tw / 2
      e.fs:SetPoint("TOP", ln, "BOTTOMLEFT", cx, base - 8 - (row - 1) * 13)
    end
    Fit(e.fs, m.label)
    e.fs:Show()
  end
  for k = n + 1, #ln.marks do ln.marks[k].line:Hide() ln.marks[k].dash:Hide() ln.marks[k].fs:Hide() end
  -- your margin: a band from the materials' cost to the price you'd list at, and what each makes after the cut
  local craftM, listM
  for _, m in ipairs(L.marks) do
    if m.color == T.blue then craftM = m elseif m.color == T.accent then listM = m end
  end
  if L.margin and craftM and listM then
    local a, b = X(craftM.v), X(listM.v)
    ln.band:ClearAllPoints() ln.band:SetPoint("BOTTOMLEFT", ln, "BOTTOMLEFT", a, base - 4) ln.band:SetSize(math.max(1, b - a), 3)
    Kit.Paint(ln.band, T.blue, 0.5) ln.band:Show()
    ln.bandText:ClearAllPoints() ln.bandText:SetPoint("TOP", ln, "BOTTOMLEFT", math.max(x0 + 80, math.min(x0 + w - 80, (a + b) / 2)), base - 34)
    Fit(ln.bandText, "your margin: " .. MW.Money(math.floor(L.margin + 0.5)) .. " each")
    ln.bandText:Show()
  else
    ln.band:Hide() ln.bandText:Hide()
  end
  if L.over.n > 0 then
    ln.over:ClearAllPoints() ln.over:SetPoint("BOTTOMRIGHT", -8, 4)
    Fit(ln.over, "+ " .. C.Short(L.over.n) .. " up to " .. MW.Money(L.over.top) .. ", off the line")
    ln.over:Show()
  else
    ln.over:Hide()
  end
end

-- "7 of 24h": the hours of a day (or of today so far) the Forge watched closely, under the day's bar or "?". nil for a
-- day nobody scanned. Under half an hour: "<1".
local function WatchedOf(x)
  if not (x and (x.span or 0) > 0 and ((x.watched or 0) > 0 or x.guess)) then return nil end
  local h = math.floor((x.watched or 0) / 3600 + 0.5)
  return ((x.watched or 0) > 0 and h == 0 and "<1" or h) .. " of " .. math.max(1, math.floor(x.span / 3600 + 0.5)) .. "h"
end
C.WatchedOf = WatchedOf

-- An item's decision page from y down: the cards, the price line, sold each day and each 3 hours, how fast and yours,
-- the price. The y under it, and the note to end on.
function C.ShowPage(id, opts, mode, p, y)
  if not pg then BuildPage() end
  C.pg = pg
  pg:Show()
  local M = MW.Money
  local cards = C.Decide(p, opts)
  C.cards = cards
  local cw = math.floor((CIW - 2 * C.PAGE_GAP) / 3)
  for i, c in ipairs(cards) do
    local card = pg.cards[i]
    card:ClearAllPoints() card:SetPoint("TOPLEFT", P + (i - 1) * (cw + C.PAGE_GAP), y)
    card.Set(c[1], c[2], c[3], c[4], c[5])
    card:Show()
  end
  y = y - CARD_H - 8
  -- a caution under the cards: the sales figure resting on little
  local lines = p.caveat and C.Wrap(pg.warn[1], p.caveat, CIW) or {}
  for i = 1, 2 do
    local fs = pg.warn[i]
    local text = lines[i]
    if i == 2 and lines[3] then text = table.concat(lines, " ", 2) end
    if text then
      fs:ClearAllPoints() fs:SetPoint("TOPLEFT", P, y) Fit(fs, text) fs:Show()
      y = y - 15
    else
      fs:Hide()
    end
  end
  if p.caveat then y = y - 4 end
  -- where the price sits
  y = y - 4
  local listed = C.Listed(id)
  local L = C.PriceLine(p, listed and listed.lots)
  C.line = L
  if L then
    pg.h1.At(y, "WHERE THE PRICE SITS", "every decision on one line")
    y = y - 16
    pg.line:ClearAllPoints() pg.line:SetPoint("TOPLEFT", P, y) pg.line:Show()
    DrawLine(pg.line, L)
    y = y - LINE_H - 12
  else
    pg.h1.l:Hide() pg.h1.r:Hide() pg.line:Hide()
  end
  -- sold each day this week, and each 3 hours of the last 2 days: the Forge's counts, else this PC's scans
  local fs = C.ForgeSeries(id)
  local week = p.week
  local daySold, dayLabels, dayFaint, days = {}, {}, {}, {}
  local any, guessed = false, false
  for i, d in ipairs(week.days) do
    local v, part, guess
    if fs then
      v, part = fs.days[i] and fs.days[i].sold, fs.days[i] and fs.days[i].part   -- nil: not watched, left blank
      guess = fs.days[i] and fs.days[i].guess                                  -- only long gaps: "?"
    else
      v = d.sold
      if v and v <= 0 then v = nil end
    end
    daySold[i] = v and v > 0 and v or nil
    dayLabels[i] = v and Short(v) or (guess and "?" or "")
    if guess then guessed = true end
    dayFaint[i] = v and (i == #week.days or part) and true or nil
    days[i] = { day = d.day, of = fs and fs.whole and WatchedOf(fs.days[i]) }
    if daySold[i] then any = true end
  end
  local from = fs and "from the Forge" or "from this PC's scans"
  pg.h2.At(y, "SOLD EACH DAY, THIS WEEK", from)
  y = y - 16
  if any then
    pg.daysEmpty:Hide()
    local c = pg.days
    c:ClearAllPoints() c:SetPoint("TOPLEFT", P, y) c:Show()
    SetBars(c, daySold, dayLabels, nil, #days, dayFaint)
    BarScale(c)
    local list = {}
    local whole = fs and fs.whole
    for i, d in ipairs(days) do
      list[i] = { (i - 0.5) / #days, i == #days and (whole and "today so far" or "today") or DayName(d.day), whole and 70 or 54 }
    end
    if whole then
      -- under each day: the hours watched closely of the hours it covers ("7 of 24h"), what its figure is worked out from
      for i, d in ipairs(days) do
        if d.of then list[#list + 1] = { (i - 0.5) / #days, d.of, 70, 2 } end
      end
    else
      local now = I.Now()
      list[#list + 1] = { (#days - 0.5) / #days, "so far, " .. math.floor((now - BlockStart(now, 86400)) / 3600) .. "h", 70, 2 }
    end
    Labels(c, list)
    Midnights(c, {}, #days)
    y = y - DAYS_H - 20 - LABEL_ROW
  else
    pg.days:Hide()
    local e = pg.daysEmpty
    e:ClearAllPoints() e:SetPoint("TOPLEFT", P, y) e:Show()
    e.Set("No sales counted yet.", guessed and "The Forge hasn't watched it closely enough this week to count them."
      or fs and "The Forge hasn't seen it sell this week." or "This PC counts them after an hour of scans; the Forge's come with its next answer.")
    y = y - DAYS_H - 10
  end
  local blocks
  if fs then
    blocks = fs.blocks
  else
    blocks = C.Blocks(id, { block = C.BLOCK3, blocks = C.BLOCKS3, noPrices = true }).blocks
  end
  local bSold, bLabels, bFaint, best = {}, {}, {}, nil
  for k, b in ipairs(blocks) do
    local v = b.sold
    -- the Forge watched it closely and none sold: 0; only long gaps between scans: "?"; not watched: blank
    bLabels[k] = v and (fs or v > 0) and Short(v) or (b.guess and "?" or "")
    if v and v <= 0 then v = nil end
    bSold[k] = v
    bFaint[k] = v and (k == #blocks or b.part or (not fs and (b.cover or 0) < (b.hours or 3) / 2)) or nil
    if v and not bFaint[k] and (not best or v > bSold[best]) then best = k end
  end
  local bestText = best and ("busiest " .. HourName(blocks[best].t) .. " to " .. HourName(blocks[best].t + C.BLOCK3)) or nil
  pg.h3.At(y, "SOLD EACH 3 HOURS, LAST 2 DAYS", bestText)
  y = y - 16
  local anyB = false
  for k = 1, #blocks do if bSold[k] then anyB = true end end
  if anyB then
    pg.threeEmpty:Hide()
    local c = pg.three
    c:ClearAllPoints() c:SetPoint("TOPLEFT", P, y) c:Show()
    SetBars(c, bSold, bLabels, nil, #blocks, bFaint)
    if best then Kit.Paint(c.bars[best], T.accent, 1) end
    BlockLabels(c, blocks, "now")
    y = y - THREE_H - 20 - LABEL_ROW
  else
    pg.three:Hide()
    local e = pg.threeEmpty
    e:ClearAllPoints() e:SetPoint("TOPLEFT", P, y) e:Show()
    local guessB = false
    for k = 1, #blocks do if blocks[k].guess then guessB = true end end
    e.Set("None counted in the last 2 days yet.", guessB and "The Forge hasn't watched it closely enough to count them."
      or "Each bar is 3 hours; they fill in as sales are counted.")
    y = y - THREE_H - 10
  end
  -- how fast it sells, and yours
  y = y - 4
  local hw = math.floor((CIW - C.PAGE_GAP) / 2)
  local f = pg.fast
  f:ClearAllPoints() f:SetPoint("TOPLEFT", P, y) f:Show()
  local forgeN, forgeH = nil, nil
  if MW.ForgeSold then forgeN, forgeH = MW.ForgeSold(id) end
  if p.per then
    f.Set("HOW FAST IT SELLS", "Est: " .. MW.Commas(math.floor(p.per + 0.5)) .. " a day",
      forgeN and ("From the Forge, " .. math.floor((forgeH or 0) + 0.5) .. " hours watched.")
        or ("From this PC's scans, " .. math.floor((p.hours or 0) + 0.5) .. " hours."), T.line)
  else
    f.Set("HOW FAST IT SELLS", "Not counted yet", "Takes two scans a few hours apart.", T.line, T.faint)
  end
  local frac = p.through and math.min(1, p.through / 24) or 0
  f.fill:SetSize(math.max(1, (hw - 16) * frac), 6)
  f.fill:SetShown(frac > 0)
  Fit(f.left, MW.Commas(p.listed) .. " listed")
  Fit(f.right, p.through and ("est. gone in " .. C.Span(p.through)) or "")
  local yc = pg.yours
  yc:ClearAllPoints() yc:SetPoint("TOPLEFT", P + hw + C.PAGE_GAP, y) yc:Show()
  local sold = (week.mine or 0) > 0 and ("Sold this week: " .. week.mine .. " for " .. M(week.net) .. ".") or "Sold this week: none."
  if p.mine == 0 then
    local n = math.floor(1 / p.share + 0.5)
    yc.Set("YOURS", "None listed", "Your share of sales near the lowest: est. 1 in " .. n .. ". " .. sold, T.line, T.faint)
  else
    local o = p.ours
    local where = (o and o.myEach) and ((o.cheaper == 0 and "The cheapest" or (o.cheaper .. " cheaper ahead of yours")) .. ", as of " .. MW.Ago(o.t) .. ". ") or ""
    yc.Set("YOURS", MW.Commas(p.mine) .. " listed" .. ((o and o.myEach) and (" at " .. M(o.myEach)) or ""), where .. sold, T.good)
  end
  y = y - CARD2_H - 12
  -- each day's pace, a sideways bar a day, oldest first: is it selling faster or slower than it was (C.Pace)
  local pace = C.Pace(fs)
  C.pace = pace
  local rows = pg.paceRows
  if pace then
    local key = { { T.accentD, "A day's pace" } }
    for _, r in ipairs(pace) do if r.lumps > 0 then key[2] = { T.blue, "All at once" } end end
    Legend(pg.h6.l, pg.paceKey, y, "PACE EACH DAY", key)
    pg.h6.l:Show() pg.h6.r:Hide()
    y = y - 16
    local max = 0
    for _, r in ipairs(pace) do max = math.max(max, r.pace + r.lumps) end
    local barX, barW = 40, C.PACE_W
    for i, r in ipairs(pace) do
      local row = rows[i]
      if not row then
        row = { day = Text(pg, "GameFontHighlightSmall", 36, "LEFT", T.dim), bar = Tex(pg, "ARTWORK", T.accentD),
                lump = Tex(pg, "ARTWORK", T.blue), val = Text(pg, "GameFontHighlightSmall", 80, "LEFT", T.text),
                lv = Text(pg, "GameFontHighlightSmall", 50, "LEFT", T.blue), hrs = Text(pg, "GameFontHighlightSmall", 70, "RIGHT", T.faint) }
        rows[i] = row
      end
      local len = r.pace > 0 and math.max(1, barW * r.pace / max) or 0
      local llen = r.lumps > 0 and math.max(1, barW * r.lumps / max) or 0
      row.day:ClearAllPoints() row.day:SetPoint("TOPLEFT", P, y) Fit(row.day, r.today and "today" or DayName(r.day))
      row.bar:ClearAllPoints() row.bar:SetPoint("TOPLEFT", P + barX, y - 2) row.bar:SetSize(len, 9)
      row.bar.pale = r.thin
      Kit.Paint(row.bar, T.accentD, r.thin and FAINT_A or 1)
      row.lump:ClearAllPoints() row.lump:SetPoint("TOPLEFT", P + barX + len, y - 2) row.lump:SetSize(llen, 9)
      local vw = math.ceil(Width(row.val, Short(r.pace) .. " a day")) + 2
      row.val:SetWidth(vw) row.val.boxW = vw
      row.val:ClearAllPoints() row.val:SetPoint("TOPLEFT", P + barX + len + llen + 4, y) Fit(row.val, Short(r.pace) .. " a day")
      Color(row.val, r.thin and T.faint or T.text)
      row.lv:ClearAllPoints() row.lv:SetPoint("TOPLEFT", P + barX + len + llen + 4 + vw + 3, y) Fit(row.lv, "+" .. Short(r.lumps))
      local h = math.floor(r.watched / 3600 + 0.5)
      row.hrs:ClearAllPoints() row.hrs:SetPoint("TOPRIGHT", -P, y) Fit(row.hrs, (h == 0 and "<1" or h) .. "h watched")
      for _, x in pairs(row) do x:Show() end
      row.bar:SetShown(len > 0)
      row.lump:SetShown(llen > 0) row.lv:SetShown(r.lumps > 0)
      y = y - 13
    end
    y = y - 10
  else
    pg.h6.l:Hide() pg.h6.r:Hide()
    for _, e in ipairs(pg.paceKey) do e.sq:Hide() e.fs:Hide() end
  end
  for i = (pace and #pace or 0) + 1, #rows do for _, x in pairs(rows[i]) do x:Hide() end end
  -- the price: the week by day, or the last 3 days at each scan
  -- The graph starts where the prices do: with a day of prices in a week, the week's empty days were most of it.
  local low, typ, cost, npts = {}, {}, {}, 0
  local sup = {}   -- how many listed: at each of the Forge's scans (the last 3 days), or each day (the week)
  local weekDays
  if mode == "days" then
    local data = C.Blocks(id, opts)
    local n = #data.blocks
    local first = n
    local at = {}
    for i, pt in ipairs(data.prices) do
      local k = n
      while k > 1 and pt.t < data.blocks[k].t do k = k - 1 end
      at[i] = k
      if pt.low then first = math.min(first, k) end
    end
    -- the Forge's scans start the graph too, where they're earlier than this PC's
    local fs = MW.ForgeScans and MW.ForgeScans(id)
    for _, q in ipairs(fs or {}) do
      if q[1] >= data.blocks[1].t and q[1] <= data.now then
        local k = n
        while k > 1 and q[1] < data.blocks[k].t do k = k - 1 end
        first = math.min(first, k)
      end
    end
    local shown = {}
    for k = first, n do shown[#shown + 1] = data.blocks[k] end
    local m = #shown
    for i, pt in ipairs(data.prices) do
      local k = at[i]
      if k >= first then
        local x = math.min(1, math.max(0, (k - first + (pt.t - data.blocks[k].t) / C.BLOCK) / m))
        low[#low + 1], typ[#typ + 1], cost[#cost + 1] = { x, pt.low }, { x, pt.typical }, { x, pt.cost }
        if pt.low then npts = npts + 1 end
      end
    end
    -- the typical price at every scan the Forge has (MW.ForgeScans: yours, guildmates' and the collector's), from its
    -- first on, not only this PC's newest of each 3 hours: a day's swings and a scan that stands alone show
    if fs and #shown > 0 then
      local from = math.max(fs[1][1], shown[1].t)
      local mine, j = typ, 0
      typ = {}
      for i, pt in ipairs(data.prices) do   -- this PC's own, only before the Forge's first
        if at[i] >= first then
          j = j + 1
          if pt.t < from then typ[#typ + 1] = mine[j] end
        end
      end
      for _, q in ipairs(fs) do
        if q[1] >= from and q[1] <= data.now then
          local k = #shown
          while k > 1 and q[1] < shown[k].t do k = k - 1 end
          local x = math.min(1, math.max(0, (k - 1 + (q[1] - shown[k].t) / C.BLOCK) / m))
          typ[#typ + 1] = { x, q[2] }
          if q[3] then sup[#sup + 1] = { x, q[3] } end
          npts = npts + 1
        end
      end
      pg.forgeScans = true
    else
      pg.forgeScans = nil
    end
    pg.priceDays = shown
  else
    local first = #week.days
    for i, d in ipairs(week.days) do if d.low then first = math.min(first, i) end end
    weekDays = {}
    for i = first, #week.days do weekDays[#weekDays + 1] = week.days[i] end
    local n = #weekDays
    -- the Forge's days are UTC days: each taken as the local day its noon falls on
    local listedOn = {}
    for _, fd in ipairs((MW.ForgeDays and MW.ForgeDays(id)) or {}) do
      if fd[3] then listedOn[I.DayOf(fd[1] * 86400 + 43200)] = fd[3] end
    end
    for i, d in ipairs(weekDays) do
      local x = (i - 0.5) / n
      low[i], typ[i], cost[i] = { x, d.low }, { x, d.typical }, { x, d.cost }
      if d.low then npts = npts + 1 end
      if listedOn[d.day] then sup[#sup + 1] = { x, listedOn[d.day] } end
    end
    pg.priceDays = nil
  end
  pg.priceWeek = weekDays
  -- what you'd list at, dashed straight across; what it costs to craft in blue, as on the price line (it was the red
  -- "Materials" line until 6 Dec 2026: the same figure, at each point's prices, now named and coloured as the mockup's)
  local refs = {}
  local key = { { T.text, "Lowest" }, { T.dim, "Typical" } }
  if p.sellAt and not p.sellIsMine and not p.sellNotUnder then refs[#refs + 1] = { p.sellAt, T.accent } key[#key + 1] = { T.accent, "List at" } end
  if opts.cost then key[#key + 1] = { T.blue, "Craft cost" } end
  Legend(pg.h4.l, pg.key, y, mode == "days" and "PRICE, LAST 3 DAYS" or "PRICE, THIS WEEK", npts >= 2 and key or {})
  pg.h4.r:Hide()
  y = y - 16
  if npts >= 2 then
    pg.priceEmpty:Hide()
    local c = pg.price
    c:ClearAllPoints() c:SetPoint("TOPLEFT", P, y) c:Show()
    SetLines(c, { { low, T.text }, { typ, T.dim }, { cost, T.blue } }, { series = 1, every = mode ~= "days", w = c.w / math.max(1, #low) - 2 }, refs)
    if mode == "days" then BlockLabels(c, pg.priceDays) else DayLabels(c, weekDays) end
    y = y - PRICE_H - (mode == "days" and 20 + LABEL_ROW or 20)
  else
    pg.price:Hide()
    local e = pg.priceEmpty
    e:ClearAllPoints() e:SetPoint("TOPLEFT", P, y) e:Show()
    e.Set(p.low and ("One look so far: " .. M(p.low) .. " lowest" .. (p.typical and (", " .. M(p.typical) .. " typical") or "") .. ".") or "No prices seen yet.",
      "The graph draws itself once there are two. No empty axes.")
    y = y - PRICE_H - 10
  end
  -- how many are listed, under the price on the same times: the supply side (the owner, 8 Dec 2026: "show graphs like
  -- we would every few hours where we can with the supply side too"). From the Forge's scans; none: not drawn.
  pg.supplyShown = #sup >= 2 and npts >= 2
  if pg.supplyShown then
    pg.h5.At(y, mode == "days" and "LISTED, LAST 3 DAYS" or "LISTED, THIS WEEK")
    y = y - 16
    local c = pg.supply
    c:ClearAllPoints() c:SetPoint("TOPLEFT", P, y) c:Show()
    SetLines(c, { { sup, T.accent } }, { series = 1, every = mode ~= "days", w = c.w / math.max(1, #sup) - 2 })
    if mode == "days" then BlockLabels(c, pg.priceDays) else DayLabels(c, weekDays) end
    y = y - SUPPLY_H - (mode == "days" and 20 + LABEL_ROW or 20)
  else
    pg.supply:Hide()
    pg.h5.l:Hide() pg.h5.r:Hide()
  end
  -- how fresh it all is
  pg.footLine:ClearAllPoints() pg.footLine:SetPoint("TOPLEFT", P, y) pg.footLine:SetSize(CIW, 1) pg.footLine:Show()
  y = y - 8
  local bits = {}
  if p.at then bits[#bits + 1] = "Prices from " .. MW.Ago(p.at) end
  if listed then bits[#bits + 1] = "listings from a " .. listed.from .. " " .. MW.Ago(listed.t) end
  if forgeN then bits[#bits + 1] = "Forge figures from " .. math.floor((forgeH or 0) + 0.5) .. " hours" end
  pg.foot:ClearAllPoints() pg.foot:SetPoint("TOPLEFT", P, y)
  Fit(pg.foot, table.concat(bits, " · "))
  pg.foot:Show()
  return y - 16
end

function C.PageHidden()
  if pg then pg:Hide() end
end

-- The Writ view: an item a Craftsman's Writ wants and the writ, side by side, from the Forge. Each writ wants 1, so
-- the writ's sales a day against the item's say how much of the item's selling writs take; their sales each 3 hours,
-- one over the other on the same clock, show whether they move together.
local wv
local function BuildWrit()
  wv = CreateFrame("Frame", nil, cf)
  wv:SetPoint("TOPLEFT")
  wv:SetSize(CH_W, 10)
  local hw = math.floor((CIW - C.PAGE_GAP) / 2)
  wv.h1, wv.h2, wv.h3 = Head(wv), Head(wv), Head(wv)
  wv.cards = { Card(wv, hw, CARD_H), Card(wv, hw, CARD_H) }
  for _, c in ipairs(wv.cards) do c.most = 2 end
  wv.share = Text(wv, "GameFontHighlight", CIW, "LEFT", T.text)
  wv.note = Text(wv, "GameFontHighlightSmall", CIW, "LEFT", T.faint)
  wv.bars = { MakeChart(wv, 0, THREE_H, 0), MakeChart(wv, 0, THREE_H, 0) }
  wv.h4 = Head(wv)
  wv.mats = {}   -- rows: { cell per C.MAT_COLS }
  wv.empty = { Empty(wv, CIW, THREE_H), Empty(wv, CIW, THREE_H) }
end

function C.WritHidden()
  if wv then wv:Hide() end
end

-- One side's figures, the Forge's: sales a day (nil until watched long enough), typical price, how many listed.
function C.WritSide(id)
  if not id then return nil end
  local items = MW.ForgeItems and MW.ForgeItems()
  local e = items and items[id]
  local sold = MW.ForgeSold and MW.ForgeSold(id)
  return { id = id, sold = sold, typ = type(e) == "table" and tonumber(e.typ) or nil,
    listed = type(e) == "table" and tonumber(e.listed) or nil }
end

-- The materials table: heading, width, justify.
C.MAT_COLS = { { "MATERIAL", 170, "LEFT" }, { "EACH", 44, "RIGHT" }, { "FOR WRITS", 70, "RIGHT" },
               { "FOR ITS SALES", 84, "RIGHT" }, { "IT SELLS", 70, "RIGHT" }, { "SHARE", 56, "RIGHT" } }

-- What an item is made from (Craftwright's book: its first recipe), each material with how many a craft takes and
-- how many the writ's sales (writSold a day) and the item's (itemSold) use a day: sold times what a craft takes, over
-- what a craft makes. A guide, not a count: crafters use what they gathered, and some sales are resellers'. share:
-- the item's use over the material's own sales a day. nil without Craftwright or a recipe.
function C.WritMats(item, itemSold, writSold)
  local CW = rawget(_G, "Craftwright")
  local K = item and type(CW) == "table" and CW.Book and CW.Book.Known
  if not (K and K.Makers and K.Recipe) then return nil end
  local spells = K.Makers(item) or {}
  local r = spells[1] and K.Recipe(spells[1])
  if not (r and r.reagents and #r.reagents > 0) then return nil end
  local makes = r.makes or 1
  local function Many(n) return n and MW.Commas(math.floor(n + 0.5)) or "-" end
  local out = {}
  for i = 1, #r.reagents, 2 do
    local mid, n = r.reagents[i], r.reagents[i + 1]
    local m = { id = mid, n = n }
    m.writs = writSold and writSold * n / makes
    m.sales = itemSold and itemSold * n / makes
    m.sold = MW.ForgeSold and MW.ForgeSold(mid) or nil
    m.share = m.sales and m.sold and m.sold > 0 and m.sales / m.sold or nil
    m.over = m.share and m.share > 1
    local share = "-"
    if m.share then share = m.over and "over all" or (m.share < 0.01 and "under 1%" or (math.floor(m.share * 100 + 0.5) .. "%")) end
    local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(mid)
    m.cells = { (icon and ("|T" .. icon .. ":12|t ") or "") .. (ItemName(mid) or ("Item " .. mid)), MW.Commas(n),
                Many(m.writs), Many(m.sales), Many(m.sold), share }
    out[#out + 1] = m
  end
  return out
end

function C.ShowWrit(id, item, writ, y)
  if not wv then BuildWrit() end
  wv:Show()
  C.wv = wv
  local M = MW.Money
  local sides = { C.WritSide(item), C.WritSide(writ) }
  local names = { item and ItemName(item) or (MW.Writs and select(1, MW.Writs.Wants(id))) or "The item",
    writ and ItemName(writ) or "Its writ" }
  wv.h1.At(y, "THE ITEM AND ITS WRIT", "from the Forge")
  y = y - 16
  local hw = math.floor((CIW - C.PAGE_GAP) / 2)
  for i, c in ipairs(wv.cards) do
    local s = sides[i]
    c:ClearAllPoints() c:SetPoint("TOPLEFT", P + (i - 1) * (hw + C.PAGE_GAP), y) c:Show()
    local bits = {}
    if s and s.typ then bits[#bits + 1] = "Typical " .. M(s.typ) end
    if s and s.listed then bits[#bits + 1] = MW.Commas(s.listed) .. " listed" end
    local sub = #bits > 0 and (table.concat(bits, ", ") .. ".") or "Not seen on the auction house."
    if s and s.sold then
      c.Set(names[i], "Est: " .. MW.Commas(math.floor(s.sold + 0.5)) .. " a day", sub, i == 1 and T.accent or T.blue)
    else
      c.Set(names[i], "Not counted yet", sub, T.line, T.faint)
    end
  end
  y = y - CARD_H - 10
  local share = MW.Writs and MW.Writs.Share(sides[1] and sides[1].sold, sides[2] and sides[2].sold)
  wv.share:ClearAllPoints() wv.share:SetPoint("TOPLEFT", P, y)
  Fit(wv.share, share or "Not enough counted yet to compare.")
  y = y - 18
  wv.note:ClearAllPoints() wv.note:SetPoint("TOPLEFT", P, y)
  Fit(wv.note, "1 a writ. Writs opened from Sealed Writs never sell here, so writs take more than this.")
  y = y - 22
  -- what it's made from, and how many of each the writ's and the item's sales use. The owner, 10 Dec 2026: "if it takes
  -- 8 to make and 4 were bought maybe 32 were for that. it is not perfect, it's just quick"
  local mats = C.WritMats(sides[1] and sides[1].id, sides[1] and sides[1].sold, sides[2] and sides[2].sold)
  local cols = C.MAT_COLS
  if mats and #mats > 0 then
    wv.h4.At(y, "WHAT IT'S MADE FROM", "a day, from the Forge")
    y = y - 16
    for k = 0, #mats do
      local row = wv.mats[k + 1]
      if not row then
        row = {}
        local x = P
        for c, col in ipairs(cols) do
          row[c] = Text(wv, k == 0 and "GameFontNormalSmall" or "GameFontHighlightSmall", col[2], col[3], k == 0 and T.faint or T.text)
          row[c].x = x
          x = x + col[2] + 6
        end
        wv.mats[k + 1] = row
      end
      local m = mats[k]
      for c, col in ipairs(cols) do
        local fs = row[c]
        fs:ClearAllPoints() fs:SetPoint("TOPLEFT", fs.x, y)
        Fit(fs, k == 0 and col[1] or m.cells[c])
        if k > 0 then fs.color = (c == #cols and m.over) and T.warn or (m.cells[c] == "-" and T.faint or T.text) Kit.Ink(fs, fs.color) end
        fs:Show()
      end
      y = y - 15
    end
    for k = #mats + 2, #wv.mats do for _, fs in ipairs(wv.mats[k]) do fs:Hide() end end
    y = y - 8
  else
    wv.h4.l:Hide() wv.h4.r:Hide()
    for _, row in ipairs(wv.mats) do for _, fs in ipairs(row) do fs:Hide() end end
  end
  -- their sales each 3 hours, the last 2 days, one over the other
  for i, h in ipairs({ wv.h2, wv.h3 }) do
    h.At(y, (i == 1 and "ITEM" or "WRIT") .. " SOLD EACH 3 HOURS, LAST 2 DAYS")
    y = y - 16
    local fs = sides[i] and C.ForgeSeries(sides[i].id)
    local vals, labels, faint, any = {}, {}, {}, false
    for k, b in ipairs(fs and fs.blocks or {}) do
      local v = b.sold
      labels[k] = v and Short(v) or (b.guess and "?" or "")
      if v and v <= 0 then v = nil end
      vals[k] = v
      faint[k] = v and (k == #fs.blocks or b.part) or nil
      if v then any = true end
    end
    local c, e = wv.bars[i], wv.empty[i]
    if any then
      e:Hide()
      c:ClearAllPoints() c:SetPoint("TOPLEFT", P, y) c:Show()
      SetBars(c, vals, labels, nil, #fs.blocks, faint)
      BlockLabels(c, fs.blocks, "now")
      y = y - THREE_H - 20 - LABEL_ROW
    else
      c:Hide()
      e:ClearAllPoints() e:SetPoint("TOPLEFT", P, y) e:Show()
      e.Set("None counted in the last 2 days yet.", "Each bar is 3 hours; they fill in as the Forge counts sales.")
      y = y - THREE_H - 10
    end
  end
  return y - 4
end

-- Taller than the screen (a long page: both sales graphs, the price, what's listed): drawn smaller to fit, never cut
-- off at the top or bottom. Back to full size when it fits.
C.SCREEN_ROOM = 40
function C.FitScreen()
  local sh = UIParent and UIParent.GetHeight and UIParent:GetHeight()
  local h = cf:GetHeight()
  local s = 1
  if sh and sh > 0 and h and h > 0 and h > sh - C.SCREEN_ROOM then s = (sh - C.SCREEN_ROOM) / h end
  -- open already (Week to Table, a longer page): its top left stays where it is. A place is counted in the window's
  -- own scale, so a new scale alone moved it across the screen, also after you'd dragged it
  local was = cf.GetScale and cf:GetScale() or 1
  local l, t = cf.GetLeft and cf:GetLeft(), cf.GetTop and cf:GetTop()
  cf:SetScale(s)
  if cf:IsShown() and type(was) == "number" and was > 0 and s ~= was and type(l) == "number" and type(t) == "number" then
    cf:ClearAllPoints()
    cf:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l * was / s, t * was / s)
  end
  return s
end

-- An item's page: its words, then its graphs (mode "week" or "days") or its days' table ("table"). Without a mode,
-- the one shown last. Placed (Place) once its height and scale are set: placed first, it was put by the size of the
-- page before and then moved by its own new scale.
function C.Show(id, opts, mode)
  id = tonumber(id)
  if not id then return end
  opts = opts or {}
  if not cf then Build() end
  local want = mode or opts.mode or chartMode or "week"
  local item, writ
  if MW.Writs and MW.Writs.Pair then item, writ = MW.Writs.Pair(id) end
  local paired = item ~= nil or writ ~= nil
  mode = want
  if mode == "writ" and not paired then mode = "week" end
  if mode ~= "days" and mode ~= "table" and mode ~= "writ" then mode = "week" end
  -- an item without a writ shows the week, and the next writ's page opens on the Writ view again
  shownId, shownOpts, shownMode = id, opts, mode
  waiting = {}
  if not (want == "writ" and not paired) then chartMode = mode end
  C.PageShown(true)
  C.WritHidden()
  cf.writBtn:SetShown(paired)
  cf.writBtn:SetOn(mode == "writ")
  cf.weekBtn:SetOn(mode == "week") cf.dayBtn:SetOn(mode == "days") cf.tableBtn:SetOn(mode == "table")
  cf.title.boxW = paired and (CH_W - 252) or (CH_W - 208)
  cf.title:SetWidth(cf.title.boxW)
  Fit(cf.title, (MW.Flags and MW.Flags.Mark(id) or "") .. (ItemName(id) or ("Item " .. id)))
  local y = -42
  if opts.line1 then
    cf.line1:Show()
    Fit(cf.line1, opts.line1)
    y = y - 20
  else
    cf.line1:Hide()
  end
  -- its flags (MW.Flags), a line each: the Darkmoon Faire takes it, what a writ wants and its writ sells for
  cf.flagLines = cf.flagLines or {}
  local flags = MW.Flags and MW.Flags.Lines(id) or {}
  for i = 1, math.max(#flags, #cf.flagLines) do
    local fs = cf.flagLines[i]
    if flags[i] then
      if not fs then fs = Text(cf, "GameFontHighlightSmall", CIW, "LEFT", T.dim) cf.flagLines[i] = fs end
      fs:ClearAllPoints() fs:SetPoint("TOPLEFT", P, y) Fit(fs, flags[i]) fs:Show()
      y = y - 16
    elseif fs then
      fs:Hide()
    end
  end
  if #flags > 0 then y = y - 4 end
  if mode == "writ" then
    for _, fs in ipairs(cf.pl) do fs:Hide() end
    for _, fs in ipairs(cf.pv) do fs:Hide() end
    C.TableShown(false)
    C.PageHidden()
    cf.note:Hide()
    y = C.ShowWrit(id, item, writ, y - 4)
    cf:SetHeight(-y + 14)
    C.FitScreen()
    Place(opts.anchor)
    cf:Show()
    if not quiet then cf:Raise() end
    return
  end
  local p = C.Panel(id, opts)
  C.shown = p
  if mode ~= "table" then
    -- the decision page (C.ShowPage): none of the table's words or the old graphs
    for _, fs in ipairs(cf.pl) do fs:Hide() end
    for _, fs in ipairs(cf.pv) do fs:Hide() end
    C.TableShown(false)
    y = C.ShowPage(id, opts, mode, p, y - 4)
    cf.note:Hide()
    cf:SetHeight(-y + 14)
    C.FitScreen()
    Place(opts.anchor)
    cf:Show()
    if not quiet then cf:Raise() end
    return
  end
  C.PageHidden()
  cf.note:Show()
  local n = 0
  for k, l in ipairs(C.PageLines(p, opts)) do
    if l[1] and k > 1 then y = y - 6 end
    local probe = cf.pv[1] or Text(cf, "GameFontHighlightSmall", VW, "LEFT", T.text)
    cf.pv[1] = probe
    for j, part in ipairs(C.Wrap(probe, l[2], VW)) do
      n = n + 1
      local h = cf.pl[n] or Text(cf, "GameFontNormalSmall", LW, "LEFT", T.faint)
      local v = cf.pv[n] or Text(cf, "GameFontHighlightSmall", VW, "LEFT", T.text)
      cf.pl[n], cf.pv[n] = h, v
      h:ClearAllPoints() h:SetPoint("TOPLEFT", P, y)
      v:ClearAllPoints() v:SetPoint("TOPLEFT", P + LW + 4, y)
      Fit(h, j == 1 and l[1] or "")
      h:SetShown(j == 1 and l[1] ~= nil)
      Fit(v, part)
      v.color = l[3]
      Color(v, l[3])
      v:Show()
      y = y - 15
    end
  end
  for k = n + 1, #cf.pl do cf.pl[k]:Hide() end
  for k = n + 1, #cf.pv do cf.pv[k]:Hide() end
  y = y - 12
  local note
  y, note = C.ShowTable(p, opts, y)
  cf.note:ClearAllPoints()
  cf.note:SetPoint("TOPLEFT", P, y - 6)
  Fit(cf.note, note)
  cf:SetHeight(-(y - 6) + 26)
  C.FitScreen()
  Place(opts.anchor)
  cf:Show()
  if not quiet then cf:Raise() end
end

function C.ShowMySales(anchor)
  if not cf then Build() end
  local w = C.MyWeek()
  if not w then return end
  shownId = nil
  Place(anchor)
  C.PageShown(false)
  Fit(cf.title, "Your sales: the last week")
  Fit(cf.line1, w.n > 0 and (w.n .. " sold for " .. MW.Money(w.net) .. ", after the house's cut"
    .. (w.costed > 0 and ("; profit " .. MW.Money(w.profit)) or "")) or "No sales yet this week")
  Fit(cf.t1, "GOLD A DAY, after the house's cut")
  local vals, labels = {}, {}
  for i, d in ipairs(w.days) do
    vals[i] = d.net > 0 and d.net or nil
    labels[i] = d.net > 0 and MW.Money(d.net) or ""
  end
  SetBars(cf.c1, vals, labels, nil, #w.days)
  DayLabels(cf.c1, w.days)
  Fit(cf.t2, "MOST GOLD")
  for i, l in ipairs(cf.list) do
    local it = w.items[i]
    if it then
      Fit(l[1], it.n .. "  " .. (it.name or "?") .. (it.vendor and " (vendor)" or ""))
      -- the gold, then the profit on those whose cost is known
      Fit(l[2], MW.Money(it.net) .. (it.profit and ((it.profit < 0 and ", " or ", +") .. MW.Money(it.profit)) or ""))
      Color(l[2], it.profit and it.profit < 0 and T.bad or T.good)
      l[1]:Show() l[2]:Show()
    else
      l[1]:Hide() l[2]:Hide()
    end
  end
  if w.costed > 0 then
    Fit(cf.sum, "Profit " .. MW.Money(w.profit) .. " on " .. w.costed .. " of " .. w.n .. " sold"
      .. (w.costedNet > 0 and (" (" .. math.floor(w.profit / w.costedNet * 100 + 0.5) .. "% of what they brought)") or "") .. ".")
    Color(cf.sum, w.profit < 0 and T.bad or T.text)
  else
    Fit(cf.sum, w.n > 0 and "Profit shows for what you buy or craft from now on." or "")
    Color(cf.sum, T.dim)
  end
  Fit(cf.note, "Cost: what you paid, or the materials when you crafted it.")
  cf:Show()
  cf:Raise()
end

function C.Shown() return cf and cf:IsShown() or false end

---------------------------------------------------------------------------------------------------------------------
-- Opening one from an item: the right mouse button going up while the tooltip shows an item. Plain, in the auction
-- house window (Blizzard's or Hammerprice's) while it's open; with Ctrl, anywhere. What the mouse pointed at is noted
-- when the button goes down (by the time it's up, the click may have changed it). Craftwright's own windows open
-- their charts themselves.

local function Within(frame, list)
  local n = 0
  while frame and n < 50 do
    for _, x in ipairs(list) do if x and frame == x then return true end end
    frame = frame.GetParent and frame:GetParent() or nil
    n = n + 1
  end
  return false
end

-- The item the tooltip was opened for. A recipe's tooltip ends with the item it makes, and GetItem gives that one
-- (Ctrl+right-click on "Recipe: Elixir of Strength" opened Elixir of Strength), so the tooltip's own data comes first.
function C.TooltipItem(tt)
  if not (tt and tt.IsShown and tt:IsShown()) then return nil end
  if tt.GetPrimaryTooltipData then
    local ok, d = pcall(tt.GetPrimaryTooltipData, tt)
    local item = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item or 0
    if ok and type(d) == "table" and d.type == item and type(d.id) == "number" and d.id > 0 then return d.id end
  end
  if not tt.GetItem then return nil end
  local ok, _, link = pcall(tt.GetItem, tt)
  return ok and type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

local function Hovered()
  local tt = GameTooltip
  local id = C.TooltipItem(tt)
  if not id then return nil end
  return id, tt.GetOwner and tt:GetOwner() or nil
end

-- What a right-click at this moment opens: an item id, or nil.
function C.RightClick(id, owner)
  if not id then return nil end
  local alt = IsAltKeyDown and IsAltKeyDown()
  local shift = IsShiftKeyDown and IsShiftKeyDown()
  local ctrl = IsControlKeyDown and IsControlKeyDown()
  if alt or shift then return nil end
  if owner and Within(owner, { _G.MarketwrightCharts, _G.CraftwrightMoney, _G.CraftwrightFrame }) then return nil end
  if ctrl then return id end
  if MW.S and MW.S.ahOpen and owner and Within(owner, { _G.AuctionHouseFrame, _G.AuctionFrame, _G.HammerpriceFrame }) then
    return id
  end
  return nil
end

-- A name the page was waiting on has come (its title or a writ's material read "Item 11590" until it was reopened):
-- the same page drawn again where it is, once for a burst of them. Not Your sales (no item shown).
local redraw = false
local names = CreateFrame("Frame")
pcall(names.RegisterEvent, names, "GET_ITEM_INFO_RECEIVED")
names:SetScript("OnEvent", function(_, _, id, success)
  if not (id and waiting[id]) then return end
  waiting[id] = nil
  -- the game has no such item: a redraw would ask again and loop on it for good
  if success == false then return end
  if redraw or not (C.Shown() and shownId) then return end
  redraw = true
  local function again()
    redraw = false
    if not (C.Shown() and shownId) then return end
    local keep = chartMode   -- the view the next page opens on: not this redraw's to change
    quiet = true
    pcall(C.Show, shownId, shownOpts, shownMode)
    quiet, chartMode = false, keep
  end
  if C_Timer and C_Timer.After then C_Timer.After(0.3, again) else again() end
end)

local aim
local mouse = CreateFrame("Frame")
pcall(mouse.RegisterEvent, mouse, "GLOBAL_MOUSE_DOWN")
pcall(mouse.RegisterEvent, mouse, "GLOBAL_MOUSE_UP")
mouse:SetScript("OnEvent", function(_, event, button)
  if button ~= "RightButton" or not MW.On() then return end
  if event == "GLOBAL_MOUSE_DOWN" then
    local id, owner = Hovered()
    aim = id and { id = id, owner = owner } or nil
    return
  end
  local a = aim
  aim = nil
  local id = a and C.RightClick(a.id, a.owner)
  if id then pcall(C.Show, id) end
end)

-- an item link in chat: Ctrl+right-click it
if hooksecurefunc and SetItemRef then
  pcall(hooksecurefunc, "SetItemRef", function(link, _, button)
    if button == "RightButton" and MW.On() and IsControlKeyDown and IsControlKeyDown() and type(link) == "string" then
      local id = tonumber(link:match("^item:(%d+)"))
      if id then pcall(C.Show, id) end
    end
  end)
end
