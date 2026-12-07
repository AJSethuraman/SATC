"""Adversarial findings for DezzStreak (dezzstreak/DezzStreak/DezzStreak.lua), written 6 Dec 2026 against 1.0.0, fixed in 1.0.1.

Each test asserted behavior a player would call correct and failed against 1.0.0; they now guard the fixes. Run with the
rest of the suite (`pytest -q` from dezzstreak/).

Five of the reviewer's findings were left out on purpose:
  - names differing only by a space ("Ann Lee" / "Annlee") colliding in the victim record and the Kill List lookup:
    player names cannot contain spaces, so it cannot happen;
  - keeping the streak and the session best across /reload: the owner's call;
  - every Kill List channel unticked also silencing the streak yell: a judgment call.

The harness is tests/test_findings.py's (Lua 5.1 through lupa, a small WoW mock) with one addition: font strings are
remembered on the frame that made them (frame._fs[n]), so the counter, the banner and the nearby list can be read back.

Where a test also proves the clean case (the same path with ordinary input does the right thing), that control is
asserted first, so a red test is red for the reason its docstring gives and not because the harness cannot reach it.
"""
import os
import sys

from lupa.lua51 import LuaRuntime

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_findings as _h  # noqa: E402  (the harness only; none of its tests are imported by name, so none are collected)

SEC, ev = _h.SEC, _h.ev

# remember every font string on the frame that made it, in the order they were made
_HOOK = 'if k=="HookScript" then'
_CAP = ('if k=="CreateFontString" then return function(self) local f=mkproxy() local t=rawget(self,"_fs") '
        'if not t then t={} rawset(self,"_fs",t) end t[#t+1]=f return f end end\n    ' + _HOOK)
assert _HOOK in _h.PRELUDE
PRELUDE = _h.PRELUDE.replace(_HOOK, _CAP, 1)

HELPERS = r'''
os.setlocale("C") -- bytes above 127 are never letters or punctuation, whatever the machine running the tests is set to
-- true when every "|" in s is half of a "||" pair (the only form the game's chat accepts)
function PIPES_OK(s) return (s:gsub("||", "")):find("|", 1, true) == nil end
function UTF8OK(s)
  local i, n = 1, #s
  while i <= n do
    local c = s:byte(i)
    local need = (c < 0x80 and 0) or (c >= 0xC2 and c < 0xE0 and 1) or (c >= 0xE0 and c < 0xF0 and 2) or (c >= 0xF0 and c < 0xF5 and 3) or -1
    if need < 0 or i + need > n then return false end
    for k = 1, need do local b = s:byte(i + k) if b < 0x80 or b > 0xBF then return false end end
    i = i + need + 1
  end
  return true
end
SPOKEN = {}
C_VoiceChat = { SpeakText = function(voice, text) SPOKEN[#SPOKEN + 1] = text end }
-- the counter's font strings, in the order the file makes them: 3 is the big streak number, 5 the session best
function STREAK_SHOWN() return DezzStreakCounter._fs[3]._text end
function SESSION_SHOWN() return DezzStreakCounter._fs[5]._text end
function ALL_SENT() local o = {} for _, s in ipairs(SENT) do o[#o + 1] = s.ch .. ": " .. s.msg end return table.concat(o, " // ") end
'''

# an enemy player on "target": TFIRST / TLAST / TGUILD say who, TON says whether they are there
ENEMY = (SEC + "TON=true TFIRST='Evil' TLAST='Guy' "
         "UnitExists=function(u) return u=='target' and TON end UnitIsPlayer=function() return true end "
         "UnitIsUnit=function() return false end UnitIsDeadOrGhost=function() return false end "
         "UnitFactionGroup=function(u) if u=='player' then return 'Horde' end return 'Alliance' end "
         "UnitName=function(u) if u=='target' then return TFIRST, TLAST end return 'Me' end "
         "GetGuildInfo=function(u) return TGUILD end ")


