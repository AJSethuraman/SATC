-- The guild add-ons' shared look: one theme (two colours, the rest fixed or worked out from them), the colour table
-- every window paints from, and the pieces windows are built of. A theme change repaints everything at once: every
-- colour set through Kit.Paint (textures) or Kit.Ink (text) is remembered, with the colour table it came from, and
-- those tables change in place.
--
-- THE MASTER COPY is guild-addons/kit/Kit.lua. Each add-on carries a copy, byte for byte, so it works on its own;
-- guild-addons/tests/test_kit_copies.py fails if a copy drifts. Change the master, then copy it into every add-on.
-- Nothing in here names an add-on: the game passes the add-on's name in, and the add-on binds its own saved theme.
--
--   <AddOn>Kit (a global, e.g. DezzStreakKit), and ns.Kit in the add-on's own namespace
--   Kit.Bind{ get, set, log, scales }   where the add-on keeps its theme: get() -> name, main, accent;
--                                       set(name, main, accent) saves it; log(text) for repaint errors (optional);
--                                       scales() -> the saved table window sizes go in (optional, for ScaleGrip)
--   Kit.T                               the colours (bg, head, panel, panel2, line, ink, text, dim, faint, accent, ...)
--   Kit.Paint(tex, c, a)                colour a texture (remembered); Kit.Ink(fontString, c, a) for text
--   Kit.Tex / Fill / Border / SetBorder / Text / Fit / FitShrink / Width / Button / Tab / Link / Glyph / Check
--   Kit.Accent(frame)                   the 3px accent bar down a header's left edge
--   Kit.Section(parent, label, w)       a muted caps label with a hairline after it
--   Kit.Window(name, w, h, title)       a flat window with a header, dragged by it, closed with Esc
--   Kit.Confirm(o)                      asks before something that can't be undone (every reset)
--   Kit.ScaleGrip(frame, key)           a corner that makes the whole window bigger or smaller, kept for next time
--   Kit.SetTheme(name [, main, accent]) "Forge" ... or "Custom" with two hex colours; saved
--   Kit.Load()                          at login: the saved theme (a dropped one by its nearest pick)
--   Kit.OnTheme(fn)                     fn() after each theme change
--   Kit.ShowThemes(owner)               the theme picker, beside owner
--   Kit.MinimapButton(o)                a round button on the minimap's edge
local ADDON, ns = ...
local Kit = {}
if type(ns) == "table" then ns.Kit = Kit end
if type(ADDON) == "string" then _G[ADDON .. "Kit"] = Kit end
Kit.ADDON = ADDON

local host = {}
function Kit.Bind(o) host = o or {} end

---------------------------------------------------------------------------------------------------------------------
-- Colours

local function Hex(h)
  h = tostring(h or ""):gsub("^%s*#?", ""):gsub("%s*$", "")
  if not h:match("^%x%x%x%x%x%x$") then return nil end
  return tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255
end
Kit.Hex = Hex

local function ToHex(r, g, b)
  local function c(v) return math.floor(math.max(0, math.min(1, v)) * 255 + 0.5) end
  return ("#%02X%02X%02X"):format(c(r), c(g), c(b))
end
Kit.ToHex = ToHex

local function ToHSL(r, g, b)
  local mx, mn = math.max(r, g, b), math.min(r, g, b)
  local l = (mx + mn) / 2
  if mx == mn then return 0, 0, l end
  local d = mx - mn
  local s = l > 0.5 and d / (2 - mx - mn) or d / (mx + mn)
  local h
  if mx == r then h = (g - b) / d + (g < b and 6 or 0)
  elseif mx == g then h = (b - r) / d + 2
  else h = (r - g) / d + 4 end
  return h / 6, s, l
end
Kit.ToHSL = ToHSL

local function FromHSL(h, s, l)
  if s == 0 then return l, l, l end
  local function hue(p, q, t)
    if t < 0 then t = t + 1 end
    if t > 1 then t = t - 1 end
    if t < 1 / 6 then return p + (q - p) * 6 * t end
    if t < 1 / 2 then return q end
    if t < 2 / 3 then return p + (q - p) * (2 / 3 - t) * 6 end
    return p
  end
  local q = l < 0.5 and l * (1 + s) or l + s - l * s
  local p = 2 * l - q
  return hue(p, q, h + 1 / 3), hue(p, q, h), hue(p, q, h - 1 / 3)
end
Kit.FromHSL = FromHSL

