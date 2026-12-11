-- The vendor flip list beside the auction house, and the Sell button beside a vendor (Flips.lua does the work).
-- At the auction house with flips on: the flips found, best first, and one Buy button that does the next step: pay for
-- a price that's in, check the next, buy what's checked. Its key is in Key Bindings, AddOns, Marketwright.
-- At a vendor holding flips (on or off): one button sells them.
local MW = Marketwright
local Kit = MW.Kit
local T = Kit.T
local F = MW.Flips
local S = F.S
local U = {}
F.UI = U

local SW, P, ROW_H, FIT = 300, 10, 18, 12
local SIW = SW - 2 * P
local TOP = -70          -- the rows start here
local COL = { name = { 20, 150 }, n = { 172, 36 }, gain = { 210, 56 } }

local pf, sell
local rows, offset = {}, 0

local function Fit(fs, text) Kit.Fit(fs, text) end
local function Ink(fs, c) fs.color = c Kit.Ink(fs, c) end
local function Money(c) return F.Money(c) end
local function Signed(c) return F.Signed(c) end   -- "+27s", or "-10s" for a loss

---------------------------------------------------------------------------------------------------------------------
-- The status line: what's searched between full scans. { text, scan }

function U.WatchStatus()
  local w = S.watch
  local items = w and w.list and #w.list or 0
  local out = { count = w and w.seen or 0, last = w and w.lastId }
  if w and w.lastGT then
    local d = math.max(0, math.floor(GetTime() - w.lastGT + 0.5))
    out.ago = d < 60 and (d .. "s") or (math.floor(d / 60) .. "m")
  end
  local A = MW.AH
  local okW, sweepAt, page = false, nil, nil
  if A and A.Sweeping then okW, sweepAt, page = pcall(A.Sweeping) end
  local lastAt, lastPages
  if A and A.LastSweep then
    local okL, at, _, _, pages, whole = pcall(A.LastSweep)
    -- a sweep that stopped short says nothing of how long the list is
    if okL then lastAt, lastPages = at, (whole ~= false) and pages or nil end
  end
  local nextIn = lastAt and math.max(0, math.ceil(lastAt + F.SWEEP_EVERY - GetTime())) or nil
  -- your own search took the house's list: no sweep for 2 minutes (AH.SWEEP_QUIET)
  local quiet = A and A.BrowseQuiet and A.BrowseQuiet() or nil
  local what
  if not F.AnyOn() then what = "Flips off: nothing watched"
  elseif F.Selling() then what = "Paused while you list"
  elseif MW.ScanFirst and MW.ScanFirst() then what = "Full scan first"
  elseif okW and sweepAt then
    what = "Sweeping, page " .. (page or 1) .. (lastPages and lastPages >= (page or 1) and (" of " .. lastPages) or "")
  elseif A and A.OtherQuiet and A.OtherQuiet() then
    local oq, who = A.OtherQuiet()
    what = tostring(who) .. " searching: next sweep in " .. math.max(math.ceil(oq), nextIn or 0) .. "s"
  elseif quiet then what = "You searched: next sweep in " .. math.max(math.ceil(quiet), nextIn or 0) .. "s"
  elseif F.Held(true) then what = "Watching " .. items .. ", waiting for " .. F.Held(true)
  elseif items == 0 then
    what = nextIn and nextIn > 0 and ("Next sweep in " .. nextIn .. "s") or "Nothing to watch yet"
  elseif out.count > 0 then what = "Watching " .. items .. ", " .. out.count .. " checked, " .. (out.ago or "0s") .. " ago"
  else what = "Watching " .. items .. ", starting" end
  out.text, out.quiet = what, quiet
  if MW.ScanState then
    local okS, _, frac, state = pcall(MW.ScanState)
    if okS and state == "busy" then out.scan = "scanning " .. math.floor((frac or 0) * 100) .. "%"
    elseif okS and state == "wait" then out.scan = "scan starting"
    elseif MW.CanScan then
      local can, wait = MW.CanScan()
      out.scan = can and "scan ready" or ("scan in " .. math.max(1, math.ceil((wait or 0) / 60)) .. "m")
    end
  end
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- The Buy button

-- What a press does next, long and short.
function U.QuickLabel(a)
  if not a then return "" end
  local name = F.ItemName(a.row.id)
  if a.n == 0 then return "Not enough gold for " .. name, "Not enough gold" end
  if not a.n then return "Check " .. name, "Check the next one" end
  return "Buy " .. a.n .. " " .. name .. "  " .. Signed(a.gain or 0), "Buy " .. a.n .. "  " .. Signed(a.gain or 0)
end