def world(setup="", db="{}"):
    l = LuaRuntime(unpack_returned_tuples=True)
    l.globals().SRC_TEXT = open(_h.SRC).read()
    l.globals().KIT_TEXT = open(_h.KIT).read()
    l.execute(PRELUDE)
    l.execute(HELPERS)
    if setup:
        l.execute(setup)
    l.execute("LOAD(" + db + ")")
    return l


# ------------------------------------------------------------------------------------------------ chat: the lone "|"
def test_a_bar_typed_into_a_message_is_doubled_before_it_is_sent():
    """The game drops a chat line that holds a lone "|" (guild-addons/CLAUDE.md: "the lone | that silently drops a chat
    line"). The message editor knows it: its "Looks like:" preview doubles every bar. The line that is really sent does
    not, so a player who types "%s | %n kills" sees a fine preview and never sees the yell."""
    l = world()
    ok = ev(l, "DB.chYell=true DB.tierText='%s plain %n' T=T+100 BLOW('Some Body') FLUSH() return SENT[1].msg")
    assert ok == "First Blood plain 1", ok  # control: an ordinary message goes out as typed
    l = world()
    msg = ev(l, "DB.chYell=true DB.tierText='%s | %n kills' T=T+100 BLOW('Some Body') FLUSH() return SENT[1].msg")
    assert ev(l, "return PIPES_OK(SENT[1].msg)"), "sent with a lone bar: %r" % msg


def test_a_bar_in_a_streak_name_is_doubled_in_the_party_line():
    """"Post tiers to party" builds its own line from the streak's name and never goes through Yell(), so it needs its own
    care. A streak renamed "First|Blood" (the editor takes it; the counter doubles the bar when it shows the name) puts a
    lone bar into party chat."""
    l = world("IsInGroup=function() return true end", db="{tiers={{n=1,t='First|Blood',s='',c=1}}}")
    r = ev(l, "DB.say=true DB.chYell=false T=T+100 BLOW('Some Body') FLUSH() return SENT[1].ch .. ': ' .. SENT[1].msg")
    assert r.startswith("PARTY: "), r
    assert ev(l, "return PIPES_OK(SENT[1].msg)"), "sent with a lone bar: %r" % r


def test_a_bar_in_a_kill_list_reason_is_doubled_in_the_yell():
    """%r puts the Kill List entry's reason into the yell. That text was written by whoever listed the player (often a
    guildmate), so one bar in someone else's reason silently loses your Kill List announcement."""
    l = world("NexiumKillListDB={lists={a={entries={x={f='Foe',l='Last',b=100,r='camped me | twice'}}}},settings={}}")
    msg = ev(l, "DB.kchYell=true DB.klText='%v down: %r' T=T+100 BLOW('Foe Last') FLUSH() return SENT[1].msg")
    assert ev(l, "return PIPES_OK(SENT[1].msg)"), "sent with a lone bar: %r" % msg


# ------------------------------------------------------------------------------------------------ chat: cut mid-letter
def test_a_long_yell_is_never_cut_in_the_middle_of_a_letter():
    """Yell() cuts a line to 250 bytes with msg:sub(1, 250). An accented letter is two bytes; when the cut lands between
    them the line ends in half a letter, which is not valid text. Every fixture name is plain ASCII, so the cut has only
    ever landed on a whole letter. The message box takes 200 letters and %v adds the victim's name on top."""
    l = world()
    r = ev(l, "DB.chYell=true DB.tierText=string.rep('x',198)..' %v' T=T+100 BLOW(string.rep('\\195\\169',30)) FLUSH() "
              "return #SENT[1].msg .. '|' .. tostring(UTF8OK(SENT[1].msg))")
    assert r.split("|")[1] == "true", "the %s byte line that was sent ends in half a letter" % r.split("|")[0]


def test_the_hated_guild_tag_is_never_cut_in_the_middle_of_a_letter():
    """The nearby list shows a hated guild's first word, cut to 10 bytes with :sub(1, 10). For a first word with accented
    letters the cut can land inside one, and the row is then drawn from broken text."""
    l = world(ENEMY + "TGUILD='x" + "\\195\\169" * 8 + " Olympus'")
    ok = ev(l, "DB.radar=true local rf=DezzStreakRadar rf._scripts.OnUpdate(rf,0.6) "
               "local row=DezzStreakRadar._fs[2]._text assert(row:find('Evil Guy',1,true), row) return UTF8OK(row)")
    assert ok, "row 1 of the nearby list holds half a letter"


