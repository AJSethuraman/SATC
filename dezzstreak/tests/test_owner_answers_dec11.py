"""The owner's answers of 11 Dec 2026 (guild-addons/OPEN-QUESTIONS-2026-12-11.md, items 26 to 28).

  26. "Post tiers to party" is retired: anyone with it ticked is moved onto the Group channel once, and the box is gone.
  27. The message editor has a Default button that puts the line on screen back to its built-in text (it asks first,
      like every other reset).
  28. The Bounty (%g) token button is offered only on the Kill List line. A line already holding %g keeps working.

Harness: tests/test_adversarial_findings.py's, plus frames that remember where they were put and how big they are, so
the editor's layout can be checked for overlaps."""
import os
import sys

from lupa.lua51 import LuaRuntime

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_adversarial_findings as A  # noqa: E402

ev = A.ev
_h = A._h

# frames remember SetPoint / SetSize / SetWidth / SetHeight (font strings keep the harness's own _w untouched)
_HOOK = 'if k=="SetScript" then'  # first in the proxy's lookup, so these win over the harness's own Show / Hide
_GEOM = ('if k=="SetPoint" then return function(self,p,rel,rp,x,y) if type(rel)=="number" then rel,rp,x,y=nil,nil,rel,rp end '
         'self._pt={p,rel,rp,x or 0,y or 0} end end\n    '
         'if k=="ClearAllPoints" then return function(self) self._pt=nil end end\n    '
         'if k=="SetSize" then return function(self,w,h) self._bw,self._bh=w,h end end\n    '
         'if k=="SetWidth" then return function(self,w) self._bw=w end end\n    '
         'if k=="SetHeight" then return function(self,h) self._bh=h end end\n    '
         # a frame is shown until hidden, as in the game (the harness's own _shown starts false and stays as it was)
         'if k=="Show" then return function(self) self._shown=true self._hid=false end end\n    '
         'if k=="Hide" then return function(self) self._shown=false self._hid=true end end\n    '
         'if k=="SetShown" then return function(self,v) self._shown=v and true or false self._hid=not v end end\n    ' + _HOOK)
assert _HOOK in A.PRELUDE
PRELUDE = A.PRELUDE.replace(_HOOK, _GEOM, 1)

UI = r'''
function OPEN() SlashCmdList["DEZZSTREAK"]("settings") end
function LABELLED(label)
  for _, f in ipairs(EVS_ALL) do
    local t = rawget(f, "text")
    if t and rawget(t, "_text") == label and f._scripts.OnClick then return f end
  end
end
function CLICK(label) local b = LABELLED(label) if not b then error("no button " .. label) end b._scripts.OnClick(b) end
function TEXTS()
  local o = {}
  for _, fr in ipairs(EVS_ALL) do for _, f in ipairs(rawget(fr, "_fs") or {}) do o[#o + 1] = tostring(f._text) end end
  return table.concat(o, "\n")
end
function MSGBOX()
  for _, fr in ipairs(EVS_ALL) do
    local s = fr._scripts
    if s.OnTextChanged and s.OnEscapePressed and s.OnEnterPressed and (rawget(fr, "_bw") or 0) > 200 then return fr end
  end
  error("message edit box not found")
end
function TYPE(box, text) box._text = text box._scripts.OnTextChanged(box, true) end
function YES() local y = NAMED.DezzStreakConfirm.yes y._scripts.OnClick(y) end
function NO() local n = NAMED.DezzStreakConfirm.no n._scripts.OnClick(n) end
-- every frame placed TOPLEFT on the message editor, as "x y w h name" lines
function EDITOR_RECTS()
  local box = MSGBOX()
  local E = rawget(box, "_pt")[2]
  local o = {}
  for _, f in ipairs(EVS_ALL) do
    local p = rawget(f, "_pt")
    if p and p[2] == E and p[1] == "TOPLEFT" and p[3] == "TOPLEFT" and rawget(f, "_bw") and rawget(f, "_bh") then
      local t = rawget(f, "text")
      local name = (f == box and "EDITBOX") or (t and rawget(t, "_text")) or "?"
      local shown = not rawget(f, "_hid")
      o[#o + 1] = table.concat({ p[4], p[5], f._bw, f._bh, shown and "1" or "0", name }, "\t")
    end
  end
  return table.concat(o, "\n"), rawget(E, "_bw"), rawget(E, "_bh")
end
'''

GROUP = "IsInGroup=function() return true end"
DRAIN = "for i=1,6 do T=T+1 FLUSH() end return ALL_SENT()"


def world(setup="", db="{}"):
    l = LuaRuntime(unpack_returned_tuples=True)
    l.globals().SRC_TEXT = open(_h.SRC).read()
    l.globals().KIT_TEXT = open(_h.KIT).read()
    l.execute(PRELUDE)
    l.execute(A.HELPERS)
    l.execute(UI)
    if setup:
        l.execute(setup)
    l.execute("LOAD(" + db + ")")
    return l


# ------------------------------------------------------------------------------------- 26: Post tiers to party retired
def test_post_tiers_to_party_ticked_moves_onto_the_group_channel():
    l = world(GROUP, db="{say=true, chGroup=false}")
    assert ev(l, "return DB.chGroup") is True
    assert ev(l, "return DB.say") is None
    sent = ev(l, "DB.chYell=false T=T+100 BLOW('Some Body') " + DRAIN)
    assert sent == "PARTY: First Blood! Me is on a 1 kill streak!", sent


