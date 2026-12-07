-- An item's page: what to decide from, in words (its price now against its usual, how fast what's up sells, where
-- yours stand, what to list at, and what's worth buying to flip or craft), then its graphs (the week, or the last 3
-- days) or its days as a table; and your own sales this week. Open one: right-click an item in the auction house window
-- (Blizzard's or Hammerprice's), Ctrl+right-click an item anywhere else (bags, chat links, other windows), or
-- /mw price <item link or name>.
--
--   Marketwright.Charts.Show(id, opts, mode)   mode: "week" (graphs), "days" (the last 3 days' graphs) or "table";
--                                          none: the one shown last. opts, all optional: line1 (the line under the title);
--                                          ids (other items cost needs prices of); cost(price), materials cost each
--                                          from price(id) -> lowest, typical at that point; anchor (a frame to sit under)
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

local function ItemName(id)
  local name
  if C_Item and C_Item.GetItemNameByID then name = C_Item.GetItemNameByID(id) end
  if not name and GetItemInfo then name = GetItemInfo(id) end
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
  local out = {}
  for pid, pr in pairs(m and m.pairs or {}) do
    if pr.a and pr.b and pr.b > from and pr.b > pr.a then
      local key = pid .. "@" .. pr.a .. "-" .. pr.b
      local sold = spanCache[key]
      if not sold then
        local text = I.Unpack(pr.enc, pr.data)
        sold = text and I.SoldFromText(text) or {}
        spanCache[key] = sold
      end
      out[#out + 1] = { a = pr.a, b = pr.b, sold = sold }
    end
  end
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
  out.prices = C.Points(id, start, opts)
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
    local k = sale.vendor and (sale.name .. "|vendor") or sale.name
    local it = byItem[k]
    if not it then it = { name = sale.name, id = sale.id, n = 0, net = 0, costed = 0, vendor = sale.vendor } byItem[k] = it end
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
local CH_W, CH_H = 460, 392
local CIW = CH_W - 2 * P
local BAR_H = 96   -- Your sales' bars
local G_H = 78     -- an item's two graphs
local LABEL_ROW = 13  -- the 3 days: the second line of labels under a graph (the days), this far under the first
local FAINT_A = 0.35 -- a pale bar's strength
local GUT = 44     -- the graphs' left edge: room for the price scale (both graphs, so their days line up)
local cf
local shownId, shownOpts, chartMode   -- the item shown and how ("week", "days", "table"); nil id: your sales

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
  c.max = max
end

-- Lines: { { points = { { x (0-1), value } }, color } }; a dot at each point, joined to the one before (a point with no
-- value breaks the line). The price at the top and bottom of what's drawn, on the left with a faint line across;
-- `mark` = { series, every (each point; else the newest), w }: that line's prices written over its dots.
local function SetLines(c, series, mark)
  local lo, hi
  for _, sr in ipairs(series) do
    for _, pt in ipairs(sr[1]) do
      if pt[2] then lo, hi = math.min(lo or pt[2], pt[2]), math.max(hi or pt[2], pt[2]) end
    end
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
    Fit(t, MW.Money(v))
    t:Show()
  end
  if lo then
    local dataLo, dataHi = lo, hi
    if hi - lo < 1 then hi, lo = hi + 1, math.max(0, lo - 1) end
    local room = c.h - 22   -- room over the top dot for its price
    local function y(v) return 6 + room * (v - lo) / (hi - lo) end
    -- the scale: the highest price drawn and the lowest (one, when they're the same)
    for _, v in ipairs(math.floor(dataHi + 0.5) == math.floor(dataLo + 0.5) and { dataLo } or { dataHi, dataLo }) do
      ns = ns + 1
      local fs = c.scale[ns] or Text(c, "GameFontHighlightSmall", GUT - 4, "RIGHT", T.dim)
      local g = c.grid[ns] or Tex(c, "BORDER", T.line)
      c.scale[ns], c.grid[ns] = fs, g
      fs:ClearAllPoints()
      fs:SetPoint("RIGHT", c, "BOTTOMLEFT", c.x0 - 4, y(v))
      Fit(fs, MW.Money(v))
      fs:Show()
      g:ClearAllPoints()
      g:SetPoint("LEFT", c, "BOTTOMLEFT", c.x0, y(v))
      g:SetSize(c.w, 1)
      Kit.Paint(g, T.line, 0.8)
      g:Show()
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
    end
  end
  for i = nd + 1, #c.dots do c.dots[i]:Hide() end
  for i = nl + 1, #c.lines do if c.lines[i] then c.lines[i]:Hide() end end
  for i = nm + 1, #c.marks do c.marks[i]:Hide() end
  for i = ns + 1, #c.scale do c.scale[i]:Hide() c.grid[i]:Hide() end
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
  -- an item's page: a heading and its words a line, then its graphs (C.ShowGraphs) or its days' table (C.ShowTable)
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
  cf.g1 = MakeChart(cf, 0, G_H, GUT)
  cf.g2 = MakeChart(cf, 0, G_H, GUT)
  cf.gh1 = Text(cf, "GameFontNormalSmall", 220, "LEFT", T.faint)
  cf.gh2 = Text(cf, "GameFontNormalSmall", 140, "LEFT", T.faint)
  cf.g3 = MakeChart(cf, 0, G_H, GUT)
  cf.gh3 = Text(cf, "GameFontNormalSmall", 160, "LEFT", T.faint)
  cf.g4 = MakeChart(cf, 0, G_H, 0)   -- sold each 3 hours: no price scale, so the bars and their numbers have the room
  cf.gh4 = Text(cf, "GameFontNormalSmall", 220, "LEFT", T.faint)
  cf.lg4 = {}
  cf.bsum = Text(cf, "GameFontHighlightSmall", CIW, "LEFT", T.dim)
  cf.lsum1 = Text(cf, "GameFontHighlightSmall", CIW, "LEFT", T.text)
  cf.lsum2 = Text(cf, "GameFontHighlightSmall", CIW, "LEFT", T.dim)
  cf.lg1, cf.lg2, cf.lg3 = {}, {}, {}
  cf.gsum = Text(cf, "GameFontHighlightSmall", CIW, "LEFT", T.text)
end

-- Where it opens: under the frame that asked, beside the auction house window, or in the middle. Once open, it stays
-- where you put it.
local function Place(anchor)
  if cf:IsShown() then return end
  cf:ClearAllPoints()
  if anchor and anchor.IsShown and anchor:IsShown() then cf:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6) return end
  for _, ah in ipairs({ _G.HammerpriceFrame, _G.AuctionHouseFrame, _G.AuctionFrame }) do
    if ah and ah.IsVisible and ah:IsVisible() and ah.GetRight and ah:GetRight() and UIParent.GetRight and UIParent:GetRight()
       and ah:GetRight() * ah:GetEffectiveScale() + CH_W * cf:GetEffectiveScale() + 8 < UIParent:GetRight() * UIParent:GetEffectiveScale() then
      cf:SetPoint("TOPLEFT", ah, "TOPRIGHT", 6, 0)
      return
    end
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

function Midnights(c, ks, n)
  for i, k in ipairs(ks) do
    local l = c.days[i] or Tex(c, "BORDER", T.line)
    c.days[i] = l
    Kit.Paint(l, T.line, 0.9)
    l:ClearAllPoints()
    l:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", c.x0 + (k - 1) / n * c.w, 0)
    l:SetSize(1, c.h)
    l:Show()
  end
  for i = #ks + 1, #c.days do c.days[i]:Hide() end
end

local function BlockLabels(c, blocks)
  local list, n, starts = {}, #blocks, {}
  for k, b in ipairs(blocks) do list[k] = { (k - 0.5) / n, HourName(b.t), 32 } end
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
--   low, listed, typical, at, near (MW.Item); usual (its usual lowest: the middle of the days' lowest, 2 days or more),
--   verdict ("cheap", "about usual", "high"; nil without a usual), rangeLo, rangeHi, rangeDays;
--   per, hours (MW.SoldPerDay), through (hours for what's up to sell through);
--   mine (how many of yours are up), mineAt, ours (C.Ours, when you have some up);
--   sellAt (one step under the lowest; the lowest when it's yours), share, sellUnits, sellHours, vendor;
--   buy = { { basis ("vendor", "resell", "craft"), under, now (the lowest is under it now) } };
--   caveat (MW.SalesEvidence's line); week (C.Week); days (the days with anything scanned, newest first).
function C.Panel(id, opts)
  opts = opts or {}
  local p = { id = id }
  local low, listed, typ, at, near = MW.Item(id)
  p.low, p.listed, p.typical, p.at, p.near = low, listed or 0, typ, at, near
  local week = C.Week(id, opts)
  p.week = week
  local lows, lo, hi = {}, nil, nil
  for _, d in ipairs(week.days) do
    if d.low then
      lows[#lows + 1] = d.low
      lo, hi = math.min(lo or d.low, d.low), math.max(hi or d.low, d.low)
    end
  end
  p.rangeDays = #lows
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

-- The page's words: { { heading (on a section's first line), text, colour } }, a section at a time.
function C.PageLines(p, opts)
  local out = {}
  local function add(head, text, c) out[#out + 1] = { head, text, c or T.text } end
  local M, C2 = MW.Money, MW.Commas
  -- price now: the lowest and what it means, then typical and its range, each its own line
  if p.low then
    local v = "Lowest " .. M(p.low)
    if p.verdict == "cheap" then v = v .. ": cheap, " .. math.floor(-p.off * 100 + 0.5) .. "% under its usual " .. M(p.usual)
    elseif p.verdict == "high" then v = v .. ": high, " .. math.floor(p.off * 100 + 0.5) .. "% over its usual " .. M(p.usual)
    elseif p.verdict then v = v .. ": about its usual " .. M(p.usual) end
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
    add("SUPPLY", C2(p.listed) .. " listed, about " .. Num(p.per) .. " sell a day"
      .. (p.through and (": sells out in about " .. C.Span(p.through)) or "") .. ".")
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
      or ("List at " .. M(p.sellAt) .. ", " .. M(p.low - p.sellAt) .. " under the lowest."))
    if p.sellHours then
      local n = math.floor(1 / p.share + 0.5)
      local what = (p.mine > 1 and ("Your " .. C2(p.sellUnits))) or (p.mine == 1 and "Yours")
        or (p.sellUnits > 1 and ("A stack of " .. p.sellUnits)) or "One"
      local why
      if p.near == 0 then why = "; no one else is near the lowest."
      elseif p.near then why = " at 1 in " .. n .. " sales (" .. p.near .. (p.near == 1 and " other" or " others") .. " near the lowest)."
      else why = " at an assumed 1 in " .. n .. " sales." end
      add(nil, what .. (p.mine > 1 and " sell" or " sells") .. " in about " .. C.Span(p.sellHours) .. why, T.dim)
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
    elseif b.basis == "resell" then v = "Resell under " .. M(b.under) .. " (usual " .. M(p.usual) .. " less the 5% cut)"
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

-- Shows or hides an item's graphs.
function C.GraphsShown(on)
  if not cf then return end
  for _, x in ipairs({ cf.g1, cf.g2, cf.gh1, cf.gh2, cf.gsum }) do x:SetShown(on) end
  if not on then
    for _, x in ipairs({ cf.g3, cf.gh3, cf.lsum1, cf.lsum2 }) do x:Hide() end
    for _, pool in ipairs({ cf.lg1, cf.lg2, cf.lg3 }) do for _, e in ipairs(pool) do e.sq:Hide() e.fs:Hide() end end
  end
  if not on then C.ThreeShown(false) end
end

-- Shows or hides the sold-each-3-hours graph (the week's view only).
function C.ThreeShown(on)
  if not cf then return end
  for _, x in ipairs({ cf.g4, cf.gh4, cf.bsum }) do x:SetShown(on) end
  if not on then for _, e in ipairs(cf.lg4) do e.sq:Hide() e.fs:Hide() end end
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
  if on then
    for _, l in ipairs(cf.list) do l[1]:Hide() l[2]:Hide() end
  else
    for _, fs in ipairs(cf.pl) do fs:Hide() end
    for _, fs in ipairs(cf.pv) do fs:Hide() end
    C.TableShown(false)
    C.GraphsShown(false)
    cf.note:ClearAllPoints()
    cf.note:SetPoint("TOPLEFT", P, -354)
    cf.line1:Show()
    cf:SetHeight(CH_H)
  end
end

-- Sold each 3 hours over the last 2 days, from y down: a bar for each with its number, the one now pale (still
-- filling) and any scans saw under half of pale too, the hours under them and the days under those, and the busiest
-- named. The owner, 6 Dec 2026: "the sales graph is just so hard to read, i want to see sales per day and 3 hours
-- still". The y under it.
function C.ShowThree(id, y)
  C.ThreeShown(true)
  local data = C.Blocks(id, { block = C.BLOCK3, blocks = C.BLOCKS3 })
  local n = #data.blocks
  local sold, labels, mine, faint = {}, {}, {}, {}
  local best
  for k, b in ipairs(data.blocks) do
    sold[k], mine[k] = b.sold, b.mine
    labels[k] = b.sold and Short(b.sold) or ""
    faint[k] = b.sold and (k == n or (b.cover or 0) < b.hours / 2) or nil
    if b.sold and not faint[k] and (not best or b.sold > data.blocks[best].sold) then best = k end
  end
  Legend(cf.gh4, cf.lg4, y, "SOLD EACH 3 HOURS, LAST 2 DAYS", {})
  y = y - 16
  local g = cf.g4
  g:ClearAllPoints()
  g:SetPoint("TOPLEFT", P, y)
  SetBars(g, sold, labels, mine, n, faint)
  BlockLabels(g, data.blocks)
  y = y - G_H - 20 - LABEL_ROW
  cf.bsum:ClearAllPoints()
  cf.bsum:SetPoint("TOPLEFT", P, y)
  if best then
    local b = data.blocks[best]
    Fit(cf.bsum, "Busiest: " .. HourName(b.t) .. " to " .. HourName(b.t + C.BLOCK3) .. " " .. date("%a", b.t)
      .. ", about " .. Short(b.sold) .. ". Pale: still filling, or few scans.")
  else
    Fit(cf.bsum, "None seen sold in the last 2 days yet.")
  end
  return y - 18
end

-- An item's graphs from y down: how many sold (everyone's and yours) and its prices, a day at a time for the week
-- ("week") or 6 hours at a time for the last 3 days ("days"). The y under them, and the note to end on.
function C.ShowGraphs(id, opts, mode, y)
  C.GraphsShown(true)
  local sold, labels, mine, faint, n = {}, {}, {}, {}, 0
  local low, typ, cost = {}, {}, {}
  local sum, xlabels
  if mode == "days" then
    local data = C.Blocks(id, opts)
    n = #data.blocks
    for k, b in ipairs(data.blocks) do
      sold[k], mine[k] = b.sold, b.mine
      labels[k] = b.sold and Num(b.sold) or ""
      faint[k] = b.sold and (b.cover or 0) < b.hours / 2 or nil   -- scans saw under half of it: a guess, drawn pale
    end
    for _, pt in ipairs(data.prices) do
      local k = n
      while k > 1 and pt.t < data.blocks[k].t do k = k - 1 end
      local x = math.min(1, math.max(0, (k - 1 + (pt.t - data.blocks[k].t) / C.BLOCK) / n))
      low[#low + 1], typ[#typ + 1], cost[#cost + 1] = { x, pt.low }, { x, pt.typical }, { x, pt.cost }
    end
    xlabels = function(c) BlockLabels(c, data.blocks) end
    local got = math.floor(data.sold + 0.5)
    sum = (got > 0 and ("The last 3 days: about " .. got .. " sold.") or "The last 3 days: none seen sold.")
      .. (data.mine > 0 and (" You sold " .. data.mine .. " for " .. MW.Money(data.net) .. ".") or "")
  else
    local data = C.Week(id, opts)
    n = #data.days
    for i, d in ipairs(data.days) do
      sold[i], mine[i] = d.sold, d.mine
      labels[i] = d.sold and Short(d.sold) or ""
      if i == #data.days and d.sold then faint[i] = true end   -- today: still filling
      local x = (i - 0.5) / n
      low[i], typ[i], cost[i] = { x, d.low }, { x, d.typical }, { x, d.cost }
    end
    xlabels = function(c) DayLabels(c, data.days) end
    local h = math.floor(data.hours + 0.5)
    sum = h >= 1 and ("This week: " .. math.floor(data.sold + 0.5) .. " seen sold in " .. h .. (h == 1 and " hour" or " hours") .. " of your scans.")
      or "This week: no scans yet to count sales from."
    local forge = MW.ForgeSold and MW.ForgeSold(id)
    if forge then sum = sum .. " The Forge: about " .. Short(forge) .. " a day." end
    sum = sum .. (data.mine > 0 and (" You sold " .. data.mine .. " for " .. MW.Money(data.net) .. ".") or "")
  end
  Legend(cf.gh1, cf.lg1, y, mode == "days" and "SOLD EACH 6 HOURS" or "SOLD EACH DAY, THIS WEEK", { { T.accentD, "Everyone" }, { T.good, "Yours" } })
  y = y - 16
  cf.g1:ClearAllPoints()
  cf.g1:SetPoint("TOPLEFT", P, y)
  SetBars(cf.g1, sold, labels, mine, n, faint)
  xlabels(cf.g1)
  local under = mode == "days" and 20 + LABEL_ROW or 20   -- the 3 days: hours, then days, under each graph
  y = y - G_H - under
  if mode ~= "days" then y = C.ShowThree(id, y) else C.ThreeShown(false) end
  local key = { { T.text, "Lowest" }, { T.blue, "Typical" } }
  if opts.cost then key[3] = { T.bad, "Materials" } end
  Legend(cf.gh2, cf.lg2, y, "PRICE EACH", key)
  y = y - 16
  cf.g2:ClearAllPoints()
  cf.g2:SetPoint("TOPLEFT", P, y)
  SetLines(cf.g2, { { low, T.text }, { typ, T.blue }, { cost, T.bad } }, { series = 1, every = mode ~= "days", w = cf.g2.w / n - 2 })
  xlabels(cf.g2)
  y = y - G_H - under
  y = C.ShowListed(id, y)
  cf.gsum:ClearAllPoints()
  cf.gsum:SetPoint("TOPLEFT", P, y)
  Fit(cf.gsum, sum)
  y = y - 16
  return y, mode == "days" and "Typical: middle of the cheapest 15%. Blank: no scan. Pale: few scans."
    or "Typical: the middle of the cheapest 15%. Blank days had no scan."
end

-- What's listed now at each price, from y down: bars of how many at each price (yours in green), a line where half of
-- them are cheaper, and that in words. The owner, 6 Dec 2026: "show where the prices are centered and somehow take
-- into account the supply at that price". None seen: nothing drawn. The y under it.
function C.ShowListed(id, y)
  local g = cf.g3
  local L = C.Listed(id)
  local lad = L and C.Ladder(L.lots)
  if not lad then
    for _, x in ipairs({ g, cf.gh3, cf.lsum1, cf.lsum2 }) do x:Hide() end
    for _, e in ipairs(cf.lg3) do e.sq:Hide() e.fs:Hide() end
    return y
  end
  for _, x in ipairs({ g, cf.gh3, cf.lsum1, cf.lsum2 }) do x:Show() end
  local mineAny = false
  for _, b in ipairs(lad.bands) do if b.mine > 0 then mineAny = true end end
  local key = { { T.accentD, "Everyone" } }
  if mineAny then key[#key + 1] = { T.good, "Yours" } end
  key[#key + 1] = { T.blue, "Half are cheaper" }
  Legend(cf.gh3, cf.lg3, y, "LISTED AT EACH PRICE", key)
  y = y - 16
  g:ClearAllPoints()
  g:SetPoint("TOPLEFT", P, y)
  local vals, labels, mine = {}, {}, {}
  for k, b in ipairs(lad.bands) do
    vals[k], mine[k] = b.n > 0 and b.n or nil, b.mine
    labels[k] = b.n > 0 and Short(b.n) or ""
  end
  local n = #lad.bands
  SetBars(g, vals, labels, mine, n)
  -- the middle: a line up the graph at its price, the price over it
  local frac = lad.hi > lad.lo and math.min(1, (lad.middle - lad.lo) / (lad.hi - lad.lo)) or 0.5
  local x = g.x0 + frac * g.w
  g.mid = g.mid or Tex(g, "OVERLAY", T.blue)
  Kit.Paint(g.mid, T.blue, 0.9)
  g.mid:ClearAllPoints()
  g.mid:SetPoint("BOTTOMLEFT", g, "BOTTOMLEFT", x, 0)
  g.mid:SetSize(2, g.h)
  g.mid:Show()
  -- the cheapest under the first bar, the dearest drawn under the last, the middle's price at its line
  Labels(g, { { 0.5 / n, MW.Money(lad.lo), 70 }, { (n - 0.5) / n, MW.Money(lad.hi), 70 } })
  Midnights(g, {}, n)
  y = y - G_H - 20
  cf.lsum1:ClearAllPoints()
  cf.lsum1:SetPoint("TOPLEFT", P, y)
  Fit(cf.lsum1, "Half of the " .. Short(lad.total) .. " listed are " .. MW.Money(lad.middle) .. " or less.")
  y = y - 15
  local ago = C.Span(math.max(0, I.Now() - L.t) / 3600)
  cf.lsum2:ClearAllPoints()
  cf.lsum2:SetPoint("TOPLEFT", P, y)
  Fit(cf.lsum2, (L.from == "search" and "From a search " or "From the scan ") .. ago .. " ago."
    .. (lad.over > 0 and (" " .. Short(lad.over) .. " more are dearer, up to " .. MW.Money(lad.top) .. ".") or ""))
  return y - 18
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

-- Taller than the screen (a long page: both sales graphs, the price, what's listed): drawn smaller to fit, never cut
-- off at the top or bottom. Back to full size when it fits.
C.SCREEN_ROOM = 40
function C.FitScreen()
  local sh = UIParent and UIParent.GetHeight and UIParent:GetHeight()
  local h = cf:GetHeight()
  local s = 1
  if sh and sh > 0 and h and h > 0 and h > sh - C.SCREEN_ROOM then s = (sh - C.SCREEN_ROOM) / h end
  cf:SetScale(s)
  return s
end

-- An item's page: its words, then its graphs (mode "week" or "days") or its days' table ("table"). Without a mode,
-- the one shown last.
function C.Show(id, opts, mode)
  id = tonumber(id)
  if not id then return end
  opts = opts or {}
  if not cf then Build() end
  mode = mode or opts.mode or chartMode or "week"
  if mode ~= "days" and mode ~= "table" then mode = "week" end
  shownId, shownOpts, chartMode = id, opts, mode
  Place(opts.anchor)
  C.PageShown(true)
  cf.weekBtn:SetOn(mode == "week") cf.dayBtn:SetOn(mode == "days") cf.tableBtn:SetOn(mode == "table")
  Fit(cf.title, ItemName(id) or ("Item " .. id))
  local y = -42
  if opts.line1 then
    cf.line1:Show()
    Fit(cf.line1, opts.line1)
    y = y - 20
  else
    cf.line1:Hide()
  end
  local p = C.Panel(id, opts)
  C.shown = p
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
  if mode == "table" then
    C.GraphsShown(false)
    y, note = C.ShowTable(p, opts, y)
  else
    C.TableShown(false)
    y, note = C.ShowGraphs(id, opts, mode, y)
  end
  cf.note:ClearAllPoints()
  cf.note:SetPoint("TOPLEFT", P, y - 6)
  Fit(cf.note, note)
  cf:SetHeight(-(y - 6) + 26)
  C.FitScreen()
  cf:Show()
  cf:Raise()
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