-- The button as things are now: { long, short, can, next }. A buy under way (a price to pay, gear to bid on again, the
-- walk down the list) says that; otherwise the quick buy's next.
function U.ButtonState()
  if S.quote or S.flipBuy or (S.flipRun and not S.flipReady) then
    local a = F.Action()
    if a then return a.label, nil, a.run ~= nil, nil end
  end
  local a = F.FlipNext()
  local long, short = U.QuickLabel(a)
  if long == "" then long = "Nothing to buy" end
  return long, short, a and a.can or false, a
end

-- When the next buy is a resell: the relist price and what it makes, and the share of your gold when it's over half,
-- for the foot line (the Buy button has room for one line). pending: its price is in, waiting for your click.
function U.ResellNote()
  local q = S.quote
  if q and q.flip and q.flip.resell then
    local a = F.Action()
    return a and a.sub, true
  end
  local a = F.FlipNext()
  local row = a and a.row
  if row and row.kind == "resell" and row.plan and a.n and a.n > 0 then
    return "Relist at " .. Money(row.plan.relist) .. ": " .. Signed(a.gain or 0) .. "." .. MW.Resell.SpendNote(a.pay), false
  end
  return nil
end

function U.QuickSync(force)
  local q = pf and pf.buy
  if not (q and pf:IsShown()) then return end
  local long, short, can, a = U.ButtonState()
  local key = long .. "|" .. tostring(can)
  q.next = a
  if key == q.key and not force then return end
  q.key = key
  local text = long
  if short and Kit.Width(q.text, long) > q.text.boxW then text = short end
  q:SetLabel(text)
  -- lit with something checked to buy: the sound, so you know to press (a straight buy isn't checked yet)
  local buy = a and a.can and a.n and a.n > 0 and not a.direct or false
  if buy and not q.lit then F.FlipPing(a.row) end
  q.lit = buy
  q:SetOn(can)
  q:SetAlpha(can and 1 or 0.45)
end

---------------------------------------------------------------------------------------------------------------------
-- The list

-- A resell's tooltip: the item's name, then a label and a figure a line. The owner, 8 Dec 2026: "maybe even fewer
-- words. just like Sells a day / number".
local function ResellTip(self, row)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText(F.ItemName(row.id), 1, 1, 1)
  for _, l in ipairs(MW.Resell.TipLines(row)) do
    local c = T[l[3] or "text"] or T.text
    GameTooltip:AddDoubleLine(l[1], l[2], T.dim[1], T.dim[2], T.dim[3], c[1], c[2], c[3])
  end
  if not row.done then GameTooltip:AddLine("Shift-click: ignore for a day", T.faint[1], T.faint[2], T.faint[3]) end
  GameTooltip:Show()
end

local function RowTip(self)
  local row = self.row
  if not row then return end
  if row.kind == "resell" then return ResellTip(self, row) end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  if GameTooltip.SetItemByID then GameTooltip:SetItemByID(row.id) else GameTooltip:SetText(F.ItemName(row.id), 1, 1, 1) end
  local function line(text, c) GameTooltip:AddLine(text, c[1], c[2], c[3], true) end
  line("A vendor pays " .. Money(row.sell or 0) .. " each.", T.text)
  -- a stack comes straight to your bags (row.inBags, set when its buy went through); gear comes by mail
  if row.done then line("Bought " .. (row.got or 0) .. (row.inBags and ". In your bags." or ". They come by mail."), T.good)
  elseif row.gone then line("None left under that.", T.dim)
  else
    local n = F.FlipOffer(row)
    line(n and n > 0 and "Checked. Click to buy." or "Click to check, then again to buy.", T.accent)
  end
  GameTooltip:Show()
end

local function MakeRow(i)
  local r = CreateFrame("Button", nil, pf.list)
  r:SetSize(SIW, ROW_H - 1)
  r.hi = Kit.Fill(r, "HIGHLIGHT", T.white, 0.05)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(16, 16)
  r.icon:SetPoint("LEFT", 0, 0)
  r.name = Kit.Text(r, "GameFontHighlightSmall", COL.name[2], "LEFT", T.text)
  r.name:SetPoint("LEFT", COL.name[1], 0)
  r.n = Kit.Text(r, "GameFontHighlightSmall", COL.n[2], "RIGHT", T.text)
  r.n:SetPoint("LEFT", COL.n[1], 0)
  r.gain = Kit.Text(r, "GameFontHighlightSmall", COL.gain[2], "RIGHT", T.good)
  r.gain:SetPoint("LEFT", COL.gain[1], 0)
  r.mark = r:CreateTexture(nil, "ARTWORK")
  r.mark:SetSize(14, 14)
  r.mark:SetPoint("RIGHT", 0, 0)
  r.mark:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
  r:SetScript("OnEnter", RowTip)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- right-click: the item's page on its last 3 days, the price and how many are listed at each scan, to judge it by
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r:SetScript("OnClick", function(self, button)
    GameTooltip:Hide()
    if not (self.row and self.row.id) then return end
    -- Shift-click a resell: the item's ignored for a day (Resell.lua's R.Ignore)
    if self.row.kind == "resell" and not self.row.done and IsShiftKeyDown and IsShiftKeyDown() then
      MW.Resell.Ignore(self.row.id)
      U.Render()
      return
    end
    if button == "RightButton" then
      if MW.Charts and MW.Charts.Show then MW.Charts.Show(self.row.id, { anchor = pf }, "days") end
      return
    end
    F.FlipDo(self.row) U.Render()
  end)
  rows[i] = r
  return r
