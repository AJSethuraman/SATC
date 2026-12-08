"""The minimap button shows the add-on's icon on its disc in place of the letter, and the letter when the game won't
take the icon, so a button is never an empty disc. The owner, 8 Dec 2026: "work on actual icons for our circle icons
on the map, not just the letters".

These run the master kit (guild-addons/kit/Kit.lua) in Lua 5.1 against a small mock that records what each texture
was given. How it looks is checked in the game.

Run with: cd guild-addons && python -m pytest -q
"""
from pathlib import Path

from lupa.lua51 import LuaRuntime

MASTER = Path(__file__).resolve().parents[1] / "kit" / "Kit.lua"

MOCK = r"""
TAKES = true      -- what SetTexture answers for the icon: true, false (the game wouldn't take it) or "error"
local function obj(kind)
  local o = { kind = kind, shown = true, points = {}, scripts = {} }
  return setmetatable(o, { __index = function(s, k)
    if k == "CreateTexture" then return function(self, _, layer) local t = obj("Texture") t.layer = layer
      self.textures = self.textures or {} self.textures[#self.textures + 1] = t return t end end
    if k == "CreateFontString" then return function(self) return obj("FontString") end end
    if k == "SetTexture" then return function(self, f)
      if f ~= ICON then self.file = f return true end
      if TAKES == "error" then error("bad texture") end
      self.file = f return TAKES end end
    if k == "SetSize" then return function(self, w, h) self.w, self.h = w, h end end
    if k == "SetPoint" then return function(self, ...) self.points[#self.points + 1] = { ... } end end
    if k == "ClearAllPoints" then return function(self) self.points = {} end end
    if k == "SetScript" then return function(self, n, fn) self.scripts[n] = fn end end
    if k == "SetText" then return function(self, t) self.text = t end end
    if k == "Show" then return function(self) self.shown = true end end
    if k == "Hide" then return function(self) self.shown = false end end
    if k == "SetShown" then return function(self, v) self.shown = v and true or false end end
    if k == "GetFont" then return function() return "Fonts\\FRIZQT__.TTF", 18, "" end end
    if k == "GetStringWidth" or k == "GetUnboundedStringWidth" then return function() return 10 end end
    if k == "GetWidth" then return function() return 140 end end
    if type(k) == "string" and k:match("^%u") then return function() end end
  end })
end
UIParent, Minimap, GameTooltip = obj("Frame"), obj("Frame"), obj("Frame")
GameFontNormal, GameFontHighlightSmall = {}, {}
function CreateFrame(kind, name) local f = obj(kind) if name then _G[name] = f end return f end
function GetMinimapShape() return "ROUND" end
"""

ICON = "Interface\\Minimap\\Tracking\\Auctioneer"


def button(takes="true", icon=ICON, size=None):
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(MOCK)
    lua.execute("TAKES = " + takes)
    lua.globals().ICON = icon
    kit = lua.execute(MASTER.read_text(encoding="utf-8").replace("local ADDON, ns = ...", "local ADDON, ns = 'Test', {}")
                      + "\nreturn Kit")
    lua.globals().Kit = kit
    lua.execute("STORE = {} B = Kit.MinimapButton({ name = 'TestMinimapButton', letter = 'T', icon = ICON, iconSize = "
                + (str(size) if size else "nil") + ", store = function() return STORE end, onLeft = function() end, "
                "onRight = function() end, tip = function() end })")
    return lua


def ev(lua, code):
    return lua.eval(code)


def test_the_icon_is_on_the_disc_and_the_letter_is_hidden():
    l = button()
    assert ev(l, "B.icon ~= nil")
    assert ev(l, "B.icon.file") == ICON
    assert ev(l, "B.icon.layer") == "ARTWORK"  # above the disc, under the gold ring (OVERLAY)
    assert ev(l, "B.icon.w") == 20 and ev(l, "B.icon.h") == 20
    assert ev(l, "B.icon.points[1][1] == 'CENTER' and B.icon.points[1][2] == B.bg")
    assert ev(l, "B.letter.shown") is False
    # the letter still says the add-on's letter, for anything that reads it
    assert ev(l, "B.letter.text") == "T"


def test_the_icon_size_can_be_set():
    l = button(size=24)
    assert ev(l, "B.icon.w") == 24 and ev(l, "B.icon.h") == 24


def test_the_icon_sinks_a_pixel_while_pressed():
    l = button()
    l.execute("B.scripts.OnMouseDown(B)")
    assert ev(l, "B.icon.points[1][4]") == 1 and ev(l, "B.icon.points[1][5]") == -1
    l.execute("B.scripts.OnMouseUp(B)")
    assert ev(l, "B.icon.points[1][4]") == 0 and ev(l, "B.icon.points[1][5]") == 0


def test_the_letter_shows_when_the_game_wont_take_the_icon():
    for takes in ("false", "'error'"):
        l = button(takes=takes)
        assert ev(l, "B.icon") is None, takes
        assert ev(l, "B.letter.shown") is True, takes
        assert ev(l, "B.letter.points[1][1] == 'CENTER' and B.letter.points[1][2] == B.bg"), takes
        # the texture that wasn't taken is not left on the disc
        assert ev(l, "(function() for _, t in ipairs(B.textures) do if t.layer == 'ARTWORK' and t.shown then "
                     "return true end end return false end)()") is False, takes


def test_no_icon_given_is_the_letter_as_before():
    l = button(icon=None)
    assert ev(l, "B.icon") is None
    assert ev(l, "B.letter.shown") is True
    assert ev(l, "B.letter.text") == "T"


def _body(path):
    import re
    s = path.read_text(encoding="utf-8").replace("\r\n", "\n")
    m = re.search(r"\nfunction Kit\.MinimapButton\(o\)\n(.*?)\nend\n", s, re.S)
    assert m, f"Kit.MinimapButton is missing from {path}"
    return m.group(1)


def test_marketwrights_kit_draws_the_button_the_same_way():
    """Marketwright/Kit.lua isn't a copy of the master yet (test_kit_copies.py says why), and Craftwright uses it too:
    its minimap button is the master's, line for line, so all five show an icon the same way."""
    mw = MASTER.parents[2] / "craftwright-marketwright" / "Marketwright" / "Kit.lua"
    assert _body(mw) == _body(MASTER)
