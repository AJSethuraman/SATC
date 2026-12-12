-- Craftwright window. Flat and dark, one accent colour. Every piece of text has a fixed box and is cut to fit it
-- (UI.Fit), and the window is clamped to the screen.
local _, CW = ...
local UI = {}
CW.UI = UI
local S = CW.S

-- The colours and building blocks are Marketwright's kit (Kit.lua), shared by both addons: one theme, and a theme
-- change repaints every window at once.
local Kit = Marketwright.Kit
local T = Kit.T
UI.T = T
UI.Kit = Kit
-- a theme change: everything drawn again in it (what's painted already took it at once)
Kit.OnTheme(function() if CW.Changed then CW.Changed() end end)

local W, P = 360, 12
local IW = W - 2 * P
local FULL_H = 560
local ROW_H, MAT_H = 20, 20

local f   -- the window

---------------------------------------------------------------------------------------------------------------------
-- Building blocks

local Font = Kit.Font
local Tex, Fill, Border, SetBorder, Text = Kit.Tex, Kit.Fill, Kit.Border, Kit.SetBorder, Kit.Text
local Color = Kit.Ink
local Width = Kit.Width
UI.Width = Width
UI.Fit = Kit.Fit
UI.FitShrink = Kit.FitShrink
local Paint = Kit.Paint

local function SetColor(fs, c, a) fs.color = c Color(fs, c, a) end

local function Icon(parent, size)
  local h = CreateFrame("Frame", nil, parent)
  h:SetSize(size, size)
  h.edge = Fill(h, "BACKGROUND", { 0, 0, 0 }, 0.7)
  h.tex = h:CreateTexture(nil, "ARTWORK")
  h.tex:SetPoint("TOPLEFT", 1, -1)
  h.tex:SetPoint("BOTTOMRIGHT", -1, 1)
  h.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  function h:Set(icon, edge)
    self.tex:SetTexture(icon or CW.ICON.unknown)
    local c = edge or { 0, 0, 0 }
    Paint(self.edge, c, edge and 1 or 0.7)
  end
  return h
end

local function Divider(parent)
  local t = Tex(parent, "ARTWORK", T.line)
  t:SetHeight(1)
  return t
end

-- A small flat button (raised; the accent with dark ink text when on), a text link, and the header glyphs: the kit's.
local SmallButton = Kit.Button
local Link = Kit.Link
local GlyphButton = Kit.Glyph

---------------------------------------------------------------------------------------------------------------------
-- The big button

local FILL = { primary = T.accent, confirm = T.goodD, warn = T.warnD, busy = T.panel2, info = T.panel }
local EDGE = { primary = T.accent, confirm = T.good, warn = T.warn, busy = T.line, info = T.line }
-- the label on each fill: dark ink on the accent, white on the darker fills, the usual text on an info card
local INK = { primary = T.ink, confirm = T.white, warn = T.white, busy = T.white }

local function ActionButton(parent)
  local b = CreateFrame("Button", "CraftwrightActionButton", parent)
  b:SetSize(IW, 48)
  b.bg = Fill(b, "BACKGROUND", T.accent)
  b.prog = Tex(b, "BORDER", T.good, 0.30)
  b.prog:SetPoint("TOPLEFT", 1, -1)
  b.prog:SetPoint("BOTTOMLEFT", 1, 1)
  b.hi = Fill(b, "HIGHLIGHT", { 1, 1, 1 }, 0.09)
  b.flash = Fill(b, "OVERLAY", { 1, 0.85, 0.4 }, 1)
  b.flash:SetBlendMode("ADD")
  b.flash:SetAlpha(0)
  Border(b, T.accent)
  b.icon = Icon(b, 32)
  b.icon:SetPoint("LEFT", 8, 0)
  b.label = Text(b, "GameFontHighlightLarge", IW - 58, "LEFT", T.text)
  b.label:SetPoint("TOPLEFT", 48, -8)
  b.label:SetHeight(18)
  b.sub = Text(b, "GameFontHighlightSmall", IW - 58, "LEFT", T.text)
  b.sub:SetPoint("BOTTOMLEFT", 48, 8)
  b.sub:SetHeight(12)
  b:SetScript("OnMouseDown", function(self) if self.live then self.icon:SetPoint("LEFT", 9, -1) end end)
  b:SetScript("OnMouseUp", function(self) self.icon:SetPoint("LEFT", 8, 0) end)
  b:SetScript("OnClick", function(self)
    local a = self.action
    if a and a.run then a.run() CW.Changed() end
  end)
  b:SetScript("OnEnter", function(self)
    local a = self.action
    if not (a and a.tip) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(a.tipTitle or a.label, 1, 1, 1)
    for _, l in ipairs(a.tip) do GameTooltip:AddDoubleLine(l[1], l[2], T.text[1], T.text[2], T.text[3], T.dim[1], T.dim[2], T.dim[3]) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- Using an item (a recipe to learn) is the game's secure action: a secure button over this one does it, shown only
  -- for those. Its attributes can't change in combat, so it's set up outside of it.
  local use = CreateFrame("Button", "CraftwrightUseButton", b, "SecureActionButtonTemplate")
  use:SetAllPoints(b)
  use:RegisterForClicks("AnyUp", "AnyDown")
  use:SetAttribute("type", "item")
  use:Hide()
  use:SetScript("OnEnter", function(self)
    b:LockHighlight()
    local a = b.action
    if a and a.useItem then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetItemByID(a.useItem)
      GameTooltip:Show()
    end
  end)
  use:SetScript("OnLeave", function() b:UnlockHighlight() GameTooltip:Hide() end)
  use:HookScript("OnMouseDown", function() b.icon:SetPoint("LEFT", 9, -1) end)
  use:HookScript("OnMouseUp", function() b.icon:SetPoint("LEFT", 8, 0) end)
  use:HookScript("OnClick", function()
    local a = b.action
    CW.Log("use item %s", tostring(a and a.useItem))
    C_Timer.After(0.5, CW.Changed)
  end)
  b.use = use
  -- the fight's over: the button waiting on it ("After combat") is drawn again
  local regen = CreateFrame("Frame")
  regen:RegisterEvent("PLAYER_REGEN_ENABLED")
  regen:SetScript("OnEvent", function()
    local db = CW.DB and CW.DB()
    if not (db and db.off) then CW.Changed() end
  end)
  function b:Set(a)
    self.action = a
    local kind = a.kind or "info"
    local fight = InCombatLockdown and InCombatLockdown()
    if not fight then
      if a.useItem then
        self.use:SetAttribute("item", "item:" .. a.useItem)
        self.use:Show()
      else
        self.use:Hide()
      end
      self.useFor = a.useItem
    end
    -- in combat the secure button stays as it was: not up for this item, or still up for another action (it would
    -- take the click), the button waits
    local up = self.use:IsShown()
    if fight and ((a.useItem and not up) or (up and self.useFor ~= a.useItem)) then
      a = { kind = "info", label = a.label, sub = "After combat", icon = a.icon }
      self.action = a
      kind = "info"
    end
    self.live = a.run ~= nil or a.useItem ~= nil
    Paint(self.bg, FILL[kind] or T.panel)
    SetBorder(self, EDGE[kind] or T.line)
    self.hi:SetAlpha(self.live and 1 or 0)
    self.icon:Set(a.icon)
    self.icon.tex:SetDesaturated(kind == "info")
    self.label.color = INK[kind] or T.text
    self.sub.color = INK[kind] or T.dim
    UI.FitShrink(self.label, a.label, { "GameFontHighlightLarge", "GameFontHighlightMedium", "GameFontHighlight" })
    Color(self.sub, self.sub.color, kind == "info" and 1 or 0.85)
    UI.Fit(self.sub, a.sub or "")
    if a.progress then
      self.prog:Show()
      self.prog:SetWidth(math.max(1, (IW - 2) * math.min(1, a.progress)))
    else
      self.prog:Hide()
    end
  end
  return b
end

---------------------------------------------------------------------------------------------------------------------
-- Tooltips

local function TipItem(owner, id)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if GameTooltip.SetItemByID then GameTooltip:SetItemByID(id) else GameTooltip:SetHyperlink("item:" .. id) end
end

local function TipRecipe(owner, spell)
  local r = CW.K.Known.Recipe(spell)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if r and r.item then
    if GameTooltip.SetItemByID then GameTooltip:SetItemByID(r.item) else GameTooltip:SetHyperlink("item:" .. r.item) end
  elseif GameTooltip.SetSpellByID then
    GameTooltip:SetSpellByID(spell)
  else
    GameTooltip:SetText(CW.RecipeName(spell), 1, 1, 1)
  end
end

local function Line(text, c)
  c = c or T.dim
  GameTooltip:AddLine(text, c[1], c[2], c[3], true)
end

local FRESHC = { live = T.good, recent = T.warn, old = T.bad, none = T.bad, vendor = T.blue, gone = T.bad }
local FRESHT = { live = "searched", recent = "seen", old = "average", none = "no price", vendor = "vendor", gone = "none listed" }
UI.FRESHC = FRESHC

local function Double(l, r, lc, rc)
  lc, rc = lc or T.text, rc or T.dim
  GameTooltip:AddDoubleLine(l, r, lc[1], lc[2], lc[3], rc[1], rc[2], rc[3])
end

-- Every material of a step: how many, what you own, the price each and where it's from, what buying the rest costs.
function UI.Breakdown(st)
  local b = CW.StepMoney(st)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Materials for " .. b.crafts .. (b.crafts == 1 and " craft" or " crafts"), T.accent[1], T.accent[2],
    T.accent[3])
  for _, l in ipairs(b.lines) do
    local name = (l.indent and "   " or "") .. l.qty .. " " .. CW.ItemName(l.id)
    if l.made then
      if (l.owned or 0) > 0 then name = name .. " (" .. l.owned .. " owned)" end
      Double(name, "you craft them: " .. l.crafts .. " crafts", T.text, T.accent)
    else
      if l.owned > 0 then name = name .. " (" .. l.owned .. " owned)" end
      local right
      if l.buy <= 0 then right = "all owned"
      elseif l.cost and l.listed and l.listed < l.buy then right = "only " .. l.listed .. " listed: " .. CW.Money(l.cost)
      elseif l.cost then right = l.buy .. " x " .. CW.Money(l.unit) .. " = " .. CW.Money(l.cost)
      else right = "no price" end
      local when = l.kind ~= "vendor" and l.t and (" " .. CW.Ago(l.t)) or ""
      Double(name, right .. "  (" .. (FRESHT[l.kind] or "?") .. when .. ")", T.text, FRESHC[l.kind] or T.dim)
    end
  end
  Double("To buy", CW.Money(b.buy) .. (b.unpriced and " + unpriced" or ""), T.text, T.text)
  if (b.learn or 0) > 0 then Double("Recipes", CW.Money(b.learn), T.text, T.text) end
  if b.backHow == "keep" then
    Double("Crafts back: none, you keep them", "0", T.text, T.dim)
  end
  if b.back > 0 or b.backHow == "nodemand" then
    local m, how = b.backMarket, b.backHow
    local sells = b.backPerDay and (math.floor(b.backPerDay + 0.5) .. " a day sell, " .. (b.backFrom == "network" and "network" or b.backFrom == "forge" and "the Forge" or "your scans") .. "; ") or ""
    local text
    if how == "market" then
      text = b.backMade .. " at the lowest listing, " .. CW.Money(m.lowest) .. " (" .. sells .. m.listed .. " listed)"
      if CW.DB().listAll and b.backPerDay and b.backPerDay > 0 and b.backMade / b.backPerDay >= 1.5 then
        text = text .. ", est. " .. math.floor(b.backMade / b.backPerDay + 0.5) .. " days to sell"
      end
    elseif how == "partial" then
      local limit = (b.backPerDay and b.backPerDay < m.listed) and (sells .. m.listed .. " listed") or ("only " .. m.listed .. " listed")
      text = b.backOnAH .. " at the lowest listing, " .. CW.Money(m.lowest) .. " (" .. limit .. "), "
        .. (b.backMade - b.backOnAH) .. " at vendor " .. CW.Money(b.backVendor)
    elseif how == "nodemand" then
      text = b.backMade .. " at vendor " .. CW.Money(b.backVendor) .. " (none sold between your scans)"
    elseif how == "thin" then
      text = b.backMade .. " at vendor " .. CW.Money(b.backVendor) .. " (only " .. m.listed .. " listed, under your "
        .. (CW.DB().minListed or 0) .. ")"
    elseif how == "nomarket" then
      text = b.backMade .. " at vendor " .. CW.Money(b.backVendor) .. " (no listing seen lately)"
    elseif how == "vendorbetter" then
      text = b.backMade .. " at vendor " .. CW.Money(b.backVendor) .. " (pays more than the auction house)"
    else
      text = b.backMade .. " at vendor " .. CW.Money(b.backVendor)
    end
    if b.backTrust and (b.backOnAH or 0) > 0 then
      local t = b.backTrust
      text = text .. ", auction house sales counted at " .. (t == 0.75 and "3/4" or t == 0.5 and "1/2" or t == 0.25 and "1/4"
        or (math.floor(t * 100 + 0.5) .. "%"))
    end
    Double("Crafts back: " .. text, CW.Money(b.back), T.text, T.good)
  end
  local net = b.net or (b.buy + (b.learn or 0) - b.back)
  Double(net < 0 and "Earns" or "Costs", CW.Money(math.abs(net)) .. (b.unpriced and " + unpriced" or ""), T.text,
    net < 0 and T.good or T.text)
  Line("Green: searched just now. Yellow: seen in the last 3 hours. Red: an older average. Blue: vendor price.", T.faint)
end

---------------------------------------------------------------------------------------------------------------------
-- The window

local head, bar, nowF, routeF, foot, btn, hint, skipLink, opts, menu, logF
local matRows, routeRows, segs = {}, {}, {}
local routeOffset = 0

local function SavePos()
  local point, _, rel, x, y = f:GetPoint(1)
  CW.DB().pos = { point, rel, x, y }
end

function UI.Place()
  if not f then return end
  local db = CW.DB()
  f:SetScale(db.scale or 1)
  if opts then opts:SetScale(db.scale or 1) end
  f:ClearAllPoints()
  local p = db.pos
  if p then f:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else f:SetPoint("CENTER", UIParent, "CENTER", 320, 40) end
end

-- Columns of a material row (x and width inside the row, which is IW wide).
local COL = { name = { 22, 102 }, have = { 126, 54 }, each = { 182, 62 }, buy = { 246, 74 }, dot = 326 }
local function MakeMatRow(i)
  local r = CreateFrame("Button", nil, nowF)
  r:SetSize(IW, MAT_H - 2)
  r.hi = Fill(r, "HIGHLIGHT", { 1, 1, 1 }, 0.05)
  r.icon = Icon(r, 16)
  r.icon:SetPoint("LEFT", 0, 0)
  r.name = Text(r, "GameFontHighlightSmall", COL.name[2], "LEFT", T.text)
  r.name:SetPoint("LEFT", COL.name[1], 0)
  r.count = Text(r, "GameFontHighlightSmall", COL.have[2], "RIGHT", T.text)
  r.count:SetPoint("LEFT", COL.have[1], 0)
  r.each = Text(r, "GameFontHighlightSmall", COL.each[2], "RIGHT", T.dim)
  r.each:SetPoint("LEFT", COL.each[1], 0)
  r.cost = Text(r, "GameFontHighlightSmall", COL.buy[2], "RIGHT", T.dim)
  r.cost:SetPoint("LEFT", COL.buy[1], 0)
  r.dot = Tex(r, "ARTWORK", T.good)
  r.dot:SetSize(6, 6)
  r.dot:SetPoint("LEFT", COL.dot, 0)
  r:SetScript("OnEnter", function(self)
    local m = self.m
    if not m then return end
    TipItem(self, m.id)
    GameTooltip:AddLine(" ")
    Line("In your bags: " .. m.have .. "   Needed: " .. m.total, m.have >= m.total and T.good or T.text)
    if m.bank > 0 then Line(m.bank .. " more in your bank", T.blue) end
    if (m.mail or 0) > 0 then Line(m.mail .. " more in your mailbox", T.blue) end
    local unit, kind, t = CW.UnitPrice(m.id)
    if kind == "vendor" then
      Line("Vendor price: " .. CW.Money(unit) .. " each", T.blue)
    elseif kind == "live" then
      Line("Auction price: " .. CW.Money(unit) .. " each (the cheapest 20, searched " .. CW.Ago(t) .. ")", T.good)
    elseif kind == "recent" then
      Line("Auction price: " .. CW.Money(unit) .. " each (lowest listing, seen " .. CW.Ago(t) .. ")", T.warn)
    elseif kind == "gone" then
      Line("None listed on the auction house (checked " .. CW.Ago(t) .. ")", T.bad)
    elseif unit then
      Line("Average price: " .. CW.Money(unit) .. " each (no listing seen lately)", T.bad)
    else
      Line("No price yet. Search at the auction house.", T.bad)
    end
    if m.short > 0 and kind ~= "vendor" then
      local ladder, total, listed = CW.BuyLadder(m.id, m.short)
      if ladder then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Buying " .. m.short .. " now takes:", T.text[1], T.text[2], T.text[3])
        for i, l in ipairs(ladder) do
          if i > 6 then Line("  and " .. (#ladder - 6) .. " more price levels", T.dim) break end
          Double("  " .. l.qty .. " at " .. CW.Money(l.price), CW.Money(l.qty * l.price))
        end
        Double("  Total", CW.Money(total), T.text, T.text)
        Line(listed .. " listed in all", T.dim)
      end
    end
    if m.kind == "craft" and m.sub then Line("You craft it: " .. CW.RecipeName(m.sub) .. ". Those crafts count for skill.", T.accent) end
    if kind == "vendor" then
      local v = CW.Vendors({ m.id })[1]
      if v then
        Line("Sold by " .. v.name .. (v.sub and (" <" .. v.sub .. ">") or "") .. ", "
          .. (v.dist and (math.floor(v.dist + 0.5) .. " yd") or ("in " .. CW.MapName(v.uiMap))) .. ". Click to go there.", T.blue)
      end
    end
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r:SetScript("OnClick", function(self)
    local m = self.m
    if m and CW.Vendor(m.id) then
      local v = CW.Vendors({ m.id })[1]
      if v then GameTooltip:Hide() CW.GoTo(v) end
    end
  end)
  matRows[i] = r
  return r
end

-- What one craft makes: "Makes 1-5 a craft, counted as 3", "Makes 2 a craft". From the game when it has said, else
-- the game's data files (Book.lua). nil for a recipe that makes no item.
function UI.MakesText(r)
  if not (r and r.item) then return nil end
  local lo, hi = r.makesMin or r.makes or 1, r.makesMax or r.makes or 1
  local t = lo == hi and ("Makes " .. lo .. " a craft")
    or ("Makes " .. lo .. "-" .. hi .. " a craft, counted as " .. string.format("%g", r.makes))
  return t
end

-- A route step's tooltip: what it takes, then its money, once (UI.Breakdown). self.plan: the route it's a step of.
local function StepTip(self)
  local st = self.st
  if not st then return end
  TipRecipe(self, st.spell)
  GameTooltip:AddLine(" ")
  if st.job then
    local j = CW.Job()
    Line("Making " .. (j and j.n or "?") .. " to sell: " .. math.ceil(st.crafts - 1e-9) .. " crafts left", T.text)
    Line("Then list them at the auction house. Right-click to stop and go back to leveling.", T.faint)
    GameTooltip:Show()
    return
  end
  Line("Skill " .. st.from .. " to " .. st.to .. ", est. " .. math.ceil(st.crafts - 1e-9) .. " crafts", T.text)
  local made = UI.MakesText(CW.K.Known.Recipe(st.spell))
  if made then Line(made, T.text) end
  local sec, measured = CW.Time.StepCraft(st)
  if sec then
    Double("Crafting them", (measured and "" or "est. ") .. CW.Time.Text(sec), T.text, T.text)
    if not measured then Line("From the game's cast time until Craftwright has timed you crafting it.", T.faint) end
  end
  -- its money is worked out once, at the bottom (UI.Breakdown), the same as its row and the totals show
  if self.plan then CW.PlanMoney(self.plan) end
  if CW.StepMoney(st).unpriced then Line("Some materials have no price yet", T.bad) end
  for _, m in pairs(st.make or {}) do
    Line("Makes its own " .. CW.RecipeName(m.spell) .. ": " .. (st.subCrafts or 0) .. " crafts, which count for skill", T.accent)
  end
  for _, l in ipairs(CW.StepLearns(st)) do
    if l.src.kind == "item" then Line("Learn first: " .. CW.ItemName(l.src.item) .. (l.src.price and (", est. " .. CW.Money(l.src.price)) or ""), T.warn)
    else Line("Learn first: " .. CW.RecipeName(l.spell) .. ", from a trainer", T.warn) end
  end
  UI.Breakdown(st)
  Line("Click for what it makes on the market, beside its materials. Right-click to skip this recipe", T.faint)
  GameTooltip:Show()
end

-- The window a row is in: the frame under UIParent it hangs from, for a page to open beside.
local function WindowOf(fr)
  local w = fr
  while w and w.GetParent and w:GetParent() and w:GetParent() ~= UIParent do w = w:GetParent() end
  return w or fr
end

-- A route row: in the main window's route (parent routeF), or the planner's. onSkip: what a right-click does.
local function MakeRouteRow(i, parent, store, onSkip)
  local r = CreateFrame("Button", nil, parent or routeF)
  r:SetSize(IW, ROW_H - 1)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.bg = Fill(r, "BACKGROUND", T.panel, 0)
  r.hi = Fill(r, "HIGHLIGHT", { 1, 1, 1 }, 0.05)
  r.mark = Tex(r, "ARTWORK", T.accent)
  r.mark:SetPoint("TOPLEFT") r.mark:SetPoint("BOTTOMLEFT") r.mark:SetWidth(3)
  r.icon = Icon(r, 16)
  r.icon:SetPoint("LEFT", 7, 0)
  r.name = Text(r, "GameFontHighlightSmall", 138, "LEFT", T.text)
  r.name:SetPoint("LEFT", 28, 0)
  r.range = Text(r, "GameFontHighlightSmall", 58, "RIGHT", T.dim)
  r.range:SetPoint("LEFT", 168, 0)
  r.crafts = Text(r, "GameFontHighlightSmall", 40, "RIGHT", T.dim)
  r.crafts:SetPoint("LEFT", 228, 0)
  r.cost = Text(r, "GameFontHighlightSmall", 62, "RIGHT", T.text)
  r.cost:SetPoint("LEFT", 270, 0)
  r:SetScript("OnEnter", StepTip)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r:SetScript("OnClick", function(self, button)
    if button == "RightButton" and self.st then
      GameTooltip:Hide()
      if self.st.job then CW.StopJob() else (onSkip or CW.Skip)(self.st.spell) end
    elseif self.st then
      GameTooltip:Hide()
      UI.ShowRecipePage(self.st.spell, WindowOf(self))
    end
  end)
  ;(store or routeRows)[i] = r
  return r
end

local function Seg(i)
  local s = segs[i]
  if s then return s end
  s = CreateFrame("Button", nil, bar)
  s.tex = Fill(s, "ARTWORK", T.panel2)
  s.strip = Tex(s, "OVERLAY", T.panel2)
  s.strip:SetPoint("BOTTOMLEFT") s.strip:SetPoint("BOTTOMRIGHT")
  s.strip:SetHeight(3)
  s:SetScript("OnEnter", function(self)
    if not self.st then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(CW.RecipeName(self.st.spell), 1, 1, 1)
    Line("Skill " .. self.st.from .. " to " .. self.st.to, T.dim)
    GameTooltip:Show()
  end)
  s:SetScript("OnLeave", function() GameTooltip:Hide() end)
  segs[i] = s
  return s
end

---------------------------------------------------------------------------------------------------------------------
-- Settings and the profession menu

-- The settings sit beside the window, so the route and the next step stay in view as you change them: next to it on
-- a side with room, or past the planner, the money list or the auction house list when one is already there; over
-- the window only when there's no room anywhere. Worked out in screen pixels (each window has its own scale).
local OPTS_W = 600
local function PlaceOpts()
  if not (opts and f) then return end
  opts:ClearAllPoints()
  local function edges(w)
    local l, r, sc = w:GetLeft(), w:GetRight(), w:GetEffectiveScale() or 1
    if not (l and r) then return nil end
    return l * sc, r * sc
  end
  local fl, fr = edges(f)
  local sw = UIParent.GetRight and UIParent:GetRight()
  if not (fl and fr and sw) then opts:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -46) return end
  sw = sw * (UIParent:GetEffectiveScale() or 1)
  local need = (OPTS_W + 8) * (opts:GetEffectiveScale() or f:GetEffectiveScale() or 1)
  -- our other windows beside this one: the outermost on each side
  local rightOf, leftOf, rx, lx = f, f, fr, fl
  for _, name in ipairs({ "CraftwrightPlanner", "CraftwrightMoney", "CraftwrightShop" }) do
    local w = _G[name]
    if w and w:IsShown() then
      local l, r = edges(w)
      if l and r then
        -- on whichever side its middle is, even when it overlaps the window a little
        if l + r > fl + fr then if r > rx then rightOf, rx = w, r end
        elseif l < lx then leftOf, lx = w, l end
      end
    end
  end
  if fr + need <= sw and rightOf == f then opts:SetPoint("TOPLEFT", f, "TOPRIGHT", 6, 0)
  elseif fl - need >= 0 and leftOf == f then opts:SetPoint("TOPRIGHT", f, "TOPLEFT", -6, 0)
  elseif rx + need <= sw then opts:SetPoint("TOPLEFT", rightOf, "TOPRIGHT", 6, 0)
  elseif lx - need >= 0 then opts:SetPoint("TOPRIGHT", leftOf, "TOPLEFT", -6, 0)
  else opts:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -46) end
end
UI.PlaceOpts = PlaceOpts
-- the settings move aside again when one of our windows opens, closes or is moved beside the main one
local function ReOpts() if opts and opts:IsShown() then PlaceOpts() end end
UI.ReOpts = ReOpts
local function FollowOpts(w)
  w:HookScript("OnShow", ReOpts)
  w:HookScript("OnHide", ReOpts)
end

-- Settings: a window of its own beside the main one, two columns of grouped rows. Every control reads and writes
-- the same saved setting it always has.
local OPTS_H, COL_W = 458, 282
local function BuildOpts()
  opts = Kit.Window("CraftwrightSettings", OPTS_W, OPTS_H, "Craftwright settings")
  opts:SetFrameStrata("DIALOG")
  opts:SetScale(CW.DB().scale or 1)
  local X = { 12, 12 + COL_W + 12 }
  local Y = { -44, -44 }
  local function right(c) return X[c] + COL_W end   -- a column's right edge, from the window's left
  local function section(c, label)
    local sec = Kit.Section(opts, label, COL_W)
    sec:SetPoint("TOPLEFT", X[c], Y[c])
    Y[c] = Y[c] - 18
  end
  local function label(c, text, w)
    local t = Text(opts, "GameFontHighlightSmall", w, "LEFT", T.text)
    t:SetPoint("TOPLEFT", X[c], Y[c] - 4)
    UI.Fit(t, text)
    return t
  end
  local function tipOn(frame, title, line)
    frame:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(title, 1, 1, 1)
      if line then Line(line, T.dim) end
      GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  -- a row of buttons ending at the column's right edge: { value, label, width, tip title, tip }
  local function buttons(c, list, field, onPick)
    local out = {}
    local x = right(c)
    for i = #list, 1, -1 do
      local m = list[i]
      local b = SmallButton(opts, m[3], 20, m[2])
      x = x - m[3]
      b:SetPoint("TOPLEFT", x, Y[c] - 3)
      x = x - 3
      b:SetScript("OnClick", function() onPick(m[1]) end)
      if m[4] then tipOn(b, m[4], m[5]) end
      b[field] = m[1]
      out[i] = b
    end
    return out
  end
  -- a checkbox for a saved setting; the full wording in its tooltip where the label is shorter
  local function toggle(c, text, key, after, tip)
    local b = Kit.Check(opts, COL_W, text, function() return CW.DB()[key] end, function(v)
      CW.DB()[key] = v and true or false
      if after then after() end
    end)
    b:SetPoint("TOPLEFT", X[c], Y[c])
    if tip then
      b:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(text, 1, 1, 1)
        Line(tip, T.dim)
        GameTooltip:Show()
      end)
      b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    end
    Y[c] = Y[c] - 22
    return b
  end
  -- a number: - [ n ] +, then a unit
  local function stepper(c, unit)
    local x = right(c) - 52 - 6 - 22 - 4 - 44 - 4 - 22
    local minus = SmallButton(opts, 22, 20, "-")
    minus:SetPoint("TOPLEFT", x, Y[c] - 3)
    local eb = CreateFrame("EditBox", nil, opts)
    eb:SetSize(44, 20)
    eb:SetPoint("LEFT", minus, "RIGHT", 4, 0)
    eb:SetFontObject(Font("GameFontHighlightSmall"))
    eb:SetJustifyH("CENTER")
    eb:SetAutoFocus(false)
    eb:SetNumeric(true)
    eb:SetMaxLetters(3)
    Fill(eb, "BACKGROUND", T.bg)
    Border(eb, T.line)
    local plus = SmallButton(opts, 22, 20, "+")
    plus:SetPoint("LEFT", eb, "RIGHT", 4, 0)
    local u = Text(opts, "GameFontHighlightSmall", 52, "LEFT", T.faint)
    u:SetPoint("LEFT", plus, "RIGHT", 6, 0)
    UI.Fit(u, unit or "")
    return minus, eb, plus, u
  end
  local replan = function() CW.Replan() end

  ---------------------------------------------------------------- left: PLAN
  section(1, "Plan")
  label(1, "Target skill", 120)
  local minus, eb, plus, cap = stepper(1, "")
  local function apply()
    local n = tonumber(eb:GetText())
    eb:ClearFocus()   -- first: a refused target puts the old one back in the box
    if n and S.prof then CW.SetTarget(n) end
  end
  eb:SetScript("OnEnterPressed", apply)
  eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() UI.SyncOpts() end)
  minus:SetScript("OnClick", function() if S.target then CW.SetTarget(math.max((S.rank or 1) + 1, S.target - 5)) end end)
  plus:SetScript("OnClick", function() if S.target then CW.SetTarget(math.min(S.target + 5, 450)) end end)
  opts.eb, opts.cap = eb, cap
  Y[1] = Y[1] - 26
  local learnT = toggle(1, "Plan with recipes I can still learn", "learn", replan)
  local ownT = toggle(1, "Craft my own materials", "makeOwn", replan, "Craft my own materials (they give skill too).")
  -- your time, in the plan's choice of recipes: off (0) unless you set it
  local rl = label(1, "My time is worth", 110)
  local rMinus, reb, rPlus, rUnit = stepper(1, "g an hour")
  local function setRate(n)
    n = math.max(0, math.min(999, math.floor(n or 0)))
    CW.DB().timeRate = n > 0 and n or nil
    reb:ClearFocus()
    UI.SyncOpts()
    CW.Replan()
  end
  reb:SetScript("OnEnterPressed", function(self) setRate(tonumber(self:GetText())) end)
  reb:SetScript("OnEscapePressed", function(self) self:ClearFocus() UI.SyncOpts() end)
  rMinus:SetScript("OnClick", function() setRate((CW.DB().timeRate or 0) - 5) end)
  rPlus:SetScript("OnClick", function() setRate((CW.DB().timeRate or 0) + 5) end)
  local tipRate = function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("What your time is worth", 1, 1, 1)
    Line("0, the usual: the plan picks the cheapest recipes and only shows how long they take. Set, a slower recipe has to be cheaper by its extra crafting time at this many gold an hour.", T.dim)
    GameTooltip:Show()
  end
  for _, w in ipairs({ rl, rMinus, rPlus, rUnit }) do
    if w.SetScript and w.EnableMouse then w:EnableMouse(true) w:SetScript("OnEnter", tipRate) w:SetScript("OnLeave", function() GameTooltip:Hide() end) end
  end
  opts.rateEb = reb
  Y[1] = Y[1] - 26
  local sk = Text(opts, "GameFontHighlightSmall", 200, "LEFT", T.text)
  sk:SetPoint("TOPLEFT", X[1], Y[1] - 4)
  local reset = SmallButton(opts, 70, 20, "Bring back")
  reset:SetPoint("TOPLEFT", right(1) - 70, Y[1] - 3)
  reset:SetScript("OnClick", function() CW.Unskip() end)
  tipOn(reset, "Bring back skipped recipes", "Every recipe you skipped (right-click on a route row) can be planned with again.")
  opts.skipText, opts.reset = sk, reset
  Y[1] = Y[1] - 26 - 6

  ---------------------------------------------------------------- left: CRAFTS
  section(1, "Crafts")
  -- What happens to the crafts: vendored (the plan counts the vendor price) or listed on the AH (its price).
  label(1, "Crafts go to", 100)
  local MODES = {
    vendor = { "You vendor your crafts", "The plan counts what a vendor pays for them." },
    ah = { "You list your crafts on the auction house", "The plan counts the lowest listing, less the cut: for a day's sales "
           .. "(and no more than are listed now) with the rest at the vendor price, or for all of them when you list "
           .. "them all. No listing seen lately, fewer than your minimum, or none selling: the vendor price." },
    keep = { "You keep your crafts", "The plan counts nothing back: the route is just what the materials cost." },
  }
  opts.resale = buttons(1, { { "vendor", "Vendor", 54 }, { "ah", "AH", 54 }, { "keep", "Keep", 54 } }, "mode", function(v)
    CW.DB().resale = v
    UI.SyncOpts()
    CW.Replan()
  end)
  for _, b in ipairs(opts.resale) do
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(MODES[self.mode][1], 1, 1, 1)
      Line(MODES[self.mode][2], T.dim)
      if self.mode == "ah" then
        local n, hours = CW.DemandInfo()
        if n > 0 then
          Line("What sells in a day comes from your full scans: " .. math.floor(hours + 0.5) .. " hours of them so far. "
            .. "Each scan a few hours after the last makes it better.", T.good)
        else
          Line("What sells in a day comes from your full scans, once you have two a few hours apart. Until then, as many "
            .. "as are listed count.", T.warn)
        end
      end
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  Y[1] = Y[1] - 26
  -- AH mode: under this many listed, a craft counts at the vendor price
  local ml = label(1, "Vendor if under", 100)
  local mMinus, meb, mPlus, mUnit = stepper(1, "listed")
  local function setMin(n)
    CW.DB().minListed = math.max(0, math.min(999, math.floor(n or 0)))
    meb:ClearFocus()
    UI.SyncOpts()
    CW.Replan()
  end
  meb:SetScript("OnEnterPressed", function(self) setMin(tonumber(self:GetText())) end)
  meb:SetScript("OnEscapePressed", function(self) self:ClearFocus() UI.SyncOpts() end)
  mMinus:SetScript("OnClick", function() setMin((CW.DB().minListed or 0) - 5) end)
  mPlus:SetScript("OnClick", function() setMin((CW.DB().minListed or 0) + 5) end)
  local tipMin = function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Too few listed: no market", 1, 1, 1)
    Line("With crafts going to the auction house, one with fewer listed than this counts at the vendor price. 0 turns it off.", T.dim)
    GameTooltip:Show()
  end
  for _, w in ipairs({ mMinus, mPlus }) do
    w:SetScript("OnEnter", tipMin)
    w:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  opts.minRow = { ml, mMinus, meb, mPlus, mUnit }
  opts.minEb = meb
  Y[1] = Y[1] - 26
  -- AH mode: list a day's sales and vendor the rest, or list them all and wait
  local ll = label(1, "On the AH, list", 110)
  opts.listMode = buttons(1, {
    { false, "A day's sales", 84, "A day's sales, the rest to a vendor",
      "Craftwright lists as many as sell in a day (less what you have up already) and sells the rest at a vendor. "
      .. "The plan counts them the same way." },
    { true, "All of them", 72, "All of them, however long it takes",
      "Craftwright lists every one, and says how many days they'll take to sell at the pace they sell now. The plan "
      .. "counts them all at the auction house price." },
  }, "all", function(v)
    CW.DB().listAll = v
    UI.SyncOpts()
    CW.Replan()
  end)
  opts.listRow = { ll, opts.listMode[1], opts.listMode[2] }
  Y[1] = Y[1] - 26
  -- AH mode: how much of what AH sales would bring the plan counts on
  local tl2 = label(1, "Count AH sales at", 110)
  opts.trust = buttons(1, {
    { 0.5, "Half", 44, "Count auction house sales at half", "Careful: a route only buys a lot up front to sell on the auction house when it pays even if half the sales don't come." },
    { 0.75, "3/4", 40, "Count auction house sales at three quarters", "The default. Sales may not all happen, and the money comes after you've spent it, so an auction house route has to be clearly better than vendoring." },
    { 1, "All", 40, "Count auction house sales in full", "Every sale the plan expects counts. Cheapest on paper, and the most bought up front." },
  }, "trust", function(v)
    CW.DB().ahTrust = v
    UI.SyncOpts()
    CW.Replan()
  end)
  opts.trustRow = { tl2, opts.trust[1], opts.trust[2], opts.trust[3] }
  Y[1] = Y[1] - 26
  -- your share of each market: worked out from who else sells it (Auto), or set
  local sl = label(1, "Your share of sales", 120)
  opts.share = buttons(1, {
    { false, "Auto", 40, "Your share: worked out", "1 in (others selling near the lowest + 1), from your latest full scan. A quarter when it doesn't say who sells." },
    { 0.25, "1/4", 34, "Count on a quarter of each market", "However many others sell it." },
    { 0.5, "1/2", 34, "Count on half of each market", "However many others sell it." },
    { 1, "All", 34, "Count on all of each market's sales", "As if every sale were yours." },
  }, "share", function(v)
    CW.DB().marketShare = v or nil
    UI.SyncOpts()
    if CW.Profit then CW.Profit.cache = nil end
    if UI.MoneyStale then UI.MoneyStale() end
    CW.Replan()
  end)
  opts.shareRow = { sl, opts.share[1], opts.share[2], opts.share[3], opts.share[4] }
  Y[1] = Y[1] - 26
  local sellT = toggle(1, "Offer to sell my crafts at vendors", "sellCrafts", replan)

  ---------------------------------------------------------------- right: AUCTION HOUSE
  section(2, "Auction house")
  local refreshT = toggle(2, "Search prices when the AH opens", "autoRefresh", nil,
    "Search prices when the auction house opens: the route's materials, then the money list's.")
  local aheadT = toggle(2, "Buy for the next steps too", "buyAhead", function() if S.ahList then CW.RebuildAHList() end end,
    "At the auction house, buy for the next steps too, not only the one you're on.")
  -- (vendor flips: Marketwright's since 6 Dec 2026, in its settings, /mw)
  Y[2] = Y[2] - 6

  ---------------------------------------------------------------- right: AUTOMATIC
  section(2, "Automatic")
  local openT = toggle(2, "Open with the profession window", "autoOpen")
  local travelT = toggle(2, "Point me to the next place", "autoTravel", nil, "Point me to the next place while the window is open.")
  local learnAT = toggle(2, "Learn at trainers on their own", "autoLearn")
  local mailT = toggle(2, "Take what I need from the mailbox", "autoMail")
  Y[2] = Y[2] - 6

  ---------------------------------------------------------------- right: LOOK
  section(2, "Look")
  label(2, "Theme", 80)
  opts.theme = SmallButton(opts, 110, 20, "")
  opts.theme:SetPoint("TOPLEFT", right(2) - 110, Y[2] - 3)
  opts.theme:SetScript("OnClick", function() Kit.ShowThemes(opts) end)
  tipOn(opts.theme, "Theme", "Ten themes and a custom one, for Craftwright's and Marketwright's windows.")
  opts.swatch = { Tex(opts, "ARTWORK", T.panel2), Tex(opts, "ARTWORK", T.accent) }
  opts.swatch[1]:SetSize(10, 12) opts.swatch[1]:SetPoint("TOPLEFT", right(2) - 110 - 27, Y[2] - 7)
  opts.swatch[2]:SetSize(10, 12) opts.swatch[2]:SetPoint("TOPLEFT", right(2) - 110 - 16, Y[2] - 7)
  Y[2] = Y[2] - 26
  label(2, "Window size", 100)
  opts.sizes = buttons(2, { { 0.85, "S", 30 }, { 1, "M", 30 }, { 1.15, "L", 30 } }, "scale", function(v)
    CW.DB().scale = v
    f:SetScale(v)
    opts:SetScale(v)
    -- the other windows, open or not, by name: their locals are further down this file
    for _, name in ipairs({ "CraftwrightPlanner", "CraftwrightMoney", "CraftwrightShop", "CraftwrightWrits" }) do
      local w = _G[name]
      if w then w:SetScale(v) end
    end
    PlaceOpts()
    UI.SyncOpts()
  end)
  Y[2] = Y[2] - 26
  opts.mini = Kit.Check(opts, COL_W, "Show the minimap button", function() return not CW.DB().minimapHide end, function(v)
    CW.DB().minimapHide = (not v) or nil
    if UI.Minimap then UI.Minimap() end
  end)
  opts.mini:SetPoint("TOPLEFT", X[2], Y[2])
  opts.mini:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Minimap button", 1, 1, 1)
    Line("Left click: the plan window. Right click: turn Craftwright on or off. Drag: move it around the minimap. /craft minimap", T.dim)
    GameTooltip:Show()
  end)
  opts.mini:HookScript("OnLeave", function() GameTooltip:Hide() end)
  Y[2] = Y[2] - 22 - 6

  ---------------------------------------------------------------- right: DEBUG
  section(2, "Debug")
  local debugT = toggle(2, "Print debug lines to chat", "debug")
  local log = Link(opts, 120, "Show debug log", "LEFT")
  log:SetPoint("TOPLEFT", X[2], Y[2] - 3)
  log:SetScript("OnClick", function() UI.ShowLog() end)

  opts.toggles = { learnT, ownT, sellT, refreshT, aheadT, openT, travelT, learnAT, mailT, debugT, opts.mini }
  opts:SetScript("OnShow", function() UI.SyncOpts() end)
  opts.OnMoved = function() end
  Kit.OnTheme(function() if opts:IsShown() then UI.SyncOpts() end end)
  opts:Hide()