end

local function Build()
  pf = CreateFrame("Frame", "MarketwrightFlips", UIParent)
  pf:SetSize(SW, 200)
  pf:SetFrameStrata("HIGH")
  pf:SetClampedToScreen(true)
  pf:SetMovable(true)
  pf:EnableMouse(true)
  pf:Hide()
  Kit.Fill(pf, "BACKGROUND", T.bg)
  Kit.Border(pf, T.line)

  local head = CreateFrame("Frame", nil, pf)
  head:SetPoint("TOPLEFT") head:SetPoint("TOPRIGHT")
  head:SetHeight(28)
  Kit.Fill(head, "BACKGROUND", T.head)
  Kit.Accent(head)
  head:EnableMouse(true)
  head:RegisterForDrag("LeftButton")
  head:SetScript("OnDragStart", function() pf:StartMoving() end)
  head:SetScript("OnDragStop", function() pf:StopMovingOrSizing() end)
  pf.title = Kit.Text(head, "GameFontHighlight", SW - 60, "LEFT", T.text)
  pf.title:SetPoint("LEFT", P, 0)
  Fit(pf.title, "Vendor flips")
  pf.close = Kit.Glyph(head, "close")
  pf.close:SetPoint("RIGHT", -4, 0)
  pf.close.tip = "Close"
  pf.close.tipLine = "Back next visit, or /mw flips."
  pf.close:SetScript("OnClick", function() S.panelClosed = true pf:Hide() end)

  -- how many and what they make; a click buys them one after another
  pf.sum = CreateFrame("Button", nil, pf)
  pf.sum:SetSize(SIW, 14)
  pf.sum:SetPoint("TOPLEFT", P, -36)
  pf.sum.text = Kit.Text(pf.sum, "GameFontHighlightSmall", SIW, "LEFT", T.dim)
  pf.sum.text:SetPoint("LEFT", 0, 0)
  pf.sum:SetScript("OnClick", function() if pf.sum.run then F.FlipRun(not S.flipRun) U.Render() end end)
  Kit.Tip(pf.sum, "Buy them all", function()
    return { S.flipRun and "Click to stop." or "Click, then each press of Buy does the next one." }
  end)

  pf.status = CreateFrame("Frame", nil, pf)
  pf.status:SetSize(SIW, 14)
  pf.status:SetPoint("TOPLEFT", P, -52)
  pf.status.left = Kit.Text(pf.status, "GameFontHighlightSmall", SIW - 74, "LEFT", T.faint)
  pf.status.left:SetPoint("LEFT", 0, 0)
  pf.status.right = Kit.Text(pf.status, "GameFontHighlightSmall", 70, "RIGHT", T.faint)
  pf.status.right:SetPoint("RIGHT", 0, 0)

  pf.list = CreateFrame("Frame", nil, pf)
  pf.list:SetPoint("TOPLEFT", P, TOP)
  pf.list:SetSize(SIW, FIT * ROW_H)
  pf.list:EnableMouseWheel(true)
  pf.list:SetScript("OnMouseWheel", function(_, delta)
    offset = math.max(0, offset - delta * 3)
    U.Render()
  end)

  local foot = CreateFrame("Frame", nil, pf)
  foot:SetPoint("BOTTOMLEFT") foot:SetPoint("BOTTOMRIGHT")
  foot:SetHeight(30)
  Kit.Fill(foot, "BACKGROUND", T.head)
  -- what just happened, on two lines if it needs them
  pf.foot = Kit.Text(foot, "GameFontHighlightSmall", SIW, "LEFT", T.faint)
  pf.foot:SetWordWrap(true)
  pf.foot:SetHeight(26)
  pf.foot:SetPoint("LEFT", P, 0)

  pf.buy = Kit.Button(pf, SIW, 24, "")
  pf.buy:SetPoint("BOTTOMLEFT", P, 34)
  pf.buy:SetScript("OnClick", function()
    GameTooltip:Hide()
    F.Press(false)
    U.QuickSync(true)
    U.Render()
  end)
  Kit.Tip(pf.buy, "Buy", function()
    local k = GetBindingKey and GetBindingKey("MARKETWRIGHT_FLIPBUY")
    return { "The most profit checked first, then a check of the next.", "Never for more than a vendor pays.",
             k and ("Key: " .. k) or "Set a key: Key Bindings, AddOns, Marketwright." }
  end)

  -- the button checked often: the house is free again a moment after a buy, and no event says so
  local acc, accR = 0, 0
  pf:SetScript("OnUpdate", function(_, dt)
    acc, accR = acc + (dt or 0), accR + (dt or 0)
    if acc >= 0.05 then acc = 0 U.QuickSync() end
    if accR >= 0.5 then accR = 0 U.Render() end
  end)