-- The ten themes every guild add-on offers, as the owner picked them on 5 Dec 2026 from the twenty the add-ons had
-- (guild-addons/docs/theme-picker.html). Each keeps exactly the colours it was picked by: the window, side rail,
-- card, raised control and ink (dark text on the accent) are fixed here, not worked out again. MAIN is the swatch,
-- and where a Custom theme starts from.
Kit.THEMES = {
  { name = "Forge", main = "#3B4263", accent = "#FF8C26",
    win = "#0F1117", rail = "#151720", card = "#1D1F2B", raised = "#272A3A", ink = "#0C0E18" },
  { name = "Oxblood and sand", main = "#5A2229", accent = "#E7C9A0",
    win = "#170F10", rail = "#201517", card = "#2B1D1E", raised = "#3A2729", ink = "#180C0D" },
  { name = "Slate and ice", main = "#35424F", accent = "#7CC4F0",
    win = "#0F1317", rail = "#151B20", card = "#1D242B", raised = "#27303A", ink = "#0C1218" },
  { name = "Ink and violet", main = "#2B2B5A", accent = "#9D8CFF",
    win = "#0F0F17", rail = "#151520", card = "#1D1D2B", raised = "#27273A", ink = "#0C0C18" },
  { name = "Jade", main = "#3D5C58", accent = "#2DD4BF",
    win = "#0F1413", rail = "#0B0E0D", card = "#171E1D", raised = "#1F2827", ink = "#0C1817" },
  { name = "Midnight", main = "#2F336A", accent = "#FFB86B",
    win = "#0D0E16", rail = "#090A0F", card = "#141521", raised = "#1B1C2C", ink = "#18120C" },
  { name = "Sunset", main = "#643550", accent = "#FF7A59",
    win = "#150E12", rail = "#0F0A0D", card = "#20161C", raised = "#2A1D25", ink = "#180E0C" },
  { name = "Aurora", main = "#326067", accent = "#7CF29A",
    win = "#0E1415", rail = "#0A0E0F", card = "#151F21", raised = "#1C292C", ink = "#0C180F" },
  { name = "Champagne", main = "#584F41", accent = "#E9CFA0",
    win = "#131210", rail = "#0D0D0B", card = "#1D1B18", raised = "#272520", ink = "#18140C" },
  { name = "Noir", main = "#4C4C4C", accent = "#EDEDED",
    win = "#111111", rail = "#0C0C0C", card = "#1B1B1B", raised = "#242424", ink = "#180C0C" },
}
Kit.DEFAULT = "Forge"
-- names a theme went by before (in any guild add-on, any case), and the one it is now, so an old save still finds one
Kit.RENAMED = {
  default = "Forge", orange = "Forge",
  ["navy and amber"] = "Midnight", ["plum and coral"] = "Sunset", ["deep teal"] = "Jade",
  ["moss and gold"] = "Champagne", ["cocoa and copper"] = "Forge", ["graphite and lime"] = "Aurora",
  crimson = "Sunset", violet = "Ink and violet", frost = "Slate and ice", azure = "Slate and ice",
  ember = "Sunset", rose = "Sunset", gold = "Champagne", venom = "Jade", steel = "Noir",
}
-- quick picks for a custom theme
Kit.CHIPS_MAIN = { "#3B4263", "#5A2229", "#35424F", "#2B2B5A", "#3D5C58", "#4C4C4C" }
Kit.CHIPS_ACCENT = { "#FF8C26", "#E7C9A0", "#7CC4F0", "#9D8CFF", "#2DD4BF", "#FF7A59" }
local MIN_ACCENT_L = 0.45   -- an accent darker than this is lifted, so text and fills in it stay readable

local function Theme(name)
  local key = tostring(name or ""):lower()
  key = (Kit.RENAMED[key] or key):lower()
  for _, t in ipairs(Kit.THEMES) do if t.name:lower() == key then return t end end
  return nil
end
Kit.Theme = Theme

-- A Custom theme's surfaces: MAIN's hue at fixed saturation and lightness, and the accent (lifted when too dark).
-- A grey MAIN gives grey surfaces (no hue to tint with).
function Kit.Derive(main, accent)
  local mr, mg, mb = Hex(main)
  local ar, ag, ab = Hex(accent)
  if not (mr and ar) then return nil end
  local h, ms = ToHSL(mr, mg, mb)
  local tint = ms < 0.05 and 0 or 0.20
  local out = {}
  out.win = { FromHSL(h, tint, 0.075) }
  out.rail = { FromHSL(h, tint, 0.105) }
  out.card = { FromHSL(h, tint, 0.14) }
  out.raised = { FromHSL(h, tint, 0.19) }
  out.ink = { FromHSL(h, tint > 0 and 0.35 or 0, 0.07) }
  local ah, as, al = ToHSL(ar, ag, ab)
  if al < MIN_ACCENT_L then ar, ag, ab = FromHSL(ah, as, MIN_ACCENT_L) end
  out.accent = { ar, ag, ab }
  return out
end

local function C(h, a) local r, g, b = Hex(h) return { r, g, b, a } end
-- The colour table. The surfaces and the accent change with the theme (in place); text and status colours don't.
local T = {
  bg = { 0, 0, 0, 1 }, head = { 0, 0, 0, 1 }, panel = { 0, 0, 0, 1 }, panel2 = { 0, 0, 0, 1 }, ink = { 0, 0, 0, 1 },
  accent = { 1, 0.55, 0.15 }, accentD = { 0.82, 0.41, 0.08 },
  line = { 1, 1, 1, 0.10 },          -- hairlines: white at low opacity
  text = C("#EEEEF3"), dim = C("#B0B3C0"), faint = C("#9195A4"),
  good = C("#6BDB7E"), bad = C("#FF6B61"), blue = C("#84BBFF"), warn = C("#FFCC4D"),
  goodD = { 0.17, 0.55, 0.28 }, warnD = { 0.78, 0.52, 0.06 },
  white = { 1, 1, 1 },
  diff = { optimal = { 1.00, 0.50, 0.25 }, medium = { 1.00, 0.90, 0.20 }, easy = { 0.35, 0.80, 0.35 },
           trivial = { 0.55, 0.55, 0.55 } },
}
Kit.T = T

local function Set(dst, src) dst[1], dst[2], dst[3] = src[1], src[2], src[3] end

---------------------------------------------------------------------------------------------------------------------
-- Painting, remembered

local painted = setmetatable({}, { __mode = "k" })
local themeFns = {}

function Kit.Paint(t, c, a)
  t:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1)
  painted[t] = { c, a, 1 }
end

function Kit.Ink(fs, c, a)
  fs:SetTextColor(c[1], c[2], c[3], a or 1)
  painted[fs] = { c, a, 2 }
end