def test_title_case_banners_leave_the_inside_of_an_accented_word_alone():
    """With "Show banner titles in ALL CAPS" off, banner phrases are put in Title Case. Title() finds words with %a, and
    in the game's Lua an accented letter is not %a, so it ends the word and the next letter is capitalised as if it began
    one: the hated guild "Los Ninos" with an n-tilde is announced as "Los NinOs Spotted" (with the tilde)."""
    l = world(ENEMY + "TGUILD='Los Ni\\195\\177os'")
    title = ev(l, "DB.bannerCaps=false DB.hated='Los' DB.radar=true local rf=DezzStreakRadar rf._scripts.OnUpdate(rf,0.6) "
                  "return DezzStreakBanner._fs[1]._text")
    assert title == "Los Niños Spotted", title


# ------------------------------------------------------------------------------------------------ kills
def test_your_killing_blow_counts_even_when_the_game_cannot_name_the_victim():
    """PARTY_KILL says you landed the killing blow on a player. If the victim is not your target, focus, mouseover or a
    nameplate and GetPlayerInfoByGUID has nothing yet, OnPartyKill returns and the kill is gone: no streak, no total.
    "Cannot tell who" is not "no kill". Everything downstream already copes with no name (%v becomes "someone", the
    victim record is skipped). Every existing kill test goes through BLOW(), which always supplies a name."""
    l = world()
    r = ev(l, "T=T+100 BLOW('Known Foe') return DB.kills .. '|' .. STREAK_SHOWN()")
    assert r == "1|1", r  # control: a named kill counts and shows
    r = ev(l, "T=T+100 FIRE('PARTY_KILL','Player-1-ME','Player-1-NOBODYKNOWS') return DB.kills .. '|' .. STREAK_SHOWN() .. '|' .. ERRS()")
    assert r == "2|2|", "kills | streak shown | errors after an unnamed killing blow: %s" % r


def test_two_different_players_killed_seconds_apart_both_count():
    """The "count it once" rule drops a second kill within 6 s when one name is the other's first word. It was written
    for the days when the honor message and PARTY_KILL both reported the same kill; today only PARTY_KILL counts, and it
    carries a GUID that RegisterKill is handed and never looks at. "Ann" and "Ann Lee" are two players with two GUIDs;
    killing both in one fight (an AoE, a cleave) must be two kills."""
    l = world()
    n = ev(l, "T=T+100 BLOW('Bob Stone') T=T+2 BLOW('Cat Stone') return DB.kills")
    assert n == 2, n  # control: two unrelated names two seconds apart are two kills
    l = world()
    n = ev(l, "T=T+100 BLOW('Ann') T=T+2 BLOW('Ann Lee') return DB.kills")
    assert n == 2, "kills counted for Ann (Player-1-Ann) then Ann Lee (Player-1-AnnLee): %s" % n


def test_a_kill_confirmed_after_you_died_does_not_start_your_next_life_at_one():
    """With "Also count kills that give no honor" off, a killing blow waits 2 s for its honor message before it counts.
    If you die inside those 2 s (a trade), the death resets the streak first and the late kill then sets it to 1, so you
    come back from the graveyard already on a streak. The streak starts over when you die; that kill belongs to the life
    that ended."""
    l = world()
    r = ev(l, "DB.noHonorKills=false T=T+100 BLOW('Foe A') HONOR('Foe A') T=T+2 RUN_TIMERS() return DB.kills .. '|' .. STREAK_SHOWN()")
    assert r == "1|1", r  # control: in this mode a kill with its honor message counts
    l = world()
    r = ev(l, "DB.noHonorKills=false T=T+100 BLOW('Foe A') HONOR('Foe A') T=T+1 FIRE('PLAYER_DEAD') T=T+1 RUN_TIMERS() "
              "return DB.kills .. '|' .. STREAK_SHOWN()")
    assert r == "1|0", "total kills | streak shown after dying: %s" % r


