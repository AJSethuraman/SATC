-- Charts: any item's last week (how many sold a day, its prices a day) and last 3 days (sold each 6 hours, its prices
-- at each scan and search), and your own sales this week. Open one: right-click an item in the auction house window
-- (Blizzard's or Hammerprice's), Ctrl+right-click an item anywhere else (bags, chat links, other windows), or
-- /mw price <item link or name>.
--
--   Marketwright.Charts.Show(id, opts)     opts, all optional: mode ("week", "days"); line1 (the line under the title);
--                                          ids (other items cost needs prices of); cost(price), materials cost each
--                                          from price(id) -> lowest, typical at that point; anchor (a frame to sit under)
--   Marketwright.Charts.ShowMySales(anchor)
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

-- Where the block holding t starts: 12a, 6a, 12p or 6p your time.
local function BlockStart(t)
  local h, mi, se = tonumber(date("%H", t)), tonumber(date("%M", t)), tonumber(date("%S", t))
  local c = t - ((h % (C.BLOCK / 3600)) * 3600 + mi * 60 + se)
  -- on the days the clock goes back or ahead, the hour on it is off by one from the time gone: put it right
  local ch = tonumber(date("%H", c))
  if ch % (C.BLOCK / 3600) ~= 0 then
    for _, shift in ipairs({ 3600, -3600 }) do
      local c2 = c + shift
      if c2 <= t and tonumber(date("%H", c2)) % (C.BLOCK / 3600) == 0 and date("%M%S", c2) == "0000" then return c2 end
    end
  end
  return c
end
C.BlockStart = BlockStart