function Kit.Repaint()
  for o, p in pairs(painted) do
    local c, a = p[1], p[2]
    if p[3] == 1 then o:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1)
    else o:SetTextColor(c[1], c[2], c[3], a or 1) end
  end
  for _, fn in ipairs(themeFns) do
    local ok, err = pcall(fn)
    if not ok and host.log then pcall(host.log, "theme repaint error: " .. tostring(err)) end
  end
end

function Kit.OnTheme(fn) themeFns[#themeFns + 1] = fn end

-- A listed theme's own fixed colours, in the shape Kit.Derive gives.
local function Fixed(t)
  if not (t and t.win) then return nil end
  return { win = { Hex(t.win) }, rail = { Hex(t.rail) }, card = { Hex(t.card) }, raised = { Hex(t.raised) },
           ink = { Hex(t.ink) }, accent = { Hex(t.accent) } }
end

-- Puts a theme's colours into T, in place: everything painted from T takes them at the next repaint.
-- theme: the listed theme being used, or nil for Custom (worked out from main and accent)
local function Use(main, accent, theme)
  local d = Fixed(theme) or Kit.Derive(main, accent)
  if not d then return false end
  Set(T.bg, d.win) Set(T.head, d.rail) Set(T.panel, d.card) Set(T.panel2, d.raised) Set(T.ink, d.ink)
  Set(T.accent, d.accent)
  T.accentD[1], T.accentD[2], T.accentD[3] = d.accent[1] * 0.82, d.accent[2] * 0.82, d.accent[3] * 0.82
  return true
end
Use(Theme(Kit.DEFAULT).main, Theme(Kit.DEFAULT).accent, Theme(Kit.DEFAULT))

local function Saved()
  if not host.get then return nil end
  local ok, name, main, accent = pcall(host.get)
  if not ok then return nil end
  return name, main, accent
end

-- The theme in use: its name, and its two colours.
function Kit.Current()
  local name, main, accent = Saved()
  if name == "Custom" and Hex(main) and Hex(accent) then return "Custom", ToHex(Hex(main)), ToHex(Hex(accent)) end
  local t = Theme(name) or Theme(Kit.DEFAULT)
  return t.name, t.main, t.accent
end

-- Uses and saves a theme: a name from the list, or "Custom" with two hex colours. A bad colour changes nothing.
function Kit.SetTheme(name, main, accent)
  if name == "Custom" then
    if not (Hex(main) and Hex(accent)) then return false end
    main, accent = ToHex(Hex(main)), ToHex(Hex(accent))
  else
    local t = Theme(name)
    if not t then return false end
    name, main, accent = t.name, t.main, t.accent
  end
  if not Use(main, accent, name ~= "Custom" and Theme(name) or nil) then return false end
  if host.set then pcall(host.set, name, main, accent) end
  Kit.Repaint()
  return true
end

-- At login: the saved theme (a dropped or renamed one by the nearest pick), or Forge.
function Kit.Load()
  local saved, smain, saccent = Saved()
  local name, main, accent = Kit.Current()
  -- a dropped name is saved as its pick, so the picker shows it selected
  if saved and saved ~= name and host.set then
    if name == "Custom" then pcall(host.set, name, smain, saccent) else pcall(host.set, name, main, accent) end
  end
  Use(main, accent, name ~= "Custom" and Theme(name) or nil)
  Kit.Repaint()
  return name
end

---------------------------------------------------------------------------------------------------------------------
-- Building blocks

local function Font(name) return _G[name] or _G.GameFontHighlightSmall end
Kit.Font = Font

function Kit.Tex(parent, layer, c, a)
  local t = parent:CreateTexture(nil, layer or "BACKGROUND")
  Kit.Paint(t, c, a)
  return t
end

function Kit.Fill(parent, layer, c, a)
  local t = Kit.Tex(parent, layer, c, a)
  t:SetAllPoints()
  return t
end

function Kit.Border(frame, c, a)
  c = c or T.line
  local e = {}
  local top, bottom, left, right = Kit.Tex(frame, "BORDER", c, a), Kit.Tex(frame, "BORDER", c, a),
    Kit.Tex(frame, "BORDER", c, a), Kit.Tex(frame, "BORDER", c, a)
  top:SetPoint("TOPLEFT") top:SetPoint("TOPRIGHT") top:SetHeight(1)
  bottom:SetPoint("BOTTOMLEFT") bottom:SetPoint("BOTTOMRIGHT") bottom:SetHeight(1)
  left:SetPoint("TOPLEFT") left:SetPoint("BOTTOMLEFT") left:SetWidth(1)
  right:SetPoint("TOPRIGHT") right:SetPoint("BOTTOMRIGHT") right:SetWidth(1)
  e[1], e[2], e[3], e[4] = top, bottom, left, right
  frame.edges = e
end

function Kit.SetBorder(frame, c, a)
  for _, t in ipairs(frame.edges or {}) do Kit.Paint(t, c, a) end
end

-- A line of text in a box of width w: never wraps; shrinks to fit, and is cut with "..." only below 8 point.
function Kit.Text(parent, font, w, justify, c)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  fs:SetFontObject(Font(font))
  fs:SetWordWrap(false)
  if fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(false) end
  fs:SetJustifyH(justify or "LEFT")
  fs:SetJustifyV("MIDDLE")
  fs.boxW = w
  if w then fs:SetWidth(w) end
  fs.color = c or T.text
  Kit.Ink(fs, fs.color)
  return fs
end

-- The whole line's width. GetStringWidth on a box with a set width measures the text already cut, so it is measured
-- on a font string of its own, unbounded.
local measure
function Kit.Width(fs, text)
  if not measure then
    measure = UIParent:CreateFontString(nil, "OVERLAY")
    measure:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", -4000, -4000)
    measure:SetAlpha(0)
    measure:SetWordWrap(false)
  end
  local font, size, flags = fs:GetFont()
  if type(font) == "string" and type(size) == "number" then measure:SetFont(font, size, flags or "")
  else measure:SetFontObject(fs:GetFontObject()) end
  measure:SetText(text)
  local w = measure.GetUnboundedStringWidth and measure:GetUnboundedStringWidth()
  if type(w) ~= "number" then w = measure:GetStringWidth() end
  return type(w) == "number" and w or 0
end

local function Chars(s)
  local t = {}
  for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do t[#t + 1] = ch end
  return t
end

Kit.MIN_SIZE = 8   -- text shrinks to this point size before it is ever cut

-- Sets text in the box: at its own size when it fits, else shrunk a point at a time down to 8 point, and only then
-- cut with "...". Returns what was shown. The size a font string started at is remembered, so shorter text later
-- grows back to it.
function Kit.Fit(fs, text, w)
  text = tostring(text or "")
  w = w or fs.boxW
  local base = fs.fitBase
  if not base then
    local f, s, fl = fs:GetFont()
    if type(f) == "string" and type(s) == "number" then base = { f, s, fl or "" } fs.fitBase = base end
  end
  if base then fs:SetFont(base[1], base[2], base[3]) end
  if not w or Kit.Width(fs, text) <= w then fs:SetText(text) return text end
  if base then
    local s = base[2]
    while s > Kit.MIN_SIZE do
      local tw = Kit.Width(fs, text)
      if tw <= 0 then break end
      s = math.max(Kit.MIN_SIZE, math.min(s - 1, math.floor(s * w / tw)))
      fs:SetFont(base[1], s, base[3])
      if Kit.Width(fs, text) <= w then fs:SetText(text) return text end
    end
  end
  local cs = Chars(text)
  local lo, hi = 0, #cs
  while lo < hi do
    local mid = math.floor((lo + hi + 1) / 2)
    if Kit.Width(fs, table.concat(cs, "", 1, mid) .. "...") <= w then lo = mid else hi = mid - 1 end
  end
  local out = table.concat(cs, "", 1, lo):gsub("[%s%p]+$", "") .. "..."
  fs:SetText(out)
  return out
end

-- Tries each font, largest first; the smallest then shrinks, and is cut only below 8 point.
function Kit.FitShrink(fs, text, fonts, w)
  w = w or fs.boxW
  local have = {}
  for _, name in ipairs(fonts) do if _G[name] then have[#have + 1] = name end end
  fonts = #have > 0 and have or { "GameFontHighlightSmall" }
  for i, name in ipairs(fonts) do
    fs:SetFontObject(Font(name))
    fs.fitBase = nil
    Kit.Ink(fs, fs.color or T.text)
    if i == #fonts or Kit.Width(fs, tostring(text or "")) <= w then return Kit.Fit(fs, text, w) end
  end
end

-- The 3px accent bar down a header's left edge.
function Kit.Accent(frame)
  local t = Kit.Tex(frame, "ARTWORK", T.accent)
  t:SetPoint("TOPLEFT") t:SetPoint("BOTTOMLEFT")
  t:SetWidth(3)
  frame.accentBar = t
  return t
end

-- A small flat button: a raised fill with dim text; on (selected), the accent with dark ink text.
-- kind "ghost": no fill, a hairline and light text (secondary actions). kind "danger": an accent edge and accent
-- text (resets and anything that erases).
function Kit.Button(parent, w, h, label, kind)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, h)
  b.kind = kind
  b.bg = Kit.Fill(b, "BACKGROUND", T.panel2)
  b.hi = Kit.Fill(b, "HIGHLIGHT", T.white, 0.07)
  Kit.Border(b, T.line)
  b.text = Kit.Text(b, "GameFontHighlightSmall", w - 6, "CENTER", T.dim)
  b.text:SetPoint("CENTER", 0, 0)
  Kit.Fit(b.text, label)
  function b:SetLabel(s) Kit.Fit(self.text, s) end
  function b:SetOn(on)
    self.on = on and true or false
    if on then
      Kit.Paint(self.bg, T.accent)
      Kit.SetBorder(self, T.accent)
      self.text.color = T.ink
    elseif self.kind == "ghost" then
      Kit.Paint(self.bg, T.panel2, 0)
      Kit.SetBorder(self, T.line)
      self.text.color = T.text
    elseif self.kind == "danger" then
      Kit.Paint(self.bg, T.panel2, 0)
      Kit.SetBorder(self, T.accent, 0.55)
      self.text.color = T.accent
    else
      Kit.Paint(self.bg, T.panel2)
      Kit.SetBorder(self, T.line)
      self.text.color = T.dim
    end
    Kit.Ink(self.text, self.text.color)
  end
  function b:SetLive(live)
    self:EnableMouse(live)
    self:SetAlpha(live and 1 or 0.45)
  end
  b:SetOn(false)
  return b
end

-- A side-rail tab: no fill and dim text; selected, a raised fill, light text and the 3px accent bar on its left.
function Kit.Tab(parent, w, h, label)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, h)
  b.bg = Kit.Fill(b, "BACKGROUND", T.panel2, 0)
  b.hi = Kit.Fill(b, "HIGHLIGHT", T.white, 0.05)
  b.bar = Kit.Accent(b)
  b.text = Kit.Text(b, "GameFontHighlight", w - 24, "LEFT", T.dim)
  b.text:SetPoint("LEFT", 16, 0)
  Kit.Fit(b.text, label)
  function b:SetLabel(s) Kit.Fit(self.text, s) end
  function b:SetOn(on)
    self.on = on and true or false
    self.bar:SetShown(self.on)
    Kit.Paint(self.bg, T.panel2, self.on and 1 or 0)
    self.text.color = self.on and T.text or T.dim
    Kit.Ink(self.text, self.text.color)
  end
  b:SetOn(false)
  return b
end

-- A text-only link: faint, accent on hover.
function Kit.Link(parent, w, label, justify)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, 14)
  b.text = Kit.Text(b, "GameFontHighlightSmall", w, justify or "RIGHT", T.faint)
  b.text:SetAllPoints()
  Kit.Fit(b.text, label)
  b:SetScript("OnEnter", function(self) Kit.Ink(self.text, T.accent) end)
  b:SetScript("OnLeave", function(self) Kit.Ink(self.text, self.text.color) end)
  return b
