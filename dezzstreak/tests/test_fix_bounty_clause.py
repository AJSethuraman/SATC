"""Repairs of 11 Dec 2026 to the "title alone" fixes, after review. Each test failed before its repair.
  1. a Kill List kill with no bounty still sent the title alone on the streak, multi-kill, record and milestone lines;
  2. dropping only the Bounty token left a broken sentence ("strikes again for!", "kills ()", "bounty collected!" with no amount);
  3. "you were dead" was read when the kill was counted (2 seconds later in honor-only mode), not when the blow landed;
  4. the editor's "Looks like" line still used the game's upper() for CAPS.
Harness: tests/test_adversarial_findings.py's."""
import os
import sys

import pytest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_adversarial_findings as A  # noqa: E402
import test_fix_title_alone as TA  # noqa: E402

world, ev = A.world, A.ev

NK = "NexiumKillListDB={lists={a={entries={x={f='Foe',l='Last'%s}}}},settings={}}"
FIRST = "DB.chYell=true DB.tierText=[[%s]] T=T+100 BLOW('%s') FLUSH() return SENT[1].msg"

# template -> the line an ordinary kill sends
ORDINARY = [
    ("%s! %p is on a %n kill streak, %g so far!", "First Blood! Me is on a 1 kill streak!"),
    ("%s! %p is on a %n kill streak. %g bounty collected!", "First Blood! Me is on a 1 kill streak."),
    ("%s! %p has %n kills (%g)", "First Blood! Me has 1 kills"),
    ("%s! %p has %n kills [%g]!", "First Blood! Me has 1 kills!"),
    ("%s! %p has %n kills (%b best, %g)", "First Blood! Me has 1 kills (1 best)"),
    ("%s! %p strikes for %g!", "First Blood! Me strikes!"),
    ("%s! %p is on a %n kill streak%g!", "First Blood! Me is on a 1 kill streak!"),
    ("%s! %g so far, %p is on %n!", "First Blood! Me is on 1!"),
    ("%s! %p is on %n. %g so far. Who is next?", "First Blood! Me is on 1. Who is next?"),
    ("%s! %p has %n kills - %g", "First Blood! Me has 1 kills"),
    ("%s! %p is on a %n kill streak!", "First Blood! Me is on a 1 kill streak!"),  # control: no Bounty token, untouched
]


@pytest.mark.parametrize("template,want", ORDINARY)
def test_an_ordinary_kill_drops_the_bounty_clause_and_leaves_a_whole_sentence(template, want):
    l = world()
    msg = ev(l, FIRST % (template, "Some Body"))
    assert msg == want, msg


def test_the_multi_kill_line_drops_for_the_bounty_whole():
    l = world()
    sent = ev(l, "DB.chYell=true DB.yellTier=false DB.multiText='%m! %p strikes again for %g!' "
                 "T=T+100 BLOW('A B') T=T+1 BLOW('C D') FLUSH() T=T+1 FLUSH() return ALL_SENT()")
    assert sent == "YELL: Double Kill! Me strikes again!", sent


def test_a_line_that_is_the_title_and_the_bounty_never_sends_the_title_alone():
    l = world()
    msg = ev(l, FIRST % ("%s! %g bounty!", "Some Body"))
    assert msg != "First Blood!" and msg.startswith("First Blood! "), msg


@pytest.mark.parametrize("template,want", ORDINARY)
def test_a_kill_list_kill_with_no_bounty_reads_as_an_ordinary_kill_on_the_streak_line(template, want):
    """'Yell Kill List kills' off: the streak line is sent for a listed victim, and most entries carry no bounty."""
    l = world(NK % "")
    msg = ev(l, "DB.klYell=false " + FIRST % (template, "Foe Last"))
    assert msg == want, msg


def test_a_kill_list_kill_with_no_bounty_keeps_the_record_line_whole():
    """The record line goes out before the Kill List line, whatever 'Yell Kill List kills' says."""
    l = world(NK % "")
    msg = ev(l, "DB.chYell=true DB.yell=true DB.yellHigh=true DB.highMin=1 DB.best=0 DB.highText='New record! %p is on %n, %g so far!' "
                "T=T+100 BLOW('Foe Last') FLUSH() return SENT[1].msg")
    assert msg == "New record! Me is on 1!", msg


def test_the_kill_list_line_itself_is_unchanged():
    l = world(NK % "")
    msg = ev(l, "T=T+100 BLOW('Foe Last') FLUSH() return SENT[1].msg")
    assert msg == "Foe Last was on the Kill List!", msg
    l = world(NK % "")
    msg = ev(l, "DB.klText='%g bounty claimed' T=T+100 BLOW('Foe Last') FLUSH() return SENT[1].msg")
    assert msg == "no bounty claimed", msg
    l = world(NK % ",b=1500")
    msg = ev(l, "T=T+100 BLOW('Foe Last') FLUSH() return SENT[1].msg")
    assert msg == "Foe Last was on the Kill List! 1,500g bounty claimed by Me!", msg


def test_a_bounty_on_the_victim_still_fills_every_line_in():
    l = world(NK % ",b=1500")
    msg = ev(l, "DB.klYell=false " + FIRST % ("%s! %p has %n kills (%g)", "Foe Last"))
    assert msg == "First Blood! Me has 1 kills (1,500g)", msg


# ---------------------------------------------------------------- dead at the blow, up again before the honor wait ends
DEAD = "ISDEAD=false UnitIsDeadOrGhost=function(u) return u=='player' and ISDEAD end UnitIsFeignDeath=function() return false end "
HONOR_ONLY = "DB.noHonorKills=false T=T+100 %s BLOW('Foe A') HONOR('Foe A') T=T+2 ISDEAD=false RUN_TIMERS() return DB.kills .. '|' .. STREAK_SHOWN()"


def test_honor_only_mode_a_blow_landed_while_dead_starts_no_streak_even_if_you_are_up_when_it_is_counted():
    l = world(DEAD)
    r = ev(l, HONOR_ONLY % "")
    assert r == "1|1", r  # control: alive at the blow, a streak of 1
    l = world(DEAD)
    r = ev(l, HONOR_ONLY % "FIRE('PLAYER_DEAD') T=T+3 ISDEAD=true")
    assert r == "1|0", "total kills | streak shown: %s" % r


# ---------------------------------------------------------------- the editor preview and CAPS
def test_the_editor_preview_in_caps_never_touches_the_bytes_of_an_accented_name():
    bad = ("local up = string.upper string.upper = function(s) return (up(s):gsub('[\\128-\\255]', "
           "function(c) return string.char(c:byte() - 32 >= 128 and c:byte() - 32 or c:byte() - 1) end)) end "
           "UnitName = function() return 'Zo\\195\\169' end")
    l = world(bad)
    l.execute(TA.EDITOR)
    looks = ev(l, "OPEN() DB.capsYell=true local b = MSGBOX() TYPE(b, '%p has %n kills') return LOOKS()")
    assert "ZOé HAS 7 KILLS" in looks, repr(looks)


def test_the_editor_preview_drops_the_bounty_clause_the_way_the_sent_line_does():
    l = world()
    l.execute(TA.EDITOR)
    looks = ev(l, "OPEN() local b = MSGBOX() TYPE(b, '%n kills, %g so far!') return LOOKS()")
    assert "7 kills!" in looks and "so far" not in looks and "1,500g" not in looks, looks