end

-- Beside the auction house: right of it where there's room, else left.
local function Dock()
  pf:ClearAllPoints()
  local ahf = rawget(_G, "AuctionHouseFrame")
  if not (ahf and ahf.IsShown and ahf:IsShown()) then pf:SetPoint("RIGHT", UIParent, "RIGHT", -40, 80) return end
  local r, sw = ahf:GetRight(), UIParent:GetRight()
  if r and sw and r * ahf:GetEffectiveScale() + SW * pf:GetEffectiveScale() + 8 < sw * UIParent:GetEffectiveScale() then
    pf:SetPoint("TOPLEFT", ahf, "TOPRIGHT", 4, 0)
  else
    pf:SetPoint("TOPRIGHT", ahf, "TOPLEFT", -4, 0)
  end
end

function U.Shown() return pf and pf:IsShown() or false end
function U.Frame() return pf end

function U.Render()
  U.RenderSell()
  local here = F.ready and MW.On() and MW.S.ahOpen and F.AnyOn() and not S.panelClosed
  if not here then
    if pf and pf:IsShown() then pf:Hide() end
    return
  end
  -- vendor flips, then the resells under their own heading
  local list = {}
  for _, row in ipairs(F.FlipRows()) do list[#list + 1] = row end
  local resells = MW.Resell and MW.Resell.Rows() or {}
  if resells[1] then
    list[#list + 1] = { head = "Resell" }
    for _, row in ipairs(resells) do list[#list + 1] = row end
  end
  if not pf then Build() end
  Fit(pf.title, F.FlipsOn() and "Vendor flips" or "Resell")
  if not pf:IsShown() then
    Dock()
    offset = 0
    pf:Show()
  end
  local st = U.WatchStatus()
  pf.status.info = st
  Fit(pf.status.left, st.text)
  Fit(pf.status.right, st.scan or "")
  -- vendor flips and resells counted apart: buying them all walks the vendor flips only
  local left, rleft, gain = 0, 0, 0
  for _, row in ipairs(list) do
    if not (row.head or row.done or row.gone) then
      if row.kind == "resell" then rleft = rleft + 1 else left = left + 1 end
      gain = gain + (row.profit or 0)
    end
  end
  pf.sum.run = left > 0
  if left + rleft > 0 then
    local what = {}
    if left > 0 then what[#what + 1] = left .. (left == 1 and " flip" or " flips") end
    if rleft > 0 then what[#what + 1] = rleft .. (rleft == 1 and " resell" or " resells") end
    Ink(pf.sum.text, S.flipRun and T.accent or T.dim)
    Fit(pf.sum.text, table.concat(what, ", ") .. "  ·  " .. Signed(gain)
      .. (left == 0 and "" or (S.flipRun and "  ·  buying: click to stop" or "  ·  click to buy all")))
  else
    Ink(pf.sum.text, T.dim)
    local fl = S.flips
    if not F.FlipsOn() then Fit(pf.sum.text, "None far under its usual price yet")
    else Fit(pf.sum.text, (fl and fl.missing) and "No scan yet" or ((not fl or S.flipJob) and "Working it out" or "None under a vendor's price")) end
  end
  local book = F.FlipBook()
  local note, pending = U.ResellNote()
  local function ShowNote()
    Ink(pf.foot, note:find("% of your gold", 1, true) and T.warn or (pending and T.accent or T.dim))
    pf.foot:SetText(note)
  end
  if note and pending then ShowNote()
  elseif S.msg then
    Ink(pf.foot, T[S.msg.tone] or T.dim)
    pf.foot:SetText(S.msg.text)
  elseif note then ShowNote()
  elseif book.life.sold > 0 then
    Ink(pf.foot, T.good)
    pf.foot:SetText("Made " .. Signed(F.FlipMade(S.flipSession)) .. " this session, " .. Signed(F.FlipMade(book.life)) .. " in all")
  else
    Ink(pf.foot, T.faint)
    pf.foot:SetText("Click a row to buy just that one.")
  end
  local n = math.min(#list, FIT)
  offset = math.max(0, math.min(offset, #list - n))
  pf:SetHeight(-TOP + n * ROW_H + 4 + 28 + 34)
  for i = 1, n do
    local row = list[i + offset]
    local r = rows[i] or MakeRow(i)
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    if row.head then
      r.row = nil
      r.icon:SetTexture(nil)
      Ink(r.name, T.accent)
      Fit(r.name, row.head)
      Fit(r.n, "")
      Fit(r.gain, "")
      r.mark:SetShown(false)
      r:Show()
    else
      r.row = row
      r.icon:SetTexture(F.ItemIcon(row.id))
      local over = row.done or row.gone
      local ready = F.FlipIsReady(row)
      Ink(r.name, over and T.dim or (row == S.flipReady and T.accent or (ready and T.good or T.text)))
      Fit(r.name, F.ItemName(row.id))
      Ink(r.n, over and T.dim or T.text)
      Fit(r.n, row.done and tostring(row.got or 0) or (row.n and tostring(row.n) or "?"))
      Ink(r.gain, row.gone and T.dim or T.good)
      Fit(r.gain, row.gone and "too high"
        or Signed(row.done and ((row.sell or 0) * (row.got or 0) - (row.spent or 0)) or row.profit))
      r.mark:SetShown((row.done or ready) and true or false)
      Kit.Paint(r.mark, ready and T.good or T.accent)
      r:Show()
    end
  end
  for i = n + 1, #rows do rows[i]:Hide() end
  U.QuickSync(true)
end

---------------------------------------------------------------------------------------------------------------------
-- At a vendor: Sell flips

local function BuildSell()
  sell = CreateFrame("Frame", "MarketwrightFlipSell", UIParent)
  sell:SetSize(220, 78)
  sell:SetFrameStrata("HIGH")
  sell:EnableMouse(true)
  sell:Hide()
  Kit.Fill(sell, "BACKGROUND", T.bg)
  Kit.Border(sell, T.line)
  local head = CreateFrame("Frame", nil, sell)
  head:SetPoint("TOPLEFT") head:SetPoint("TOPRIGHT")
  head:SetHeight(24)
  Kit.Fill(head, "BACKGROUND", T.head)
  Kit.Accent(head)
  sell.title = Kit.Text(head, "GameFontHighlightSmall", 200, "LEFT", T.text)
  sell.title:SetPoint("LEFT", P, 0)
  Fit(sell.title, "Vendor flips")
  sell.line = Kit.Text(sell, "GameFontHighlightSmall", 200, "LEFT", T.dim)
  sell.line:SetPoint("TOPLEFT", P, -30)
  sell.button = Kit.Button(sell, 200, 22, "")
  sell.button:SetPoint("BOTTOMLEFT", P, 8)
  sell.button:SetScript("OnClick", function()
    local a = F.FlipSellAction()
    if a then a.run() end
    U.RenderSell()
  end)
  Kit.Tip(sell.button, "Sell flips", { "Only what flips bought. Your own stay." })
end

function U.SellShown() return sell and sell:IsShown() or false end
function U.SellFrame() return sell end

function U.RenderSell()
  local a = F.ready and S.merchant and F.FlipSellAction()
  if not (a or (S.merchant and S.selling)) then
    if sell and sell:IsShown() then sell:Hide() end
    return
  end
  if not sell then BuildSell() end
  if not sell:IsShown() then
    sell:ClearAllPoints()
    local mf = rawget(_G, "MerchantFrame")
    if mf and mf.IsShown and mf:IsShown() then sell:SetPoint("TOPLEFT", mf, "TOPRIGHT", 4, 0)
    else sell:SetPoint("RIGHT", UIParent, "RIGHT", -40, 80) end
    sell:Show()
  end
  if S.selling then
    Fit(sell.line, "Selling, " .. S.selling.done .. " of " .. S.selling.total)
    sell.button:SetLabel("Selling")
    sell.button:SetOn(false)
    return
  end
  local _, units, value, cost = F.FlipSellable()
  Fit(sell.line, units .. " held  ·  " .. Money(value) .. "  ·  " .. Signed(value - cost))
  sell.button:SetLabel(a.label)
  sell.button:SetOn(true)
end