end

-- Header glyph buttons (close, menu, fold), drawn from lines so they need no art, on a raised square.
function Kit.Glyph(parent, kind)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(22, 22)
  b.bg = Kit.Fill(b, "BACKGROUND", T.panel2)
  b.hi = Kit.Fill(b, "HIGHLIGHT", T.white, 0.08)
  local function line(w, x, y, rot)
    local t = Kit.Tex(b, "ARTWORK", T.dim)
    t:SetSize(w, 2)
    t:SetPoint("CENTER", x or 0, y or 0)
    if rot and t.SetRotation then t:SetRotation(rot) end
    return t
  end
  b.lines = {}
  if kind == "close" then
    b.lines = { line(11, 0, 0, math.rad(45)), line(11, 0, 0, math.rad(-45)) }
  elseif kind == "menu" then
    b.lines = { line(10, 0, 3), line(10, 0, 0), line(10, 0, -3) }
  elseif kind == "fold" then
    b.lines = { line(10, 0, 0), line(10, 0, 0, math.rad(90)) }
    function b:SetFolded(folded) self.lines[2]:SetShown(folded) end
  end
  b:SetScript("OnEnter", function(self)
    for _, t in ipairs(self.lines) do Kit.Paint(t, T.accent) end
    if self.tip then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(self.tip, 1, 1, 1)
      if self.tipLine then GameTooltip:AddLine(self.tipLine, T.dim[1], T.dim[2], T.dim[3], true) end
      GameTooltip:Show()
    end
  end)
  b:SetScript("OnLeave", function(self)
    for _, t in ipairs(self.lines) do Kit.Paint(t, T.dim) end
    GameTooltip:Hide()
  end)
  return b
