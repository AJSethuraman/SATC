-- The market as indexes, like a stock index: goods grouped by the game's own item types (Metal & Stone, Herb, Cloth,
-- Potion, Projectile and so on), each group's typical price now against its usual, weighted by the gold of each item
-- that trades a day. 100 is the group's usual; 110, its prices are a tenth over. Then the items moving most, up and down.
--
--   Marketwright.Index.Compute()   { all, groups (most gold first), up, down, kinds } or nil with no market yet:
--                                   all and each group { name, value, n, gold, change (since the last day recorded),
--                                   since (that day) }; up, down { { id, kind, ratio, now, usual, gold, bought } }
--   Marketwright.Index.Show()      the window (/mw market)
--
-- An item counts once it has X.DAYS days of prices (Marketwright.History), is listed now, and has sales a day
-- (Marketwright.SoldPerDay: the Forge's once it has figures). Its weight: its usual price times its sales a day. Each
-- day's values are kept (X.KEEP days) so the next day can say how far each group moved.

local MW = Marketwright
local I = MW.I
local X = {}
MW.Index = X

X.DAYS = 3            -- an item counts once its usual price has this many days behind it
X.MOVE = 0.15         -- a mover: its typical price this far or more off its usual
X.MOVER_MIN = 10000   -- and at least this much of it (1g) trading a day at its usual
X.KEEP = 30           -- days of index values kept
X.ROWS = 12           -- groups in the window, the most traded first
X.MOVERS = 6          -- movers each way

-- An item's group: the game's item type, and for trade goods and consumables the kind within it (Cloth, Potion).
function X.Kind(id)
  local f = (C_Item and C_Item.GetItemInfoInstant) or rawget(_G, "GetItemInfoInstant")
  if not f then return "Other" end
  local ok, _, itemType, subType, _, _, classID = pcall(f, id)
  if not ok or not itemType or itemType == "" then return "Other" end
  if (classID == 7 or classID == 0) and subType and subType ~= "" then return subType end
  return itemType
end

local function Group(name) return { name = name, w = 0, wr = 0, n = 0, gold = 0 } end

function X.Compute()
  local m = I.Market()
  if not m then return nil end
  local hist = m.hist or {}
  local all, groups, movers = Group("All goods"), {}, {}
  for id in pairs(hist) do
    local usual, _, _, days = MW.History.Get(id)
    if usual and usual > 0 and (days or 0) >= X.DAYS then
      local low, listed, typical = MW.Item(id)
      local now = typical or low
      if now and now > 0 and (listed or 0) > 0 then
        local sold = MW.SoldPerDay(id)
        if sold and sold > 0 then
          local kind = X.Kind(id)
          local g = groups[kind] or Group(kind)
          groups[kind] = g
          local w, ratio = usual * sold, now / usual
          for _, t in ipairs({ g, all }) do
            t.w, t.wr, t.n, t.gold = t.w + w, t.wr + w * ratio, t.n + 1, t.gold + w
          end
          if w >= X.MOVER_MIN and math.abs(ratio - 1) >= X.MOVE then
            local mv = { id = id, kind = kind, ratio = ratio, now = now, usual = usual, gold = w }
            local okR, r = pcall(MW.History.Reset, id)
            mv.bought = okR and r or nil
            movers[#movers + 1] = mv
          end
        end
      end
    end
  end
  local out = { all = all, groups = {}, up = {}, down = {}, kinds = {} }
  for _, g in pairs(groups) do out.groups[#out.groups + 1] = g end
  table.sort(out.groups, function(a, b) if a.gold ~= b.gold then return a.gold > b.gold end return a.name < b.name end)
  for _, t in ipairs(out.groups) do t.value = 100 * t.wr / t.w out.kinds[t.name] = t end
  all.value = all.n > 0 and 100 * all.wr / all.w or nil
  for _, mv in ipairs(movers) do
    if mv.ratio > 1 then out.up[#out.up + 1] = mv else out.down[#out.down + 1] = mv end
  end
  table.sort(out.up, function(a, b) return a.ratio > b.ratio end)
  table.sort(out.down, function(a, b) return a.ratio < b.ratio end)
  -- each group's biggest mover, either way
  for _, list in ipairs({ out.up, out.down }) do
    for _, mv in ipairs(list) do
      local g, size = out.kinds[mv.kind], math.abs(math.log(mv.ratio))
      if not g.top or size > g.topSize then g.top, g.topSize = mv, size end
    end
  end
  -- today's values kept; how far each moved since the last day kept
  if all.value then
    m.idx = m.idx or {}
    local today = I.DayOf(I.Now())
    local rec = { all = all.value }
    for _, g in ipairs(out.groups) do rec[g.name] = g.value end
    m.idx[today] = rec
    local prev
    for d, r in pairs(m.idx) do
      if d < today - X.KEEP then m.idx[d] = nil
      elseif d < today and (not prev or d > prev) then prev = d end
    end
    if prev then
      local p = m.idx[prev]
      all.change, all.since = p.all and (all.value - p.all) or nil, prev
      for _, g in ipairs(out.groups) do
        if p[g.name] then g.change, g.since = g.value - p[g.name], prev end
      end
    end
  end
  return out
end

-- "+12%", "-40%", "8x" (eight times its usual and more)
function X.Pct(ratio)
  if ratio >= 3 then return math.floor(ratio + 0.5) .. "x" end
  local p = math.floor((ratio - 1) * 100 + 0.5)
  return (p > 0 and "+" or "") .. p .. "%"
end

function X.Change(c)
  if not c then return "" end
  local v = math.floor(c * 10 + 0.5) / 10
  if v == math.floor(v) then v = math.floor(v) end
  return (v > 0 and "+" or "") .. string.format(v == math.floor(v) and "%d" or "%.1f", v)
end

---------------------------------------------------------------------------------------------------------------------
-- The window

-- An item's name, or nil until the game has it: never "Item 1234" (the owner, 6 Dec 2026: "item #s are
-- unacceptable"). Names seen before are kept (Flips.lua's MarketwrightDB names); one the game hasn't loaded is asked
-- for, and the window drawn again when it comes (GET_ITEM_INFO_RECEIVED, below). Until then it's left off the list.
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
  if not name then X.waiting[id] = true end   -- Flips.ItemName has asked the game for it
  return name
end

local Kit = MW.Kit
local T = Kit.T
local Text, Fit, Tex = Kit.Text, Kit.Fit, Kit.Tex
local Color = Kit.Ink
local P, W = 12, 560
local IW = W - 2 * P
local ROW = 18
-- the groups' columns: x, width
local COL = { name = { 0, 120 }, value = { 122, 36 }, bar = { 166, 100 }, change = { 270, 44 }, gold = { 318, 60 }, mover = { 386, IW - 386 } }
local BAR_SPAN = 0.5   -- the bar's half-width is this far off the usual (50%); further is drawn at its end
local wf
X.shownKind = nil

local function Ago(t) return MW.Ago and MW.Ago(t) or "" end

local function Build()
  wf = Kit.Window("MarketwrightMarket", W, 480, "Market")
  -- a place on screen: Kit.Window gives none, and a frame with none isn't drawn (6 Dec 2026: "/mw market" did nothing)
  wf:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -60, -120)   -- to the right, so an item's page has room beside it
  wf.line1 = Text(wf, "GameFontHighlightSmall", IW, "LEFT", T.dim)
  wf.line1:SetPoint("TOPLEFT", P, -44)
  wf.allName = Text(wf, "GameFontNormalLarge", 120, "LEFT", T.text)
  wf.allName:SetPoint("TOPLEFT", P, -64)
  wf.allValue = Text(wf, "GameFontNormalLarge", 80, "LEFT", T.text)
  wf.allValue:SetPoint("TOPLEFT", P + 122, -64)
  wf.allChange = Text(wf, "GameFontHighlightSmall", IW - 240, "LEFT", T.dim)
  wf.allChange:SetPoint("TOPLEFT", P + 236, -68)
  wf.heads = {}
  for key, label in pairs({ name = "GROUP", value = "INDEX", bar = "VS USUAL", change = "SINCE", gold = "A DAY", mover = "MOVING MOST" }) do
    local c = COL[key]
    local h = Text(wf, "GameFontNormalSmall", c[2], (key == "value" or key == "change" or key == "gold") and "RIGHT" or "LEFT", T.faint)
    h:SetPoint("TOPLEFT", P + c[1], -94)
    Fit(h, label)
    wf.heads[key] = h
  end
  wf.rows = {}
  for i = 1, X.ROWS do
    local r = CreateFrame("Button", nil, wf)
    r:SetSize(IW, ROW - 1)
    r:SetPoint("TOPLEFT", P, -110 - (i - 1) * ROW)
    r.hi = Kit.Fill(r, "HIGHLIGHT", { 1, 1, 1 }, 0.05)
    r.on = Kit.Fill(r, "BACKGROUND", T.accent, 0.12)
    for key, c in pairs(COL) do
      if key ~= "bar" then
        local t = Text(r, "GameFontHighlightSmall", c[2], (key == "value" or key == "change" or key == "gold") and "RIGHT" or "LEFT", T.text)
        t:SetPoint("LEFT", c[1], 0)
        r[key] = t
      end
    end
    -- the bar: a line at the usual, and a bar from it to where the group is
    r.mid = Tex(r, "ARTWORK", T.line)
    r.mid:SetSize(1, ROW - 5)
    r.mid:SetPoint("LEFT", COL.bar[1] + COL.bar[2] / 2, 0)
    r.bar = Tex(r, "ARTWORK", T.good)
    r.bar:SetHeight(8)
    r:SetScript("OnClick", function(self)
      if not self.kind then return end
      X.shownKind = X.shownKind ~= self.kind and self.kind or nil
      X.Show()
    end)
    r:SetScript("OnEnter", function(self)
      local g = self.group
      if not g then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(g.name, 1, 1, 1)
      GameTooltip:AddLine(g.n .. (g.n == 1 and " item, " or " items, ") .. MW.Money(g.gold) .. " of them trading a day at their usual prices.", 0.8, 0.8, 0.8, true)
      GameTooltip:AddLine("Index " .. math.floor(g.value + 0.5) .. ": their typical prices now, " .. X.Pct(g.value / 100) .. " on their usual, the most traded counting most.", 0.8, 0.8, 0.8, true)
      if g.change then GameTooltip:AddLine(X.Change(g.change) .. " since " .. date("!%a", g.since * 86400) .. ".", 0.8, 0.8, 0.8, true) end
      GameTooltip:AddLine("Click for its movers.", 1, 0.55, 0.15)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    wf.rows[i] = r
  end
  local y = -110 - X.ROWS * ROW - 10
  wf.upHead = Text(wf, "GameFontNormalSmall", IW / 2 - 6, "LEFT", T.faint)
  wf.upHead:SetPoint("TOPLEFT", P, y)
  wf.downHead = Text(wf, "GameFontNormalSmall", IW / 2 - 6, "LEFT", T.faint)
  wf.downHead:SetPoint("TOPLEFT", P + IW / 2 + 6, y)
  wf.up, wf.down = {}, {}
  for side, list in pairs({ up = wf.up, down = wf.down }) do
    local x = side == "up" and P or (P + IW / 2 + 6)
    for i = 1, X.MOVERS do
      local b = CreateFrame("Button", nil, wf)
      b:SetSize(IW / 2 - 6, 15)
      b:SetPoint("TOPLEFT", x, y - 16 - (i - 1) * 16)
      b.hi = Kit.Fill(b, "HIGHLIGHT", { 1, 1, 1 }, 0.05)
      b.name = Text(b, "GameFontHighlightSmall", IW / 2 - 6 - 118, "LEFT", T.text)
      b.name:SetPoint("LEFT", 0, 0)
      b.pct = Text(b, "GameFontHighlightSmall", 40, "RIGHT", side == "up" and T.good or T.bad)
      b.pct:SetPoint("LEFT", IW / 2 - 6 - 116, 0)
      b.price = Text(b, "GameFontHighlightSmall", 74, "RIGHT", T.dim)
      b.price:SetPoint("RIGHT", 0, 0)
      if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
      b:SetScript("OnClick", function(self) if self.mv and MW.Charts then MW.Charts.Show(self.mv.id, { anchor = wf }) end end)
      b:SetScript("OnEnter", function(self)
        local mv = self.mv
        if not mv then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(X.ItemName(mv.id) or "", 1, 1, 1)
        GameTooltip:AddLine("Typical " .. MW.Money(mv.now) .. " now, usual " .. MW.Money(mv.usual) .. ": " .. X.Pct(mv.ratio) .. ".", 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(MW.Money(mv.gold) .. " of it trades a day at its usual price. " .. mv.kind .. ".", 0.8, 0.8, 0.8, true)
        if mv.bought then
          GameTooltip:AddLine("Bought out " .. Ago(mv.bought.t) .. ": " .. MW.Commas(mv.bought.gone) .. " at " .. MW.Money(mv.bought.from) .. ". It may fall back.", 1, 0.8, 0.3, true)
        end
        GameTooltip:AddLine("Click for its page.", 1, 0.55, 0.15)
        GameTooltip:Show()
      end)
      b:SetScript("OnLeave", function() GameTooltip:Hide() end)
      list[i] = b
    end
  end
  wf.foot = Text(wf, "GameFontHighlightSmall", IW, "LEFT", T.faint)
  wf.foot:SetPoint("TOPLEFT", P, y - 16 - X.MOVERS * 16 - 8)
  wf:SetHeight(-(y - 16 - X.MOVERS * 16 - 8) + 24)
  wf.empty = Text(wf, "GameFontHighlightSmall", IW, "LEFT", T.dim)
  wf.empty:SetPoint("TOPLEFT", P, -110)
end

local function Tone(ratio) return ratio >= 1 and T.good or T.bad end

local ItemName = X.ItemName

function X.Show()
  if not wf then Build() end
  local ok, d = pcall(X.Compute)
  if not ok then MW.Log("market index error: %s", tostring(d)) d = nil end
  X.last = d
  local all = d and d.all
  local any = all and all.value ~= nil
  if X.shownKind and not (d and d.kinds[X.shownKind]) then X.shownKind = nil end
  wf.empty:SetShown(not any)
  Fit(wf.empty, "Not enough yet: it needs items with " .. X.DAYS .. " days of prices and sales counted.")
  for _, h in pairs(wf.heads) do h:SetShown(any) end
  wf.allName:SetShown(any) wf.allValue:SetShown(any) wf.allChange:SetShown(any)
  local at
  if MW.Status then local okS, a = pcall(MW.Status) if okS then at = a end end
  if any then
    Fit(wf.line1, all.n .. " items, " .. MW.Money(all.gold) .. " trading a day. 100 is their usual price." .. (at and (" Prices from " .. Ago(at) .. ".") or ""))
    Fit(wf.allName, "All goods")
    Fit(wf.allValue, tostring(math.floor(all.value + 0.5)))
    Color(wf.allValue, Tone(all.value / 100))
    Fit(wf.allChange, X.Pct(all.value / 100) .. " on usual" .. (all.change and ("  ·  " .. X.Change(all.change) .. " since " .. date("!%a", all.since * 86400)) or ""))
  else
    Fit(wf.line1, "")
  end
  for i, r in ipairs(wf.rows) do
    local g = any and d.groups[i]
    r.group, r.kind = g or nil, g and g.name or nil
    if g then
      Fit(r.name, g.name)
      Fit(r.value, tostring(math.floor(g.value + 0.5)))
      Color(r.value, Tone(g.value / 100))
      Fit(r.change, X.Change(g.change))
      Color(r.change, g.change and (g.change >= 0 and T.good or T.bad) or T.dim)
      Fit(r.gold, MW.Money(g.gold))
      Color(r.gold, T.dim)
      local top = g.top
      local topName = top and ItemName(top.id)
      if not topName then top = nil end
      Fit(r.mover, top and (topName .. " " .. X.Pct(top.ratio)) or "")
      Color(r.mover, top and (top.bought and T.warn or Tone(top.ratio)) or T.dim)
      -- the bar: from the usual to the group, as far as half again either way
      local off = math.max(-BAR_SPAN, math.min(BAR_SPAN, g.value / 100 - 1))
      local half = COL.bar[2] / 2
      local len = math.max(1, math.abs(off) / BAR_SPAN * half)
      r.bar:ClearAllPoints()
      r.bar:SetWidth(len)
      if off >= 0 then r.bar:SetPoint("LEFT", COL.bar[1] + half, 0) else r.bar:SetPoint("LEFT", COL.bar[1] + half - len, 0) end
      Kit.Paint(r.bar, Tone(g.value / 100))
      r.barLen, r.barUp = len, off >= 0
      r.on:SetShown(X.shownKind == g.name)
      r:Show()
    else
      r:Hide()
    end
  end
  -- the movers: all of them, or one group's
  local k = X.shownKind
  local function pick(list)
    local out = {}
    for _, mv in ipairs(list or {}) do if (not k or mv.kind == k) and ItemName(mv.id) then out[#out + 1] = mv end end
    return out
  end
  local up, down = pick(d and d.up), pick(d and d.down)
  Fit(wf.upHead, any and ("UP MOST" .. (k and (" IN " .. k:upper()) or "")) or "")
  Fit(wf.downHead, any and ("DOWN MOST" .. (k and (" IN " .. k:upper()) or "")) or "")
  for side, list in pairs({ up = up, down = down }) do
    for i, b in ipairs(wf[side]) do
      local mv = list[i]
      b.mv = mv
      if mv then
        Fit(b.name, ItemName(mv.id))
        Color(b.name, mv.bought and T.warn or T.text)
        Fit(b.pct, X.Pct(mv.ratio))
        Fit(b.price, MW.Money(mv.now))
        b:Show()
      else
        b:Hide()
      end
    end
  end
  if any and #up == 0 then wf.up[1]:Show() wf.up[1].mv = nil Fit(wf.up[1].name, "None up " .. math.floor(X.MOVE * 100) .. "% or more.") Fit(wf.up[1].pct, "") Fit(wf.up[1].price, "") Color(wf.up[1].name, T.dim) end
  if any and #down == 0 then wf.down[1]:Show() wf.down[1].mv = nil Fit(wf.down[1].name, "None down " .. math.floor(X.MOVE * 100) .. "% or more.") Fit(wf.down[1].pct, "") Fit(wf.down[1].price, "") Color(wf.down[1].name, T.dim) end
  Fit(wf.foot, any and "The most traded count most. Yellow: just bought out. Click a group for its movers, an item for its page." or "")
  wf:Show()
  wf:Raise()
end

function X.Shown() return wf and wf:IsShown() or false end

-- a name the window was waiting on has come: drawn again, once for a burst of them
local redraw = false
local ev = CreateFrame("Frame")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:SetScript("OnEvent", function(_, _, id)
  if not (id and X.waiting[id]) then return end
  X.waiting[id] = nil
  if redraw or not X.Shown() then return end
  redraw = true
  local function again() redraw = false if X.Shown() then X.Show() end end
  if C_Timer and C_Timer.After then C_Timer.After(0.3, again) else again() end
end)
function X.Frame() return wf end
