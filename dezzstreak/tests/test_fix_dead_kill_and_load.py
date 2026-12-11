"""Fixes of 11 Dec 2026: a killing blow that lands while you are dead, the nearby list's Kill List lookups, the Black
List send queue, and the remote sighting's distance wording. Each test failed before its fix."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_adversarial_findings as A  # noqa: E402

world, ev, ENEMY = A.world, A.ev, A.ENEMY
SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "DezzStreak", "DezzStreak.lua")

DEAD = "ISDEAD=false FEIGN=false UnitIsDeadOrGhost=function(u) return u=='player' and ISDEAD end UnitIsFeignDeath=function(u) return FEIGN end "
BLOW_DEAD = "DB.chYell=true T=T+100 FIRE('PLAYER_DEAD') ISDEAD=true T=T+3 BLOW('Foe A') FLUSH() return DB.kills .. '|' .. STREAK_SHOWN() .. '|' .. ALL_SENT()"


def test_a_killing_blow_that_lands_while_you_are_dead_counts_but_starts_no_streak():
    """Default settings: you die, three seconds later your DoT or pet finishes the enemy."""
    l = world(DEAD)
    r = ev(l, "DB.chYell=true T=T+100 BLOW('Foe A') FLUSH() return DB.kills .. '|' .. STREAK_SHOWN() .. '|' .. ALL_SENT()")
    assert r == "1|1|YELL: First Blood! Me is on a 1 kill streak!", r  # control: alive, it is a streak of 1
    l = world(DEAD)
    r = ev(l, BLOW_DEAD)
    assert r == "1|0|", "total kills | streak shown | sent: %s" % r


def test_a_kill_after_you_are_back_up_starts_the_streak_as_usual():
    l = world(DEAD)
    r = ev(l, "T=T+100 FIRE('PLAYER_DEAD') ISDEAD=true T=T+30 ISDEAD=false BLOW('Foe A') return DB.kills .. '|' .. STREAK_SHOWN()")
    assert r == "1|1", r


def test_a_kill_while_feigning_death_is_a_live_kill():
    l = world(DEAD)
    r = ev(l, "T=T+100 ISDEAD=true FEIGN=true BLOW('Foe A') return DB.kills .. '|' .. STREAK_SHOWN()")
    assert r == "1|1", r


# ---------------------------------------------------------------- nearby list: Kill List lookups
def _biglist(n=300):
    rows = ",".join("{f='Name%d',l='Sur'}" % i for i in range(n))
    return "NexiumKillListDB={lists={a={entries={" + rows + ",{f='Evil',l='Guy',b=5}}}},settings={}} "


COUNT = "LOWERS=0 local lo=string.lower string.lower=function(s) LOWERS=LOWERS+1 return lo(s) end "
TICK = "local rf=DezzStreakRadar rf._scripts.OnUpdate(rf,0.6) "


def test_the_nearby_list_reads_the_kill_list_once_per_tick_not_once_per_unit():
    l = world(ENEMY + _biglist() + COUNT)
    n = ev(l, "DB.radar=true T=T+100 LOWERS=0 " + TICK + "local first=LOWERS T=T+1 LOWERS=0 " + TICK +
              "assert(DezzStreakRadar._fs[2]._text:find('Evil Guy',1,true)) return first .. '|' .. LOWERS")
    first, later = (int(x) for x in n.split("|"))
    # 301 entries: one walk is 301 lower-casings. Before, a unit already on the list cost two walks a tick (602+).
    assert later < 450, "lower-casings in one tick for one listed unit: %d (first sight: %d)" % (later, first)


def test_the_nearby_list_follows_the_kill_list_as_it_changes():
    """Someone of your own faction is on the nearby list only while they are on the Kill List."""
    same = "UnitFactionGroup=function() return 'Horde' end NexiumKillListDB={lists={a={entries={}}},settings={}} "
    seen = "tostring((DezzStreakRadar._fs[2]._text or ''):find('Evil Guy',1,true) ~= nil)"
    l = world(ENEMY + same)
    r = ev(l, "DB.radar=true T=T+100 " + TICK + "local a=" + seen +
              " NexiumKillListDB.lists.a.entries.x={f='Evil',l='Guy'} T=T+1 " + TICK + "local b=" + seen +
              " return a .. '|' .. b")
    assert r == "false|true", r


# ---------------------------------------------------------------- Black List send queue
def test_a_second_black_list_send_does_not_queue_the_same_lines_again():
    mine = ",".join("{n='Bad%d',f=1,u=%d}" % (i, 1000 - i) for i in range(60))
    setup = ("ADDON={} C_ChatInfo={SendAddonMessage=function(p,m,ch) ADDON[#ADDON+1]=ch..':'..m end, RegisterAddonMessagePrefix=function() end} "
             "IsInGuild=function() return true end NexiumBlackListDB={mine={" + mine + "}} ")
    l = world(setup)
    n = ev(l, "TIMERS={} ADDON={} SlashCmdList['DEZZSTREAK']('bl sync') SlashCmdList['DEZZSTREAK']('bl sync') "
              "for i=1,400 do if #TIMERS==0 then break end RUN_TIMERS() end return #ADDON")
    assert n == 62, "addon messages for a 60-name list sent twice in a row (61 once, plus the line already gone): %d" % n
    n = ev(l, "ADDON={} SlashCmdList['DEZZSTREAK']('bl sync') for i=1,400 do if #TIMERS==0 then break end RUN_TIMERS() end return #ADDON")
    assert n == 61, "a send after the queue has emptied is a full one: %d" % n


def test_a_remote_sighting_distance_is_marked_est_not_with_a_tilde():
    src = open(SRC, encoding="utf-8").read()
    assert '("est. %d yd")' in src and '"~%d yd"' not in src