end

function UI.SyncOpts()
  if not opts then return end
  if not opts.eb:HasFocus() then opts.eb:SetText(S.target and tostring(S.target) or "") end
  UI.Fit(opts.cap, S.max and ("cap " .. S.max) or "")
  for _, t in ipairs(opts.toggles) do t:Sync() end
  for _, b in ipairs(opts.resale) do b:SetOn((CW.DB().resale or "vendor") == b.mode) end
  local ah = CW.DB().resale == "ah"
  if not opts.minEb:HasFocus() then opts.minEb:SetText(tostring(CW.DB().minListed or 0)) end
  if opts.rateEb and not opts.rateEb:HasFocus() then opts.rateEb:SetText(tostring(CW.DB().timeRate or 0)) end
  for _, w in ipairs(opts.minRow) do
    w:SetAlpha(ah and 1 or 0.4)
    if w.EnableMouse then w:EnableMouse(ah) end
  end
  for _, b in ipairs(opts.listMode) do b:SetOn((CW.DB().listAll and true or false) == b.all) end
  for _, b in ipairs(opts.trust) do b:SetOn(math.abs((CW.DB().ahTrust or 1) - b.trust) < 0.01) end
  for _, b in ipairs(opts.share) do b:SetOn((CW.DB().marketShare or false) == b.share) end
  for _, w in ipairs(opts.shareRow) do
    w:SetAlpha(ah and 1 or 0.4)
    if w.EnableMouse then w:EnableMouse(ah) end
  end
  for _, w in ipairs(opts.trustRow) do
    w:SetAlpha(ah and 1 or 0.4)
    if w.EnableMouse then w:EnableMouse(ah) end
  end
  for _, w in ipairs(opts.listRow) do
    w:SetAlpha(ah and 1 or 0.4)
    if w.EnableMouse then w:EnableMouse(ah) end
  end
  local n = CW.SkipCount()
  UI.Fit(opts.skipText, n > 0 and ("Skipped recipes: " .. n) or "No skipped recipes")
  opts.reset:SetLive(n > 0)
  for _, b in ipairs(opts.sizes) do b:SetOn(math.abs((CW.DB().scale or 1) - b.scale) < 0.01) end
  opts.theme:SetLabel((Kit.Current()))
end

