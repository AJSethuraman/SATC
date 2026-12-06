"""Nothing in the nearby list may be cut off with "...".

The owner, 5 Dec 2026, on a row reading "Tommygun Goboom L48 35-40...": "look at the list it just weirdly cuts off".
The cause: Fit measured with GetStringWidth, which on a box with a set width gives the width of the text as already
cut, so it never looked too wide and never shrank. This harness measures text the way the game does: GetStringWidth is
held to the box's width, GetUnboundedStringWidth is the whole line. Character widths are an estimate for the game's
font, checked against that screenshot: the 170 wide box cut the line right after "35-40" at 11 point.
"""
from lupa.lua51 import LuaRuntime

from test_findings import KIT, PRELUDE, SEC, SRC

MEASURE = r'''
    if k=="SetFont" then return function(self,font,size,flags) self._size=size end end
    if k=="SetWidth" then return function(self,w) self._w=w end end
    if k=="SetWordWrap" then return function(self,v) self._wrap=v end end
    if k=="GetUnboundedStringWidth" then return function(self) return TEXTW(self._text or "", rawget(self, "_size") or 12) end end
    if k=="GetStringWidth" then return function(self)
      local w = TEXTW(self._text or "", rawget(self, "_size") or 12)
      if self._w and self._wrap == false and w > self._w then return self._w end -- the game cuts it and measures the cut
      return w
    end end
'''

WIDTHS = r'''
function PLAIN(t) return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
function TEXTW(t, size)
  t = PLAIN(t)
  if t == "" then return 0 end
  local em = 0
  for ch in t:gmatch(".") do
    if ch:match("[%u%d]") then em = em + 0.68 elseif ch:match("%l") then em = em + 0.55
    elseif ch == " " then em = em + 0.30 else em = em + 0.40 end
  end
  return em * size + 1
end
'''

OLD_GSW = 'if k=="GetStringWidth" then return function() return 50 end end'
assert OLD_GSW in PRELUDE

ENEMY = (SEC + "UnitExists=function(u) return u=='target' end UnitIsPlayer=function() return true end "
         "UnitIsUnit=function() return false end UnitIsDeadOrGhost=function() return false end "
         "UnitFactionGroup=function(u) if u=='player' then return 'Horde' end return 'Alliance' end "
         "UnitName=function(u) if u=='target' then return TNAME,'' end return 'Me' end "
         "UnitLevel=function() return 48 end UnitClass=function() return 'Paladin','PALADIN' end "
         "RAID_CLASS_COLORS={PALADIN={r=0.96,g=0.55,b=0.73}} "
         "GetGuildInfo=function(u) return TGUILD end TNAME='Tommygun Goboom' ")


def world(setup="", db="{}"):
    l = LuaRuntime(unpack_returned_tuples=True)
    l.globals().SRC_TEXT = open(SRC).read()
    l.globals().KIT_TEXT = open(KIT).read()
    l.execute(WIDTHS)
    l.execute(PRELUDE.replace(OLD_GSW, MEASURE))
    if setup:
        l.execute(setup)
    l.execute("LOAD(" + db + ")")
    return l


def rowtext(l, dist):
    """bind the list with the target at `dist` (None: no reading); returns (plain text, unbounded width, box width, size)"""
    l.globals().DIST = dist
    r = l.eval("""(function()
        DB.radar=true DB.enabled=true
        DezzStreakRNG.Text = function() return DIST end
        local rf=DezzStreakRadar rf._scripts.OnUpdate(rf,0.6)
        local fs = ROW1
        return PLAIN(fs._text) .. '#' .. fs:GetUnboundedStringWidth() .. '#' .. tostring(fs._w) .. '#' .. tostring(fs._size)
            .. '#' .. PLAIN(HEAD._text) .. '#' .. HEAD:GetUnboundedStringWidth() .. '#' .. tostring(HEAD._w)
    end)()""")
    text, w, box, size, head, hw, hbox = r.split("#")
    assert float(hw) <= float(hbox), "header %r is %s wide in a %s box" % (head, hw, hbox)
    return text, float(w), float(box), float(size)


# The list's font strings are made in the file's main chunk; catch them as they are made: the first on the list frame
# is the header, the second is row 1's text.
CATCH = r'''
local _CF = CreateFrame
CreateFrame = function(kind, name, parent, tmpl)
  local f = _CF(kind, name, parent, tmpl)
  if name == "DezzStreakRadar" then
    local mt = getmetatable(f)
    local idx = mt.__index
    local made = 0
    rawset(f, "CreateFontString", function(self, ...)
      local fs = idx(self, "CreateFontString")(self, ...)
      made = made + 1
      if made == 1 then HEAD = fs end
      if made == 2 then ROW1 = fs end
      return fs
    end)
  end
  return f
end
'''


def lworld(extra="", db="{}"):
    return world(ENEMY + CATCH + extra, db)


def test_two_word_name_level_and_distance_fit_at_full_size():
    """'Tommygun Goboom  L48  35-40 yd' fits its box at the full 11 point: nothing cut, nothing shrunk."""
    l = lworld()
    text, w, box, size = rowtext(l, "35-40 yd")
    assert "Tommygun Goboom" in text and "L48" in text and "35-40 yd" in text, text
    assert w <= box, "row %r is %.0f wide in a %.0f box" % (text, w, box)
    assert size == 11, "row shrank to %s point" % size


def test_long_row_shrinks_or_drops_extras_but_never_cuts():
    """A hated guild tag, the LIST tag, a long two-word name, a level and a distance: the row shrinks, and if 8 point
    is still too wide the extras go. The name and the distance always stay, and nothing is cut."""
    for name in ("Tommygun Goboom", "Bartholomewxx Vanderbiltxyz"):
        kl = "NexiumKillListDB={lists={a={entries={x={f='%s',l='%s',st=SERVER-30,b=0}}}},settings={}} " % tuple(name.split(" "))
        for dist in ("35-40 yd", "under 28 yd", None):
            l = lworld(kl + "TNAME='%s' TGUILD='Olympus Rising Forever'" % name)
            text, w, box, size = rowtext(l, dist)
            assert name in text, text
            if name == "Tommygun Goboom":
                assert "OLYMPUS" in text and "LIST" in text, "the warnings went before the level: %r" % text
            assert ((dist or "? yd").replace("under ", "<")) in text, text
            assert w <= box, "row %r is %.0f wide in a %.0f box (the game would cut it with ...)" % (text, w, box)
            assert size >= 8, size


def test_no_reading_says_so():
    """With no distance reading the row says '? yd' rather than leaving a gap."""
    l = lworld()
    text, w, box, size = rowtext(l, None)
    assert text.endswith("? yd"), text
    assert w <= box
