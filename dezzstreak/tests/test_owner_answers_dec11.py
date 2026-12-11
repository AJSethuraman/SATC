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
_HOOK = 'if k=="HookScript" then'
_GEOM = ('if k=="SetPoint" then return function(self,p,rel,rp,x,y) if type(rel)=="number" then rel,rp,x,y=nil,nil,rel,rp end '
         'self._pt={p,rel,rp,x or 0,y or 0} end end\n    '
         'if k=="ClearAllPoints" then return function(self) self._pt=nil end end\n    '
         'if k=="SetSize" then return function(self,w,h) self._bw,self._bh=w,h end end\n    '
         'if k=="SetWidth" then return function(self,w) self._bw=w end end\n    '
         'if k=="SetHeight" then return function(self,h) self._bh=h end end\n    ' + _HOOK)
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
    if s.OnTextChanged and s.OnEscapePressed and s.OnEnterPressed and fr._bw and fr._bw > 200 then return fr end
  end
  error("message edit box not found")
end
function TYPE(box, text) box._text = text box._scripts.OnTextChanged(box, true) end
function YES() local y = NAMED.DezzStreakConfirm.yes y._scripts.OnClick(y) end
function NO() local n = NAMED.DezzStreakConfirm.no n._scripts.OnClick(n) end
-- every frame placed TOPLEFT on the message editor, as "x y w h name" lines
function EDITOR_RECTS()
  local box = MSGBOX()
  local E = box._pt[2]
  local o = {}
  for _, f in ipairs(EVS_ALL) do
    local p = f._pt
    if p and p[2] == E and p[1] == "TOPLEFT" and p[3] == "TOPLEFT" and f._bw and f._bh then
      local t = rawget(f, "text")
      local name = (f == box and "EDITBOX") or (t and rawget(t, "_text")) or "?"
      local shown = f._shown or f == box
      o[#o + 1] = table.concat({ p[4], p[5], f._bw, f._bh, shown and "1" or "0", name }, "\t")
    end
  end
  return table.concat(o, "\n"), E._bw, E._bh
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