end

-- A checkbox row: a 14px box (hairline; the accent with a dark tick when on) and its label. The whole row clicks.
-- get() says whether it's on; set(on) changes it.
function Kit.Check(parent, w, label, get, set)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, 20)
  b.box = CreateFrame("Frame", nil, b)
  b.box:SetSize(14, 14)
  b.box:SetPoint("LEFT", 0, 0)
  b.box.bg = Kit.Fill(b.box, "BACKGROUND", T.bg)
  Kit.Border(b.box, T.line)
  b.box.fill = Kit.Fill(b.box, "ARTWORK", T.accent)
  -- the tick: two short strokes in the ink colour
  b.box.t1 = Kit.Tex(b.box, "OVERLAY", T.ink)
  b.box.t1:SetSize(5, 2)
  b.box.t1:SetPoint("CENTER", -2, -1)
  if b.box.t1.SetRotation then b.box.t1:SetRotation(math.rad(-45)) end
  b.box.t2 = Kit.Tex(b.box, "OVERLAY", T.ink)
  b.box.t2:SetSize(8, 2)
  b.box.t2:SetPoint("CENTER", 2, 1)
  if b.box.t2.SetRotation then b.box.t2:SetRotation(math.rad(45)) end
  b.text = Kit.Text(b, "GameFontHighlightSmall", w - 22, "LEFT", T.text)
  b.text:SetPoint("LEFT", 22, 0)
  Kit.Fit(b.text, label)
  b.hi = Kit.Fill(b, "HIGHLIGHT", T.white, 0.04)
  function b:Sync()
    local on = get() and true or false
    self.box.fill:SetShown(on) self.box.t1:SetShown(on) self.box.t2:SetShown(on)
    Kit.SetBorder(self.box, on and T.accent or T.line)
  end
  b:SetScript("OnClick", function(self)
    set(not get())
    self:Sync()
  end)
  b:Sync()
  return b
end

-- A section label: small muted caps, then a hairline to the end of the column.
function Kit.Section(parent, label, w)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w, 16)
  f.text = Kit.Text(f, "GameFontNormalSmall", w, "LEFT", T.faint)
  f.text:SetPoint("LEFT", 0, 0)
  Kit.Fit(f.text, label:upper())
  local tw = math.min(w - 8, Kit.Width(f.text, label:upper()))
  f.line = Kit.Tex(f, "ARTWORK", T.line)
  f.line:SetHeight(1)
  f.line:SetPoint("LEFT", tw + 8, 0)
  f.line:SetPoint("RIGHT", 0, 0)
  return f
end

-- A tooltip on hover: a title and lines (each { text, colour } or text).
function Kit.Tip(frame, title, lines)
  frame:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(type(title) == "function" and title() or title, 1, 1, 1)
    local ls = type(lines) == "function" and lines() or lines or {}
    for _, l in ipairs(ls) do
      local text, c = l, T.dim
      if type(l) == "table" then text, c = l[1], l[2] or T.dim end
      GameTooltip:AddLine(text, c[1], c[2], c[3], true)
    end
    GameTooltip:Show()
  end)
  frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- A window: the window colour, a hairline edge, a header in the rail colour with the accent bar, a title and a close
