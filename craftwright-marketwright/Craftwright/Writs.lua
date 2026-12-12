-- Craftsman's Writs, the other way round from Marketwright's Writ tab: every writ, and the cheapest way to fill it.
-- The owner, 10 Dec 2026: "a list of all writs and the cheapest thing we could fill them with. i think this is a good
-- add on for CW". Each writ wants 1 of an item (Marketwright.Writs): buy it (the lowest listing, or a vendor's price),
-- or craft it (the cheapest recipe, its materials bought: Craftwright.Profit.CraftCost), when you, your characters or a
-- guildmate knows a recipe for it. Beside it, what the writ itself sells for and how many a day (the Forge's).
--
--   Craftwright.Writs.Rows()   every writ's row, cheapest to fill first
--   Craftwright.Writs.Show()   the window (/craft writs, or Writs in the crafts window)
local _, CW = ...
local WR = {}
CW.Writs = WR

local function MW() return rawget(_G, "Marketwright") end

-- Who knows a recipe for an item: you first, then your characters, then a guildmate. nil when nobody does; the second
-- value: whether any recipe makes it at all; the third: its recipes someone knows, { [spell] = true }.
-- crafters (optional): CW.Profit.Crafters("guild"), read once for a whole list.
function WR.Who(item, crafters)
  local K = CW.Book and CW.Book.Known
  local spells = K and K.Makers and K.Makers(item) or {}
  if #spells == 0 then return nil, false end
  local best
  local known = {}
  for _, c in ipairs(crafters or CW.Profit.Crafters("guild")) do
    for _, sp in ipairs(spells) do
      if c.known and c.known[sp] then
        known[sp] = true
        local rank = c.me and 1 or (c.mine and 2 or 3)
        if not best or rank < best.rank then best = { name = c.name, me = c.me, mine = c.mine, rank = rank } end
      end
    end
  end
  return best, true, known
end

-- One writ: { want, item, writ, buy, buyFrom ("ah", "vendor"), craft, who, recipe (any recipe makes it), cost (the
-- cheapest way), how ("buy", "craft"), writPrice, writSold }. craft: the cheapest recipe someone you know has; with
-- nobody, the cheapest of any (shown greyed, never the way picked).
-- crafters, forge (optional): CW.Profit.Crafters("guild") and Marketwright.ForgeItems(), read once for a whole list.
function WR.Row(w, crafters, forge)
  local r = { want = w.want, item = w.item, writ = w.writ }
  local mw = MW()
  if w.item then
    local ok, low, listed = pcall(mw.Item, w.item)
    if ok and low and (listed or 0) > 0 then r.buy, r.buyFrom = low, "ah" end
    local v = CW.Vendor(w.item)
    if v and (not r.buy or v <= r.buy) then r.buy, r.buyFrom = v, "vendor" end
    local known
    r.who, r.recipe, known = WR.Who(w.item, crafters)
    r.craft = CW.Profit.CraftCost(w.item, r.who and known or nil)
  end
  if r.buy then r.cost, r.how = r.buy, "buy" end
  if r.craft and r.who and (not r.cost or r.craft < r.cost) then r.cost, r.how = r.craft, "craft" end
  if w.writ and mw.ForgeItems then
    local items = forge or mw.ForgeItems()
    local e = items and items[w.writ]
    r.writPrice = type(e) == "table" and tonumber(e.typ) or nil
    r.writSold = mw.ForgeSold and mw.ForgeSold(w.writ) or nil
  end
  return r
end

function WR.Rows()
  local mw = MW()
  if not (mw and mw.Writs and mw.Writs.All) then return {} end
  local out = {}
  -- read once for the list, not once a writ (each is a copy of every character's recipes, or the Forge's whole table)
  local crafters = CW.Profit.Crafters("guild")
  local forge = mw.ForgeItems and mw.ForgeItems() or nil
  for _, w in ipairs(mw.Writs.All()) do out[#out + 1] = WR.Row(w, crafters, forge) end
  table.sort(out, function(a, b)
    if (a.cost ~= nil) ~= (b.cost ~= nil) then return a.cost ~= nil end
    if a.cost and a.cost ~= b.cost then return a.cost < b.cost end
    return a.want < b.want
  end)
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- The window

local Kit = Marketwright.Kit
local T = Kit.T
local Text, Fill, Border, Tex = Kit.Text, Kit.Fill, Kit.Border, Kit.Tex
local P, W, ROW_H, SHOWN = 12, 640, 18, 22
local COLS = {   -- heading, key, width, justify
  { "WRIT WANTS", "want", 190, "LEFT" }, { "BUY", "buy", 70, "RIGHT" }, { "CRAFT", "craft", 70, "RIGHT" },
  { "WHO CRAFTS", "who", 96, "LEFT" }, { "WRIT SELLS", "writ", 80, "RIGHT" }, { "A DAY", "day", 50, "RIGHT" },
}
local wf
WR.offset = 0

local function Money(c) return CW.Money(math.floor(c + 0.5)) end

local function Tip(self)
  local r = self.row
  if not r then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText(r.want, 1, 1, 1)
  local function Line(s, c) GameTooltip:AddLine(s, c[1], c[2], c[3], true) end
  Line(r.buy and ("Buy: " .. Money(r.buy) .. (r.buyFrom == "vendor" and " at a vendor." or " on the auction house.")) or "Buy: none listed.", T.dim)
  if r.craft then
    Line("Craft: " .. Money(r.craft) .. " in materials." .. (r.who and "" or " Nobody you know has the recipe."), r.who and T.dim or T.faint)
  elseif r.recipe then
    Line("Craft: materials not all priced.", T.faint)
  end
  if r.writPrice then Line("The writ sells for " .. Money(r.writPrice) .. (r.writSold and (", est. " .. math.floor(r.writSold + 0.5) .. " a day.") or "."), T.dim) end
  Line("Click: its page, on the Writ tab.", T.accent)
  GameTooltip:Show()
end

local function Build()
  wf = CreateFrame("Frame", "CraftwrightWrits", UIParent)
  wf:SetSize(W, 92 + SHOWN * ROW_H + 12)
  wf:SetFrameStrata("HIGH")
  wf:SetToplevel(true)
  wf:SetClampedToScreen(true)
  wf:SetMovable(true)
  wf:EnableMouse(true)
  wf:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  wf:Hide()
  Fill(wf, "BACKGROUND", T.bg)
  Border(wf, T.line)
  if UISpecialFrames then table.insert(UISpecialFrames, "CraftwrightWrits") end
  local head = CreateFrame("Frame", nil, wf)
  head:SetPoint("TOPLEFT") head:SetPoint("TOPRIGHT")
  head:SetHeight(36)
  Fill(head, "BACKGROUND", T.head)
  Kit.Accent(head)
  head:EnableMouse(true)
  head:RegisterForDrag("LeftButton")
  head:SetScript("OnDragStart", function() wf:StartMoving() end)
  head:SetScript("OnDragStop", function() wf:StopMovingOrSizing() end)
  wf.title = Text(head, "GameFontHighlight", 300, "LEFT", T.text)
  wf.title:SetPoint("LEFT", P, 0)
  Kit.Fit(wf.title, "Craftsman's Writs")
  local close = Kit.Glyph(head, "close")
  close:SetPoint("RIGHT", -8, 0)
  close.tip = "Close"
  close:SetScript("OnClick", function() wf:Hide() end)
  wf.sub = Text(wf, "GameFontHighlightSmall", W - 2 * P, "LEFT", T.dim)
  wf.sub:SetPoint("TOPLEFT", P, -46)
  wf.heads = {}
  local x = P
  for i, c in ipairs(COLS) do
    local h = Text(wf, "GameFontNormalSmall", c[3], c[4], T.faint)
    h:SetPoint("TOPLEFT", x, -68)
    Kit.Fit(h, c[1])
    wf.heads[i] = h
    c.x = x
    x = x + c[3] + 8
  end
  wf.rows = {}
  for i = 1, SHOWN do
    local b = CreateFrame("Button", nil, wf)
    b:SetPoint("TOPLEFT", P, -86 - (i - 1) * ROW_H)
    b:SetSize(W - 2 * P, ROW_H)
    b.hl = Tex(b, "BACKGROUND", T.panel)
    b.hl:SetAllPoints() b.hl:Hide()
    b.cells = {}
    for k, c in ipairs(COLS) do
      local fs = Text(b, "GameFontHighlightSmall", c[3], c[4], T.text)
      fs:SetPoint("LEFT", c.x - P, 0)
      b.cells[c[2]] = fs
    end
    b:SetScript("OnEnter", function(self) self.hl:Show() Tip(self) end)
    b:SetScript("OnLeave", function(self) self.hl:Hide() GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self)
      local r = self.row
      local mw = MW()
      local id = r and (r.item or r.writ)
      if id and mw and mw.Charts then mw.Charts.Show(id, nil, "writ") end
    end)
    wf.rows[i] = b
  end
  wf:EnableMouseWheel(true)
  wf:SetScript("OnMouseWheel", function(_, d)
    WR.offset = math.max(0, math.min(WR.offset - d * 3, math.max(0, #(wf.list or {}) - SHOWN)))
    WR.Render()
  end)
end

local function Set(fs, text, color) Kit.Fit(fs, text) fs.color = color Kit.Ink(fs, color) end

function WR.Render()
  if not wf then return end
  local list = wf.list or {}
  Kit.Fit(wf.sub, #list .. " writs, 1 each. Cheapest to fill first: green is the cheaper way.")
  for i, b in ipairs(wf.rows) do
    local r = list[i + WR.offset]
    b.row = r
    b:SetShown(r ~= nil)
    if r then
      local c = b.cells
      local icon = r.item and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(r.item)
      Set(c.want, (icon and ("|T" .. icon .. ":14|t ") or "") .. r.want, r.cost and T.text or T.faint)
      Set(c.buy, r.buy and (Money(r.buy) .. (r.buyFrom == "vendor" and " v" or "")) or "-",
        r.how == "buy" and T.good or (r.buy and T.dim or T.faint))
      Set(c.craft, r.craft and Money(r.craft) or (r.recipe and "?" or "-"),
        r.how == "craft" and T.good or (r.craft and r.who and T.dim or T.faint))
      local who = r.who and (r.who.me and "You" or (r.who.name:gsub("%-.*$", ""))) or (r.recipe and "nobody" or "")
      Set(c.who, who, r.who and (r.who.me and T.good or (r.who.mine and T.text or T.blue)) or T.faint)
      Set(c.writ, r.writPrice and Money(r.writPrice) or "-", r.writPrice and T.text or T.faint)
      Set(c.day, r.writSold and tostring(math.floor(r.writSold + 0.5)) or "-", r.writSold and T.text or T.faint)
    end
  end
end

function WR.Show()
  if not wf then Build() end
  wf:SetScale(CW.DB().scale or 1)
  wf.list = WR.Rows()
  WR.offset = 0
  wf:Show()
  wf:Raise()
  WR.Render()
end

function WR.Shown() return wf and wf:IsShown() or false end
WR.Frame = function() return wf end