-- An item's last 3 days in 6-hour blocks: { start, now, blocks = { { t, hours (how long; the last one: so far),
-- sold (about how many, nil: no scans then), mine, cover (hours seen) } }, prices = C.Points, sold, mine, net }. Sold
-- in a block: the rate from the stretches that cover it (averaged where they overlap), over the whole block.
function C.Blocks(id, opts)
  local now = I.Now()
  local starts = { BlockStart(now) }
  for k = 2, C.BLOCKS do starts[k] = BlockStart(starts[k - 1] - 1) end   -- back a block at a time (clock changes too)
  local list = {}
  for k = C.BLOCKS, 1, -1 do list[#list + 1] = starts[k] end
  local start = list[1]
  local out = { start = start, now = now, blocks = {}, sold = 0, mine = 0, net = 0 }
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
    local c = costs[sale]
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
local CH_W, CH_H = 420, 392
local CIW = CH_W - 2 * P
local BAR_H, LINE_H = 96, 96
local cf
local shownId, shownOpts, chartMode   -- what's shown: an item and how; nil id: your sales

local function DayName(day) return date("!%a", day * 86400) end
local function HourName(t) return (date("%I%p", t):gsub("^0", ""):gsub("M$", ""):lower()) end
local function Num(x) return x >= 10 and tostring(math.floor(x + 0.5)) or tostring(math.floor(x * 10 + 0.5) / 10) end

-- A chart area: bars (n columns), dots and lines; labels under it.
local function MakeChart(parent, y, h)
  local c = CreateFrame("Frame", nil, parent)
  c:SetPoint("TOPLEFT", P, y)
  c:SetSize(CIW, h)
  Fill(c, "BACKGROUND", T.panel, 0.6)
  c.h = h
  c.bars, c.mine, c.vals, c.labels, c.dots, c.lines = {}, {}, {}, {}, {}, {}
  return c
end

local function Labels(c, list)   -- list: { { x (0-1), text, width } }
  for i, l in ipairs(list) do
    local fs = c.labels[i]
    if not fs then fs = Text(c:GetParent(), "GameFontHighlightSmall", 60, "CENTER", T.dim) c.labels[i] = fs end
    fs:SetWidth(l[3] or 56)
    fs.boxW = l[3] or 56
    fs:ClearAllPoints()
    fs:SetPoint("TOP", c, "BOTTOMLEFT", l[1] * CIW, -2)
    Fit(fs, l[2])
    fs:Show()
  end
  for i = #list + 1, #c.labels do c.labels[i]:Hide() end
end

-- Bars: n values (nil: none), labels over them (or none), and a part of each in green (mine).
local function SetBars(c, values, labels, mine, n)
  n = n or #values
  local colw = CIW / n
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
    local v = i <= n and values[i] or nil
    if v and v > 0 and max > 0 then
      local hh = math.max(1, room * v / max)
      b:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", (i - 1) * colw + gap, 0)
      b:SetSize(colw - 2 * gap, hh)
      b:Show()
      t:SetPoint("BOTTOM", c, "BOTTOMLEFT", (i - 0.5) * colw, hh + 2)
    else
      b:Hide()
      t:SetPoint("BOTTOM", c, "BOTTOMLEFT", (i - 0.5) * colw, 2)
    end
    local mv = i <= n and mine and mine[i] or 0
    if mv > 0 and max > 0 then
      m:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", (i - 1) * colw + gap, 0)
      m:SetSize(colw - 2 * gap, math.max(1, room * mv / max))
      m:Show()
    else
      m:Hide()
    end
    if labels and i <= n then
      t:SetWidth(math.min(54, colw - 2))
      t.boxW = math.min(54, colw - 2)
      Fit(t, labels[i] or "")
      Color(t, v and T.text or T.faint)
      t:Show()
    else
      t:Hide()
    end
  end
  c.max = max
end

-- Lines: { { points = { { x (0-1), value } }, color } }; a dot at each point, joined to the one before (a point with no
-- value breaks the line).
local function SetLines(c, series)
  local lo, hi
  for _, sr in ipairs(series) do
    for _, pt in ipairs(sr[1]) do
      if pt[2] then lo, hi = math.min(lo or pt[2], pt[2]), math.max(hi or pt[2], pt[2]) end
    end
  end
  for i = 1, #c.bars do c.bars[i]:Hide() c.mine[i]:Hide() c.vals[i]:Hide() end
  local nd, nl = 0, 0
  c.dataLo, c.dataHi = lo, hi   -- the prices themselves (the scale below is widened when they're all one)
  if lo then
    if hi - lo < 1 then hi, lo = hi + 1, math.max(0, lo - 1) end
    local room = c.h - 12
    local function y(v) return 6 + room * (v - lo) / (hi - lo) end
    for _, sr in ipairs(series) do
      local px, py
      for _, pt in ipairs(sr[1]) do
        if pt[2] then
          local x, yy = pt[1] * CIW, y(pt[2])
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
          px, py = x, yy
        else
          px, py = nil, nil
        end
      end
    end
  end
  for i = nd + 1, #c.dots do c.dots[i]:Hide() end
  for i = nl + 1, #c.lines do if c.lines[i] then c.lines[i]:Hide() end end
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
  cf.title = Text(head, "GameFontHighlight", CH_W - 170, "LEFT", T.text)
  cf.title:SetPoint("LEFT", P, 0)
  local close = CloseButton(head)
  close:SetPoint("RIGHT", -6, 0)
  close:SetScript("OnClick", function() cf:Hide() end)
  cf.dayBtn = SmallButton(head, 54, 18, "3 days")
  cf.dayBtn:SetPoint("RIGHT", close, "LEFT", -6, 0)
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
  cf.c2 = MakeChart(cf, -214, LINE_H)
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

local function DayLabels(c, days)
  local list = {}
  for i, d in ipairs(days) do list[i] = { (i - 0.5) / #days, DayName(d.day), 54 } end
  Labels(c, list)
end

-- Under each 6-hour block: the day's name where a day starts, the hour otherwise.
local function BlockLabels(c, blocks)
  local list = {}
  for k, b in ipairs(blocks) do
    local h = tonumber(date("%H", b.t))
    list[k] = { (k - 0.5) / #blocks, h == 0 and date("%a", b.t) or HourName(b.t), 32 }
  end
  Labels(c, list)
end

-- The line under the title for an item nobody passed one for: its price now and how many sell a day.
local function DefaultLine(id)
  local low, listed, typ, at = MW.Item(id)
  local per = MW.SoldPerDay(id)
  local parts = {}
  if low then
    parts[#parts + 1] = "Lowest " .. MW.Money(low) .. ((typ and typ ~= low) and (", typical " .. MW.Money(typ)) or "")
    parts[#parts + 1] = listed .. " up"
  else
    local usual = MW.History and MW.History.Get(id)
    parts[#parts + 1] = at and ("None up now" .. (usual and (", usually " .. MW.Money(usual)) or "")) or "Not in a scan yet"
  end
  parts[#parts + 1] = per and ("about " .. Num(per) .. " sell a day") or "how many sell isn't known yet"
  return table.concat(parts, "  ·  ")
end

-- An item's week or last 3 days.
function C.Show(id, opts, mode)
  id = tonumber(id)
  if not id then return end
  opts = opts or {}
  if not cf then Build() end
  mode = mode or opts.mode or chartMode or "week"
  shownId, shownOpts, chartMode = id, opts, mode
  Place(opts.anchor)
  cf.weekBtn:Show() cf.dayBtn:Show()
  cf.weekBtn:SetOn(mode == "week") cf.dayBtn:SetOn(mode == "days")
  Fit(cf.title, ItemName(id) or ("Item " .. id))
  Color(cf.sum, T.text)
  Fit(cf.line1, opts.line1 or DefaultLine(id))
  cf.c2:Show()
  for _, l in ipairs(cf.list) do l[1]:Hide() l[2]:Hide() end
  if mode == "days" then
    local data = C.Blocks(id, opts)
    local n = #data.blocks
    local sold, labels, mine = {}, {}, {}
    for k, b in ipairs(data.blocks) do
      sold[k], mine[k] = b.sold, b.mine
      labels[k] = b.sold and Num(b.sold) or ""
    end
    SetBars(cf.c1, sold, labels, mine, n)
    BlockLabels(cf.c1, data.blocks)
    Fit(cf.t1, "SOLD EACH 6 HOURS: everyone (orange), yours (green)")
    local low, typ, cost = {}, {}, {}
    for _, p in ipairs(data.prices) do
      local k = n
      while k > 1 and p.t < data.blocks[k].t do k = k - 1 end
      local x = math.min(1, math.max(0, (k - 1 + (p.t - data.blocks[k].t) / C.BLOCK) / n))
      low[#low + 1], typ[#typ + 1], cost[#cost + 1] = { x, p.low }, { x, p.typical }, { x, p.cost }
    end
    SetLines(cf.c2, { { low, T.text }, { typ, T.blue }, { cost, T.bad } })
    BlockLabels(cf.c2, data.blocks)
    Fit(cf.sum, "Last 3 days: about " .. math.floor(data.sold + 0.5) .. " sold"
      .. (data.mine > 0 and ("; you sold " .. data.mine .. " for " .. MW.Money(data.net)) or "") .. ".")
    Fit(cf.note, "Blank blocks had no scans. The last block is so far.")
  else
    local data = C.Week(id, opts)
    local sold, labels, mine = {}, {}, {}
    for i, d in ipairs(data.days) do
      sold[i] = d.sold
      labels[i] = d.sold and Num(d.sold) or ""
      mine[i] = d.mine
    end
    SetBars(cf.c1, sold, labels, mine, #data.days)
    DayLabels(cf.c1, data.days)
    Fit(cf.t1, "SOLD A DAY: everyone (orange), yours (green)")
    local low, typ, cost = {}, {}, {}
    for i, d in ipairs(data.days) do
      local x = (i - 0.5) / #data.days
      low[i], typ[i], cost[i] = { x, d.low }, { x, d.typical }, { x, d.cost }
    end
    SetLines(cf.c2, { { low, T.text }, { typ, T.blue }, { cost, T.bad } })
    DayLabels(cf.c2, data.days)
    Fit(cf.sum, "This week: " .. math.floor(data.sold + 0.5) .. " counted sold in " .. math.floor(data.hours + 0.5)
      .. " hours of scans" .. (data.mine > 0 and ("; you sold " .. data.mine .. " for " .. MW.Money(data.net)) or "") .. ".")
    Fit(cf.note, "Blank days had no scan. It fills in as you and your guild scan.")
  end
  local lo, hi = cf.c2.dataLo, cf.c2.dataHi
  Fit(cf.t2, "PRICE EACH: lowest (white), typical (blue)" .. (opts.cost and ", materials (red)" or "")
    .. (lo and ("  ·  " .. (math.floor(lo + 0.5) == math.floor(hi + 0.5) and MW.Money(lo) or (MW.Money(lo) .. " to " .. MW.Money(hi)))) or ""))
  cf:Show()
  cf:Raise()
end

-- Your sales this week.
function C.ShowMySales(anchor)
  if not cf then Build() end
  local w = C.MyWeek()
  if not w then return end
  shownId = nil
  Place(anchor)
  cf.weekBtn:Hide() cf.dayBtn:Hide()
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
  cf.c2:Hide()
  Labels(cf.c2, {})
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

local function Hovered()
  local tt = GameTooltip
  if not (tt and tt.IsShown and tt:IsShown() and tt.GetItem) then return nil end
  local ok, _, link = pcall(tt.GetItem, tt)
  local id = ok and type(link) == "string" and tonumber(link:match("item:(%d+)"))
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