-- button; dragged by its header, clamped to the screen, closed with Esc.
function Kit.Window(name, w, h, title)
  local f = CreateFrame("Frame", name, UIParent)
  f:SetSize(w, h)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:Hide()
  Kit.Fill(f, "BACKGROUND", T.bg)
  Kit.Border(f, T.line)
  if name and UISpecialFrames then table.insert(UISpecialFrames, name) end
  local head = CreateFrame("Frame", nil, f)
  head:SetPoint("TOPLEFT") head:SetPoint("TOPRIGHT")
  head:SetHeight(34)
  Kit.Fill(head, "BACKGROUND", T.head)
  Kit.Accent(head)
  head:EnableMouse(true)
  head:RegisterForDrag("LeftButton")
  head:SetScript("OnDragStart", function() f:StartMoving() end)
  head:SetScript("OnDragStop", function() f:StopMovingOrSizing() if f.OnMoved then f:OnMoved() end end)
  f.head = head
  if title then
    f.title = Kit.Text(head, "GameFontNormalSmall", w - 60, "LEFT", T.accent)
    f.title:SetPoint("LEFT", 12, 0)
    Kit.Fit(f.title, title:upper())
  end
  f.close = Kit.Glyph(head, "close")
  f.close:SetPoint("RIGHT", -6, 0)
  f.close.tip = "Close"
  f.close:SetScript("OnClick", function() f:Hide() end)
  return f
end

---------------------------------------------------------------------------------------------------------------------
-- Asking first: o = { title, lines = { what it erases, ..., what it keeps }, yes = "Reset session", onYes }.
-- One box per add-on, reused; Esc or Cancel changes nothing.

local confirm
function Kit.Confirm(o)
  if not confirm then
    confirm = Kit.Window((ADDON or "GuildKit") .. "Confirm", 380, 150, "")
    confirm:SetFrameStrata("FULLSCREEN_DIALOG")
    confirm:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    confirm.lines = {}
    for i = 1, 4 do
      local l = Kit.Text(confirm, "GameFontHighlightSmall", 356, "LEFT", i == 1 and T.text or T.dim)
      l:SetPoint("TOPLEFT", 12, -44 - (i - 1) * 18)
      confirm.lines[i] = l
    end
    confirm.yes = Kit.Button(confirm, 150, 24, "", "danger")
    confirm.yes:SetPoint("BOTTOMRIGHT", -12, 12)
    confirm.no = Kit.Button(confirm, 80, 24, "Cancel")
    confirm.no:SetPoint("RIGHT", confirm.yes, "LEFT", -8, 0)
    confirm.no:SetScript("OnClick", function() confirm:Hide() end)
  end
  Kit.Fit(confirm.title, tostring(o.title or "Are you sure?"):upper())
  for i, l in ipairs(confirm.lines) do Kit.Fit(l, o.lines and o.lines[i] or "") end
  confirm.yes:SetLabel(o.yes or "Yes")
  confirm.yes:SetScript("OnClick", function()
    confirm:Hide()
    if o.onYes then o.onYes() end
  end)
  confirm:Show()
  return confirm
end

---------------------------------------------------------------------------------------------------------------------
-- A corner to drag: the whole window bigger or smaller, its top left staying put, and kept for next time in the
-- host's scales() table under key (without one, it lasts until /reload). The owner, 7 Dec 2026: "i want to be able
-- to increase MW Market window size". A window's pieces are laid out at one width, so it grows as a whole, text and
-- all, the way the game's UI scale does. Double-click: back to its usual size.
Kit.SCALE_MIN, Kit.SCALE_MAX = 0.75, 2
local function Scales()
  if not host.scales then return nil end
  local ok, t = pcall(host.scales)
  return ok and type(t) == "table" and t or nil
end
function Kit.ScaleGrip(f, key)
  local function Clamp(s) return math.max(Kit.SCALE_MIN, math.min(Kit.SCALE_MAX, s)) end
  local d = Scales()
  local saved = d and tonumber(d[key])
  function f:SetSizeScale(s)
    s = Clamp(s)
    local was = self:GetScale() or 1
    local l, t = self:GetLeft(), self:GetTop()
    self:SetScale(s)
    if l and t then
      -- where it was, in the new scale's units
      self:ClearAllPoints()
      self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l * was / s, t * was / s)
    end
    local kept = Scales()
    if kept then kept[key] = (math.abs(s - 1) > 0.001) and s or nil end
  end
  if saved then f:SetScale(Clamp(saved)) end
  local g = CreateFrame("Button", nil, f)
  g:SetSize(16, 16)
  g:SetPoint("BOTTOMRIGHT", -2, 2)
  g:SetFrameLevel((f:GetFrameLevel() or 1) + 10)
  g:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  g:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  g:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  g.tip = "Size"
  Kit.Tip(g, "Size", { "Drag to make the window bigger or smaller.", "Double-click: back to its usual size." })
  local function Stop() g:SetScript("OnUpdate", nil) end
  g:SetScript("OnMouseDown", function()
    local ue = UIParent:GetEffectiveScale() or 1
    local cx = GetCursorPosition and GetCursorPosition()
    local s0, l, w = f:GetScale() or 1, f:GetLeft(), f:GetWidth()
    if not (cx and l and w and w > 0) then return end
    local left = l * s0                         -- its left edge, in the screen's units: stays put
    local grab = cx / ue - (left + w * s0)      -- where on the grip it was taken: no jump
    g:SetScript("OnUpdate", function()
      local x = GetCursorPosition()
      if x then f:SetSizeScale((x / ue - grab - left) / w) end
    end)
  end)
  g:SetScript("OnMouseUp", Stop)
  g:SetScript("OnHide", Stop)
  g:SetScript("OnDoubleClick", function() Stop() f:SetSizeScale(1) end)
  f.grip = g
  return g