# ------------------------------------------------------------------------------------------------ announcements
def test_a_kill_list_target_with_no_bounty_is_not_announced_as_a_0g_bounty():
    """A Kill List entry does not need a bounty (Shift+click on "+ LIST" adds one with none). The banner knows: it only
    mentions a bounty above 0. The default yell does not: "%g bounty claimed" comes out as "0g bounty claimed by Me!".
    /dezz testlist, the only preview of this line, always uses a 1,500g entry."""
    l = world("NexiumKillListDB={lists={a={entries={x={f='Foe',l='Last',b=1500}}}},settings={}}")
    msg = ev(l, "T=T+100 BLOW('Foe Last') FLUSH() return SENT[1].msg")
    assert "1,500g bounty" in msg, msg  # control: a real bounty is announced
    l = world("NexiumKillListDB={lists={a={entries={x={f='Foe',l='Last'}}}},settings={}}")
    msg = ev(l, "T=T+100 BLOW('Foe Last') FLUSH() return SENT[1].msg")
    assert "0g" not in msg, msg


def test_an_empty_streak_message_does_not_swallow_the_every_n_kills_yell():
    """YellRules: "the every-N-kills milestone only fills in when nothing more specific fired". With the streak-name
    message left empty nothing more specific fires (Yell returns on an empty line), but YellRules has already marked the
    tier as sent, so the milestone at 5 kills (Rampage) is lost too. The same happens at 15 and 20."""
    quiet = "DB.chYell=true DB.yellHigh=false DB.yellMulti=false "
    kills = "for i=1,5 do T=T+20 BLOW('Foe'..string.char(64+i)..' X') FLUSH() end return ALL_SENT()"
    l = world()
    assert "Rampage" in ev(l, quiet + kills)  # control: with the default message the 5th kill yells its streak name
    l = world()
    sent = ev(l, quiet + "DB.tierText='' " + kills)
    assert "5 kills and still standing" in sent, "sent over five kills: %r" % sent


# ------------------------------------------------------------------------------------------------ nearby enemies
def test_a_kill_list_player_reported_by_a_guildmate_still_gets_the_spotted_alert_when_you_find_them():
    """"A Kill List target gets the full treatment: banner, flash, voice and sound (once a minute per player)". The
    once-a-minute stamp is kept in one table by two functions on two clocks: RadarPoll (a guildmate's report) writes the
    server's clock (seconds since 1970), RadarAdd (you see them yourself) compares against GetTime() (seconds since the
    PC started). After one guild report the stamp is about fifty years ahead of GetTime(), so when you reach that player
    ten minutes later there is no banner and no spoken alert, for the rest of the session."""
    listed = "NexiumKillListDB={lists={a={entries={x={f='Evil',l='Guy',st=%s,sb='Other',b=0}}}},settings={}}"
    see = "TON=true rf._scripts.OnUpdate(rf,0.6) return table.concat(SPOKEN, ';')"
    l = world(ENEMY + "TON=false " + listed % "nil")
    spoken = ev(l, "DB.radar=true local rf=DezzStreakRadar " + see)
    assert spoken == "Kill list target spotted", spoken  # control: with no guild report first, finding them speaks
    l = world(ENEMY + "TON=false " + listed % "SERVER-30")
    spoken = ev(l, """DB.radar=true local rf=DezzStreakRadar
        rf._scripts.OnUpdate(rf,2.1)                              -- first look at the list: nothing is alerted
        NexiumKillListDB.lists.a.entries.x.st=SERVER-5            -- a guildmate reports Evil Guy
        rf._scripts.OnUpdate(rf,2.1)
        assert(table.concat(SPOKEN, ';') == 'Kill list target reported', table.concat(SPOKEN, ';'))
        SPOKEN={} T=T+600 SERVER=SERVER+600 rf._scripts.OnUpdate(rf,0.6)   -- ten minutes pass; the report has aged out
        """ + see)
    assert spoken == "Kill list target spotted", "spoken when you find them ten minutes after the report: %r" % spoken