def test_post_tiers_to_party_unticked_leaves_the_group_channel_as_it_was():
    l = world(db="{say=false, chGroup=false}")
    assert ev(l, "return DB.chGroup") is False and ev(l, "return DB.say") is None
    l = world(db="{say=false, chGroup=true}")
    assert ev(l, "return DB.chGroup") is True


def test_the_move_happens_once_so_unticking_group_afterwards_sticks():
    l = world(db="{say=true, chGroup=false}")
    assert ev(l, "return DB.chGroup") is True
    l2 = world(db="{chGroup=false}")  # the saved file after that first load, with Group unticked by hand
    assert ev(l2, "return DB.chGroup") is False


def test_a_leftover_say_flag_never_sends_the_old_party_line():
    """Even a file that still says say=true after load (set again by hand) never sends 'Me: FIRST BLOOD (1 kill)'."""
    l = world(GROUP)
    sent = ev(l, "DB.say=true DB.chYell=true DB.chGroup=false T=T+100 BLOW('Some Body') " + DRAIN)
    assert sent == "YELL: First Blood! Me is on a 1 kill streak!", sent


def test_the_post_tiers_box_is_gone_from_settings():
    l = world()
    texts = ev(l, "OPEN() return TEXTS()")
    assert "Minimap button" in texts  # control: the Display page's boxes are found
    assert "Post tiers to party" not in texts


# ------------------------------------------------------------------------------------------------ 27: Default button
def test_default_puts_the_streak_tier_line_back_after_asking():
    l = world()
    ev(l, "OPEN() CLICK('Yelling') CLICK('Streak tier') TYPE(MSGBOX(), '%s!')")
    assert ev(l, "return DB.tierText") == "%s!"
    ev(l, "CLICK('Default')")
    assert ev(l, "return NAMED.DezzStreakConfirm._shown") is True
    assert ev(l, "return DB.tierText") == "%s!", "Default changed the line before asking"
    ev(l, "NO()")
    assert ev(l, "return DB.tierText") == "%s!"
    ev(l, "CLICK('Default') YES()")
    want = "%s! %p is on a %n kill streak!"
    assert ev(l, "return DB.tierText") == want
    assert ev(l, "return MSGBOX()._text") == want
    assert ev(l, "return DB.yellText") == "%n kills and still standing! Who is next?"  # the other lines untouched
    assert ev(l, "return ERRS()") == ""


def test_default_on_the_kill_list_tab_puts_the_kill_list_line_back():
    l = world()
    ev(l, "OPEN() CLICK('Kill List') TYPE(MSGBOX(), '%v')")
    ev(l, "CLICK('Default') YES()")
    assert ev(l, "return DB.klText") == "%v was on the Kill List! %g bounty claimed by %p!"


def _no_overlaps(l, tab):
    ev(l, "CLICK('%s')" % tab)
    rects, ew, eh = ev(l, "return EDITOR_RECTS()")
    rows = [r.split("\t") for r in rects.split("\n")]
    boxes = [(float(x), float(y), float(w), float(h), s == "1", n) for x, y, w, h, s, n in rows]
    names = [b[5] for b in boxes]
    assert "EDITBOX" in names and "Default" in names and "Reason" in names, names  # control: the editor is read
    shown = [b for b in boxes if b[4]]
    for x, y, w, h, _, n in shown:
        assert x >= 0 and x + w <= ew and y <= 0 and -y + h <= eh, ("outside the editor", n, x, y, w, h, ew, eh)
        assert -y + h <= 172, ("runs into the 'Looks like' bar at 172 down", n, y, h)
    for i, a in enumerate(shown):
        for b in shown[i + 1:]:
            ax, ay, aw, ah = a[0], -a[1], a[2], a[3]
            bx, by, bw, bh = b[0], -b[1], b[2], b[3]
            apart = ax + aw <= bx or bx + bw <= ax or ay + ah <= by or by + bh <= ay
            assert apart, ("overlap", tab, a, b)
    return names


def test_the_default_button_fits_the_editor_and_overlaps_nothing():
    """Checked on both tabs the editor sits on; the token buttons re-flow when Bounty is left out."""
    l = world()
    ev(l, "OPEN()")
    _no_overlaps(l, "Yelling")
    assert "Bounty" in _no_overlaps(l, "Kill List")


# --------------------------------------------------------------------------------------- 28: Bounty only on Kill List
def _bounty_shown(l):
    return ev(l, "local b = LABELLED('Bounty') return b and not rawget(b, '_hid')")


def test_bounty_token_is_offered_only_on_the_kill_list_line():
    l = world()
    ev(l, "OPEN() CLICK('Kill List')")
    assert _bounty_shown(l) is True  # control: the button exists and shows where it belongs
    assert ev(l, "return not rawget(LABELLED('Reason'), '_hid')") is True
    for line in ("Milestone", "High score", "Streak tier", "Multi-kill"):
        ev(l, "CLICK('Yelling') CLICK('%s')" % line)
        assert _bounty_shown(l) is False, line
        assert ev(l, "return not rawget(LABELLED('Reason'), '_hid')") is True, line
    ev(l, "CLICK('Kill List')")
    assert _bounty_shown(l) is True


def test_a_streak_line_already_holding_a_bounty_token_still_works():
    nk = "NexiumKillListDB={lists={a={entries={x={f='Foe',l='Last',b=1500}}}},settings={}}"
    l = world(nk)
    msg = ev(l, "OPEN() CLICK('Yelling') CLICK('Streak tier') "
                "DB.klYell=false DB.chYell=true DB.tierText='%s! %g bounty!' T=T+100 BLOW('Foe Last') FLUSH() return SENT[1].msg")
    assert msg == "First Blood! 1,500g bounty!", msg
