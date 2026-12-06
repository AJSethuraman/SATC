"""DezzStreak has no raid marker, and nothing in it may run a script line.

1.3.0 marked the player you clicked in the nearby list. On this client SetRaidTarget is protected (patch 12.0), and the
add-on fell back to /script and /run lines, which carry the ForceTaint_Strong taint: the game blocked them and put up
"blocked from an action only available to the Blizzard UI" on every click. 1.3.1 marked with /tm only; the owner tried
it in game, 5 Dec 2026: "it does not mark just remove it". 1.3.2 takes the feature out. These tests keep it out.
"""
import re

from test_findings import NK_ONE, SEC, SRC, ev, world

BANNED = ("/tm ", "/tm\n", "/targetmarker", "SetRaidTarget", "/run", "/script", "/dump")

ENEMY = (SEC + "UnitExists=function(u) return u=='target' end UnitIsPlayer=function() return true end "
         "UnitIsUnit=function() return false end UnitIsDeadOrGhost=function() return false end "
         "UnitFactionGroup=function(u) if u=='player' then return 'Horde' end return 'Alliance' end "
         "UnitName=function(u) if u=='target' then return 'Evil','' end return 'Me' end "
         "GetGuildInfo=function(u) return nil end "
         "SET_RT = 0 SetRaidTarget=function() SET_RT = SET_RT + 1 end "
         "GetRaidTargetIndex=function() return nil end ")


def code_lines():
    """the add-on's source without its comment lines"""
    for n, line in enumerate(open(SRC, encoding="utf-8").read().splitlines(), 1):
        if not line.strip().startswith("--"):
            yield n, line


def test_no_code_marks_or_runs_script_lines():
    """No code line holds /tm, /targetmarker, SetRaidTarget, /run, /script or /dump."""
    bad = ["%d: %s" % (n, line.strip()) for n, line in code_lines()
           if any(b in line for b in BANNED) or re.search(r"/tm\b", line)]
    assert not bad, "marker or script line in the add-on:\n" + "\n".join(bad)


def test_row_and_find_macros_only_target():
    """The row macro is '/targetexact Name' and nothing else, even with the old marker settings saved; the Find
    button's macro is only /targetexact lines; clicking never calls SetRaidTarget; the old settings are cleared."""
    l = world(ENEMY + NK_ONE % "Guy", "{clickMark=true, markIcon=8, markVariant=4}")
    r = ev(l, """DB.radar=true DB.enabled=true
        local rf=DezzStreakRadar rf._scripts.OnUpdate(rf,0.6)
        local row = DezzStreakRadarRow1._attr.macrotext
        local b=DezzStreakFind
        b._scripts.PreClick() local find=b._attr.macrotext
        if b._scripts.PostClick then b._scripts.PostClick() end
        RUN_TIMERS() RUN_TIMERS() RUN_TIMERS()
        return tostring(row) .. '#' .. tostring(find) .. '#' .. SET_RT .. '#'
            .. tostring(DB.clickMark) .. tostring(DB.markIcon) .. tostring(DB.markVariant)""")
    row, find, calls, saved = r.split("#")
    assert row == "/targetexact Evil", row
    lines = [x for x in find.split("\n") if x]
    assert lines and all(x.startswith("/targetexact ") for x in lines), find
    assert calls == "0"
    assert saved == "nilnilnil", saved


def test_every_setting_control_has_a_saved_value():
    """Every checkbox and slider in the settings window points at a value the add-on fills in, so taking a setting
    out never leaves a control reading nothing."""
    src = open(SRC, encoding="utf-8").read()
    keys = sorted(set(re.findall(r'(?:CheckBox|SliderRow)\(\w+, refreshers, "[^"]*", "(\w+)"', src)))
    assert len(keys) > 20, keys
    assert "clickMark" not in keys and "markIcon" not in keys
    l = world()
    missing = [k for k in keys if ev(l, "return DB['%s'] == nil" % k)]
    assert not missing, "controls with no saved value: %s" % missing