local function ShowMenu()
  if not menu then
    menu = CreateFrame("Frame", nil, f)
    -- above everything in the window, whatever's been raised since: nothing under it takes its clicks
    menu:SetFrameStrata("DIALOG")
    menu:EnableMouse(true)
    menu:SetClampedToScreen(true)
    Fill(menu, "BACKGROUND", T.head)
    Border(menu, T.line)
    menu.rows = {}
  end
  local list = S.profs or {}
  menu:SetSize(240, (#list + 2) * 22 + 8)
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", f, "TOPLEFT", 48, -46)
  for i, p in ipairs(list) do
    local r = menu.rows[i]
    if not r then
      r = CreateFrame("Button", nil, menu)
      r:SetSize(232, 20)
      r.hi = Fill(r, "HIGHLIGHT", { 1, 1, 1 }, 0.07)
      r.icon = Icon(r, 16)
      r.icon:SetPoint("LEFT", 6, 0)
      r.name = Text(r, "GameFontHighlight", 140, "LEFT", T.text)
      r.name:SetPoint("LEFT", 28, 0)
      r.rank = Text(r, "GameFontHighlightSmall", 56, "RIGHT", T.dim)
      r.rank:SetPoint("RIGHT", -6, 0)
      r:SetScript("OnClick", function(self) menu:Hide() CW.SetProfession(self.skill) end)
      menu.rows[i] = r
    end
    r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 22)
    r.skill = p.skill
    r.icon:Set(p.icon)
    SetColor(r.name, (S.prof and p.skill == S.prof.skill) and T.accent or T.text)
    UI.Fit(r.name, p.skill)
    UI.Fit(r.rank, (p.rank or "?") .. " / " .. (p.max or "?"))
    r:Show()
  end
  for i = #list + 1, #menu.rows do menu.rows[i]:Hide() end
  if not menu.plan then
    local r = CreateFrame("Button", nil, menu)
    r:SetSize(232, 20)
    r.hi = Fill(r, "HIGHLIGHT", { 1, 1, 1 }, 0.07)
    r.name = Text(r, "GameFontHighlightSmall", 210, "LEFT", T.accent)
    r.name:SetPoint("LEFT", 28, 0)
    UI.Fit(r.name, "Plan any profession...")
    r:SetScript("OnClick", function() menu:Hide() UI.ShowPlanner() end)
    menu.plan = r
  end
  menu.plan:ClearAllPoints()
  menu.plan:SetPoint("TOPLEFT", 4, -4 - #list * 22)
  if not menu.money then
    local r = CreateFrame("Button", nil, menu)
    r:SetSize(232, 20)
    r.hi = Fill(r, "HIGHLIGHT", { 1, 1, 1 }, 0.07)
    r.name = Text(r, "GameFontHighlightSmall", 210, "LEFT", T.good)
    r.name:SetPoint("LEFT", 28, 0)
    UI.Fit(r.name, "Crafts that make money...")
    r:SetScript("OnClick", function() menu:Hide() UI.ShowMoney() end)
    menu.money = r
  end
  menu.money:ClearAllPoints()
  menu.money:SetPoint("TOPLEFT", 4, -4 - (#list + 1) * 22)
  if opts then opts:Hide() end
  menu:Show()
end

---------------------------------------------------------------------------------------------------------------------
-- Build

function UI.Build()
  if f then return end
  f = CreateFrame("Frame", "CraftwrightFrame", UIParent)
  f:SetSize(W, FULL_H)
  f:SetFrameStrata("HIGH")   -- Hammerprice's window is HIGH too; showing raises ours above it
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:Hide()
  Fill(f, "BACKGROUND", T.bg)
  Border(f, T.line)
  table.insert(UISpecialFrames, "CraftwrightFrame")
  f:SetScript("OnShow", function(self) self:Raise() CW.DB().shown = true UI.Render() end)
  f:SetScript("OnHide", function()
    CW.DB().shown = false
    -- closed: Craftwright stops pointing the way
    if S.route then CW.EndRoute() end
    CW.CloseQuiet()
    if opts then opts:Hide() end
    if menu then menu:Hide() end
  end)

  -- Header: profession, skill, target; menu, fold, close.
  head = CreateFrame("Frame", nil, f)
  head:SetPoint("TOPLEFT") head:SetPoint("TOPRIGHT")
  head:SetHeight(50)
  Fill(head, "BACKGROUND", T.head)
  Kit.Accent(head)
  head:EnableMouse(true)
  head:RegisterForDrag("LeftButton")
  head:SetScript("OnDragStart", function() f:StartMoving() end)
  head:SetScript("OnDragStop", function() f:StopMovingOrSizing() SavePos() ReOpts() end)
  head.icon = Icon(head, 32)
  head.icon:SetPoint("TOPLEFT", 12, -9)

  head.prof = CreateFrame("Button", nil, head)
  head.prof:SetSize(176, 20)
  head.prof:SetPoint("TOPLEFT", 52, -8)
  head.prof.text = Text(head.prof, "GameFontHighlightLarge", 160, "LEFT", T.text)
  head.prof.text:SetPoint("LEFT", 0, 0)
  -- a small "v": two short lines
  head.prof.arrow = CreateFrame("Frame", nil, head.prof)
  head.prof.arrow:SetSize(12, 8)
  for i, side in ipairs({ -1, 1 }) do
    local l = Tex(head.prof.arrow, "ARTWORK", T.dim)
    l:SetSize(6, 2)
    l:SetPoint("CENTER", side * 2, 0)
    if l.SetRotation then l:SetRotation(math.rad(45 * side)) end
  end
  head.prof:SetScript("OnClick", function() if menu and menu:IsShown() then menu:Hide() else ShowMenu() end end)
  head.prof:SetScript("OnEnter", function(self) Color(self.text, T.accent) end)
  head.prof:SetScript("OnLeave", function(self) Color(self.text, T.text) end)

  head.skill = Text(head, "GameFontHighlightSmall", 112, "LEFT", T.dim)
  head.skill:SetPoint("TOPLEFT", 52, -31)
  head.target = Link(head, 110, "", "LEFT")
  head.target:SetPoint("TOPLEFT", 166, -30)
  head.target.text.color = T.dim
  Color(head.target.text, T.dim)
  head.target:SetScript("OnClick", function() if opts:IsShown() then opts:Hide() else if menu then menu:Hide() end UI.SyncOpts() PlaceOpts() opts:Show() end end)

  local close = GlyphButton(head, "close")
  close:SetPoint("TOPRIGHT", -6, -6)
  close.tip = "Close"
  close:SetScript("OnClick", function() f:Hide() end)
  local fold = GlyphButton(head, "fold")
  fold:SetPoint("RIGHT", close, "LEFT", -2, 0)
  fold.tip = "Small / full"
  fold:SetScript("OnClick", function()
    CW.DB().compact = not CW.DB().compact
    UI.Render()
  end)
  head.fold = fold
  local gear = GlyphButton(head, "menu")
  gear:SetPoint("RIGHT", fold, "LEFT", -2, 0)
  gear.tip = "Settings"
  gear:SetScript("OnClick", function()
    if opts:IsShown() then opts:Hide() else if menu then menu:Hide() end UI.SyncOpts() PlaceOpts() opts:Show() end
  end)
  -- the master switch: off, nothing runs on its own (CW.SetOn)
  head.onOff = SmallButton(head, 44, 22, "ON")
  head.onOff:SetPoint("RIGHT", gear, "LEFT", -6, 0)
  head.onOff:SetScript("OnClick", function() CW.SetOn(not CW.On()) end)
  head.onOff:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(CW.On() and "Craftwright is on" or "Craftwright is off", 1, 1, 1)
    Line("Off: the window closes and nothing runs on its own: no opening with the profession window, no price searches, "
      .. "no pointing the way, no learning at trainers or taking from the mailbox, and no list at the auction house.", T.dim)
    Line("Your plans and saved data stay as they are. /craft and the keys say it's off until you turn it on.", T.dim)
    Line("Click to turn it " .. (CW.On() and "off" or "on") .. ". Also /craft on, /craft off, or right-click the minimap button.", T.accent)
    GameTooltip:Show()
  end)
  head.onOff:SetScript("OnLeave", function() GameTooltip:Hide() end)
  head.onOff:SetOn(true)

  -- Skill bar: what you've gained fills it in orange; what's left stays dark, with the route's recipes along its bottom
  -- edge in the colours they give points at. Each gain slides the fill forward and flashes it.
  bar = CreateFrame("Frame", nil, f)
  bar:SetSize(IW, 12)
  bar:SetPoint("TOPLEFT", P, -60)
  Fill(bar, "BACKGROUND", T.bg)
  Border(bar, T.line)
  bar.done = Tex(bar, "BORDER", T.accent)
  bar.done:SetPoint("TOPLEFT") bar.done:SetPoint("BOTTOMLEFT")
  bar.done:SetWidth(0.01)
  bar.glow = Tex(bar, "ARTWORK", { 1, 0.92, 0.65 })
  bar.glow:SetPoint("TOPLEFT", bar.done, "TOPLEFT") bar.glow:SetPoint("BOTTOMRIGHT", bar.done, "BOTTOMRIGHT")
  bar.glow:SetAlpha(0)
  bar.markF = CreateFrame("Frame", nil, bar)
  bar.markF:SetAllPoints()
  bar.markF:SetFrameLevel(bar:GetFrameLevel() + 10)
  bar.mark = Tex(bar.markF, "OVERLAY", { 1, 1, 1 })
  bar.mark:SetSize(2, 16)
  bar.left = Text(f, "GameFontHighlightSmall", 80, "LEFT", T.dim)
  bar.left:SetPoint("TOPLEFT", P, -76)
  bar.mid = Text(f, "GameFontHighlightSmall", 170, "CENTER", T.text)
  bar.mid:SetPoint("TOP", f, "TOP", 0, -76)
  bar.right = Text(f, "GameFontHighlightSmall", 80, "RIGHT", T.dim)
  bar.right:SetPoint("TOPRIGHT", -P, -76)
  UI.Bar = bar

  -- Next step.
  nowF = CreateFrame("Frame", nil, f)
  nowF:SetPoint("TOPLEFT", 0, -92)
  nowF:SetSize(W, 120)
  nowF.div = Divider(nowF)
  nowF.div:SetPoint("TOPLEFT", P, 0) nowF.div:SetPoint("TOPRIGHT", -P, 0)
  nowF.label = Text(nowF, "GameFontNormalSmall", 110, "LEFT", T.accent)
  nowF.label:SetPoint("TOPLEFT", P, -10)
  UI.Fit(nowF.label, "NEXT STEP")
  nowF.diff = Text(nowF, "GameFontHighlightSmall", 210, "RIGHT", T.dim)
  nowF.diff:SetPoint("TOPRIGHT", -P, -10)
  nowF.icon = Icon(nowF, 40)
  nowF.icon:SetPoint("TOPLEFT", P, -26)
  nowF.iconBtn = CreateFrame("Button", nil, nowF)
  nowF.iconBtn:SetAllPoints(nowF.icon)
  nowF.iconBtn:SetScript("OnEnter", function(self) if S.cur then TipRecipe(self, S.cur.spell) GameTooltip:Show() end end)
  nowF.iconBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  nowF.name = Text(nowF, "GameFontHighlightLarge", IW - 50, "LEFT", T.text)
  nowF.name:SetPoint("TOPLEFT", P + 50, -27)
  nowF.name:SetHeight(18)
  nowF.sub = Text(nowF, "GameFontHighlightSmall", IW - 50, "LEFT", T.dim)
  nowF.sub:SetPoint("TOPLEFT", P + 50, -50)
  -- hovering the cost line shows where the money goes
  nowF.costBtn = CreateFrame("Button", nil, nowF)
  nowF.costBtn:SetPoint("TOPLEFT", nowF.sub, "TOPLEFT")
  nowF.costBtn:SetSize(IW - 50, 14)
  nowF.costBtn:SetScript("OnEnter", function(self)
    if not (S.cur and S.cur.step) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(CW.RecipeName(S.cur.step.spell), 1, 1, 1)
    UI.Breakdown(S.cur.step)
    GameTooltip:Show()
  end)
  nowF.costBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  nowF.head = {}
  for _, h in ipairs({ { "name", "MATERIAL", "LEFT" }, { "have", "HAVE", "RIGHT" }, { "each", "EACH", "RIGHT" }, { "buy", "TO BUY", "RIGHT" } }) do
    local fs = Text(nowF, "GameFontHighlightSmall", COL[h[1]][2], h[3], T.faint)
    fs:SetPoint("TOPLEFT", P + COL[h[1]][1], -70)
    UI.Fit(fs, h[2])
    nowF.head[#nowF.head + 1] = fs
  end

  btn = ActionButton(f)
  -- above everything it can sit over: every bit of it takes a click
  btn:SetFrameLevel(nowF:GetFrameLevel() + 10)
  UI.nowF = nowF
  hint = Text(f, "GameFontHighlightSmall", IW - 70, "LEFT", T.dim)
  skipLink = Link(f, 64, "Skip step", "RIGHT")
  skipLink:SetScript("OnClick", function()
    if S.plan and S.plan.job then CW.StopJob() elseif S.cur then CW.Skip(S.cur.spell) end
  end)
  skipLink:SetScript("OnEnter", function(self)
    Color(self.text, T.accent)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    if S.plan and S.plan.job then
      GameTooltip:SetText("Stop making it", 1, 1, 1)
      Line("Back to leveling. What you made so far stays in your bags to list.", T.dim)
    else
      GameTooltip:SetText("Plan without this recipe", 1, 1, 1)
      Line("Settings can bring it back.", T.dim)
    end
    GameTooltip:Show()
  end)
  skipLink:SetScript("OnLeave", function(self) Color(self.text, self.text.color) GameTooltip:Hide() end)

  -- Route.
  routeF = CreateFrame("Frame", nil, f)
  routeF:SetWidth(W)
  routeF.div = Divider(routeF)
  routeF.div:SetPoint("TOPLEFT", P, 0) routeF.div:SetPoint("TOPRIGHT", -P, 0)
  routeF.label = Text(routeF, "GameFontNormalSmall", 80, "LEFT", T.accent)
  routeF.label:SetPoint("TOPLEFT", P, -10)
  UI.Fit(routeF.label, "ROUTE")
  routeF.total = Text(routeF, "GameFontHighlightSmall", IW - 84, "RIGHT", T.dim)
  routeF.total:SetPoint("TOPRIGHT", -P, -10)
  -- over the total: what the route's time is made of
  local hit = CreateFrame("Frame", nil, routeF)
  hit:SetAllPoints(routeF.total)
  hit:EnableMouse(true)
  hit:SetScript("OnEnter", function(self)
    local t = S.plan and not S.plan.job and CW.Time.PlanCached(S.plan)
    if not t then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("This route", 1, 1, 1)
    Line(UI.RouteTotal(S.plan) .. ", " .. S.plan.crafts .. " crafts.", T.text)
    CW.Time.PlanLines(t, Line, Double, T)
    GameTooltip:Show()
  end)
  hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
  routeF.totalHit = hit
  routeF.empty = Text(routeF, "GameFontHighlightSmall", IW, "LEFT", T.faint)
  routeF.empty:SetPoint("TOPLEFT", P, -30)
  routeF.track = Tex(routeF, "ARTWORK", T.panel2)
  routeF.track:SetWidth(2)
  routeF.thumb = Tex(routeF, "OVERLAY", T.dim)
  routeF.thumb:SetWidth(2)
  routeF:EnableMouseWheel(true)
  routeF:SetScript("OnMouseWheel", function(_, d)
    routeOffset = math.max(0, routeOffset - d)
    UI.Render()
  end)

  -- Footer: how fresh the prices are.
  foot = CreateFrame("Frame", nil, f)
  foot:SetPoint("BOTTOMLEFT") foot:SetPoint("BOTTOMRIGHT")
  foot:SetHeight(30)
  Fill(foot, "BACKGROUND", T.head)
  foot.dot = Tex(foot, "ARTWORK", T.good)
  foot.dot:SetSize(7, 7)
  foot.dot:SetPoint("LEFT", P, 0)
  foot.text = Text(foot, "GameFontHighlightSmall", IW - 98, "LEFT", T.dim)
  foot.text:SetPoint("LEFT", P + 13, 0)
  foot.refresh = SmallButton(foot, 76, 18, "Search now")
  foot.refresh:SetPoint("RIGHT", -P, 0)
  foot.refresh:SetScript("OnClick", function() CW.StartRefresh(true) end)
  foot.refresh:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Search the next steps' materials", 1, 1, 1)
    Line(S.ctx.ah and "One item at a time, then the plan updates." or "Open the auction house first.", T.dim)
    GameTooltip:Show()
  end)
  foot.refresh:SetScript("OnLeave", function() GameTooltip:Hide() end)

  BuildOpts()
  UI.Place()
end

---------------------------------------------------------------------------------------------------------------------
-- Render

local DIFF_TEXT = { optimal = "Orange", medium = "Yellow", easy = "Green", trivial = "Grey" }

-- Where the fill and the marker sit for skill v.
local function BarX(v) return IW * (math.min(math.max(v, bar.lo), bar.hi) - bar.lo) / math.max(1, bar.hi - bar.lo) end
local function PlaceFill(v)
  bar.shown = v
  local w = BarX(v)
  bar.done:SetWidth(math.max(0.01, w))
  bar.mark:ClearAllPoints()
  bar.mark:SetPoint("CENTER", bar, "LEFT", w, 0)
end

-- The line under the bar: points left and how far along, or what you just gained.
local function BarMid()
  local rank, target = bar.rank, bar.target
  if not rank then UI.Fit(bar.mid, "") return end
  if rank >= target then SetColor(bar.mid, T.good) UI.Fit(bar.mid, "Target reached") return end
  local left = target - rank
  if bar.gain and bar.gainUntil and GetTime() < bar.gainUntil then
    SetColor(bar.mid, T.good)
    UI.Fit(bar.mid, "+" .. bar.gain .. " skill  ·  " .. left .. " to go")
  else
    local pct = math.floor(100 * (rank - bar.lo) / math.max(1, target - bar.lo) + 0.5)
    SetColor(bar.mid, T.text)
    UI.Fit(bar.mid, left .. (left == 1 and " point" or " points") .. " to go  ·  " .. pct .. "%")
  end
end

local function BarTick(self)
  local now, busy = GetTime(), false
  if self.anim then
    local t = math.min(1, (now - self.anim.t0) / 0.45)
    local e = 1 - (1 - t) ^ 3
    PlaceFill(self.anim.from + (self.anim.to - self.anim.from) * e)
    if t >= 1 then self.anim = nil else busy = true end
  end
  if self.glowAt then
    local g = 1 - (now - self.glowAt) / 0.9
    if g <= 0 then self.glow:SetAlpha(0) self.glowAt = nil else self.glow:SetAlpha(0.8 * g) busy = true end
  end
  if self.gainUntil then
    if now >= self.gainUntil then self.gainUntil, self.gain = nil, nil BarMid() else busy = true end
  end
  if not busy then self:SetScript("OnUpdate", nil) end
end
UI.BarTick = BarTick

local function RenderBar()
  local rank, target, base = S.rank, S.target, S.base
  for _, s in ipairs(segs) do s:Hide() end
  if not (rank and target) then
    bar.done:SetWidth(0.01) bar.mark:Hide() bar.rank, bar.key, bar.anim = nil, nil, nil
    UI.Fit(bar.left, "") UI.Fit(bar.mid, "") UI.Fit(bar.right, "")
    return
  end
  local lo = math.min(base or rank, rank)
  local hi = math.max(target, rank)
  local key = (S.prof and S.prof.skill or "") .. ":" .. lo .. ":" .. hi
  local prev = bar.key == key and bar.rank or nil
  bar.lo, bar.hi, bar.key, bar.rank, bar.target = lo, hi, key, rank, target
  bar.mark:Show()
  if prev and rank > prev then
    -- a gain: slide the fill from where it shows now, flash it, and say what you got for a few seconds
    local now = GetTime()
    bar.anim = { from = bar.shown or prev, to = rank, t0 = now }
    bar.glowAt = now
    bar.gain = (bar.gainUntil and now < bar.gainUntil and bar.gain or 0) + (rank - prev)
    bar.gainUntil = now + 3
    bar:SetScript("OnUpdate", BarTick)
  elseif not (bar.anim and bar.anim.to == rank) then
    bar.anim = nil
    PlaceFill(rank)
  end
  -- the route ahead, from where you are now: a faint tint you can hover, and a solid strip along the bottom
  local steps = S.plan and S.plan.steps or {}
  for i, st in ipairs(steps) do
    local a, b = BarX(math.max(st.from, rank)), BarX(st.to)
    if b - a >= 1 then
      local s = Seg(i)
      s.st, s.plan = st, S.plan
      s:ClearAllPoints()
      s:SetPoint("TOPLEFT", bar, "TOPLEFT", a + 1, 0)
      s:SetSize(math.max(1, b - a - 1), 12)
      local d = CW.K.Known.DifficultyAt(st.spell, math.max(st.from, rank)) or "trivial"
      local c = T.diff[d]
      Paint(s.tex, c, 0.10)
      Paint(s.strip, c, 0.95)
      s:Show()
    end
  end
  UI.Fit(bar.left, tostring(lo))
  UI.Fit(bar.right, tostring(hi))
  BarMid()
end

local function MatText(m)
  if m.short <= 0 then return "ready", T.good end
  local stored = (m.bank or 0) + (m.mail or 0)
  if stored >= m.short then return (m.bank >= m.short and "in bank" or "in bank/mail"), T.blue end
  if m.kind == "craft" then return "you craft " .. m.short, T.accent end
  local cost, listed, kind = CW.BuyCost(m.id, m.short)
  if kind == "vendor" then return CW.Money(cost), T.blue end
  if listed == 0 then return "none listed", T.bad end
  if listed and listed < m.short then return listed .. " listed", T.bad end
  return cost and CW.Money(cost) or "no price", cost and T.text or T.bad
end

local FRESH = { live = T.good, recent = T.warn, old = T.bad, none = T.bad, vendor = T.blue, gone = T.bad }

local function RenderNow(c, y0)
  -- y0: top of the section (from the window's top). Returns where the big button goes.
  local st = c and c.step
  nowF:SetPoint("TOPLEFT", 0, y0)
  -- no step: the button moves up over where the step was, so the step's hover spots go too, or they'd take its clicks
  nowF.iconBtn:SetShown(st ~= nil)
  nowF.costBtn:SetShown(st ~= nil)
  if not st then
    nowF.icon:Hide() nowF.name:SetText("") nowF.sub:SetText("") nowF.diff:SetText("")
    for _, h in ipairs(nowF.head) do h:Hide() end
    for _, r in ipairs(matRows) do r:Hide() end
    return y0 - 28
  end
  nowF.icon:Show()
  for _, h in ipairs(nowF.head) do h:Show() end
  local d = c.difficulty or "trivial"
  nowF.icon:Set(CW.RecipeIcon(st.spell), T.diff[d])
  UI.FitShrink(nowF.name, CW.RecipeName(st.spell), { "GameFontHighlightLarge", "GameFontHighlightMedium", "GameFontHighlight" })
  local mo = CW.StepMoney(st)
  local cost = mo.unpriced and "cost unknown" or ((mo.net >= 0 and "costs " or "earns ") .. CW.Money(math.abs(mo.net)))
  local sc = (st.subCrafts or 0) > 0 and (" + " .. st.subCrafts .. " for materials") or ""
  if st.job then
    local j = CW.Job()
    UI.Fit(nowF.sub, "To sell  ·  " .. (j and (CW.JobMade(j) .. " of " .. j.n .. " made") or (c.need .. " crafts")) .. sc)
  else
    UI.Fit(nowF.sub, "Skill " .. st.from .. " to " .. st.to .. "  ·  " .. c.need .. " crafts" .. sc .. "  ·  " .. cost)
  end
  local pct = c.chance and math.floor(c.chance * 100 + 0.5) or 0
  SetColor(nowF.diff, T.diff[d])
  UI.Fit(nowF.diff, d == "optimal" and "Orange: a point every craft" or ((DIFF_TEXT[d] or "") .. ": " .. pct .. "% per craft"))
  -- rows: each material, and under one you craft, its raw materials
  local rows = {}
  for _, m in ipairs(c.mats) do
    rows[#rows + 1] = m
    if m.kind == "craft" then
      for _, sc in ipairs(c.subs) do
        if sc.forItem == m.id then
          for j = 1, #sc.recipe.reagents, 2 do
            local id, per = sc.recipe.reagents[j], sc.recipe.reagents[j + 1]
            local have = CW.Count(id)
            local _, bank, mail = CW.Held(id)
            rows[#rows + 1] = { id = id, total = per * sc.n, have = have, bank = bank, mail = mail, indent = true,
                                short = math.max(0, per * sc.n - have), kind = CW.Vendor(id) and "vendor" or "auction" }
          end
        end
      end
    end
  end
  local y = -84
  local shown = 0
  for _, m in ipairs(rows) do
    if shown >= 8 then break end
    shown = shown + 1
    local r = matRows[shown] or MakeMatRow(shown)
    r.m = m
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", P, y)
    local ind = m.indent and 10 or 0
    r.icon:ClearAllPoints()
    r.icon:SetPoint("LEFT", ind, 0)
    r.icon:Set(CW.ItemIcon(m.id))
    r.name:ClearAllPoints()
    r.name:SetPoint("LEFT", COL.name[1] + ind, 0)
    UI.Fit(r.name, CW.ItemName(m.id), COL.name[2] - ind)
    SetColor(r.count, m.have >= m.total and T.good or T.text)
    UI.Fit(r.count, m.have .. "/" .. m.total)
    local unit, kind = CW.UnitPrice(m.id)
    if m.short > 0 and kind ~= "vendor" then
      -- the average over what you'd buy, so EACH x the shortfall is TO BUY
      local cost, listed = CW.BuyCost(m.id, m.short)
      if cost and (listed or m.short) > 0 then unit = cost / (listed or m.short) end
    end
    if m.kind == "craft" then
      SetColor(r.each, T.accent)
      UI.Fit(r.each, "craft")
    else
      SetColor(r.each, FRESHC[kind] or T.dim)
      UI.Fit(r.each, unit and CW.Money(unit) or (kind == "gone" and "none" or "?"))
    end
    local text, col = MatText(m)
    SetColor(r.cost, col)
    UI.Fit(r.cost, text)
    local fk = m.kind == "craft" and m.short > 0 and "craft" or CW.Fresh(m.id)
    local fc = fk == "craft" and T.accent or FRESH[fk] or T.bad
    Paint(r.dot, fc, 1)
    r:Show()
    y = y - MAT_H
  end
  for i = shown + 1, #matRows do matRows[i]:Hide() end
  -- the button stays put: room for at least 4 rows, and within a step for the most it has shown
  local keep = S.rowsKeep
  if not (keep and keep.spell == st.spell) then keep = { spell = st.spell, n = 0 } S.rowsKeep = keep end
  keep.n = math.max(keep.n, shown, 4)
  y = y - (keep.n - shown) * MAT_H
  return y0 + y - 6
end

-- Whether the route's total leaves something out: the planner's own count (no price at all) or the money's (a count
-- on a plan: fewer listed than needed).
function UI.RouteUnpriced(plan)
  local mo = plan and (plan.money or CW.PlanMoney(plan))
  return plan ~= nil and ((plan.unpricedSteps or 0) > 0 or (mo and tonumber(mo.unpriced) or 0) > 0)
end

-- The route's total: what it costs in all after what its crafts bring back (or what it makes).
function UI.RouteTotal(plan)
  local mo = plan and (plan.money or CW.PlanMoney(plan))
  local cost = mo and mo.net or 0
  -- a material with no price, or fewer listed than the route needs: the total is short by it, and says so here so
  -- the mark is never the part cut from a line too wide
  local gap = UI.RouteUnpriced(plan) and " + unpriced" or ""
  if cost < 0 then return "You make " .. CW.Money(-cost) .. gap end
  return "Total to spend " .. CW.Money(cost) .. gap
end

local function RenderRoute(top)
  local plan = S.plan
  local steps = plan and plan.steps or {}
  local bottom = 30
  local h = FULL_H + top - bottom
  routeF:ClearAllPoints()
  routeF:SetPoint("TOPLEFT", 0, top)
  routeF:SetHeight(math.max(1, h))
  local fits = math.max(0, math.floor((h - 30) / ROW_H))
  routeOffset = math.max(0, math.min(routeOffset, #steps - fits))
  local tot = {}
  if plan and plan.job then
    tot[#tot + 1] = "Making to sell. Right-click it to stop"
  elseif plan and #steps > 0 then
    tot[#tot + 1] = UI.RouteTotal(plan)
    if plan.stuck then tot[#tot + 1] = "stops at " .. plan.reached end
    local time = CW.Time and CW.Time.PlanText(CW.Time.PlanCached(plan))
    if time then tot[#tot + 1] = time end
    tot[#tot + 1] = plan.crafts .. " crafts"
  end
  SetColor(routeF.total, plan and not plan.job and #steps > 0 and UI.RouteUnpriced(plan) and T.bad or (plan and plan.stuck and T.warn or T.dim))
  -- the total first, then whether it stops short, then the rest, as much as fits whole
  local text = table.concat(tot, "  ·  ")
  while #tot > 1 and Width(routeF.total, text) > routeF.total.boxW do
    table.remove(tot, #tot)
    text = table.concat(tot, "  ·  ")
  end
  UI.Fit(routeF.total, text)
  for i = 1, fits do
    local st = steps[i + routeOffset]
    local r = routeRows[i] or (st and MakeRouteRow(i))
    if r then
      if st then
        r.st, r.plan = st, plan
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", P, -28 - (i - 1) * ROW_H)
        local current = (i + routeOffset) == 1
        local learns = CW.StepLearns(st)[1] ~= nil
        r.mark:SetShown(current or learns)
        Paint(r.mark, current and T.accent or T.warn)
        Paint(r.bg, T.panel, current and 1 or 0)
        r.icon:Set(CW.RecipeIcon(st.spell), T.diff[CW.K.Known.DifficultyAt(st.spell, st.from) or "trivial"])
        SetColor(r.name, learns and T.warn or T.text)
        UI.Fit(r.name, CW.RecipeName(st.spell))
        UI.Fit(r.range, st.job and "to sell" or (st.from .. "-" .. st.to))
        UI.Fit(r.crafts, "x" .. math.ceil(st.crafts - 1e-9))
        local mo = CW.StepMoney(st)
        SetColor(r.cost, mo.unpriced and T.bad or (mo.net < 0 and T.good or T.text))
        UI.Fit(r.cost, st.job and "" or (mo.unpriced and "?" or ((mo.net < 0 and "+" or "") .. CW.Money(math.abs(mo.net)))))
        r:Show()
      else
        r:Hide()
      end
    end
  end
  for i = fits + 1, #routeRows do routeRows[i]:Hide() end
  if #steps > fits and fits > 0 then
    local trackH = fits * ROW_H
    routeF.track:ClearAllPoints()
    routeF.track:SetPoint("TOPRIGHT", -3, -28)
    routeF.track:SetHeight(trackH)
    routeF.track:Show()
    local th = math.max(10, trackH * fits / #steps)
    routeF.thumb:ClearAllPoints()
    routeF.thumb:SetPoint("TOPRIGHT", -3, -28 - (trackH - th) * routeOffset / math.max(1, #steps - fits))
    routeF.thumb:SetHeight(th)
    routeF.thumb:Show()
  else
    routeF.track:Hide()
    routeF.thumb:Hide()
  end
  routeF.empty:SetShown(#steps == 0)
  local done = "Nothing left to craft for this target."
  if plan and plan.done and S.rank and S.max and S.target and S.rank >= S.max and S.target > S.max then
    done = "At your skill cap (" .. S.max .. "). Train " .. (CW.RANKS[S.max] or "the next rank") .. " to go on."
  elseif plan and plan.done and S.rank then
    done = "Target reached: " .. S.rank .. "."
  end
  UI.Fit(routeF.empty, plan and plan.idle and "Nothing planned. Click the button above to level."
    or (plan and plan.done and done or "No route yet."))
end

local function RenderFoot(c)
  local rf = S.refresh
  local col, text
  if rf then
    col, text = T.warn, "Searching prices " .. rf.done .. " of " .. rf.total
  else
    local worst, oldest = "live", nil
    local rank = { live = 1, vendor = 1, gone = 1, recent = 2, old = 3, none = 3 }
    for _, m in ipairs(c and c.mats or {}) do
      local k, t = CW.Fresh(m.id)
      if k ~= "vendor" then
        if (rank[k] or 3) > rank[worst] then worst = k end
        if t and (not oldest or t < oldest) then oldest = t end
      end
    end
    if not c then col, text = T.faint, "Prices show with the next step"
    elseif worst == "live" then col, text = T.good, "Live prices" .. (oldest and (", searched " .. CW.Ago(oldest)) or "")
    elseif worst == "recent" then col, text = T.warn, "Prices from " .. CW.Ago(oldest)
    else col, text = T.bad, "Some prices are old. " .. (S.ctx.ah and "Search now." or "Open the AH to update.") end
  end
  Paint(foot.dot, col, 1)
  UI.Fit(foot.text, text)
  foot.refresh:SetLive(S.ctx.ah and not rf and true or false)
end

local function RenderNowFrame()
  local db = CW.DB()
  local p = S.prof
  -- header
  head.icon:Set(p and p.icon or CW.ICON.book)
  local name = p and p.skill or "Craftwright"
  local w = UI.Fit(head.prof.text, name)
  local tw = math.min(180, Width(head.prof.text, w))
  head.prof.arrow:ClearAllPoints()
  head.prof.arrow:SetPoint("LEFT", head.prof, "LEFT", tw + 8, 1)
  head.prof.arrow:SetShown(S.profs and #S.profs > 1 or false)
  UI.Fit(head.skill, p and ("Skill " .. (S.rank or p.rank or "?") .. " of " .. (S.max or p.max or "?")) or "")
  UI.Fit(head.target.text, S.target and ("Target " .. S.target) or "")
  head.target:SetShown(S.target ~= nil)
  head.fold:SetFolded(db.compact)

  CW.PlanMoney(S.plan)   -- the route's money, once, for its rows, the step on top, the total and their tooltips
  RenderBar()

  local a = CW.Action()
  local c = S.cur
  -- while buying, listing or travelling the step's table stays as it was, so nothing jumps
  if c then S.lastCur = c
  elseif S.lastCur and S.plan and S.plan.steps[1] and S.lastCur.spell == S.plan.steps[1].spell then c = S.lastCur end
  local compact = db.compact
  local btnTop
  if compact then
    nowF:Hide()
    btnTop = -96
  else
    nowF:Show()
    btnTop = RenderNow(c, -92)
  end
  btn:ClearAllPoints()
  btn:SetPoint("TOPLEFT", P, btnTop)
  btn:Set(a)
  CW.AutoTravel(a)

  -- hint under the button: what just happened, or what limits this press
  local htext, hcol
  if S.msg then
    htext = S.msg.text
    hcol = ({ good = T.good, bad = T.bad, warn = T.warn })[S.msg.tone] or T.dim
  elseif c and not S.crafting and not S.quote then
    local parts = {}
    if c.canMake < c.need then parts[#parts + 1] = "Materials for " .. c.canMake .. " of " .. c.need end
    if c.room < c.need then parts[#parts + 1] = "bags hold " .. c.room .. " of " .. c.need end
    local b = c.bank[1]
    if b then parts[#parts + 1] = b.n .. " " .. CW.ItemName(b.id) .. " in your " .. (b.where == "mail" and "mailbox" or "bank") end
    if #parts == 0 then parts[1] = "Everything ready for " .. c.need .. " crafts" end
    htext, hcol = table.concat(parts, "  ·  "), #parts > 0 and T.dim or T.dim
  else
    htext, hcol = "", T.dim
  end
  hint:ClearAllPoints()
  hint:SetPoint("TOPLEFT", P, btnTop - 54)
  SetColor(hint, hcol)
  UI.Fit(hint, htext)
  skipLink:ClearAllPoints()
  skipLink:SetPoint("TOPRIGHT", -P, btnTop - 54)
  skipLink:SetShown(c ~= nil and not S.crafting)
  UI.Fit(skipLink.text, (S.plan and S.plan.job) and "Stop" or "Skip step")

  if compact then
    routeF:Hide()
    foot:Hide()
    f:SetHeight(-(btnTop - 54) + 22)
  else
    routeF:Show()
    foot:Show()
    f:SetHeight(FULL_H)
    RenderRoute(btnTop - 76)
    RenderFoot(c)
  end
  if opts:IsShown() then UI.SyncOpts() end
end

local lastErr
function UI.Render()
  if UI.RenderPlanner then
    local okP, errP = pcall(UI.RenderPlanner)
    if not okP then CW.Log("planner render error: %s", tostring(errP)) if CW.Caught then CW.Caught(errP, "the planner") end end
  end
  if UI.RenderMoney then
    local okM, errM = pcall(UI.RenderMoney)
    if not okM then CW.Log("money render error: %s", tostring(errM)) if CW.Caught then CW.Caught(errM, "the money list") end end
  end
  if UI.RenderShop then
    local okS, errS = pcall(UI.RenderShop)
    if not okS then CW.Log("shop render error: %s", tostring(errS)) if CW.Caught then CW.Caught(errS, "the shopping list") end end
  end
  if not (f and f:IsShown()) then return end
  local ok, err = pcall(RenderNowFrame)
  if not ok and err ~= lastErr then
    lastErr = err
    CW.Log("render error: %s", tostring(err))
    if CW.Caught then CW.Caught(err, "the main window") end
    CW.Say("display error. Type /craft log and send me the text.")
  end
end

-- The big button pulses for a few seconds: something needs you.
function UI.Flash()
  if not btn then return end
  local t = 0
  btn.flasher = btn.flasher or CreateFrame("Frame", nil, btn)
  btn.flasher:SetScript("OnUpdate", function(self, elapsed)
    t = t + elapsed
    if t > 3 then btn.flash:SetAlpha(0) self:SetScript("OnUpdate", nil) return end
    btn.flash:SetAlpha(0.35 * math.abs(math.sin(t * 5)))
  end)
end

---------------------------------------------------------------------------------------------------------------------
-- The planner: any profession, any skill range, the cheapest route with your settings. A preview: it changes nothing
-- in the main window. Its figures come apart: what the materials cost, the recipes, what the crafts sell for, and
-- what that leaves.

local pf, pmenu
local planRows, planOffset = {}, 0
local PW, PH = 480, 580
local PIW = PW - 2 * P
local LIST_TOP, LIST_BOTTOM = -222, 34
-- columns of a planner row: x, width
local PCOL = { name = { 28, 112 }, range = { 144, 46 }, crafts = { 194, 36 }, time = { 234, 40 }, spend = { 278, 58 },
               back = { 340, 56 }, net = { 400, 54 } }

local function SettingsSummary(pv)
  local db = CW.DB()
  local parts = {}
  if db.resale == "ah" then
    parts[#parts + 1] = "crafts: AH" .. (db.listAll and ", all listed" or ((CW.DemandInfo() > 0) and ", a day's sales" or " lowest"))
      .. ((db.minListed or 0) > 0 and (" (" .. db.minListed .. "+ listed)") or "")
  elseif db.resale == "keep" then parts[#parts + 1] = "crafts: kept"
  else parts[#parts + 1] = "crafts: vendor" end
  parts[#parts + 1] = db.makeOwn and "makes own materials" or "buys materials"
  parts[#parts + 1] = (db.learn or (pv and not pv.have)) and "learns recipes" or "known recipes only"
  return table.concat(parts, "  ·  ")
end

local function SkillInfo(skill)
  for _, p in ipairs(CW.PlanSkills()) do if p.skill == skill then return p end end
end

local function ShowPlanMenu()
  if not pmenu then
    pmenu = CreateFrame("Frame", nil, pf)
    pmenu:SetFrameStrata("DIALOG")
    pmenu:EnableMouse(true)
    pmenu:SetClampedToScreen(true)
    Fill(pmenu, "BACKGROUND", T.head)
    Border(pmenu, T.line)
    pmenu.rows = {}
  end
  local list = CW.PlanSkills()
  pmenu:SetSize(240, #list * 22 + 8)
  pmenu:ClearAllPoints()
  pmenu:SetPoint("TOPLEFT", pf.pick, "BOTTOMLEFT", 0, -2)
  for i, p in ipairs(list) do
    local r = pmenu.rows[i]
    if not r then
      r = CreateFrame("Button", nil, pmenu)
      r:SetSize(232, 20)
      r.hi = Fill(r, "HIGHLIGHT", { 1, 1, 1 }, 0.07)
      r.icon = Icon(r, 16)
      r.icon:SetPoint("LEFT", 6, 0)
      r.name = Text(r, "GameFontHighlight", 130, "LEFT", T.text)
      r.name:SetPoint("LEFT", 28, 0)
      r.rank = Text(r, "GameFontHighlightSmall", 66, "RIGHT", T.dim)
      r.rank:SetPoint("RIGHT", -6, 0)
      r:SetScript("OnClick", function(self) pmenu:Hide() UI.ShowPlanner(self.skill) end)
      pmenu.rows[i] = r
    end
    r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 22)
    r.skill = p.skill
    r.icon:Set(p.icon)
    SetColor(r.name, p.skill == pf.skill and T.accent or T.text)
    UI.Fit(r.name, p.skill)
    UI.Fit(r.rank, p.rank and (p.rank .. " / " .. (p.max or "?")) or "not learned")
    r:Show()
  end
  for i = #list + 1, #pmenu.rows do pmenu.rows[i]:Hide() end
  pmenu:Show()
end

local function PlanBox(x)
  local eb = CreateFrame("EditBox", nil, pf)
  eb:SetSize(44, 18)
  eb:SetPoint("TOPLEFT", x, -79)
  eb:SetFontObject(Font("GameFontHighlightSmall"))
  eb:SetJustifyH("CENTER")
  eb:SetAutoFocus(false)
  eb:SetNumeric(true)
  eb:SetMaxLetters(3)
  Fill(eb, "BACKGROUND", T.bg)
  Border(eb, T.line)
  return eb
end

local function RunPlan()
  if not pf.skill then return end
  pf.from:ClearFocus() pf.to:ClearFocus()
  planOffset = 0
  CW.PlanAny(pf.skill, tonumber(pf.from:GetText()) or 1, tonumber(pf.to:GetText()) or 300)
end

local function MakePlanRow(i)
  local r = CreateFrame("Button", nil, pf.list)
  r:SetSize(PIW, ROW_H - 1)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.planned = true
  r.hi = Fill(r, "HIGHLIGHT", { 1, 1, 1 }, 0.05)
  r.mark = Tex(r, "ARTWORK", T.warn)
  r.mark:SetPoint("TOPLEFT") r.mark:SetPoint("BOTTOMLEFT") r.mark:SetWidth(3)
  r.icon = Icon(r, 16)
  r.icon:SetPoint("LEFT", 7, 0)
  local function col(key, justify, c)
    local t = Text(r, "GameFontHighlightSmall", PCOL[key][2], justify, c)
    t:SetPoint("LEFT", PCOL[key][1], 0)
    r[key] = t
  end
  col("name", "LEFT", T.text)
  col("range", "RIGHT", T.dim)
  col("crafts", "RIGHT", T.dim)
  col("time", "RIGHT", T.dim)
  col("spend", "RIGHT", T.text)
  col("back", "RIGHT", T.good)
  col("net", "RIGHT", T.text)
  r:SetScript("OnEnter", StepTip)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r:SetScript("OnClick", function(self, button)
    if button == "RightButton" and self.st then GameTooltip:Hide() CW.PreviewSkip(self.st.spell)
    elseif self.st then GameTooltip:Hide() UI.ShowRecipePage(self.st.spell, pf) end
  end)
  planRows[i] = r
  return r
end

local function BuildPlanner()
  pf = CreateFrame("Frame", "CraftwrightPlanner", UIParent)
  FollowOpts(pf)
  pf:SetSize(PW, PH)
  pf:SetFrameStrata("HIGH")
  pf:SetToplevel(true)
  pf:SetClampedToScreen(true)
  pf:SetMovable(true)
  pf:EnableMouse(true)
  pf:Hide()
  Fill(pf, "BACKGROUND", T.bg)
  Border(pf, T.line)
  if UISpecialFrames then table.insert(UISpecialFrames, "CraftwrightPlanner") end

  local head = CreateFrame("Frame", nil, pf)
  head:SetPoint("TOPLEFT") head:SetPoint("TOPRIGHT")
  head:SetHeight(36)
  Fill(head, "BACKGROUND", T.head)
  Kit.Accent(head)
  head:EnableMouse(true)
  head:RegisterForDrag("LeftButton")
  head:SetScript("OnDragStart", function() pf:StartMoving() end)
  head:SetScript("OnDragStop", function() pf:StopMovingOrSizing() ReOpts() end)
  local title = Text(head, "GameFontHighlight", 300, "LEFT", T.text)
  title:SetPoint("LEFT", 12, 0)
  UI.Fit(title, "Plan a profession")
  local close = GlyphButton(head, "close")
  close:SetPoint("RIGHT", -8, 0)
  close.tip = "Close"
  close:SetScript("OnClick", function() pf:Hide() end)

  -- which profession
  local pick = CreateFrame("Button", nil, pf)
  pick:SetSize(220, 24)
  pick:SetPoint("TOPLEFT", P, -46)
  pick.bg = Fill(pick, "BACKGROUND", T.panel2)
  pick.hi = Fill(pick, "HIGHLIGHT", { 1, 1, 1 }, 0.06)
  pick.icon = Icon(pick, 18)
  pick.icon:SetPoint("LEFT", 3, 0)
  pick.text = Text(pick, "GameFontHighlight", 166, "LEFT", T.text)
  pick.text:SetPoint("LEFT", 26, 0)
  pick.arrow = CreateFrame("Frame", nil, pick)
  pick.arrow:SetSize(12, 8)
  pick.arrow:SetPoint("RIGHT", -8, 0)
  for _, side in ipairs({ -1, 1 }) do
    local l = Tex(pick.arrow, "ARTWORK", T.dim)
    l:SetSize(6, 2)
    l:SetPoint("CENTER", side * 2, 0)
    if l.SetRotation then l:SetRotation(math.rad(45 * side)) end
  end
  pick:SetScript("OnClick", function() if pmenu and pmenu:IsShown() then pmenu:Hide() else ShowPlanMenu() end end)
  pf.pick = pick
  pf.have = Text(pf, "GameFontHighlightSmall", 120, "RIGHT", T.dim)
  pf.have:SetPoint("TOPRIGHT", -P, -52)

  -- the skill range
  local fl = Text(pf, "GameFontHighlightSmall", 36, "LEFT", T.text)
  fl:SetPoint("TOPLEFT", P, -82)
  UI.Fit(fl, "Skill")
  pf.from = PlanBox(52)
  local tl = Text(pf, "GameFontHighlightSmall", 22, "CENTER", T.dim)
  tl:SetPoint("TOPLEFT", 98, -82)
  UI.Fit(tl, "to")
  pf.to = PlanBox(122)
  for _, eb in ipairs({ pf.from, pf.to }) do
    eb:SetScript("OnEnterPressed", RunPlan)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnTabPressed", function(self) (self == pf.from and pf.to or pf.from):SetFocus() end)
  end
  local go = SmallButton(pf, 80, 20, "Plan")
  go:SetPoint("TOPRIGHT", -P, -78)
  go:SetScript("OnClick", RunPlan)

  -- the settings it plans with (the main window's)
  pf.settings = CreateFrame("Button", nil, pf)
  pf.settings:SetSize(PIW, 14)
  pf.settings:SetPoint("TOPLEFT", P, -106)
  pf.settings.text = Text(pf.settings, "GameFontHighlightSmall", PIW, "LEFT", T.faint)
  pf.settings.text:SetPoint("LEFT")
  pf.settings:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Planned with your settings", 1, 1, 1)
    Line("Where crafts go (Vendor, AH, Keep), crafting your own materials, learning recipes, and the recipes you "
      .. "skipped for this profession. Click to change them; the plan follows.", T.dim)
    Line("Materials you hold count at what a vendor pays for them. You start knowing what you know now (nothing, "
      .. "for a profession you don't have). Trainer fees and rank training aren't counted.", T.dim)
    GameTooltip:Show()
  end)
  pf.settings:SetScript("OnLeave", function() GameTooltip:Hide() end)
  pf.settings:SetScript("OnClick", function() GameTooltip:Hide() if UI.ShowOpts then UI.ShowOpts() end end)

  -- the figures, apart: materials, recipes, sales, and what that leaves
  pf.figs = {}
  local FW = math.floor(PIW / 4)
  for k = 1, 4 do
    local x = P + (k - 1) * FW
    local cap = Text(pf, "GameFontNormalSmall", FW - 6, "LEFT", T.faint)
    cap:SetPoint("TOPLEFT", x, -128)
    local val = Text(pf, "GameFontHighlightLarge", FW - 6, "LEFT", T.text)
    val:SetPoint("TOPLEFT", x, -142)
    local sub = Text(pf, "GameFontHighlightSmall", FW - 6, "LEFT", T.dim)
    sub:SetPoint("TOPLEFT", x, -164)
    pf.figs[k] = { cap = cap, val = val, sub = sub }
  end
  pf.detail = Text(pf, "GameFontHighlightSmall", PIW - 124, "LEFT", T.dim)
  pf.detail:SetPoint("TOPLEFT", P, -186)
  pf.unskip = Link(pf, 120, "", "RIGHT")
  pf.unskip:SetPoint("TOPRIGHT", -P, -186)
  pf.unskip:SetScript("OnClick", function() CW.PreviewUnskip() end)

  -- column heads, then the steps
  local heads = { { "RECIPE", "name", "LEFT" }, { "SKILL", "range", "RIGHT" }, { "CRAFTS", "crafts", "RIGHT" },
                  { "TIME", "time", "RIGHT" }, { "COST", "spend", "RIGHT" }, { "SALES", "back", "RIGHT" }, { "NET", "net", "RIGHT" } }
  for _, h in ipairs(heads) do
    local c = PCOL[h[2]]
    local x, w = c[1], c[2]
    if h[2] == "crafts" then x, w = c[1] - 8, c[2] + 8 end
    local t = Text(pf, "GameFontNormalSmall", w, h[3], T.faint)
    t:SetPoint("TOPLEFT", P + x, -208)
    UI.Fit(t, h[1])
  end
  pf.list = CreateFrame("Frame", nil, pf)
  pf.list:SetPoint("TOPLEFT", 0, LIST_TOP)
  pf.list:SetSize(PW, PH + LIST_TOP - LIST_BOTTOM)
  pf.list:EnableMouseWheel(true)
  pf.list:SetScript("OnMouseWheel", function(_, delta)
    planOffset = math.max(0, planOffset - delta * 3)
    UI.RenderPlanner()
  end)

  -- prices
  local foot = CreateFrame("Frame", nil, pf)
  foot:SetPoint("BOTTOMLEFT") foot:SetPoint("BOTTOMRIGHT")
  foot:SetHeight(30)
  Fill(foot, "BACKGROUND", T.head)
  pf.prices = Text(foot, "GameFontHighlightSmall", 300, "LEFT", T.dim)
  pf.prices:SetPoint("LEFT", P, 0)
  pf.search = SmallButton(foot, 100, 20, "Search prices")
  pf.search:SetPoint("RIGHT", -8, 0)
  pf.search:SetScript("OnClick", function() CW.SearchPreview() end)
  pf.search:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Search this route's prices", 1, 1, 1)
    Line(S.ctx.ah and "Looks up its materials and recipes on the auction house, then plans again."
      or "Open the auction house first.", T.dim)
    GameTooltip:Show()
  end)
  pf.search:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function SetFig(k, cap, val, sub, c)
  local g = pf.figs[k]
  UI.Fit(g.cap, cap or "")
  SetColor(g.val, c or T.text)
  UI.Fit(g.val, val or "")
  UI.Fit(g.sub, sub or "")
end

function UI.RenderPlanner()
  if not (pf and pf:IsShown()) then return end
  local skill = pf.skill
  local info = SkillInfo(skill) or {}
  pf.pick.icon:Set(info.icon or CW.ICON.book)
  UI.Fit(pf.pick.text, skill or "Pick a profession")
  UI.Fit(pf.have, info.rank and ("You: " .. info.rank .. " / " .. (info.max or "?")) or "Not learned")
  local pv = CW.preview
  if pv and pv.skill ~= skill then pv = nil end
  UI.Fit(pf.settings.text, SettingsSummary(pv or { have = info.rank ~= nil }))
  local skipped = 0
  for _, _ in pairs(skill and CW.DB().skip[skill] or {}) do skipped = skipped + 1 end
  UI.Fit(pf.unskip.text, skipped > 0 and ("Bring back " .. skipped .. " skipped") or "")
  pf.unskip:SetShown(skipped > 0)
  pf.detail.boxW = skipped > 0 and (PIW - 124) or PIW
  pf.detail:SetWidth(pf.detail.boxW)

  local steps, plan = {}, nil
  local function noFigs() for k = 1, 4 do SetFig(k) end end
  if not pv then
    noFigs()
    SetColor(pf.detail, T.dim) UI.Fit(pf.detail, "Set the skill range and press Plan")
  elseif pv.running then
    noFigs()
    SetFig(1, "WORKING IT OUT", "Skill " .. (pv.s or pv.from), "of " .. pv.to)
    SetColor(pf.detail, T.dim) UI.Fit(pf.detail, "")
  elseif pv.err or not pv.plan then
    noFigs()
    SetColor(pf.detail, T.bad) UI.Fit(pf.detail, "Couldn't work out a plan. /craft log shows why.")
  else
    plan = pv.plan
    steps = plan.steps
    CW.PlanMoney(plan)
    if #steps == 0 then
      noFigs()
      SetColor(pf.detail, T.warn) UI.Fit(pf.detail, "No recipe gives skill at " .. pv.from .. " with these settings")
    else
      local db = CW.DB()
      local learns = 0
      for _, st in ipairs(steps) do learns = learns + #CW.StepLearns(st) end
      local mo = plan.money
      SetFig(1, "MATERIALS", CW.Money(mo.buy), mo.unpriced > 0 and "some unpriced" or "to buy, after yours")
      SetFig(2, "RECIPES", CW.Money(mo.learn), learns .. " to learn")
      local salesSub = ({ ah = db.listAll and "all listed" or ((CW.DemandInfo() > 0) and "a day's sales" or "AH lowest, less 5%"),
                          keep = "you keep them" })[db.resale] or "vendor price"
      SetFig(3, "SALES", CW.Money(mo.back), salesSub, T.good)
      local net = mo.net
      SetFig(4, net < 0 and "YOU MAKE" or "YOU SPEND", CW.Money(math.abs(net)), "after sales",
        net < 0 and T.good or T.text)
      local parts = { pv.from .. " to " .. plan.reached, plan.crafts .. " crafts" }
      local time = CW.Time.PlanText(CW.Time.PlanCached(plan))
      if time then parts[#parts + 1] = time .. " of your time" end
      if plan.stuck then parts[#parts + 1] = "stops at " .. plan.reached .. ": nothing gives skill past it" end
      SetColor(pf.detail, plan.stuck and T.warn or T.dim)
      UI.Fit(pf.detail, table.concat(parts, "  ·  "))
    end
  end

  local fits = math.floor((PH + LIST_TOP - LIST_BOTTOM) / ROW_H)
  planOffset = math.max(0, math.min(planOffset, #steps - fits))
  for i = 1, fits do
    local st = steps[i + planOffset]
    local r = planRows[i] or (st and MakePlanRow(i))
    if r then
      if st then
        r.st, r.plan = st, plan
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", P, -(i - 1) * ROW_H)
        local learn = CW.StepLearns(st)[1] ~= nil
        r.mark:SetShown(learn)
        r.icon:Set(CW.RecipeIcon(st.spell), T.diff[CW.K.Known.DifficultyAt(st.spell, st.from) or "trivial"])
        SetColor(r.name, learn and T.warn or T.text)
        UI.Fit(r.name, CW.RecipeName(st.spell))
        UI.Fit(r.range, st.from .. "-" .. st.to)
        UI.Fit(r.crafts, "x" .. math.ceil(st.crafts - 1e-9))
        local sec, measured = CW.Time.StepCraft(st)
        SetColor(r.time, measured and T.text or T.dim)
        UI.Fit(r.time, sec and CW.Time.Short(sec) or "?")
        local b = st.bd
        SetColor(r.spend, b.unpriced and T.bad or T.text)
        UI.Fit(r.spend, CW.Money(b.buy + b.learn))
        UI.Fit(r.back, b.back > 0 and CW.Money(b.back) or "-")
        -- to whole coppers before the sign: a step that breaks even is "0c", not "-0c"
        local net = b.net < 0 and -math.floor(-b.net + 0.5) or math.floor(b.net + 0.5)
        SetColor(r.net, net < 0 and T.good or T.text)
        UI.Fit(r.net, (net < 0 and "+" or (net > 0 and "-" or "")) .. CW.Money(math.abs(net)))
        r:Show()
      else
        r:Hide()
      end
    end
  end
  for i = fits + 1, #planRows do planRows[i]:Hide() end

  -- how fresh its prices are
  local rf = S.refresh
  if rf and rf.preview then
    SetColor(pf.prices, T.warn)
    UI.Fit(pf.prices, "Searching prices " .. rf.done .. " of " .. rf.total)
  elseif #steps > 0 then
    local n = { live = 0, recent = 0, old = 0, gone = 0 }
    for _, id in ipairs(CW.PreviewItems()) do
      local k = CW.Fresh(id)
      if n[k] then n[k] = n[k] + 1 elseif k == "none" then n.old = n.old + 1 end
    end
    local parts = {}
    if n.live > 0 then parts[#parts + 1] = n.live .. " searched" end
    if n.recent > 0 then parts[#parts + 1] = n.recent .. " seen lately" end
    if n.old > 0 then parts[#parts + 1] = n.old .. (n.old == 1 and " average" or " averages") end
    SetColor(pf.prices, n.old > 0 and T.warn or T.good)
    UI.Fit(pf.prices, #parts > 0 and ("Prices: " .. table.concat(parts, ", ")) or "Prices: all from vendors")
  else
    UI.Fit(pf.prices, "")
  end
  pf.search:SetLive(S.ctx.ah and not S.refresh and #steps > 0 and true or false)
end

-- Opens the planner on a profession (default: the one you're on), next to the main window, and plans it.
function UI.ShowPlanner(skill)
  if not pf then BuildPlanner() end
  local list = CW.PlanSkills()
  skill = skill or pf.skill or (S.prof and S.prof.skill) or (list[1] and list[1].skill)
  if not skill then return end
  local changed = skill ~= pf.skill
  pf.skill = skill
  pf:SetScale(CW.DB().scale or 1)
  if not pf:IsShown() then
    pf:ClearAllPoints()
    if f and f:IsShown() and f:GetRight() and UIParent:GetRight() then
      if f:GetRight() * f:GetEffectiveScale() + PW * pf:GetEffectiveScale() + 8 < UIParent:GetRight() * UIParent:GetEffectiveScale() then
        pf:SetPoint("TOPLEFT", f, "TOPRIGHT", 6, 0)
      else
        pf:SetPoint("TOPRIGHT", f, "TOPLEFT", -6, 0)
      end
    else
      pf:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end
  end
  if changed or not pf.from:GetText() or pf.from:GetText() == "" then
    local info = SkillInfo(skill) or {}
    pf.from:SetText(tostring(info.rank or 1))
    pf.to:SetText("300")
  end
  pf:Show()
  pf:Raise()
  if changed or not (CW.preview and CW.preview.skill == skill) then RunPlan() else UI.RenderPlanner() end
end

function UI.PlannerShown() return pf and pf:IsShown() or false end

---------------------------------------------------------------------------------------------------------------------
-- Crafts that make money: what you, your characters or the guild can make for more than its materials cost.

local mf
local moneyRows, moneyOffset = {}, 0
local M_TOP, M_BOTTOM = -122, 34
local PROF_W = 118   -- the profession picker
local WHO_W = 118    -- the crafter picker
local LEARN_W = 72   -- recipes to learn: their own list
local ONHAND_W = 64  -- what you hold, turned into money
local PRICES_W = 200 -- whose scan the prices are from, right of the counts
local MPW = 672
local MPIW = MPW - 2 * P
-- columns of a row: x, width. No wider than this: the auction house's own window sits in the middle of the screen.
local MCOL = { name = { 28, 128 }, who = { 160, 72 }, spend = { 236, 50 }, each = { 290, 78 }, sells = { 372, 36 },
               turn = { 412, 34 }, time = { 450, 38 }, gph = { 492, 46 }, dayCost = { 542, 50 }, day = { 596, 52 } }
-- MADE BY hidden (every row yours, made by the character you're on): CRAFT takes its room
local MNAME_WIDE = MCOL.spend[1] - 4 - MCOL.name[1]
-- the columns you can sort by: the row's field, and which way first (cost and the time least first, the rest most
-- first). Margin has no column of its own (it's in PROFIT's brackets): a right-click on PROFIT sorts by it.
local MSORT = { spend = { "net", false }, each = { "shown", true }, margin = { "margin", true }, sells = { "perDay", true },
                turn = { "turn", true }, time = { "craftT", false }, gph = { "gph", true }, dayCost = { "dayCost", false },
                day = { "day", true } }
local MSHORT = { spend = "COST", each = "PROFIT", margin = "MARGIN", sells = "SELLS", turn = "TURN", time = "TIME",
                 gph = "G/HR", dayCost = "SPEND", day = "A DAY" }
-- sorts saved by an older version, for columns now gone
UI.MSORT_WAS = { have = "day", up = "turn", wait = "time" }

-- SELLS on thin evidence (Marketwright.SalesEvidence): "!" at the cell's left edge, the number in the rest of it.
UI.SELLS_MARK_W = 6
function UI.SellsMark(r, on)
  local w = on and (MCOL.sells[2] - UI.SELLS_MARK_W) or MCOL.sells[2]
  if r.sells.boxW ~= w then
    r.sells.boxW = w
    r.sells:SetWidth(w)
    r.sells:ClearAllPoints()
    r.sells:SetPoint("LEFT", MCOL.sells[1] + MCOL.sells[2] - w, 0)
  end
  if on then UI.Fit(r.sellsMark, "!") r.sellsMark:Show() else r.sellsMark:Hide() end
end

-- Whether a SELLS figure gets the "!": a cause about this item. Few scans is the whole market's (every item has it
-- until about a day's been scanned), so it's said once on the list's line and in the tooltip, not marked on each row.
-- The owner, 5 Dec 2026, choosing that over marking every row: "Yes, go with A".
function UI.MarkWorthy(ev)
  for _, c in ipairs(ev and ev.causes or {}) do if c.key ~= "few" then return true end end
  return false
end

-- The row's tooltip: why its SELLS figure needs care, one reason a line.
function UI.EvidenceLines(row)
  local ev = row.evidence
  if not ev then return end
  local tone = UI.MarkWorthy(ev) and T.warn or T.dim
  Line("Sales estimate, use with care:", tone)
  for _, c in ipairs(ev.causes) do Line("  " .. c.text:sub(1, 1):upper() .. c.text:sub(2) .. ".", tone) end
end

-- PROFIT's cell: "12.5g (40%)". Whole gold from 100g up, so a big one still fits.
function UI.ProfitText(c, margin)
  local text
  c = c and (c < 0 and -math.floor(-c + 0.5) or math.floor(c + 0.5))   -- whole coppers first, as CW.Money: -0.4 is 0c
  if math.abs(c or 0) >= 1000000 then text = (c < 0 and "-" or "") .. math.floor(math.abs(c) / 10000 + 0.5) .. "g"
  else text = (c or 0) < 0 and ("-" .. UI.ShortMoney(-c)) or UI.ShortMoney(c) end
  if margin then text = text .. " (" .. math.floor(margin * 100 + 0.5) .. "%)" end
  return text
end

-- A number to so many decimals, without a trailing ".0" (Lua 5.3 and later write 2.0 for a whole float).
function UI.Dec(x, places)
  local m = 10 ^ (places or 1)
  local v = math.floor(x * m + 0.5) / m
  if v == math.floor(v) then return tostring(math.floor(v)) end
  return tostring(v)
end

-- TURN's cell: how many times over what's listed sells in a day: "12", "1.4", "0.35".
function UI.TurnText(x)
  if not x then return "?" end
  if x >= 10 then return tostring(math.floor(x + 0.5)) end
  if x >= 1 then return UI.Dec(x, 1) end
  if x < 0.01 then return "<.01" end
  return UI.Dec(x, 2)
end

-- WAIT's cell: days until it sells: "18h", "2.5d", "12d", "99d+".
function UI.WaitText(days)
  if not days then return "?" end
  if days < 1 then return math.max(1, math.floor(days * 24 + 0.5)) .. "h" end
  if days < 10 then return UI.Dec(days, 1) .. "d" end
  if days < 99.5 then return math.floor(days + 0.5) .. "d" end   -- 99.5 would round to "100d", past the cap
  return "99d+"
end

-- "18 hours", "2.5 days", "2 weeks".
function UI.WaitWords(days)
  if days < 1 then local h = math.max(1, math.floor(days * 24 + 0.5)) return h .. (h == 1 and " hour" or " hours") end
  if days < 14 then local d = UI.Dec(days, 1) return d .. (d == "1" and " day" or " days") end
  return math.floor(days / 7 + 0.5) .. " weeks"
end

-- How many to make, asked when a money row is clicked: Craftwright's suggestion filled in (a day's sales, less what
-- you have and have up, buying for no more than P.BATCH beyond your materials), any number typed over it. Enter or
-- Make starts it; Escape closes it.
UI.COUNT_STEP = 5
function UI.CountCost(row, n)
  local crafts = math.ceil(n / math.max(1, row.makes or 1))
  local ok, b = pcall(CW.Profit.Batch, row, crafts, {})
  if not (ok and b) then return "" end
  if b.spend <= 0 then return "All from your materials." end
  return "Materials to buy: " .. CW.Money(b.spend)
end

function UI.AskCount(row, anchor, forWho)
  local K = UI.countBox
  if not K then
    K = CreateFrame("Frame", "CraftwrightMakeCount", UIParent)
    K:SetSize(220, 96)
    K:SetFrameStrata("DIALOG")
    K:SetToplevel(true)
    K:SetClampedToScreen(true)
    K:EnableMouse(true)
    Fill(K, "BACKGROUND", T.bg)
    Border(K, T.line)
    if UISpecialFrames then table.insert(UISpecialFrames, "CraftwrightMakeCount") end
    K.title = Text(K, "GameFontHighlightSmall", 204, "LEFT", T.text)
    K.title:SetPoint("TOPLEFT", 8, -8)
    K.minus = SmallButton(K, 22, 20, "-")
    K.minus:SetPoint("TOPLEFT", 8, -26)
    local eb = CreateFrame("EditBox", nil, K)
    eb:SetSize(44, 20)
    eb:SetPoint("LEFT", K.minus, "RIGHT", 4, 0)
    eb:SetFontObject(Font("GameFontHighlightSmall"))
    eb:SetJustifyH("CENTER")
    eb:SetAutoFocus(false)
    eb:SetNumeric(true)
    eb:SetMaxLetters(3)
    Fill(eb, "BACKGROUND", T.bg)
    Border(eb, T.line)
    K.eb = eb
    K.plus = SmallButton(K, 22, 20, "+")
    K.plus:SetPoint("LEFT", eb, "RIGHT", 4, 0)
    K.go = SmallButton(K, 64, 20, "Make")
    K.go:SetPoint("TOPRIGHT", -8, -26)
    K.go:SetOn(true)
    K.hint = Text(K, "GameFontHighlightSmall", 204, "LEFT", T.faint)
    K.hint:SetPoint("TOPLEFT", 8, -54)
    K.cost = Text(K, "GameFontHighlightSmall", 204, "LEFT", T.dim)
    K.cost:SetPoint("TOPLEFT", 8, -72)
    local function n() return tonumber(eb:GetText() or "") or 0 end
    local function set(v)
      v = math.max(1, math.min(999, math.floor(v)))
      eb:SetText(tostring(v))
      UI.Fit(K.cost, UI.CountCost(K.row, K.forWho and v * math.max(1, K.row.makes or 1) or v))
    end
    K.Set = set
    local function go()
      local v = n()
      if v <= 0 or not K.row then return end
      K:Hide()
      if K.forWho then UI.OrderFor(K.row, v) else CW.StartJob(K.row, v) end
    end
    K.Go = go
    eb:SetScript("OnEnterPressed", go)
    eb:SetScript("OnEscapePressed", function() eb:ClearFocus() K:Hide() end)
    eb:SetScript("OnTextChanged", function(_, user)
      if user and K.row and n() > 0 then UI.Fit(K.cost, UI.CountCost(K.row, K.forWho and n() * math.max(1, K.row.makes or 1) or n())) end
    end)
    K.minus:SetScript("OnClick", function() set(n() - UI.COUNT_STEP) end)
    K.plus:SetScript("OnClick", function() set(n() + UI.COUNT_STEP) end)
    K.go:SetScript("OnClick", go)
    UI.countBox = K
  end
  if mf and not K.hooked then mf:HookScript("OnHide", function() K:Hide() end) K.hooked = true end
  K.row = row
  K.forWho = forWho and row.who and row.who[1] and row.who[1].name or nil
  local suggest
  if K.forWho then
    -- crafts, not items: a day's share of its sales for them to make
    suggest = CW.Profit.DayCrafts(row)
    UI.Fit(K.title, "How many crafts for " .. K.forWho:gsub("%-.*$", "") .. "?")
    local spike = CW.Profit.Spike(row)
    if spike and spike.test and spike.test < suggest then
      -- far over its usual: a test batch, not a day's
      suggest = spike.test
      SetColor(K.hint, T.warn)
      UI.Fit(K.hint, CW.Profit.SpikeHint(spike, suggest))
    else
      SetColor(K.hint, T.faint)
      UI.Fit(K.hint, "A day's sales: " .. suggest .. (suggest == 1 and " craft" or " crafts"))
    end
    K.go:SetLabel("Add")
  elseif row.onN then
    -- On hand: what the plan makes from what you hold
    -- onN counts crafts; the box, its cost line and the job count items
    local makes = math.max(1, row.makes or 1)
    local crafts = row.onN .. (row.onN == 1 and " craft" or " crafts")
    suggest = row.onN * makes
    UI.Fit(K.title, "How many to make?")
    SetColor(K.hint, T.faint)
    UI.Fit(K.hint, "From what you hold: " .. (makes > 1 and (suggest .. " (" .. crafts .. ")") or crafts))
    K.go:SetLabel("Make")
  else
    suggest = CW.Profit.MakeCount(row)
    UI.Fit(K.title, "How many to make?")
    local spike = CW.Profit.Spike(row)
    SetColor(K.hint, spike and suggest > 0 and T.warn or T.faint)
    UI.Fit(K.hint, suggest > 0 and (spike and CW.Profit.SpikeHint(spike, suggest)
      or ("Suggested: " .. suggest)) or "You have a day's worth already.")
    K.go:SetLabel("Make")
  end
  K:ClearAllPoints()
  if anchor then K:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 24, -2) else K:SetPoint("CENTER") end
  K:Show()
  K.Set(suggest > 0 and suggest or math.max(1, row.makes or 1))
  K.eb:SetFocus()
  K.eb:HighlightText()
end

-- Added to a guildmate's list (Profit.lua, P.Order), said in chat: what's bought, and where it shows.
function UI.OrderFor(row, crafts)
  local o = CW.Profit.Order(row, crafts)
  if not o then return end
  local who = row.who[1].name:gsub("%-.*$", "")
  CW.Msg("For " .. who .. ": " .. o.crafts .. " " .. CW.ItemName(row.item) .. (o.crafts == 1 and " craft" or " crafts")
    .. ". Buy " .. CW.Profit.BuysText(o.buys) .. ". It's on your auction house list; /craft for shows it.", "good")
end

-- A money row's tooltip: your time for a day's share of its sales, gold an hour of it, and how long it waits to sell.
function UI.TimeLines(row)
  local Tm, t = CW.Time, row.handsParts
  if not (Tm and row.slice) then return end
  if row.hands then
    Double("Your time for a day's " .. t.crafts .. (t.crafts == 1 and " craft" or " crafts"),
      (row.handsAbout and "est. " or "") .. Tm.Text(row.hands), T.text, T.text)
    local parts = { "crafting " .. Tm.Text(t.craft) .. (t.craftMeasured and "" or " (the game's cast time)") }
    if t.buy then parts[#parts + 1] = t.buys .. (t.buys == 1 and " purchase " or " purchases ") .. Tm.Text(t.buy) end
    if t.list then parts[#parts + 1] = "listing " .. Tm.Text(t.list) end
    if t.trip then parts[#parts + 1] = "the trip to the auction house " .. Tm.Text(t.trip) end
    Line("  " .. table.concat(parts, ", ") .. ".", T.dim)
    if row.handsLeft then
      Line("  Not timed yet, so not counted: " .. table.concat(row.handsLeft, ", ") .. ". Craftwright times them as you do them.", T.dim)
    end
    if row.gph then Double("Gold an hour of your time", CW.Money(row.gph), T.text, T.good) end
  elseif t then
    Line("Your time for it isn't known yet: the game doesn't say this recipe's cast time. Craft a few and it's timed.", T.dim)
  end
  if row.wait then
    Line("What you'd list and have up (" .. row.waitUnits .. ") sells in est. " .. UI.WaitWords(row.wait)
      .. " at your share. Waiting isn't counted as your time.", row.wait > 3 and T.warn or T.dim)
  end
end

-- A money row's tooltip: how its market is moving, from the looks Craftwright has kept (CW.Move).
function UI.MoveLines(row)
  local m = row.move
  if row.turn then
    Line("Turn " .. UI.TurnText(row.turn) .. ": a day's sales over the " .. math.floor((m and m.avg or row.listed or 0) + 0.5)
      .. " listed on average" .. (m and m.looks > 1 and (" in your last " .. m.looks .. " looks") or "") .. ".", T.dim)
  end
  if not m then return end
  if m.flag == "drain" then
    Line("Being bought out: " .. m.goneFrom .. " listed " .. CW.Time.Text(m.goneSpan) .. " ago, " .. m.listed .. " now.", T.good)
  elseif m.flag == "pile" then
    Line("Piling up: " .. m.rise .. " more listed than " .. CW.Time.Text(m.riseSpan) .. " ago, over "
      .. math.floor((row.days or 0) + 0.5) .. " days of sales waiting.", T.bad)
  elseif m.gone and m.gone > 0 then
    Line(m.gone .. " fewer listed than " .. CW.Time.Text(m.goneSpan) .. " ago.", T.dim)
  elseif m.rise and m.rise > 0 then
    Line(m.rise .. " more listed than " .. CW.Time.Text(m.riseSpan) .. " ago.", T.dim)
  end
  if m.price then
    Line("The lowest is " .. m.price .. ": " .. CW.Money(m.priceWas) .. " " .. CW.Time.Text(m.priceSpan) .. " ago, "
      .. CW.Money(m.low) .. " now.", m.price == "up" and T.good or T.warn)
  end
end

-- A count for a narrow cell: 9,999 as it is, then 15.4k, 154k, 1.5m.
function UI.ShortCount(n)
  if not n then return "?" end
  n = math.floor(n + 0.5)
  if n < 10000 then return tostring(n) end
  if n < 100000 then return (math.floor(n / 100 + 0.5) / 10) .. "k" end
  if n < 999500 then return math.floor(n / 1000 + 0.5) .. "k" end   -- 999,500 would round to "1000k": it's 1m
  return (math.floor(n / 100000 + 0.5) / 10) .. "m"
end

-- Rows in order: by one column; or, with a second one, by the first in quarters and each quarter by the second
-- (A DAY, then COST: the best quarter of earners, cheapest first). Returns the rows and each one's quarter.
function UI.MoneyOrder(rows, key, desc, thenKey, thenDesc)
  local function By(k, d)
    local field = MSORT[k] and MSORT[k][1] or "day"
    return function(a, b)
      local x, y = a[field], b[field]
      if x == nil and y == nil then return (a.day or 0) > (b.day or 0) end
      if x == nil then return false end
      if y == nil then return true end
      if x ~= y then if d then return x > y end return x < y end
      return (a.day or 0) > (b.day or 0)
    end
  end
  local out = {}
  for i, r in ipairs(rows) do out[i] = r end
  table.sort(out, By(key, desc))
  local tier = {}
  if not thenKey or thenKey == key then
    for i = 1, #out do tier[i] = 1 end
    return out, tier
  end
  local field = MSORT[key] and MSORT[key][1] or "day"
  local known = 0
  for _, r in ipairs(out) do if r[field] ~= nil then known = known + 1 end end
  local size = math.max(3, math.ceil(known / 4))
  local groups = {}
  for i, r in ipairs(out) do
    local g = r[field] == nil and 99 or math.ceil(i / size)
    groups[g] = groups[g] or {}
    table.insert(groups[g], r)
  end
  local keys = {}
  for g in pairs(groups) do keys[#keys + 1] = g end
  table.sort(keys)
  local sorted, tiers = {}, {}
  local second = By(thenKey, thenDesc)
  for n, g in ipairs(keys) do
    table.sort(groups[g], second)
    for _, r in ipairs(groups[g]) do sorted[#sorted + 1] = r tiers[#tiers + 1] = n end
  end
  return sorted, tiers
end
local SCOPES = { { "me", "You", 52 }, { "mine", "Your characters", 104 }, { "guild", "Guild", 56 } }
local MONEY_FRESH = 10   -- seconds a list stays before it's worked out again

-- How many to make of a row: a day's sales (one, for a cooldown), less what you have and have up.
local function MakeCount(row) return CW.Profit.MakeCount(row) end

local function CanMake(row)
  for _, c in ipairs(row.who) do if c.me then return true end end
  return false
end

local function MatFrom(m)
  if m.from == "vendor" then return "vendor" elseif m.from == "make" then return "you make it"
  elseif m.from == "old" then return "an old price" end
  return "auction house"
end

-- Money for a narrow cell: whole gold to a tenth, whole silver, or copper ("12.5g", "13s", "90c").
function UI.ShortMoney(c)
  c = math.floor((c or 0) + 0.5)
  if c >= 9950 then   -- 99s 50c would round to "100s": a hundred silver is 1g
    local g = math.floor(c / 1000 + 0.5) / 10
    return (g == math.floor(g) and tostring(math.floor(g)) or tostring(g)) .. "g"
  end
  if c >= 100 then return math.floor(c / 100 + 0.5) .. "s" end
  return c .. "c"
end

local function MoneyTip(self)
  local row = self.row
  if not row then return end
  if row.rest then
    TipItem(self, row.item)
    GameTooltip:AddLine(" ")
    Double("Left after the crafts", UI.ShortCount(row.n))
    Double("Sells for, after the house's 5%", CW.Money(row.each) .. " each")
    Double("All of them", CW.Money(row.worth), T.text, T.good)
    Line("Right-click for its page.", T.accent)
    GameTooltip:Show()
    return
  end
  TipItem(self, row.item)
  GameTooltip:AddLine(" ")
  Double("Sells at the lowest listing", CW.Money(row.low))
  Double("After the house's 5%", CW.Money(row.sell), T.text, T.text)
  for _, m in ipairs(row.mats) do
    Double("  " .. m.n .. " " .. CW.ItemName(m.id) .. " (" .. MatFrom(m) .. ")", "-" .. CW.Money((m.each or 0) * m.n / row.makes))
  end
  if (row.depositLoss or 0) > 0 then
    Double("  Deposits lost (" .. (math.floor(row.relists * 10 + 0.5) / 10) .. " relists each at your pace)", "-" .. CW.Money(row.depositLoss))
  end
  Double("Profit each, buying the materials", CW.Money(row.profit), T.text, row.profit > 0 and T.good or T.bad)
  if row.margin then Double("Margin: profit over the materials' cost", math.floor(row.margin * 100 + 0.5) .. "%", T.text, T.good) end
  local spike = CW.Profit.Spike(row)
  if spike then
    if spike.bought then
      local b = spike.bought
      Line("Bought out " .. CW.Ago(b.t) .. ": " .. b.gone .. " at " .. CW.Money(b.from) .. ", now " .. CW.Money(row.low) .. ". It may fall back.", T.warn)
    else
      Line(CW.Profit.SpikeText(spike) .. " (" .. spike.days .. " days of prices): it may fall back.", T.warn)
    end
    local a = math.floor(spike.atUsual + 0.5)
    Line("  At " .. CW.Money(spike.usual) .. ", each " .. (a >= 0 and ("makes " .. CW.Money(a)) or ("loses " .. CW.Money(-a))) .. "."
      .. (spike.test and (" Try " .. spike.test .. (spike.test == 1 and " craft" or " crafts") .. " first: est. "
        .. CW.Profit.TEST_HOURS .. " hours of sales.") or ""), T.warn)
  end
  -- whether it holds if the price falls back to its usual (the spike lines above say it when it's far over)
  local hold = CW.Profit.Hold(row)
  if hold then
    local M, a = CW.Money, math.floor(hold.hold + 0.5)
    if hold.over and not spike then
      if hold.holds then
        Line("Holds if the price falls back: at its usual " .. M(hold.usual) .. ", each still makes " .. M(a) .. ".", T.good)
      else
        Line("Only while the price stays up: at its usual " .. M(hold.usual) .. ", each " .. (a >= 0 and ("makes " .. M(a)) or ("loses " .. M(-a))) .. ".", T.warn)
      end
    elseif not hold.over and hold.holds then
      Line("Under its usual " .. M(hold.usual) .. " now: the profit doesn't lean on a high price.", T.good)
    end
    if hold.over and hold.holds and hold.upside >= 1 then
      Line("  " .. M(math.floor(hold.upside + 0.5)) .. " of each is the price being over its usual.", T.dim)
    end
    for _, c in ipairs(hold.cheap) do
      Line(CW.ItemName(c.id) .. " is " .. math.floor(c.under * 100 + 0.5) .. "% under its usual " .. M(c.usual) .. ": buying now locks that in.", T.good)
    end
  end
  if row.net and row.cost and row.net < row.cost - 0.5 then
    Double("Cost each, after what you hold", CW.Money(row.net) .. " (of " .. CW.Money(row.cost) .. ")", T.text, T.good)
  end
  if row.day then
    Double("Your day's sales: spend", CW.Money(row.dayCost or 0) .. " to make " .. CW.Money(row.day), T.text, T.good)
  end
  UI.TimeLines(row)
  if row.blocked then
    Line(CW.Profit.BlockedText(row.blocked) .. ".", T.bad)
    if row.blocked.noSource then Line("Nobody you know of sells it either: a drop or a quest.", T.dim) end
    if row.day then Line("If you had it: est. " .. CW.Money(row.day) .. " a day.", T.dim) end
  end
  if row.learn and not row.blocked then
    local src, how = row.learn.src or {}, nil
    if src.kind == "trainer" then how = "at a trainer" .. (src.estimate and " (est.)" or "")
    elseif src.kind == "item" then
      how = CW.ItemName(src.item) .. (src.held and ", in your bags" or (src.from == "auction" and ", on the auction house" or ", from a vendor"))
    else how = "on its own" end
    Line("Learn it first: " .. how .. ", " .. (row.learn.cost > 0 and CW.Money(row.learn.cost) or "free") .. "."
      .. (row.payback and (" Your day's sales pay that back in " .. (row.payback < 1 and "under a day"
        or (math.floor(row.payback * 10 + 0.5) / 10 .. " days")) .. ".") or ""), T.warn)
    Line("Click to go and learn it.", T.accent)
  end
  if (row.have or 0) > 0 and row.profitHeld then
    Double("From yours, over selling them back", CW.Money(row.profitHeld), T.text, row.profitHeld > 0 and T.good or T.bad)
  end
  if row.deposit and (row.depositLoss or 0) <= 0 then
    Line("Deposit " .. CW.Money(row.deposit) .. " each, back when it sells: at your pace these sell in a day, none lost.", T.dim)
  elseif not row.deposit then
    Line("Deposit not known yet: it's read at the auction house.", T.dim)
  end
  GameTooltip:AddLine(" ")
  if (row.have or 0) > 0 then
    local where = {}
    if row.fromAlts then where[#where + 1] = "your other characters" end
    if row.fromGuild then where[#where + 1] = "the guild bank" end
    Line("You have the materials for " .. row.have .. (row.have == 1 and " craft" or " crafts")
      .. (#where > 0 and (", some on " .. table.concat(where, " and ") .. ": take them first") or "") .. ".", T.good)
  end
  if (row.makeN or 0) > 0 and row.batch then
    local b = row.batch
    Line("Making " .. row.makeN .. (row.haveUnknown and " costs est. " or " costs you ") .. CW.Money(b.spend) .. ":", T.text)
    local shown = 0
    for id, n in pairs(b.makes) do
      if shown < 6 then Line("  make " .. n .. " " .. CW.ItemName(id) .. " from your materials", T.dim) shown = shown + 1 end
    end
    for id, n in pairs(b.buys) do
      if shown < 6 then
        local each = CW.Profit.BuyPrice(id) or 0
        Double("  buy " .. n .. " " .. CW.ItemName(id), CW.Money(each * n))
        shown = shown + 1
      end
    end
    if b.spend == 0 then Line("  all from what you have", T.good) end
  end
  GameTooltip:AddLine(" ")
  if row.perDay then
    local function num(x) return x >= 10 and tostring(math.floor(x + 0.5)) or tostring(math.floor(x * 10 + 0.5) / 10) end
    Line("Est: " .. num(row.perDay) .. " sell a day" .. (row.hours and (", from " .. math.floor(row.hours + 0.5) .. " hours of scans") or "") .. ".", T.text)
    UI.EvidenceLines(row)
    local why = row.shareSet and ("Your share, set to " .. (row.share >= 1 and "all" or (row.share >= 0.5 and "half" or "a quarter")))
      or (row.shareMine and ("You sold " .. row.shareMine .. " of est. " .. math.floor(row.shareMarket + 0.5)
          .. " while you were selling it: your share " .. math.floor(row.share * 100 + 0.5) .. "%"))
      or ((row.near and (row.near .. (row.near == 1 and " other sells" or " others sell") .. " near the lowest")
          or "Who else sells isn't known (Forever's scans don't say): a quarter") .. ": your share")
    Line(why .. ", est. " .. num(row.slice or 0) .. " a day, brings " .. CW.Money(row.day) .. ".", T.text)
  else
    Line("How many sell a day isn't known yet: that takes two scans a few hours apart.", T.warn)
  end
  if row.days then
    Line(row.listed .. " up now: " .. (row.days < 1 and "less than a day"
      or ("est. " .. math.floor(row.days + 0.5) .. (math.floor(row.days + 0.5) == 1 and " day" or " days")))
      .. " of sales.", row.days > 3 and T.warn or T.dim)
  end
  UI.MoveLines(row)
  if row.cooldown then Line("On a cooldown: one craft a day each.", T.warn) end
  local names = {}
  for _, c in ipairs(row.who) do names[#names + 1] = c.name .. (c.mine and "" or " (guild)") end
  Line("Made by " .. table.concat(names, ", "), T.dim)
  Line("Right-click: its prices, and what to sell or buy at.", T.faint)
  if CanMake(row) then
    local n, up = MakeCount(row)
    if n > 0 then
      local held = (row.have or 0) * (row.makes or 1)
      Line("Click to pick how many to make: " .. n .. " suggested" .. (n <= held and ", from your materials" or "") .. ".", T.accent)
    elseif (row.have or 0) == 0 and row.profit <= 0 then
      Line("Buying the materials for it doesn't pay at these prices.", T.faint)
      Line("Click to make some anyway.", T.faint)
    else
      Line("You have a day's worth" .. (up > 0 and " up" or "") .. " already.", T.accent)
      Line("Click to make more anyway.", T.faint)
    end
  elseif not row.who[1].mine then
    Line("Click to buy the materials for " .. row.who[1].name:gsub("%-.*$", "") .. ": they go on your auction house list.", T.accent)
  else
    Line("Log on " .. row.who[1].name .. " to make it.", T.faint)
  end
  GameTooltip:Show()
end

local function MakeMoneyRow(i)
  local r = CreateFrame("Button", nil, mf.list)
  r:SetSize(MPIW, ROW_H - 1)
  r.hi = Fill(r, "HIGHLIGHT", { 1, 1, 1 }, 0.05)
  r.band = Fill(r, "BACKGROUND", { 1, 1, 1 }, 0.045)   -- every other quarter, sorting by two columns
  r.icon = Icon(r, 16)
  r.icon:SetPoint("LEFT", 7, 0)
  local function col(key, justify, c)
    local t = Text(r, "GameFontHighlightSmall", MCOL[key][2], justify, c)
    t:SetPoint("LEFT", MCOL[key][1], 0)
    r[key] = t
  end
  col("name", "LEFT", T.text)
  col("who", "LEFT", T.dim)
  col("spend", "RIGHT", T.text)
  col("each", "RIGHT", T.good)
  col("sells", "RIGHT", T.text)
  -- SELLS on thin evidence: a mark at the cell's left edge, the number moved over to make room
  r.sellsMark = Text(r, "GameFontHighlightSmall", UI.SELLS_MARK_W, "LEFT", T.warn)
  r.sellsMark:SetPoint("LEFT", MCOL.sells[1], 0)
  r.sellsMark:Hide()
  col("turn", "RIGHT", T.dim)
  col("time", "RIGHT", T.dim)
  col("gph", "RIGHT", T.text)
  col("dayCost", "RIGHT", T.text)
  col("day", "RIGHT", T.good)
  -- the market's moving: a mark at the row's left edge (green: being bought out fast; red: piling up)
  r.flag = Tex(r, "ARTWORK", T.good)
  r.flag:SetPoint("TOPLEFT", 1, -2) r.flag:SetPoint("BOTTOMLEFT", 1, 2) r.flag:SetWidth(3)
  r.flag:Hide()
  r:SetScript("OnEnter", MoneyTip)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
  r:SetScript("OnClick", function(self, button)
    local row = self.row
    if row and row.rest then
      -- a material left over: its own page, no craft cost on it
      local mw = rawget(_G, "Marketwright")
      local C = button == "RightButton" and mw and mw.Charts
      if C then GameTooltip:Hide() C.Show(row.item, { anchor = mf }) end
      return
    end
    if row and button == "RightButton" then GameTooltip:Hide() UI.ShowChart(row) return end
    if not row then return end
    if row.blocked then
      local text = CW.Profit.BlockedText(row.blocked)
      CW.Msg(text, "warn")
      if UIErrorsFrame then UIErrorsFrame:AddMessage(text, 1, 0.8, 0.25) end
      return
    end
    if row.learn then GameTooltip:Hide() CW.LearnForMoney(row) return end
    if not CanMake(row) then
      -- not one of this character's recipes: say whose, rather than doing nothing
      local who = row.who and row.who[1]
      -- a guildmate's: buy its materials for them (Profit.lua, P.Order)
      if who and not who.mine then GameTooltip:Hide() UI.AskCount(row, self, true) return end
      local text = (who and who.name or "Someone else") .. " makes that: pick You for yours"
      CW.Msg(text, "warn")
      if UIErrorsFrame then UIErrorsFrame:AddMessage(text, 1, 0.8, 0.25) end
      return
    end
    GameTooltip:Hide()
    UI.AskCount(row, self)
  end)
  moneyRows[i] = r
  return r
end

local function BuildMoney()
  mf = CreateFrame("Frame", "CraftwrightMoney", UIParent)
  FollowOpts(mf)
  mf:SetSize(MPW, PH)
  mf:SetFrameStrata("HIGH")
  mf:SetToplevel(true)
  mf:SetClampedToScreen(true)
  mf:SetMovable(true)
  mf:EnableMouse(true)
  mf:Hide()
  Fill(mf, "BACKGROUND", T.bg)
  Border(mf, T.line)
  if UISpecialFrames then table.insert(UISpecialFrames, "CraftwrightMoney") end

  local head = CreateFrame("Frame", nil, mf)
  head:SetPoint("TOPLEFT") head:SetPoint("TOPRIGHT")
  head:SetHeight(36)
  Fill(head, "BACKGROUND", T.head)
  Kit.Accent(head)
  head:EnableMouse(true)
  head:RegisterForDrag("LeftButton")
  head:SetScript("OnDragStart", function() mf:StartMoving() end)
  head:SetScript("OnDragStop", function() mf:StopMovingOrSizing() ReOpts() end)
  local title = Text(head, "GameFontHighlight", 300, "LEFT", T.text)
  title:SetPoint("LEFT", 12, 0)
  UI.Fit(title, "Crafts that make money")
  local close = GlyphButton(head, "close")
  close:SetPoint("RIGHT", -8, 0)
  close.tip = "Close"
  close:SetScript("OnClick", function() mf:Hide() end)
  mf.head, mf.close = head, close

  -- whose recipes
  mf.scopes = {}
  local x = P
  for i, sc in ipairs(SCOPES) do
    local b = SmallButton(mf, sc[3], 20, sc[2])
    b:SetPoint("TOPLEFT", x, -46)
    x = x + sc[3] + 4
    b.scope = sc[1]
    b:SetScript("OnClick", function()
      CW.DB().moneyScope = sc[1]
      moneyOffset = 0
      mf.rows, mf.at = nil, nil
      UI.RenderMoney()
    end)
    mf.scopes[i] = b
  end
  -- one profession, or all of them
  mf.prof = SmallButton(mf, PROF_W, 20, "All professions")
  mf.prof:SetPoint("TOPLEFT", x + 8, -46)
  mf.prof:SetScript("OnClick", function() UI.ProfMenu() end)
  x = x + 8 + PROF_W
  -- everyone in scope, or one crafter (a guildmate, to advise them)
  mf.whoBtn = SmallButton(mf, WHO_W, 20, "Everyone")
  mf.whoBtn:SetPoint("TOPLEFT", x + 4, -46)
  mf.whoBtn:SetScript("OnClick", function() UI.WhoMenu() end)
  mf.whoBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Whose crafts", 1, 1, 1)
    Line("Everyone in scope, or one crafter. A guildmate's are priced buying every material, since what they hold isn't known here.", T.dim)
    GameTooltip:Show()
  end)
  mf.whoBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- recipes not known yet, kept apart: their own list, with what learning each costs
  mf.learnBtn = SmallButton(mf, LEARN_W, 20, "To learn")
  mf.learnAt = { x + 4, x + 4 + WHO_W + 8 }   -- in the crafter picker's place when that's hidden (You), else after it
  mf.learnBtn:SetPoint("TOPLEFT", mf.learnAt[2], -46)
  mf.learnBtn:SetScript("OnClick", function()
    local db = CW.DB()
    db.moneyLearn = not db.moneyLearn or nil
    if db.moneyLearn then db.moneyOnHand = nil end
    moneyOffset = 0
    mf.rows = nil
    UI.RenderMoney()
  end)
  mf.learnBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Recipes to learn", 1, 1, 1)
    Line("Crafts that would make money from recipes the crafters picked can learn now (their skill is up to it) and none of them knows: what learning one costs (LEARN), and how many days of sales pay it back.", T.dim)
    Line("A guildmate's are the recipes their copy hasn't sent.", T.dim)
    Line("Kept apart from what you can make today.", T.dim)
    Line("Click a row to go and learn it (a guildmate's: who to tell).", T.accent)
    GameTooltip:Show()
  end)
  mf.learnBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- what you hold, turned into money: the crafts to make from it, and the rest sold as it is
  mf.onBtn = SmallButton(mf, ONHAND_W, 20, "On hand")
  mf.onBtn:SetPoint("LEFT", mf.learnBtn, "RIGHT", 4, 0)
  mf.onBtn:SetScript("OnClick", function()
    local db = CW.DB()
    db.moneyOnHand = not db.moneyOnHand or nil
    if db.moneyOnHand then db.moneyLearn = nil end
    moneyOffset = 0
    mf.rows, mf.plan = nil, nil
    UI.RenderMoney()
  end)
  mf.onBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Turn what you hold into money", 1, 1, 1)
    Line("The crafts to make from what you hold (You: bags, bank and mailbox; Your characters: theirs too; Guild: the guild bank as well), buying nothing but vendor materials, and what's left of their materials to sell as it is.", T.dim)
    Line("Only crafts that bring more than their materials would, each up to " .. CW.Profit.ONHAND_DAYS .. " days of your share of its sales.", T.dim)
    Line("Click a craft to make it.", T.accent)
    GameTooltip:Show()
  end)
  mf.onBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- every Craftsman's Writ and the cheapest way to fill it, in a window of its own (Writs.lua)
  mf.writsBtn = SmallButton(mf.head, 44, 20, "Writs")
  mf.writsBtn:SetPoint("RIGHT", mf.close, "LEFT", -8, 0)
  mf.writsBtn:SetScript("OnClick", function() if CW.Writs then CW.Writs.Show() end end)
  mf.writsBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Craftsman's Writs", 1, 1, 1)
    Line("Every writ and the cheapest way to fill it: buy the item or craft it. Also /craft writs.", T.dim)
    GameTooltip:Show()
  end)
  mf.writsBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  mf.prices = Text(mf, "GameFontHighlightSmall", PRICES_W, "RIGHT", T.dim)
  mf.prices:SetPoint("TOPRIGHT", -P, -76)
  mf.detail = Text(mf, "GameFontHighlightSmall", MPIW - PRICES_W - 8, "LEFT", T.dim)
  mf.detail:SetPoint("TOPLEFT", P, -76)
  mf.how = Text(mf, "GameFontHighlightSmall", MPIW, "LEFT", T.faint)
  mf.how:SetPoint("TOPLEFT", P, -92)

  local heads = { { "CRAFT", "name", "LEFT" }, { "MADE BY", "who", "LEFT" }, { "COST", "spend", "RIGHT" },
                  { "PROFIT", "each", "RIGHT" }, { "SELLS", "sells", "RIGHT" }, { "TURN", "turn", "RIGHT" },
                  { "TIME", "time", "RIGHT" }, { "G/HR", "gph", "RIGHT" }, { "SPEND", "dayCost", "RIGHT" }, { "A DAY", "day", "RIGHT" } }
  local tips = {
    spend = { "Cost each", "What one costs you in materials, after what you hold in your bags, bank and mailbox (those count as paid for). Green: some are yours." },
    each = { "Profit each (margin)", "What one brings in at the lowest listing, less the house's 5%, less its materials. In brackets, that over what its materials cost: 100% and every gold you put in comes back as two. Orange: from materials you have, over selling them back. Yellow: only while its price stays over its usual." },
    sells = { "Sells a day", "How many sold a day in the scans: yours and your guildmates'." },
    turn = { "Turn", "A day's sales over what's listed on average lately. 2: what's up sells through twice a day. Under 0.33: more than 3 days' sales are waiting (orange)." },
    time = { "Time to craft", "How long crafting your share of a day's sales takes you: the game's cast time, then your own once Craftwright has timed you. Buying, listing and the trip are in G/HR." },
    gph = { "Gold an hour", "A DAY over your hands-on time for it: crafting, buying, listing and the trip to the auction house. Grey: partly an estimate until Craftwright has timed you." },
    dayCost = { "Spend for a day's sales", "What making your share of a day's sales costs in materials: the gold behind A DAY. Materials you have count as paid for." },
    day = { "Your day's sales", "Profit each times your share of a day's sales: 1 in (others selling near the lowest + 1). Profit, after SPEND comes back." },
  }
  mf.heads = {}
  for _, h in ipairs(heads) do
    local c = MCOL[h[2]]
    local b = CreateFrame("Button", nil, mf)
    b:SetSize(c[2], 14)
    b:SetPoint("TOPLEFT", P + c[1], -108)
    local t = Text(b, "GameFontNormalSmall", c[2], h[3], T.faint)
    t:SetAllPoints()
    UI.Fit(t, h[1])
    b.t, b.key, b.label = t, h[2], h[1]
    mf.heads[#mf.heads + 1] = b
    local tip = tips[h[2]]
    local sort = MSORT[h[2]]
    b:SetScript("OnEnter", function(self)
      local on = CW.DB().moneyOnHand and UI.ONHAND_HEADS[h[2]]
      if on then
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(on[1], 1, 1, 1)
        Line(on[2], T.dim)
        GameTooltip:Show()
        return
      end
      if not (tip or sort) then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(tip and tip[1] or h[1], 1, 1, 1)
      if tip then Line(tip[2], T.dim) end
      if sort then
        Line("Click to sort by it; again to turn it around.", T.accent)
        if h[2] == "each" then Line("Right-click to sort by the margin.", T.accent) end
        Line("Shift-click to sort by it inside the first sort's quarters (A DAY, then COST: the top earners, cheapest first).", T.accent)
      end
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if sort then
      if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
      b:SetScript("OnClick", function(_, button)
        if CW.DB().moneyOnHand then return end   -- On hand: in the order to make them
        -- PROFIT, right-clicked: the margin in its brackets
        local key, ksort = h[2], sort
        if button == "RightButton" then
          if key ~= "each" then return end
          key, ksort = "margin", MSORT.margin
        end
        local db = CW.DB()
        local first = db.moneySort or "day"
        if IsShiftKeyDown and IsShiftKeyDown() and key ~= first then
          if db.moneyThen == key then db.moneyThenDesc = not db.moneyThenDesc
          else db.moneyThen, db.moneyThenDesc = key, ksort[2] end
        elseif first == key then
          if db.moneyDesc == nil then db.moneyDesc = MSORT[first][2] end
          db.moneyDesc = not db.moneyDesc
        else
          db.moneySort, db.moneyDesc, db.moneyThen = key, ksort[2], nil
        end
        moneyOffset = 0
        UI.RenderMoney()
      end)
    end
  end
  mf.list = CreateFrame("Frame", nil, mf)
  mf.list:SetPoint("TOPLEFT", 0, M_TOP)
  mf.list:SetSize(MPW, PH + M_TOP - M_BOTTOM)
  mf.list:EnableMouseWheel(true)
  mf.list:SetScript("OnMouseWheel", function(_, delta)
    moneyOffset = math.max(0, moneyOffset - delta * 3)
    UI.RenderMoney()
  end)
  mf.empty = Text(mf.list, "GameFontHighlightSmall", MPIW, "LEFT", T.dim)
  mf.empty:SetPoint("TOPLEFT", P, -6)
  -- the list added up: what a day of all of it costs, and what it makes
  local tot = CreateFrame("Button", nil, mf)
  tot:SetSize(MPIW, ROW_H - 1)
  tot:SetPoint("BOTTOMLEFT", P, M_BOTTOM + 2)
  Fill(tot, "BACKGROUND", T.head)
  tot.line = Fill(tot, "ARTWORK", T.line)
  tot.line:ClearAllPoints()
  tot.line:SetPoint("TOPLEFT") tot.line:SetPoint("TOPRIGHT")
  tot.line:SetHeight(1)
  local function tcol(key, w, x, justify, c)
    local t = Text(tot, "GameFontNormalSmall", w, justify, c)
    t:SetPoint("LEFT", x, 0)
    tot[key] = t
  end
  tcol("name", MCOL.each[1] - 32, 28, "LEFT", T.text)
  tcol("margin", MCOL.each[2], MCOL.each[1], "RIGHT", T.good)
  tcol("gph", MCOL.gph[2], MCOL.gph[1], "RIGHT", T.text)
  tcol("dayCost", MCOL.dayCost[2], MCOL.dayCost[1], "RIGHT", T.text)
  tcol("day", MCOL.day[2], MCOL.day[1], "RIGHT", T.good)
  tot:SetScript("OnEnter", function(self)
    local t = self.sum
    if not t then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    if t.onHand then
      GameTooltip:SetText("What you hold, turned into money", 1, 1, 1)
      Double("Selling the materials as they are", CW.Money(t.before))
      Double("Crafting these first, then selling the rest", CW.Money(t.after), T.text, T.good)
      Double("Crafting adds", CW.Money(t.adds), T.text, T.good)
      if t.hands > 0 then
        Double("Your time for it", (t.about and "est. " or "") .. CW.Time.Text(t.hands), T.text, T.text)
        Double("Gold an hour of that", CW.Money(t.adds / (t.hands / 3600)), T.text, T.good)
        if t.about then Line("Est: cast times and map distance, until Craftwright has timed you.", T.dim) end
      end
      Line("At the lowest listings, less the 5% cut. The trip to the auction house isn't counted.", T.dim)
      GameTooltip:Show()
      return
    end
    GameTooltip:SetText("A day of everything listed", 1, 1, 1)
    Double("Materials to buy (SPEND)", CW.Money(t.cost))
    Double("Profit, after that comes back (A DAY)", CW.Money(t.day), T.text, T.good)
    Double("Sales come to", CW.Money(t.cost + t.day))
    if t.learn and t.learn > 0 then Double("Learning them first, once", CW.Money(t.learn)) end
    if t.hands > 0 then
      Double("Your time for it", (t.about and "est. " or "") .. CW.Time.Text(t.hands), T.text, T.text)
      Double("Gold an hour of that", CW.Money(t.dayTimed / (t.hands / 3600)), T.text, T.good)
      if t.untimed > 0 then Line(t.untimed .. (t.untimed == 1 and " row isn't" or " rows aren't") .. " timed: its recipe's cast time isn't known yet.", T.dim) end
      if t.about then Line("Est: cast times and map distance, until Craftwright has timed you.", T.dim) end
    end
    if t.skipped > 0 then Line(t.skipped .. (t.skipped == 1 and " row has" or " rows have") .. " no sales figures yet: not counted.", T.dim) end
    if t.later > 0 then Line("Grey rows (you can't learn them yet) aren't counted.", T.dim) end
    Line("Each row at your share of its sales, as A DAY counts it.", T.dim)
    GameTooltip:Show()
  end)
  tot:SetScript("OnLeave", function() GameTooltip:Hide() end)
  mf.total = tot

  local foot = CreateFrame("Frame", nil, mf)
  foot:SetPoint("BOTTOMLEFT") foot:SetPoint("BOTTOMRIGHT")
  foot:SetHeight(30)
  Fill(foot, "BACKGROUND", T.head)
  mf.foot = Text(foot, "GameFontHighlightSmall", MPIW - 76, "LEFT", T.dim)
  mf.foot:SetPoint("LEFT", P, 0)
  mf.sales = Link(foot, 70, "Your sales", "RIGHT")
  mf.sales:SetPoint("RIGHT", -P, 0)
  mf.sales.text.color = T.faint
  mf.sales:SetScript("OnClick", function() UI.ShowMySales() end)
end

local whoMenu   -- the crafter picker's list (UI.WhoMenu, below)
function UI.RenderMoney()
  if not (mf and mf:IsShown()) then return end
  local db = CW.DB()
  local scope = db.moneyScope or "mine"
  for _, b in ipairs(mf.scopes) do b:SetOn(b.scope == scope) end
  for _, h in ipairs(mf.heads) do if h.label then UI.Fit(h.t, h.label) end end
  mf.onBtn:SetOn(db.moneyOnHand and true or false)
  if db.moneyOnHand then return UI.RenderOnHand(scope) end
  -- one crafter, if picked and in scope
  local person = db.moneyWho
  local crafters = CW.Profit.Crafters(scope)
  local picked
  for _, c in ipairs(crafters) do if c.name == person then picked = c end end
  if scope == "me" or not picked then person = nil end
  local learn = db.moneyLearn and true or false
  mf.learnBtn:SetOn(learn)
  if not mf.rows or not mf.at or GetTime() - mf.at > MONEY_FRESH or mf.scope ~= scope or mf.person ~= person
     or mf.learn ~= learn or CW.Profit.cache == nil then
    local ok, rows = pcall(CW.Profit.Find, scope, nil, person, learn)
    if not ok then CW.Log("money list error: %s", tostring(rows)) rows = {} end
    mf.rows, mf.at, mf.scope, mf.person, mf.learn = rows, GetTime(), scope, person, learn
    CW.Profit.cache = true
  end
  mf.whoBtn:SetShown(scope ~= "me")
  mf.learnBtn:ClearAllPoints()
  mf.learnBtn:SetPoint("TOPLEFT", mf.learnAt[scope == "me" and 1 or 2], -46)
  if scope == "me" and whoMenu and whoMenu:IsShown() then whoMenu:Hide() end
  mf.whoBtn:SetLabel(person or "Everyone")
  mf.whoBtn:SetOn(person ~= nil)
  local guildmate = picked and person and not picked.mine
  -- sorted by the column picked (a day's sales by default); rows without the figure last
  if db.moneySort and not MSORT[db.moneySort] then db.moneySort, db.moneyDesc = UI.MSORT_WAS[db.moneySort], nil end
  if db.moneyThen and not MSORT[db.moneyThen] then db.moneyThen, db.moneyThenDesc = UI.MSORT_WAS[db.moneyThen], nil end
  if db.moneyThen and db.moneyThen == db.moneySort then db.moneyThen = nil end
  local key = db.moneySort or "day"
  local desc = db.moneyDesc
  if desc == nil then desc = MSORT[key] and MSORT[key][2] end
  if desc == nil then desc = true end
  -- one profession, if picked and among these crafts (one picked in another scope doesn't hide everything here)
  local skill = db.moneySkill
  if skill then
    local any = false
    for _, r in ipairs(mf.rows) do if r.skill == skill then any = true break end end
    if not any then skill = nil end
  end
  local rows = {}
  for _, r in ipairs(mf.rows) do if not skill or r.skill == skill then rows[#rows + 1] = r end end
  mf.prof:SetLabel(skill or "All professions")
  mf.prof:SetOn(skill ~= nil)
  local thenKey = db.moneyThen ~= key and MSORT[db.moneyThen or ""] and db.moneyThen or nil
  local thenDesc = db.moneyThenDesc
  if thenDesc == nil and thenKey then thenDesc = MSORT[thenKey][2] end
  local tiers
  -- recipes to learn: COST is what learning one costs (what one costs to make is in its tooltip)
  MSORT.spend = learn and { "learnCost", false } or { "net", false }
  for _, h in ipairs(mf.heads) do if h.key == "spend" then UI.Fit(h.t, learn and "LEARN" or "COST") end end
  local now, later = rows, {}
  if learn then
    -- the ones you can learn now first; the ones you can't yet after them, in grey
    now = {}
    for _, r in ipairs(rows) do if r.blocked then later[#later + 1] = r else now[#now + 1] = r end end
  end
  rows, tiers = UI.MoneyOrder(now, key, desc, thenKey, thenDesc)
  if #later > 0 then
    local lr, lt = UI.MoneyOrder(later, key, desc, thenKey, thenDesc)
    local top = tiers[#tiers] or 0
    for i, r in ipairs(lr) do rows[#rows + 1] = r tiers[#tiers + 1] = top + lt[i] end
  end
  mf.nowN, mf.laterN = #now, #later
  -- MADE BY: hidden when every row is made by the character you're on, and CRAFT takes its room
  local solo = #rows > 0
  for _, r in ipairs(rows) do if #r.who > 1 or not r.who[1].me then solo = false break end end
  mf.solo = solo
  for _, h in ipairs(mf.heads) do
    if h.key == "who" then h:SetShown(not solo)
    elseif h.key == "name" then local w = solo and MNAME_WIDE or MCOL.name[2] h:SetWidth(w) h.t.boxW = w h.t:SetWidth(w) end
  end
  local function lit(k) return k == "margin" and "each" or k end
  for _, h in ipairs(mf.heads) do Color(h.t, h.key == lit(key) and T.accent or (h.key == lit(thenKey) and T.blue or T.faint)) end

  -- where the prices and sales come from
  local mw = rawget(_G, "Marketwright")
  local at, hours, by
  if mw and mw.Status then
    local okS, a, _, _, h = pcall(mw.Status)
    if okS then at, hours = a, h end
    local m = mw.I and mw.I.Market and mw.I.Market()
    by = m and m.from and m.from ~= (mw.Me and mw.Me()) and m.from:gsub("%-.*$", "") or nil
  end
  local rf = S.refresh
  if rf and rf.money then UI.Fit(mf.prices, "Searching prices " .. math.min(rf.done + 1, rf.total) .. " of " .. rf.total)
  else UI.Fit(mf.prices, at and ((by and (by .. "'s") or "Your") .. " scan, " .. CW.Ago(at)) or "No scan yet") end
  local parts = { learn and (mf.nowN .. " to learn now" .. (mf.laterN > 0 and (", " .. mf.laterN .. " not yet (grey)") or ""))
    or (#rows .. (#rows == 1 and " craft makes money" or " crafts make money") .. (person and (" for " .. person) or "")) }
  if not person then parts[#parts + 1] = #crafters .. (#crafters == 1 and " crafter" or " crafters") end
  local firm = mw and mw.EV and mw.EV.FEW_HOURS
  if hours and hours > 0 then
    parts[#parts + 1] = math.floor(hours + 0.5) .. " hours of sales" .. ((firm and hours < firm) and (", firm at " .. firm) or "")
  end
  UI.Fit(mf.detail, table.concat(parts, "  ·  "))
  if guildmate then
    UI.Fit(mf.how, person .. "'s crafts, every material bought: what " .. person .. " holds isn't known here.")
  elseif thenKey then
    UI.Fit(mf.how, "By " .. MSHORT[key] .. " in quarters (orange), each quarter by " .. MSHORT[thenKey] .. " (blue). Click a heading to sort by one.")
  else
    UI.Fit(mf.how, "Profit: sold at the lowest, less the 5% cut, deposits lost and materials (orange: from yours).")
  end

  local fits = math.floor((PH + M_TOP - M_BOTTOM) / ROW_H) - 1
  moneyOffset = math.max(0, math.min(moneyOffset, #rows - fits))
  mf.onScreen = {}
  for i = 1, fits do
    local row = rows[i + moneyOffset]
    if row then mf.onScreen[#mf.onScreen + 1] = row end
    local r = moneyRows[i] or (row and MakeMoneyRow(i))
    if r then
      if row then
        r.row = row
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", P, -(i - 1) * ROW_H)
        r.icon:Set(CW.ItemIcon(row.item))
        local grey = row.blocked and T.faint or nil
        SetColor(r.name, grey or (row.learn and T.warn or (CanMake(row) and T.text or T.dim)))
        local nw = mf.solo and MNAME_WIDE or MCOL.name[2]
        if r.name.boxW ~= nw then r.name.boxW = nw r.name:SetWidth(nw) end
        r.who:SetShown(not mf.solo)
        UI.Fit(r.name, CW.ItemName(row.item))
        local first = row.who[1]
        SetColor(r.who, grey or (first.me and T.good or (first.mine and T.text or T.blue)))
        -- the name cut to fit, the "+2" kept
        local more = #row.who > 1 and (" +" .. (#row.who - 1)) or ""
        if more ~= "" and r.who.boxW then
          local name = first.name
          local roomFor = r.who.boxW - Width(r.who, more)
          if Width(r.who, name) > roomFor then
            local cs = {}
            for ch in name:gmatch("[%z\1-\127\194-\244][\128-\191]*") do cs[#cs + 1] = ch end
            while #cs > 1 and Width(r.who, table.concat(cs) .. "..." ) > roomFor do cs[#cs] = nil end
            name = table.concat(cs) .. "..."
          end
          UI.Fit(r.who, name .. more)
        else
          UI.Fit(r.who, first.name .. more)
        end
        if row.learn then
          SetColor(r.spend, grey or T.warn)
          UI.Fit(r.spend, not row.learn.cost and "-" or (row.learn.cost > 0 and UI.ShortMoney(row.learn.cost) or "free"))
        else
          local net = row.net or row.cost
          SetColor(r.spend, grey or ((net and row.cost and net < row.cost - 0.5) and T.good or T.text))
          UI.Fit(r.spend, net and UI.ShortMoney(net) or "?")
        end
        local hold = CW.Profit.Hold(row)
        SetColor(r.each, grey or ((CW.Profit.Spike(row) or (hold and hold.over and not hold.holds)) and T.warn)
          or (row.fromHeld and T.accent or T.good))
        UI.Fit(r.each, UI.ProfitText(row.shown or row.profit, row.margin))
        if thenKey and tiers[i + moneyOffset] % 2 == 0 then r.band:Show() else r.band:Hide() end
        SetColor(r.sells, grey or T.text)
        UI.SellsMark(r, UI.MarkWorthy(row.evidence) and not grey)
        UI.Fit(r.sells, row.perDay and (row.perDay >= 10 and UI.ShortCount(row.perDay)
          or tostring(math.floor(row.perDay * 10 + 0.5) / 10)) or "?")
        SetColor(r.turn, grey or (row.turn and row.turn < 1 / 3 and T.warn or T.dim))
        UI.Fit(r.turn, UI.TurnText(row.turn))
        SetColor(r.time, grey or T.dim)
        UI.Fit(r.time, row.craftT and CW.Time.Short(row.craftT) or "?")
        SetColor(r.gph, grey or (row.handsAbout and T.dim or T.text))
        UI.Fit(r.gph, row.gph and UI.ShortMoney(row.gph) or "?")
        local mv = row.move and row.move.flag
        r.flag:SetShown(mv ~= nil and not grey)
        if mv then Paint(r.flag, mv == "drain" and T.good or T.bad) end
        SetColor(r.dayCost, grey or T.text)
        UI.Fit(r.dayCost, row.day and CW.Money(row.dayCost or 0) or "?")
        SetColor(r.day, grey or T.good)
        UI.Fit(r.day, row.day and CW.Money(row.day) or "?")
        r:Show()
      else
        r:Hide()
      end
    end
  end
  for i = fits + 1, #moneyRows do moneyRows[i]:Hide() end
  -- the total: every row with sales figures that you can make (or learn now)
  local sum = { cost = 0, day = 0, learn = 0, n = 0, skipped = 0, later = 0, hands = 0, dayTimed = 0, untimed = 0 }
  for _, row in ipairs(rows) do
    if row.blocked then sum.later = sum.later + 1
    elseif row.day then
      sum.cost, sum.day, sum.n = sum.cost + (row.dayCost or 0), sum.day + row.day, sum.n + 1
      if row.learn and row.learn.cost then sum.learn = sum.learn + row.learn.cost end
      if row.hands then
        sum.hands, sum.dayTimed = sum.hands + row.hands, sum.dayTimed + row.day
        if row.handsAbout then sum.about = true end
      else sum.untimed = sum.untimed + 1 end
    else sum.skipped = sum.skipped + 1 end
  end
  mf.total.sum = sum
  mf.total:SetShown(sum.n > 0)
  UI.Fit(mf.total.name, (learn and "All " .. sum.n .. " to learn now" or ("All " .. sum.n)) .. ", a day"
    .. (sum.hands > 0 and (": " .. (sum.about and "est. " or "") .. CW.Time.Short(sum.hands) .. " of your time") or ""))
  UI.Fit(mf.total.margin, sum.cost > 0 and (math.floor(sum.day / sum.cost * 100 + 0.5) .. "%") or "")
  SetColor(mf.total.gph, sum.about and T.dim or T.text)
  UI.Fit(mf.total.gph, sum.hands > 0 and UI.ShortMoney(sum.dayTimed / (sum.hands / 3600)) or "")
  UI.Fit(mf.total.dayCost, CW.Money(sum.cost))
  UI.Fit(mf.total.day, CW.Money(sum.day))
  local empty = ""
  if #rows == 0 then
    if not at then empty = "Open the auction house: its scan fills this in. A guildmate's scan does too."
    elseif #crafters == 0 then empty = "No recipes known. Open each character's profession window once."
    else empty = "Nothing here makes money at today's prices." end
  end
  UI.Fit(mf.empty, empty)
  local job = CW.Job()
  local left, worth = 0, 0
  for _, t in ipairs(CW.Leftovers(true)) do
    left = left + t.total
    worth = worth + (CW.Profit.Worth(t.id) or 0) * t.total
  end
  local foot
  if job then foot = "Making " .. job.n .. " " .. CW.ItemName(CW.K.Known.Recipe(job.spell).item) .. ": the main window has the steps"
  elseif left > 0 then foot = "Left from leveling: " .. left .. " items, " .. CW.Money(worth) .. ". Orange rows beat selling them back."
  else foot = "Green names: you. White: your other characters. Blue: guildmates." end
  UI.Fit(mf.foot, foot)
end

-- On hand: the money list's columns, read for what you hold. The crafts in the order to make them (best return on the
-- materials first), then what's left of their materials, sold as it is.
UI.ONHAND_HEADS = {
  spend = { "MAKE", "Crafts to make from what you hold." },
  each = { "ADDS EACH", "What one brings over selling its materials as they are, after the house's 5%." },
  time = { "TIME", "How long crafting them takes you: the game's cast time, then your own once Craftwright has timed you." },
  gph = { "G/HR", "ADDS over your time crafting and listing them." },
  dayCost = { "MATS", "What the materials they use would sell for as they are." },
  day = { "ADDS", "What crafting them brings over selling those materials." },
}
function UI.RenderOnHand(scope)
  local db = CW.DB()
  if not mf.plan or not mf.at or GetTime() - mf.at > MONEY_FRESH or mf.scope ~= scope or CW.Profit.cache == nil then
    local ok, plan = pcall(CW.Profit.OnHand, scope)
    if not ok then CW.Log("on hand error: %s", tostring(plan)) plan = { crafts = {}, rest = {}, before = 0, adds = 0, after = 0 } end
    mf.plan, mf.at, mf.scope, mf.rows = plan, GetTime(), scope, nil
    CW.Profit.cache = true
  end
  local plan = mf.plan
  mf.learnBtn:SetOn(false)
  mf.whoBtn:Hide()
  if whoMenu and whoMenu:IsShown() then whoMenu:Hide() end
  mf.learnBtn:ClearAllPoints()
  mf.learnBtn:SetPoint("TOPLEFT", mf.learnAt[1], -46)
  -- one profession, if picked and among these crafts
  local skill = db.moneySkill
  if skill then
    local any = false
    for _, r in ipairs(plan.crafts) do if r.skill == skill then any = true break end end
    if not any then skill = nil end
  end
  mf.prof:SetLabel(skill or "All professions")
  mf.prof:SetOn(skill ~= nil)
  local rows = {}
  for _, r in ipairs(plan.crafts) do if not skill or r.skill == skill then rows[#rows + 1] = r end end
  local nCrafts = #rows
  for _, r in ipairs(plan.rest) do rows[#rows + 1] = r end
  for _, h in ipairs(mf.heads) do
    local on = UI.ONHAND_HEADS[h.key]
    if on then UI.Fit(h.t, on[1]) end
    if h.key == "who" then h:SetShown(true)
    elseif h.key == "name" then h:SetWidth(MCOL.name[2]) h.t.boxW = MCOL.name[2] h.t:SetWidth(MCOL.name[2]) end
    Color(h.t, T.faint)
  end
  mf.solo = false
  UI.Fit(mf.prices, "")
  UI.Fit(mf.detail, nCrafts .. (nCrafts == 1 and " craft" or " crafts") .. " from what you hold  ·  "
    .. #plan.rest .. (#plan.rest == 1 and " material" or " materials") .. " left to sell as is")
  UI.Fit(mf.how, "Most added on the materials first. Orange: what's left, sold as it is.")
  local fits = math.floor((PH + M_TOP - M_BOTTOM) / ROW_H) - 1
  moneyOffset = math.max(0, math.min(moneyOffset, #rows - fits))
  mf.onScreen = {}
  for i = 1, fits do
    local row = rows[i + moneyOffset]
    if row then mf.onScreen[#mf.onScreen + 1] = row end
    local r = moneyRows[i] or (row and MakeMoneyRow(i))
    if r then
      if row then
        r.row = row
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", P, -(i - 1) * ROW_H)
        r.icon:Set(CW.ItemIcon(row.item))
        if r.name.boxW ~= MCOL.name[2] then r.name.boxW = MCOL.name[2] r.name:SetWidth(MCOL.name[2]) end
        r.who:Show()
        r.band:Hide()
        r.flag:Hide()
        UI.SellsMark(r, false)
        UI.Fit(r.name, CW.ItemName(row.item))
        if row.rest then
          SetColor(r.name, T.dim)
          SetColor(r.who, T.warn)
          UI.Fit(r.who, "Sell as is")
          SetColor(r.spend, T.dim)
          UI.Fit(r.spend, UI.ShortCount(row.n))
          SetColor(r.each, T.dim)
          UI.Fit(r.each, UI.ShortMoney(row.each))
          UI.Fit(r.sells, "") UI.Fit(r.turn, "") UI.Fit(r.time, "") UI.Fit(r.gph, "")
          SetColor(r.dayCost, T.warn)
          UI.Fit(r.dayCost, CW.Money(row.worth))
          UI.Fit(r.day, "")
        else
          SetColor(r.name, CanMake(row) and T.text or T.dim)
          local first = row.who[1]
          SetColor(r.who, first.me and T.good or (first.mine and T.text or T.blue))
          UI.Fit(r.who, first.name .. (#row.who > 1 and (" +" .. (#row.who - 1)) or ""))
          SetColor(r.spend, T.text)
          UI.Fit(r.spend, tostring(row.onN))
          SetColor(r.each, T.accent)
          UI.Fit(r.each, UI.ShortMoney(row.onAdds / (row.onN * math.max(1, row.makes or 1))))
          SetColor(r.sells, T.text)
          UI.Fit(r.sells, row.perDay >= 10 and UI.ShortCount(row.perDay) or tostring(math.floor(row.perDay * 10 + 0.5) / 10))
          SetColor(r.turn, row.turn and row.turn < 1 / 3 and T.warn or T.dim)
          UI.Fit(r.turn, UI.TurnText(row.turn))
          SetColor(r.time, T.dim)
          UI.Fit(r.time, row.onT and CW.Time.Short(row.onT) or "?")
          SetColor(r.gph, T.text)
          UI.Fit(r.gph, row.onGph and UI.ShortMoney(row.onGph) or "?")
          SetColor(r.dayCost, T.text)
          UI.Fit(r.dayCost, CW.Money(row.onMats))
          SetColor(r.day, T.good)
          UI.Fit(r.day, CW.Money(row.onAdds))
        end
        r:Show()
      else
        r:Hide()
      end
    end
  end
  for i = fits + 1, #moneyRows do moneyRows[i]:Hide() end
  -- the total: selling it all as it is, against crafting the list first
  local hands, about = 0, false
  for i = 1, nCrafts do
    if rows[i].onHands then hands = hands + rows[i].onHands else about = true end
  end
  local adds, mats = 0, 0
  for i = 1, nCrafts do adds, mats = adds + rows[i].onAdds, mats + rows[i].onMats end
  mf.total.sum = { onHand = true, before = plan.before, adds = adds, after = plan.before + adds, hands = hands, about = about, n = nCrafts }
  mf.total:SetShown(nCrafts > 0)
  UI.Fit(mf.total.name, "All " .. nCrafts .. (hands > 0 and (": " .. (about and "est. " or "") .. CW.Time.Short(hands) .. " of your time") or ""))
  UI.Fit(mf.total.margin, "")
  SetColor(mf.total.gph, about and T.dim or T.text)
  UI.Fit(mf.total.gph, hands > 0 and UI.ShortMoney(adds / (hands / 3600)) or "")
  UI.Fit(mf.total.dayCost, CW.Money(mats))
  UI.Fit(mf.total.day, CW.Money(adds))
  local empty = ""
  if #rows == 0 then
    empty = "Nothing you hold makes more crafted than sold as it is, at today's prices."
  end
  UI.Fit(mf.empty, empty)
  UI.Fit(mf.foot, nCrafts > 0 and ("Sold as it is: " .. CW.Money(plan.before) .. ". Crafting these first: " .. CW.Money(plan.before + adds) .. ".")
    or "Green names: you. White: your other characters. Blue: guildmates.")
end

-- The profession picker's list: All, then each profession in the list now.
local profMenu
function UI.ProfMenu()
  if profMenu and profMenu:IsShown() then profMenu:Hide() return end
  local skills, seen = {}, {}
  -- On hand keeps its crafts in its plan, not in mf.rows
  local src = CW.DB().moneyOnHand and mf.plan and mf.plan.crafts or mf.rows or {}
  for _, r in ipairs(src) do
    if r.skill and not seen[r.skill] then seen[r.skill] = true skills[#skills + 1] = r.skill end
  end
  table.sort(skills)
  table.insert(skills, 1, false)
  if not profMenu then
    profMenu = CreateFrame("Frame", nil, mf)
    profMenu:SetFrameStrata("DIALOG")
    Fill(profMenu, "BACKGROUND", T.bg)
    Border(profMenu, T.line)
    profMenu.items = {}
  end
  profMenu:ClearAllPoints()
  profMenu:SetPoint("TOPLEFT", mf.prof, "BOTTOMLEFT", 0, -2)
  profMenu:SetSize(PROF_W, #skills * 18 + 4)
  for i, sk in ipairs(skills) do
    local b = profMenu.items[i]
    if not b then
      b = CreateFrame("Button", nil, profMenu)
      b:SetSize(PROF_W - 4, 18)
      b.hi = Fill(b, "HIGHLIGHT", { 1, 1, 1 }, 0.08)
      b.t = Text(b, "GameFontHighlightSmall", PROF_W - 12, "LEFT", T.text)
      b.t:SetPoint("LEFT", 6, 0)
      profMenu.items[i] = b
    end
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", 2, -2 - (i - 1) * 18)
    UI.Fit(b.t, sk or "All professions")
    SetColor(b.t, (CW.DB().moneySkill or false) == sk and T.accent or T.text)
    b:SetScript("OnClick", function()
      CW.DB().moneySkill = sk or nil
      moneyOffset = 0
      profMenu:Hide()
      UI.RenderMoney()
    end)
    b:Show()
  end
  for i = #skills + 1, #profMenu.items do profMenu.items[i]:Hide() end
  profMenu:Show()
end

-- The crafter picker's list: Everyone, then you, your characters, and guildmates in scope (green, white, blue, as in
-- the MADE BY column). Scrolls when it's long.
local WHO_ROWS = 16
function UI.WhoMenu()
  if whoMenu and whoMenu:IsShown() then whoMenu:Hide() return end
  local db = CW.DB()
  local list = { false }
  for _, c in ipairs(CW.Profit.Crafters(db.moneyScope or "mine")) do list[#list + 1] = c end
  table.sort(list, function(a, b)
    if a == false or b == false then return a == false and b ~= false end
    if (a.me and 1 or 0) ~= (b.me and 1 or 0) then return a.me end
    if (a.mine and 1 or 0) ~= (b.mine and 1 or 0) then return a.mine end
    return a.name < b.name
  end)
  if not whoMenu then
    whoMenu = CreateFrame("Frame", nil, mf)
    whoMenu:SetFrameStrata("DIALOG")
    Fill(whoMenu, "BACKGROUND", T.bg)
    Border(whoMenu, T.line)
    whoMenu.items = {}
    whoMenu:EnableMouseWheel(true)
    whoMenu:SetScript("OnMouseWheel", function(self, delta)
      self.offset = math.max(0, math.min((self.offset or 0) - delta, #self.list - WHO_ROWS))
      self.paint()
    end)
  end
  whoMenu.list, whoMenu.offset = list, 0
  local shown = math.min(#list, WHO_ROWS)
  whoMenu:ClearAllPoints()
  whoMenu:SetPoint("TOPLEFT", mf.whoBtn, "BOTTOMLEFT", 0, -2)
  whoMenu:SetSize(WHO_W, shown * 18 + 4)
  whoMenu.paint = function()
    for i = 1, shown do
      local c = list[i + whoMenu.offset]
      local b = whoMenu.items[i]
      if not b then
        b = CreateFrame("Button", nil, whoMenu)
        b:SetSize(WHO_W - 4, 18)
        b.hi = Fill(b, "HIGHLIGHT", { 1, 1, 1 }, 0.08)
        b.t = Text(b, "GameFontHighlightSmall", WHO_W - 12, "LEFT", T.text)
        b.t:SetPoint("LEFT", 6, 0)
        whoMenu.items[i] = b
      end
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", 2, -2 - (i - 1) * 18)
      UI.Fit(b.t, c and c.name or "Everyone")
      local on = (mf.person or false) == (c and c.name or false)
      SetColor(b.t, on and T.accent or (not c and T.text) or (c.me and T.good) or (c.mine and T.text) or T.blue)
      b:SetScript("OnClick", function()
        db.moneyWho = c and c.name or nil
        moneyOffset = 0
        whoMenu:Hide()
        UI.RenderMoney()
      end)
      b:Show()
    end
    for i = shown + 1, #whoMenu.items do whoMenu.items[i]:Hide() end
  end
  whoMenu.paint()
  whoMenu:Show()
end

function UI.ShowMoney()
  if not mf then BuildMoney() end
  mf:SetScale(CW.DB().scale or 1)
  if not mf:IsShown() then
    mf:ClearAllPoints()
    if f and f:IsShown() and f:GetRight() and UIParent:GetRight()
       and f:GetRight() * f:GetEffectiveScale() + MPW * mf:GetEffectiveScale() + 8 < UIParent:GetRight() * UIParent:GetEffectiveScale() then
      mf:SetPoint("TOPLEFT", f, "TOPRIGHT", 6, 0)
    elseif f and f:IsShown() then
      mf:SetPoint("TOPRIGHT", f, "TOPLEFT", -6, 0)
    else
      mf:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end
  end
  mf.rows = nil
  moneyOffset = 0
  mf:Show()
  mf:Raise()
  UI.RenderMoney()
end

function UI.MoneyShown() return mf and mf:IsShown() or false end
-- The money list's rows on screen now, top to bottom (none when it's closed).
function UI.MoneyOnScreen() return mf and mf:IsShown() and mf.onScreen or {} end

---------------------------------------------------------------------------------------------------------------------
-- Charts: Marketwright's (any item's last week and 3 days), with a craft's materials cost and profit added.

local function Num(x) return x >= 10 and tostring(math.floor(x + 0.5)) or tostring(math.floor(x * 10 + 0.5) / 10) end
local function Charts() local mw = rawget(_G, "Marketwright") return mw and mw.Charts end

-- A craft's materials cost each, from price(id) -> lowest, typical at a point: what a vendor sells it for, else the
-- typical price, else the lowest, else what the money list priced it at.
function UI.CostFn(row)
  local function Buy(price, id, fallback)
    local v = CW.Vendor(id)
    if v then return v end
    local ml, mt = price(id)
    return mt or ml or fallback
  end
  return function(price)
    local cost = 0
    for _, m in ipairs(row.mats or {}) do
      local each
      -- one the list makes from its own materials (bolts from linen): what those cost at that point, as the list does
      local mr = m.from == "make" and m.spell and CW.K.Known.Recipe(m.spell)
      if mr then
        local c = 0
        for j = 1, #(mr.reagents or {}), 2 do
          local e = Buy(price, mr.reagents[j])
          if not e then c = nil break end
          c = c + e * mr.reagents[j + 1]
        end
        each = c and c / (mr.makes or 1)
      end
      each = each or Buy(price, m.id, m.each)
      if not each then return nil end
      cost = cost + each * m.n
    end
    return cost / math.max(1, row.makes or 1)
  end
end

function UI.ShowChart(row, mode)
  if not row then return end
  local C = Charts()
  if not C then CW.Msg("Charts come with Marketwright 0.5: update it.") return end
  local ids = {}
  for _, m in ipairs(row.mats or {}) do ids[#ids + 1] = m.id end
  C.Show(row.item, {
    anchor = mf, ids = ids, cost = UI.CostFn(row),
    line1 = "Profit each " .. CW.Money(row.shown or row.profit) .. "  ·  "
      .. (row.perDay and ("est. " .. Num(row.perDay) .. " sell a day, your share est. " .. Num(row.slice or 0)) or "how many sell isn't known yet"),
  }, mode)
end

-- A recipe's market page, from a leveling route or planner row: the item it makes, with its materials beside it and
-- what they cost. The owner, 8 Dec 2026: "it is useful to immediately see inputs/outputs of items and their volumes".
function UI.ShowRecipePage(spell, anchor)
  local r = spell and CW.K.Known.Recipe(spell)
  if not r then return end
  local C = Charts()
  if not C then CW.Msg("Charts come with Marketwright 0.5: update it.") return end
  local mats, ids = {}, {}
  for j = 1, #(r.reagents or {}), 2 do
    mats[#mats + 1] = { id = r.reagents[j], n = r.reagents[j + 1] }
    ids[#ids + 1] = r.reagents[j]
  end
  local item = tonumber(r.item)
  if not item or item <= 0 then CW.Msg(CW.RecipeName(spell) .. " makes nothing to list, so it has no market page", "warn") return end
  C.Show(item, { anchor = anchor, ids = ids, cost = UI.CostFn({ mats = mats, makes = r.makes }) })
end

function UI.ShowMySales()
  local C = Charts()
  if C then C.ShowMySales(mf) else CW.Msg("Charts come with Marketwright 0.5: update it.") end
end

function UI.ChartsShown() local C = Charts() return C and C.Shown() or false end
function UI.ShowOpts()
  if not opts and not f and UI.Build then UI.Build() end   -- /craft settings before the main window was ever built
  if opts then UI.SyncOpts() PlaceOpts() opts:Show() end
end
-- worked out again: logged when it takes long enough to be felt (a frame is about 16 ms), at most every 30 s
local moneySlowAt = -100
function UI.MoneyStale()
  if mf then mf.rows = nil end
  if not UI.RenderMoney then return end
  local t0 = debugprofilestop and debugprofilestop() or 0
  UI.RenderMoney()
  local ms = (debugprofilestop and debugprofilestop() or 0) - t0
  if ms > 10 and GetTime() - moneySlowAt > 30 then
    moneySlowAt = GetTime()
    CW.Log("work: the money list took %d ms", math.floor(ms + 0.5))
  end
end

---------------------------------------------------------------------------------------------------------------------
-- At the auction house: everything to do there from here on (CW.AHList), beside the main window. Kept as it is while
-- you're there; the big button goes down it in order, a click on a row does that one.

local sf
local shopRows, shopOffset = {}, 0
local SW = 320
local SIW = SW - 2 * P
local S_TOP, S_BOTTOM = -80, 28
local S_FIT = 15
-- columns from the row's left: x, width
local SCOL = { name = { 20, 154 }, n = { 176, 36 }, cost = { 214, 62 } }

local function ShopTip(self)
  local line = self.line
  local row = line and line.row
  if not row then return end
  TipItem(self, row.id)
  GameTooltip:AddLine(" ")
  if row.kind == "list" then
    Line("List " .. row.n .. " of your crafts.", T.text)
  elseif row.kind == "recipe" then
    Line("To learn " .. CW.RecipeName(row.spell) .. ".", T.text)
  else
    if row.steps and #row.steps > 0 then Line("For " .. table.concat(row.steps, ", "), T.text) end
    if row.none then Line("None listed now. The route needs " .. row.want .. ".", T.bad)
    elseif row.few then Line("Only " .. row.n .. " listed. The route needs " .. row.want .. ".", T.warn) end
  end
  if row.done then Line("Done.", T.good)
  elseif row.skip then Line("Not listing: " .. row.skip .. ".", T.dim)
  elseif not row.none then Line("Click to do just this one.", T.accent) end
  GameTooltip:Show()
end

local function MakeShopRow(i)
  local r = CreateFrame("Button", nil, sf.list)
  r:SetSize(SIW, ROW_H - 1)
  r.hi = Fill(r, "HIGHLIGHT", { 1, 1, 1 }, 0.05)
  r.icon = Icon(r, 16)
  r.icon:SetPoint("LEFT", 0, 0)
  r.name = Text(r, "GameFontHighlightSmall", SCOL.name[2], "LEFT", T.text)
  r.name:SetPoint("LEFT", SCOL.name[1], 0)
  r.n = Text(r, "GameFontHighlightSmall", SCOL.n[2], "RIGHT", T.text)
  r.n:SetPoint("LEFT", SCOL.n[1], 0)
  r.cost = Text(r, "GameFontHighlightSmall", SCOL.cost[2], "RIGHT", T.dim)
  r.cost:SetPoint("LEFT", SCOL.cost[1], 0)
  r.mark = r:CreateTexture(nil, "ARTWORK")
  r.mark:SetSize(14, 14)
  r.mark:SetPoint("RIGHT", 0, 0)
  r.mark:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
  r.head = Text(r, "GameFontNormalSmall", SIW, "LEFT", T.faint)
  r.head:SetPoint("BOTTOMLEFT", 0, 3)
  r:SetScript("OnEnter", ShopTip)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r:SetScript("OnClick", function(self)
    local row = self.line and self.line.row
    if row then GameTooltip:Hide() CW.AHDo(row) end
  end)
  shopRows[i] = r
  return r
end

local function BuildShop()
  sf = CreateFrame("Frame", "CraftwrightShop", UIParent)
  FollowOpts(sf)
  sf:SetSize(SW, 200)
  sf:SetFrameStrata("HIGH")
  sf:SetClampedToScreen(true)
  sf:SetMovable(true)
  sf:EnableMouse(true)
  sf:Hide()
  Fill(sf, "BACKGROUND", T.bg)
  Border(sf, T.line)

  local head = CreateFrame("Frame", nil, sf)
  head:SetPoint("TOPLEFT") head:SetPoint("TOPRIGHT")
  head:SetHeight(32)
  Fill(head, "BACKGROUND", T.head)
  Kit.Accent(head)
  head:EnableMouse(true)
  head:RegisterForDrag("LeftButton")
  head:SetScript("OnDragStart", function() sf:StartMoving() end)
  head:SetScript("OnDragStop", function() sf:StopMovingOrSizing() sf.docked = nil ReOpts() end)
  local title = Text(head, "GameFontHighlight", SW - 60, "LEFT", T.text)
  title:SetPoint("LEFT", P, 0)
  UI.Fit(title, "At the auction house")
  local close = GlyphButton(head, "close")
  close:SetPoint("RIGHT", -6, 0)
  close.tip = "Close"
  close:SetScript("OnClick", function() S.shopClosed = true sf:Hide() end)

  sf.sum = Text(sf, "GameFontHighlightSmall", SIW - 56, "LEFT", T.dim)
  sf.sum:SetPoint("TOPLEFT", P, -42)
  sf.update = Link(sf, 52, "Update", "RIGHT")
  sf.update:SetPoint("TOPRIGHT", -P, -42)
  sf.update.text.color = T.faint
  sf.update:SetScript("OnClick", function() CW.RebuildAHList() end)
  sf.update:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Update the list", 1, 1, 1)
    Line("Work it out again from what the route needs now. What you've bought stays bought.", T.dim)
    GameTooltip:Show()
  end)
  sf.update:HookScript("OnLeave", function() GameTooltip:Hide() end)

  -- what's checked between full scans, and when the next one is
  sf.status = CreateFrame("Button", nil, sf)
  sf.status:SetSize(SIW, 14)
  sf.status:SetPoint("TOPLEFT", P, -59)
  sf.status.left = Text(sf.status, "GameFontHighlightSmall", SIW - 74, "LEFT", T.faint)
  sf.status.left:SetPoint("LEFT", 0, 0)
  sf.status.right = Text(sf.status, "GameFontHighlightSmall", 70, "RIGHT", T.faint)
  sf.status.right:SetPoint("RIGHT", 0, 0)
  sf.status:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Between full scans", 1, 1, 1)
    Line("The game allows a full scan every 15 minutes. In between, the money list's rows on screen are searched, when it's open: each craft every 2 minutes, its materials every 5.", T.dim)
    Line("They wait while you use the auction house's own search, and for Marketwright's vendor flips.", T.dim)
    local st = self.info
    if st and st.last then Line("Last one: " .. CW.ItemName(st.last) .. ", " .. st.ago .. " ago. " .. st.count .. " searched while you've been here.", T.text) end
    GameTooltip:Show()
  end)
  sf.status:SetScript("OnLeave", function() GameTooltip:Hide() end)

  sf.list = CreateFrame("Frame", nil, sf)
  sf.list:SetPoint("TOPLEFT", P, S_TOP)
  sf.list:SetSize(SIW, S_FIT * ROW_H)
  sf.list:EnableMouseWheel(true)
  sf.list:SetScript("OnMouseWheel", function(_, delta)
    shopOffset = math.max(0, shopOffset - delta * 3)
    UI.RenderShop()
  end)

  local foot = CreateFrame("Frame", nil, sf)
  foot:SetPoint("BOTTOMLEFT") foot:SetPoint("BOTTOMRIGHT")
  foot:SetHeight(S_BOTTOM - 4)
  Fill(foot, "BACKGROUND", T.head)
  sf.foot = Text(foot, "GameFontHighlightSmall", SIW, "LEFT", T.faint)
  sf.foot:SetPoint("LEFT", P, 0)
  UI.Fit(sf.foot, "Click a row to do just that one.")
end

-- The list as lines: a heading before each step's rows.
local function ShopLines(L)
  local out, last = {}, nil
  for _, row in ipairs(L.rows) do
    if row.head ~= last then
      out[#out + 1] = { head = row.head }
      last = row.head
    end
    out[#out + 1] = { row = row }
  end
  return out
end

-- Beside a window: right of it where there's room, else left.
local function Beside(w)
  local r = w:GetRight()
  local sw = UIParent:GetRight()
  if r and sw and r * w:GetEffectiveScale() + SW * sf:GetEffectiveScale() + 8 < sw * UIParent:GetEffectiveScale() then
    sf:SetPoint("TOPLEFT", w, "TOPRIGHT", 6, 0)
  else
    sf:SetPoint("TOPRIGHT", w, "TOPLEFT", -6, 0)
  end
end

-- What's searched between full scans, for the status line: { text, scan, last, ago, count }. Only the money list's
-- rows now: vendor flips, and the sweeps that find them, are Marketwright's (its own list beside the auction house).
function UI.WatchStatus()
  local mw2 = S.mwatch
  local money = mw2 and CW.UI.MoneyShown() and #CW.UI.MoneyOnScreen() or 0
  local out = { last = mw2 and mw2.lastId, count = mw2 and mw2.seen or 0 }
  if mw2 and mw2.lastGT then
    local d = math.max(0, math.floor(GetTime() - mw2.lastGT + 0.5))
    out.ago = d < 60 and (d .. "s") or (math.floor(d / 60) .. "m")
  end
  local what
  if CW.Selling() then
    what = "Paused while you list"
  elseif money == 0 then
    what = "Nothing watched"
  else
    -- what's happening now, so it's plain it moves: the count goes up with each one checked
    local rf = S.refresh
    if rf then
      what = "Watching " .. money .. ", after prices " .. math.min((rf.done or 0) + 1, rf.total or 0) .. " of " .. (rf.total or 0)
    elseif CW.FlipsWaiting() then
      what = "Watching " .. money .. ", after a vendor flip"
    elseif out.count > 0 then
      what = "Watching " .. money .. ", " .. out.count .. " checked, " .. (out.ago or "0s") .. " ago"
    else
      what = "Watching " .. money .. ", starting"
    end
  end
  out.text = what
  -- the full scan
  local mw = rawget(_G, "Marketwright")
  if mw and mw.ScanState then
    local okS, _, frac, state = pcall(mw.ScanState)
    if okS and state == "busy" then out.scan = "scanning " .. math.floor((frac or 0) * 100) .. "%"
    elseif okS and state == "wait" then out.scan = "scan starting"
    elseif mw.CanScan then
      local can, wait = mw.CanScan()
      out.scan = can and "scan ready" or ("scan in " .. math.max(1, math.ceil((wait or 0) / 60)) .. "m")
    end
  end
  return out
end

function UI.ShopShown() return sf and sf:IsShown() or false end

function UI.RenderShop()
  -- at the auction house it stays open (until you close it): the list, and what's being checked
  local here = S.ctx.ah and CW.ready and not S.shopClosed and CW.On()
  if not here then
    if sf and sf:IsShown() then sf:Hide() end
    return
  end
  local okL, L = pcall(CW.AHList)
  if not okL then CW.Log("ah list error: %s", tostring(L)) L = nil end
  if not sf then BuildShop() end
  -- Marketwright's vendor flip list sits beside the auction house: this goes beside that. It can show after this
  -- did (both open with the house), so a list placed by itself moves over when it does; one you dragged stays put.
  local mwf = CW.Flips() and CW.Flips().UI and CW.Flips().UI.Shown and CW.Flips().UI.Shown() and CW.Flips().UI.Frame()
  local redock = sf:IsShown() and sf.docked and mwf and sf.docked ~= mwf and sf.docked ~= f
  if not sf:IsShown() or redock then
    sf:SetScale(CW.DB().scale or 1)
    sf:ClearAllPoints()
    local ahf = rawget(_G, "AuctionHouseFrame")
    if f and f:IsShown() then Beside(f) sf.docked = f
    elseif mwf then Beside(mwf) sf.docked = mwf
    elseif ahf and ahf.IsShown and ahf:IsShown() then Beside(ahf) sf.docked = ahf
    else sf:SetPoint("RIGHT", UIParent, "RIGHT", -40, 80) sf.docked = UIParent end
    if not sf:IsShown() then
      shopOffset = 0
      sf:Show()
    end
  end
  local st = UI.WatchStatus()
  sf.status.info = st
  UI.Fit(sf.status.left, st.text)
  UI.Fit(sf.status.right, st.scan or "")
  local lines = L and ShopLines(L) or {}
  local todo, cost, next = 0, 0, L and CW.AHNext(L)
  for _, row in ipairs(L and L.rows or {}) do
    if not (row.done or row.none or row.skip) then
      todo = todo + 1
      if row.kind ~= "list" and row.cost then cost = cost + row.cost * (row.n - (row.got or 0)) / row.n end
    end
  end
  if L and #L.rows > 0 then
    UI.Fit(sf.sum, todo == 0 and "All done here" or (todo .. " to do" .. (cost > 0 and ("  ·  est. " .. CW.Money(cost)) or "")))
  else
    UI.Fit(sf.sum, "Nothing to buy right now")
  end
  local n = math.min(#lines, S_FIT)
  shopOffset = math.max(0, math.min(shopOffset, #lines - n))
  sf:SetHeight(-S_TOP + n * ROW_H + S_BOTTOM + (n == 0 and 0 or 4))
  for i = 1, n do
    local line = lines[i + shopOffset]
    local r = shopRows[i] or MakeShopRow(i)
    r.line = line
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    if line.head then
      r.head:Show()
      SetColor(r.head, T.faint)
      UI.Fit(r.head, line.head)
      r.icon:Hide() r.name:Hide() r.n:Hide() r.cost:Hide() r.mark:Hide()
      r:EnableMouse(false)
    else
      local row = line.row
      r.head:Hide()
      r.icon:Show() r.name:Show() r.n:Show() r.cost:Show()
      r:EnableMouse(true)
      r.icon:Set(CW.ItemIcon(row.id))
      local over = row.done or row.none or row.skip
      SetColor(r.name, over and T.dim or (row == next and T.accent or T.text))
      UI.Fit(r.name, CW.ItemName(row.id))
      SetColor(r.n, row.few and not row.done and T.warn or (over and T.dim or T.text))
      UI.Fit(r.n, row.none and "" or tostring(row.n))
      if row.none then
        SetColor(r.cost, T.bad)
        UI.Fit(r.cost, "none")
      elseif row.kind == "list" or row.kind == "sell" then
        SetColor(r.cost, T.dim)
        UI.Fit(r.cost, row.skip and "vendor" or "to list")
      else
        SetColor(r.cost, over and T.dim or T.text)
        UI.Fit(r.cost, row.cost and CW.Money(row.cost) or "?")
      end
      r.mark:SetShown(row.done and true or false)
      Paint(r.mark, T.accent)
    end
    r:Show()
  end
  for i = n + 1, #shopRows do shopRows[i]:Hide() end
end

function UI.Show() if f then f:Show() end end

-- The ON/OFF button and the minimap button, as the switch is now.
function UI.SyncOnOff()
  if head and head.onOff then
    local on = CW.On()
    head.onOff:SetOn(on)
    head.onOff:SetLabel(on and "ON" or "OFF")
  end
  if UI.Minimap then pcall(UI.Minimap) end
end

-- Turned off: every Craftwright window and marker away.
function UI.HideAll()
  for _, w in ipairs({ f, opts, menu, sf, pf, mf, logF }) do if w and w.Hide then w:Hide() end end
  if UI.UnmarkPlate then UI.UnmarkPlate() end
  if UI.HideArrow then UI.HideArrow() end
  if Kit.ThemesShown() then Kit.ShowThemes() end
end

-- The minimap button: left click the window (as the key does), right click on or off, drag to move it.
local mini
function UI.Minimap()
  if not mini then
    mini = Kit.MinimapButton({
      -- an anvil, the game's own round minimap art (file 136465 in this client), for crafting
      name = "CraftwrightMinimapButton", letter = "C", icon = "Interface\\Minimap\\Tracking\\Repair", angle = 230,
      store = function() return CW.DB() end,
      onLeft = function() Craftwright_Toggle() end,
      onRight = function() CW.SetOn(not CW.On()) end,
      tip = function(tt)
        tt:SetText("Craftwright" .. (CW.On() and "" or " (off)"), 1, 1, 1)
        if S.prof and S.rank then
          tt:AddLine(S.prof.skill .. " " .. S.rank .. (S.target and (" of " .. S.target) or ""), T.dim[1], T.dim[2], T.dim[3])
        end
        local ok, a = pcall(CW.Action)
        if ok and a and a.label and CW.On() then tt:AddLine("Next: " .. a.label, T.dim[1], T.dim[2], T.dim[3]) end
        tt:AddLine("Left click: open the plan", T.faint[1], T.faint[2], T.faint[3])
        tt:AddLine("Right click: turn on or off", T.faint[1], T.faint[2], T.faint[3])
        tt:AddLine("Drag: move around the minimap", T.faint[1], T.faint[2], T.faint[3])
      end,
    })
  end
  if mini then mini:Sync() end
end
function UI.Hide() if f then f:Hide() end end
function UI.Shown() return f and f:IsShown() or false end

---------------------------------------------------------------------------------------------------------------------
-- The arrow: which way the vendor is, and how far. Drawn from three lines, so it needs no art.

local arrow
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

local function ArrowLine(parent, w)
  local t = parent:CreateTexture(nil, "ARTWORK")
  Paint(t, T.accent, 1)
  t:SetSize(w, 3)
  return t
end

local function Place(t, x, y, rot)
  t:ClearAllPoints()
  t:SetPoint("CENTER", arrow.area, "CENTER", x, y)
  if t.SetRotation then t:SetRotation(rot) end
end

local function UpdateArrow()
  local r = S.route
  if not r then arrow:Hide() return end
  local d, rel = CW.RouteVector()
  UI.Fit(arrow.name, r.name .. (r.sub and (" <" .. r.sub .. ">") or ""))
  local here = d and d < 6
  local c = here and T.good or T.accent
  for _, t in ipairs({ arrow.shaft, arrow.h1, arrow.h2 }) do Paint(t, c, 1) end
  if rel and not here then
    for _, t in ipairs({ arrow.shaft, arrow.h1, arrow.h2 }) do t:Show() end
    local ux, uy = -math.sin(rel), math.cos(rel)   -- on screen: up is the way you face
    local phi = atan2(uy, ux)
    local tipX, tipY = ux * 15, uy * 15
    Place(arrow.shaft, 0, 0, phi)
    for i, side in ipairs({ 1, -1 }) do
      local psi = phi + math.pi + side * math.pi / 4
      Place(i == 1 and arrow.h1 or arrow.h2, tipX + 7 * math.cos(psi), tipY + 7 * math.sin(psi), psi)
    end
  else
    for _, t in ipairs({ arrow.shaft, arrow.h1, arrow.h2 }) do t:SetShown(here or false) end
    if here then
      Place(arrow.shaft, 0, 0, 0) Place(arrow.h1, 0, 0, math.pi / 2) arrow.h2:Hide()
    end
  end
  SetColor(arrow.dist, here and T.good or T.dim)
  if here then UI.Fit(arrow.dist, "You're there. Talk to them.")
  elseif d then UI.Fit(arrow.dist, CW.DistanceText(d) .. "  ·  click to stop")
  else UI.Fit(arrow.dist, "In " .. CW.MapName(r.uiMap) .. "  ·  click to stop") end
end

function UI.ShowArrow()
  if not arrow then
    arrow = CreateFrame("Button", "CraftwrightArrow", UIParent)
    arrow:SetSize(230, 84)
    arrow:SetPoint("TOP", UIParent, "TOP", 0, -110)
    arrow:SetFrameStrata("HIGH")
    arrow:SetClampedToScreen(true)
    arrow:SetMovable(true)
    arrow:EnableMouse(true)
    arrow:RegisterForDrag("LeftButton")
    arrow:SetScript("OnDragStart", arrow.StartMoving)
    arrow:SetScript("OnDragStop", arrow.StopMovingOrSizing)
    arrow.bg = Fill(arrow, "BACKGROUND", T.bg, 0.75)
    Border(arrow, T.line)
    arrow.area = CreateFrame("Frame", nil, arrow)
    arrow.area:SetSize(44, 44)
    arrow.area:SetPoint("TOP", 0, -4)
    arrow.shaft = ArrowLine(arrow.area, 30)
    arrow.h1 = ArrowLine(arrow.area, 14)
    arrow.h2 = ArrowLine(arrow.area, 14)
    arrow.name = Text(arrow, "GameFontNormal", 220, "CENTER", T.text)
    arrow.name:SetPoint("TOP", 0, -50)
    arrow.dist = Text(arrow, "GameFontHighlightSmall", 220, "CENTER", T.dim)
    arrow.dist:SetPoint("TOP", 0, -66)
    arrow:SetScript("OnClick", function() CW.EndRoute(true) end)
    arrow:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:SetText("Craftwright", T.accent[1], T.accent[2], T.accent[3])
      Line("The distance is a straight line: addons can't see walking paths. They get an orange arrow over their head "
        .. "once their nameplate shows (friendly nameplates are on until you get there).", T.dim)
      Line("Drag to move. Click to stop.", T.dim)
      GameTooltip:Show()
    end)
    arrow:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local acc = 0
    arrow:SetScript("OnUpdate", function(_, elapsed)
      acc = acc + elapsed
      if acc < 0.05 then return end
      acc = 0
      UpdateArrow()
    end)
  end
  arrow:Show()
  UpdateArrow()
end

function UI.HideArrow() if arrow then arrow:Hide() end end

-- Over the vendor's nameplate: a big arrow pointing down at them, bobbing so the eye finds it.
local marker
function UI.MarkPlate(plate, name)
  if not marker then
    marker = CreateFrame("Frame", "CraftwrightPlateMarker", UIParent)
    -- a down arrow: a shaft, and a "V" under it whose point is the arrow's tip
    marker:SetSize(48, 64)
    marker:SetFrameStrata("HIGH")
    local c = T.accent
    local shaft = marker:CreateTexture(nil, "ARTWORK")
    Paint(shaft, c, 1)
    shaft:SetSize(7, 34)
    shaft:SetPoint("TOP", 0, -2)
    for _, side in ipairs({ -1, 1 }) do
      local h = marker:CreateTexture(nil, "ARTWORK")
      Paint(h, c, 1)
      h:SetSize(7, 26)
      -- left stroke "" and right stroke "/", meeting at the bottom
      h:SetPoint("BOTTOM", side * 8, 6)
      if h.SetRotation then h:SetRotation(side * math.pi / 4) end
    end
    local t = 0
    marker:SetScript("OnUpdate", function(self, elapsed)
      t = t + elapsed
      local p = self.plate
      if not (p and p:IsShown()) then self:Hide() return end
      self:ClearAllPoints()
      self:SetPoint("BOTTOM", p, "TOP", 0, 4 + 6 * math.abs(math.sin(t * 3)))
    end)
  end
  marker.plate = plate
  marker:Show()
end

function UI.UnmarkPlate() if marker then marker.plate = nil marker:Hide() end end

---------------------------------------------------------------------------------------------------------------------
-- A tab on the profession window and the auction house that opens Craftwright.

local tabs = {}
local function Tab(parent)
  if not parent or tabs[parent] then return end
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(34, 34)
  b:SetPoint("TOPLEFT", parent, "TOPRIGHT", 2, -70)
  b:SetClampedToScreen(true)
  Fill(b, "BACKGROUND", T.head)
  Border(b, T.accent)
  b.hi = Fill(b, "HIGHLIGHT", { 1, 1, 1 }, 0.1)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", 4, -4) b.icon:SetPoint("BOTTOMRIGHT", -4, 4)
  b.icon:SetTexture(136241)
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b:SetScript("OnClick", function() Craftwright_Toggle() end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Craftwright", T.accent[1], T.accent[2], T.accent[3])
    Line("Level this profession the cheap way.", T.dim)
    if not CW.On() then Line("Craftwright is off. /craft on to turn it on.", T.warn) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  tabs[parent] = b
end

function UI.Attach()
  Tab(_G.ProfessionsFrame or _G.TradeSkillFrame)
  Tab(_G.AuctionHouseFrame or _G.AuctionFrame)
end

local att = CreateFrame("Frame")
att:RegisterEvent("AUCTION_HOUSE_SHOW")
att:RegisterEvent("TRADE_SKILL_SHOW")
att:SetScript("OnEvent", function() if CW.ready then C_Timer.After(0, UI.Attach) end end)

---------------------------------------------------------------------------------------------------------------------
-- Debug log: a box you can select and copy from.

function UI.ShowLog()
  if not logF then
    logF = CreateFrame("Frame", "CraftwrightLog", UIParent)
    logF:SetSize(560, 380)
    logF:SetPoint("CENTER")
    logF:SetFrameStrata("DIALOG")
    logF:SetClampedToScreen(true)
    logF:SetMovable(true)
    logF:EnableMouse(true)
    logF:RegisterForDrag("LeftButton")
    logF:SetScript("OnDragStart", logF.StartMoving)
    logF:SetScript("OnDragStop", logF.StopMovingOrSizing)
    Fill(logF, "BACKGROUND", T.bg)
    Border(logF, T.line)
    -- the header band, with the accent bar
    local band = CreateFrame("Frame", nil, logF)
    band:SetPoint("TOPLEFT") band:SetPoint("TOPRIGHT")
    band:SetHeight(26)
    Fill(band, "BACKGROUND", T.head)
    Kit.Accent(band)
    table.insert(UISpecialFrames, "CraftwrightLog")
    local title = Text(logF, "GameFontNormalSmall", 400, "LEFT", T.accent)
    title:SetPoint("TOPLEFT", 12, -7)
    UI.Fit(title, "CRAFTWRIGHT LOG  (Ctrl+A, Ctrl+C to copy)")
    local close = GlyphButton(logF, "close")
    close:SetPoint("TOPRIGHT", -3, -2)
    close:SetScript("OnClick", function() logF:Hide() end)
    local ok, sf = pcall(CreateFrame, "ScrollFrame", "CraftwrightLogScroll", logF, "UIPanelScrollFrameTemplate")
    if not ok then sf = CreateFrame("ScrollFrame", nil, logF) end
    sf:SetPoint("TOPLEFT", 12, -34)
    sf:SetPoint("BOTTOMRIGHT", -32, 12)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetFontObject(Font("GameFontHighlightSmall"))
    eb:SetWidth(510)
    eb:SetScript("OnEscapePressed", function() logF:Hide() end)
    sf:SetScrollChild(eb)
    logF.eb = eb
  end
  logF.eb:SetText(table.concat(CW.LogLines(), "\n"))
  logF:Show()
  logF.eb:SetFocus()
  logF.eb:HighlightText()
end
