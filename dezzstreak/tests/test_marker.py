"""The raid marker must never put up the game's "blocked from an action only available to the Blizzard UI" popup.

Since patch 12.0 SetRaidTarget is protected. Code run from /run or /script (also inside a macro) carries the
ForceTaint_Strong taint, so a macro line like `/script SetRaidTarget("target", 8)` is blocked and the popup appears.
DezzStreak 1.3.0 rotated through four marker methods and saved the one it was on; the owner's copy was saved on
method 4, a /run line, so every click on a nearby enemy put the popup up (5 Dec 2026). The only route allowed is
Blizzard's own /tm, run from a secure button by the player's click.
"""
import os
import re

from test_findings import NK_ONE, SEC, SRC, ev, world

ALLOWED = ("/targetexact ", "/cleartarget", "/tm ")

ENEMY = (SEC + "UnitExists=function(u) return u=='target' end UnitIsPlayer=function() return true end "
         "UnitIsUnit=function() return false end UnitIsDeadOrGhost=function() return false end "
         "UnitFactionGroup=function(u) if u=='player' then return 'Horde' end return 'Alliance' end "
         "UnitName=function(u) if u=='target' then return 'Evil','' end return 'Me' end "
         "GetGuildInfo=function(u) return nil end "
         "SET_RT = 0 SetRaidTarget=function() SET_RT = SET_RT + 1 end "
         "GetRaidTargetIndex=function() return nil end CanBeRaidTarget=function() return true end ")


def code_lines():
    """the add-on's source without its comment lines"""
    out = []
    for n, line in enumerate(open(SRC, encoding="utf-8").read().splitlines(), 1):
        s = line.strip()
        if s.startswith("--"):
            continue
        out.append((n, line))
    return out


def test_no_code_calls_setraidtarget_or_runs_script_lines():
    """No line of code names SetRaidTarget, and no macro text the add-on builds can hold /run, /script or /dump."""
    bad = []
    for n, line in code_lines():
        if "SetRaidTarget" in line:
            bad.append("%d: %s" % (n, line.strip()))
        if re.search(r"""["'][^"']*/(run|script|dump)\b""", line):
            bad.append("%d: %s" % (n, line.strip()))
    assert not bad, "the game blocks these and shows its popup:\n" + "\n".join(bad)


def macro_lines(text):
    return [x for x in (text or "").split("\n") if x != ""]


def check_macro(text):
    for x in macro_lines(text):
        assert x.startswith(ALLOWED), "macro line the game may block: %r (whole macro %r)" % (x, text)


def test_row_marks_with_plain_tm_whatever_method_was_saved():
    """1.3.0 saved markVariant 1 to 4 (the owner's was 4). Every saved value gives the same row macro: target, then /tm 8."""
    for v in (None, 1, 2, 3, 4):
        db = "{clickMark=true, markIcon=8%s}" % ("" if v is None else ", markVariant=%d" % v)
        l = world(ENEMY, db)
        mt = ev(l, """DB.radar=true DB.enabled=true
            local rf=DezzStreakRadar rf._scripts.OnUpdate(rf,0.6)
            return tostring(DezzStreakRadarRow1._attr.macrotext)""")
        assert mt == "/targetexact Evil\n/tm 8", "saved method %s gave %r" % (v, mt)
        check_macro(mt)
        assert ev(l, "return tostring(DB.markVariant)") == "nil"


def test_marker_choice_and_switch_reach_the_macro():
    l = world(ENEMY, "{clickMark=true, markIcon=3}")
    mt = ev(l, """DB.radar=true DB.enabled=true
        local rf=DezzStreakRadar rf._scripts.OnUpdate(rf,0.6)
        return tostring(DezzStreakRadarRow1._attr.macrotext)""")
    assert mt == "/targetexact Evil\n/tm 3", mt
    l = world(ENEMY, "{clickMark=false}")
    mt = ev(l, """DB.radar=true DB.enabled=true
        local rf=DezzStreakRadar rf._scripts.OnUpdate(rf,0.6)
        return tostring(DezzStreakRadarRow1._attr.macrotext)""")
    assert mt == "/targetexact Evil", mt


def test_find_button_marks_only_with_tm_and_nothing_calls_setraidtarget():
    """The Find button's macro marks the same way, and clicking it (with the timers after) never calls SetRaidTarget."""
    l = world(ENEMY + NK_ONE % "Guy", "{clickMark=true, markIcon=8, markVariant=4}")
    r = ev(l, """local b=DezzStreakFind
        b._scripts.PreClick() local mt=b._attr.macrotext
        if b._scripts.PostClick then b._scripts.PostClick() end
        RUN_TIMERS() RUN_TIMERS() RUN_TIMERS() RUN_TIMERS()
        local rf=DezzStreakRadar rf._scripts.OnUpdate(rf,0.6) RUN_TIMERS() RUN_TIMERS()
        return tostring(mt) .. '#' .. SET_RT""")
    mt, calls = r.rsplit("#", 1)
    check_macro(mt)
    assert mt.endswith("\n/tm 8"), mt
    assert calls == "0", "SetRaidTarget was called %s times from addon code" % calls