end

---------------------------------------------------------------------------------------------------------------------
-- The theme picker: the ten themes, and a custom one from two hex colours

local picker
local function Chip(parent, hex, onClick)
  local c = CreateFrame("Button", nil, parent)
  c:SetSize(22, 18)
  local r, g, b = Hex(hex)
  c.fill = c:CreateTexture(nil, "ARTWORK")
  c.fill:SetAllPoints()
  c.fill:SetColorTexture(r, g, b, 1)
  Kit.Border(c, T.line)
  c.hex = hex
  c:SetScript("OnClick", function() onClick(hex) end)
  c:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(hex, 1, 1, 1)
    GameTooltip:Show()
  end)
  c:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return c
end

local function HexBox(parent)
  local eb = CreateFrame("EditBox", nil, parent)
  eb:SetSize(120, 20)
  eb:SetFontObject(Font("GameFontHighlightSmall"))
  eb:SetAutoFocus(false)
  eb:SetMaxLetters(7)
  eb:SetTextInsets(6, 6, 0, 0)
  Kit.Fill(eb, "BACKGROUND", T.bg)
  Kit.Border(eb, T.line)
  return eb
end

function Kit.SyncThemes()
  if not picker then return end
  local name, main, accent = Kit.Current()
  for _, b in ipairs(picker.rows) do
    b:SetOn(b.theme == name)
  end
  picker.custom:SetOn(name == "Custom")
  if not picker.main:HasFocus() then picker.main:SetText(main) end
  if not picker.accent:HasFocus() then picker.accent:SetText(accent) end
end

local function BuildThemes()
  picker = Kit.Window((ADDON or "GuildKit") .. "Themes", 372, 330, "Theme")
  picker:SetFrameStrata("DIALOG")
  picker.rows = {}
  for i, t in ipairs(Kit.THEMES) do
    local b = Kit.Button(picker, 170, 22, "")
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    b:SetPoint("TOPLEFT", 12 + col * 178, -46 - row * 26)
    -- its two colours, then its name
    local mr, mg, mb = Hex(t.main)
    local ar, ag, ab = Hex(t.accent)
    b.sw1 = b:CreateTexture(nil, "ARTWORK")
    b.sw1:SetSize(10, 12) b.sw1:SetPoint("LEFT", 6, 0) b.sw1:SetColorTexture(mr, mg, mb, 1)
    b.sw2 = b:CreateTexture(nil, "ARTWORK")
    b.sw2:SetSize(10, 12) b.sw2:SetPoint("LEFT", 17, 0) b.sw2:SetColorTexture(ar, ag, ab, 1)
    b.text:ClearAllPoints()
    b.text:SetPoint("LEFT", 32, 0)
    b.text:SetWidth(132) b.text.boxW = 132
    b.text:SetJustifyH("LEFT")
    Kit.Fit(b.text, t.name)
    b.theme = t.name
    b:SetScript("OnClick", function() Kit.SetTheme(t.name) Kit.SyncThemes() end)
    Kit.Tip(b, t.name, { t.main .. " and " .. t.accent })
    picker.rows[i] = b
  end
  local y = -46 - 5 * 26 - 8
  local sec = Kit.Section(picker, "Custom theme", 348)
  sec:SetPoint("TOPLEFT", 12, y)
  picker.custom = Kit.Button(picker, 64, 18, "Use it")
  picker.custom:SetPoint("TOPRIGHT", -12, y + 1)
  y = y - 22
  local function apply()
    local m, a = picker.main:GetText(), picker.accent:GetText()
    if Hex(m) and Hex(a) then Kit.SetTheme("Custom", m, a) end
    Kit.SyncThemes()
  end
  picker.custom:SetScript("OnClick", apply)
  Kit.Tip(picker.custom, "Use the custom colours", { "The two colours below, as a theme of their own." })
  for col, spec in ipairs({ { "Main color", "main", Kit.CHIPS_MAIN }, { "Accent color", "accent", Kit.CHIPS_ACCENT } }) do
    local x = 12 + (col - 1) * 178
    local l = Kit.Text(picker, "GameFontHighlightSmall", 160, "LEFT", T.dim)
    l:SetPoint("TOPLEFT", x, y)
    Kit.Fit(l, spec[1])
    local eb = HexBox(picker)
    eb:SetPoint("TOPLEFT", x, y - 16)
    picker[spec[2]] = eb
    -- applies as you type; a bad hex changes nothing, and leaving the box puts the colour in use back
    eb:SetScript("OnTextChanged", function(self, user)
      if not user then return end
      local m = spec[2] == "main" and self:GetText() or picker.main:GetText()
      local a = spec[2] == "accent" and self:GetText() or picker.accent:GetText()
      if Hex(m) and Hex(a) then Kit.SetTheme("Custom", m, a) Kit.SyncThemes() end
    end)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEditFocusLost", function() Kit.SyncThemes() end)
    for i, hex in ipairs(spec[3]) do
      local c = Chip(picker, hex, function(h)
        eb:SetText(h)
        local m = spec[2] == "main" and h or picker.main:GetText()
        local a = spec[2] == "accent" and h or picker.accent:GetText()
        if Hex(m) and Hex(a) then Kit.SetTheme("Custom", m, a) end
        Kit.SyncThemes()
      end)
      c:SetPoint("TOPLEFT", x + (i - 1) * 26, y - 42)
    end
  end
  y = y - 70
  local n1 = Kit.Text(picker, "GameFontHighlightSmall", 348, "LEFT", T.faint)
  n1:SetPoint("TOPLEFT", 12, y)
  Kit.Fit(n1, "Applies as you type. A bad hex is refused: the old color stays.")
  local n2 = Kit.Text(picker, "GameFontHighlightSmall", 348, "LEFT", T.faint)
  n2:SetPoint("TOPLEFT", 12, y - 16)
  Kit.Fit(n2, "A very dark accent is lifted so it stays readable.")
  picker:SetScript("OnShow", Kit.SyncThemes)
end

function Kit.ShowThemes(owner)
  if not picker then BuildThemes() end
  if picker:IsShown() then picker:Hide() return end
  picker:ClearAllPoints()
  local sw = UIParent:GetRight()
  if owner and owner.GetRight and owner:GetRight() and sw
     and owner:GetRight() * owner:GetEffectiveScale() + 380 * picker:GetEffectiveScale() < sw * UIParent:GetEffectiveScale() then
    picker:SetPoint("TOPLEFT", owner, "TOPRIGHT", 6, 0)
  elseif owner and owner.GetLeft then
    picker:SetPoint("TOPRIGHT", owner, "TOPLEFT", -6, 0)
  else
    picker:SetPoint("CENTER")
  end
  picker:Show()
  Kit.SyncThemes()
end
function Kit.ThemesShown() return picker and picker:IsShown() or false end

---------------------------------------------------------------------------------------------------------------------
-- A minimap button: round, on the minimap's edge, dragged around it. o = { name, letter, store() (a saved table: its
-- angle and whether it's hidden go there, as minimapAngle and minimapHide), onLeft, onRight, tip(GameTooltip) }.
-- The house way: left click opens the main window, right click turns the add-on on or off, shift-click previews
-- (the add-on checks IsShiftKeyDown in onLeft), drag moves it.
-- o.icon (and o.iconSize, 20 if not given) puts a picture on the disc in place of the letter: the game's own round
-- minimap art (Interface\Minimap\Tracking\...), already a circle on a clear ground, so it needs no mask. A square
-- spell icon would show its corners past the ring. If the game won't take the texture, the letter shows instead,
-- so the button is never an empty disc. b.icon is the picture when it shows; b.letter is there either way.

function Kit.MinimapButton(o)
  if not (Minimap and CreateFrame) then return nil end
  local ok, b = pcall(CreateFrame, "Button", o.name, Minimap)
  if not ok or not b then return nil end
  -- Drawn the way the game draws its own minimap buttons: its round dark disc, its gold ring and its round glow, all
  -- art that is already a circle. Until 7 Dec 2026 it was coloured squares cut round with a mask, which the game
  -- doesn't always apply, so they could show as squares (the owner: "neat circular symbols which is the norm anyway").
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  if b.SetFrameLevel then b:SetFrameLevel(8) end
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  b.bg:SetSize(20, 20)
  b.bg:SetPoint("TOPLEFT", 7, -5)
  b.ring = b:CreateTexture(nil, "OVERLAY")
  b.ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  b.ring:SetSize(53, 53)
  b.ring:SetPoint("TOPLEFT")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  -- the add-on's icon, or its letter in the theme's accent, in the middle of the disc; it sinks a pixel while pressed
  b.letter = Kit.Text(b, "GameFontNormal", 18, "CENTER", T.accent)
  Kit.Fit(b.letter, o.letter)
  if o.icon then
    local tex = b:CreateTexture(nil, "ARTWORK")
    tex:SetSize(o.iconSize or 20, o.iconSize or 20)
    local set, took = pcall(tex.SetTexture, tex, o.icon)
    if set and took ~= false then
      b.icon = tex
      b.letter:Hide()
    else
      tex:Hide()
    end
  end
  local function Seat(dx, dy)
    local face = b.icon or b.letter
    face:ClearAllPoints()
    face:SetPoint("CENTER", b.bg, "CENTER", dx, dy)
  end
  Seat(0, 0)
  b:SetScript("OnMouseDown", function() Seat(1, -1) end)
  b:SetScript("OnMouseUp", function() Seat(0, 0) end)
  local function Place()
    local s = o.store()
    local a = math.rad(s.minimapAngle or o.angle or 200)
    local x, y = math.cos(a), math.sin(a)
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    local r = (Minimap:GetWidth() or 140) / 2 + 5
    if shape == "SQUARE" then
      local m = math.max(math.abs(x), math.abs(y))
      x, y = x / m, y / m
      r = (Minimap:GetWidth() or 140) / 2 + 2
    end
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", x * r, y * r)
  end
  b.Place = Place
  b:SetScript("OnDragStart", function(self)
    Seat(0, 0)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local sc = Minimap:GetEffectiveScale()
      if not (mx and cx) then return end
      o.store().minimapAngle = math.deg(math.atan2 and math.atan2(cy / sc - my, cx / sc - mx) or math.atan(cy / sc - my, cx / sc - mx))
      Place()
    end)
  end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  b:SetScript("OnClick", function(_, button)
    GameTooltip:Hide()
    if button == "RightButton" then o.onRight() else o.onLeft() end
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    o.tip(GameTooltip)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  function b:Sync()
    Place()
    self:SetShown(not o.store().minimapHide)
  end
  b:Sync()
  return b
end
