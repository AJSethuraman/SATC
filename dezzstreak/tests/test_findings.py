"""Adversarial findings for DezzStreak.d.lua. Every test asserts correct behavior and FAILS against the current source.
Run: python3 /tmp/adv/test_findings.py   (or python3 -m pytest /tmp/adv/test_findings.py)
Harness: Lua 5.1 (lupa.lua51) with a small WoW mock. Frame proxies record SetAttribute/SetText/scripts; C_Timer.After is queued
(RUN_TIMERS), GetTime is T, chat goes to SENT, print goes to OUT. The addon source is only read, never modified."""
import sys
from lupa.lua51 import LuaRuntime

import os
SRC = os.environ.get("DEZZ_SRC", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "DezzStreak", "DezzStreak.lua"))
KIT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "DezzStreak", "Kit.lua")  # the shared UI kit, loaded first

PRELUDE = r'''
T = 100000
SERVER = 1700000000
OUT, SENT, EVS_ALL, HOOKS, TIMERS, NAMED = {}, {}, {}, {}, {}, {}
SENT = {}
local function mkproxy(name)
  local o = {_attr={}, _text="", _shown=false, _scripts={}, _ev={}, _name=name}
  local mt = {}
  mt.__index = function(s,k)
    if k=="SetScript" then return function(self,a,b) self._scripts[a]=b end end
    if k=="GetScript" then return function(self,a) return self._scripts[a] end end
    if k=="RegisterEvent" then return function(self,e) self._ev[e]=true end end
    if k=="UnregisterEvent" then return function(self,e) self._ev[e]=nil end end
    if k=="SetAttribute" then return function(self,a,v) self._attr[a]=v end end
    if k=="GetAttribute" then return function(self,a) return self._attr[a] end end
    if k=="SetText" then return function(self,t) self._text=t end end
    if k=="GetText" then return function(self) return self._text end end
    if k=="Show" then return function(self) self._shown=true end end
    if k=="Hide" then return function(self) self._shown=false end end
    if k=="SetShown" then return function(self,v) self._shown=v and true or false end end
    if k=="IsShown" or k=="IsVisible" then return function(self) return self._shown end end
    if k=="GetEffectiveScale" or k=="GetFrameLevel" then return function() return 1 end end
    if k=="GetStringWidth" then return function() return 50 end end
    if k=="GetWidth" or k=="GetHeight" then return function() return 100 end end
    if k=="GetNumPoints" then return function() return 0 end end
    if k=="HookScript" then return function() end end
    if type(k)=='string' and k:match('^%l') then return nil end
    return function(self,...) return mkproxy() end
  end
  mt.__call = function() return mkproxy() end
  return setmetatable(o, mt)
end
PX = mkproxy
CreateFrame = function(kind, name, parent, tmpl)
  local f = mkproxy(name)
  if name then NAMED[name] = f; _G[name] = f end
  EVS_ALL[#EVS_ALL+1] = f
  return f
end
UIParent = mkproxy() WorldFrame = mkproxy() UIErrorsFrame = mkproxy() Minimap = mkproxy() GameTooltip = mkproxy()
STANDARD_TEXT_FONT = "x"
GetTime = function() return T end
GetServerTime = function() return SERVER end
hooksecurefunc = function(n, f) HOOKS[n] = f end
SlashCmdList = {}
IsInGuild = function() return false end IsInGroup = function() return false end IsInRaid = function() return false end
UnitName = function() return "Me" end GetNumLanguages = function() return 0 end
PlaySound = function() end PlaySoundFile = function() end
SendChatMessage = function(msg, ch, lang) SENT[#SENT+1] = {msg=msg, ch=ch} end
print = function(...) local t = {} for i=1,select('#',...) do t[#t+1]=tostring((select(i,...))) end OUT[#OUT+1]=table.concat(t," ") end
C_Timer = { After = function(d, f) TIMERS[#TIMERS+1] = {d=d, f=f} end }
function RUN_TIMERS() local t = TIMERS TIMERS = {} for _, x in ipairs(t) do x.f() end end
InCombatLockdown = function() return false end
UnitFactionGroup = function() return "Horde" end
tinsert = table.insert UISpecialFrames = {}
strtrim = function(x) return x end
wipe = function(t) for k in pairs(t) do t[k]=nil end return t end
UnitExists = function() return false end
UnitGUID = function(u) if u == "player" then return "Player-1-ME" end return nil end
RAID_CLASS_COLORS = {}
StaticPopupDialogs = {} StaticPopup_Show = function() end
function FIRE(ev, ...) local f = MAIN return f._scripts.OnEvent(f, ev, ...) end
function FLUSH() HOOKS.UseAction() end
function LOAD(dbinit)
  DezzStreakDB = dbinit
  local src = SRC_TEXT
  NS = {}
  if KIT_TEXT then local k, ke = loadstring(KIT_TEXT) if not k then error(ke) end k("DezzStreak", NS) end
  local f, e = loadstring(src) if not f then error(e) end
  f("DezzStreak", NS)
  for _, fr in ipairs(EVS_ALL) do if fr._ev.ADDON_LOADED then MAIN = fr end end
  FIRE("ADDON_LOADED", "DezzStreak")
  DB = DezzStreakDB
end
function HONOR(name) FIRE("CHAT_MSG_COMBAT_HONOR_GAIN", name .. " dies, honorable kill Rank: Scout (Estimated Honor Points: 10)") end
-- your own killing blow: PARTY_KILL(attacker = you, target = a player GUID whose name the game can tell us)
GUIDNAME = {}
GetPlayerInfoByGUID = function(g) local n = GUIDNAME[g] if n then return nil, nil, nil, nil, nil, n, "" end end
function BLOW(name) local g = "Player-1-" .. name:gsub("%s", "") GUIDNAME[g] = name FIRE("PARTY_KILL", "Player-1-ME", g) end
function ASSIST(name) HONOR(name) end
function ERRS() local r = {} for _, l in ipairs(OUT) do if l:find("hit an error") then r[#r+1]=l end end return table.concat(r, "\n") end
'''



def world(setup="", db="{}"):
    """fresh Lua 5.1 world with the addon loaded; `setup` runs before load, `db` is the saved-variables table literal"""
    l = LuaRuntime(unpack_returned_tuples=True)
    l.globals().SRC_TEXT = open(SRC).read()
    l.globals().KIT_TEXT = open(KIT).read()
    l.execute(PRELUDE)
    if setup:
        l.execute(setup)
    l.execute("LOAD(" + db + ")")
    return l



# ---------------------------------------------------------------- helpers
SEC = r"""
local rawtype = type
SECRET = setmetatable({}, {__mode='k'})
local function err() error('attempt to use a secret value') end
function MKSECRET(s)
  local o = setmetatable({}, {__concat=err, __index=err, __lt=err, __le=err, __len=err, __add=err, __tostring=err})
  SECRET[o] = true
  return o
end
type = function(v) if SECRET[v] then return 'string' end return rawtype(v) end
issecretvalue = function(v) return SECRET[v] == true end
"""
NK_ONE = "NexiumKillListDB={lists={a={entries={x={f='Evil',l='%s',st=SERVER-30,sb='Other',b=0}}}},settings={}}"
REC = ("C_DeathRecap={GetRecapEvents=function() return RECAP end} "
       "C_PlayerInfo={GUIDIsPlayer=function(g) return g:find('^Player')~=nil end}")


def ev(l, body):
    return l.eval("(function() " + body + " end)()")


# ---------------------------------------------------------------- findings
def test_say_option_must_not_queue_party_chat_during_preview():
    """/dezz test (and the minimap shift-click) is a preview: nothing may be sent. Yell() and Guild() honour `testing`,
    but RegisterKill's own 'Post tiers to party' (DB.say) push goes straight into pendingYell, so the next key press sends
    real PARTY chat for a fake streak."""
    l = world("IsInGroup=function() return true end")
    n = ev(l, """DB.say=true DB.chYell=false DB.chGuild=false
        SlashCmdList.DEZZSTREAK('test 5')
        for i=1,15 do FLUSH() end
        local n=0 for _,s in ipairs(SENT) do if s.ch=='PARTY' then n=n+1 end end return n""")
    assert n == 0, "preview sent %d real PARTY lines" % n


def test_chat_queue_cap_of_10_also_holds_for_guild_lines():
    """The chat queue is capped at 10 ('never let a long chain build a pile'). Yell() trims to 10 and only then calls
    Guild(), which appends, so with Yell+Guild both on the queue settles at 11 and 11 lines go out."""
    l = world("IsInGuild=function() return true end")
    n = ev(l, """DB.chYell=true DB.chGuild=true
        for i=1,30 do T=T+1 BLOW(string.char(65+i%26)..string.char(97+(i*7)%26)..i) end
        for i=1,60 do T=T+0.2 FLUSH() end return #SENT""")
    assert n <= 10, "queue held %d lines, cap is 10" % n


def test_old_saved_victims_stored_as_plain_numbers_do_not_break_kills():
    """Older DezzStreakDB versions stored victims[key] as a plain number. A kill of such a victim must still count and
    announce, and /dezz kills must work. RegisterKill does rec.n on the number and throws, so the kill is half counted
    (streak/kills bumped, no banner, no yell), and /dezz kills throws too."""
    l = world("", db="{victims={foe=3}}")
    errs = ev(l, "BLOW('Foe') return ERRS()")
    r_ = ev(l, "local a,b=pcall(SlashCmdList.DEZZSTREAK,'kills') return tostring(a)..'|'..tostring(b)"); ok, msg = r_.split('|')[0]=='true', r_
    assert errs == "" and ok, "kill path error: %r ; /dezz kills: %r" % (errs, msg)


def test_distinct_player_whose_name_extends_previous_victim_is_not_deduped():
    """The 'count it once' dedupe treats any name that merely starts with the last victim's name (within 6 s) as the same
    kill. 'Ann Lee' then 'Ann Leeson' are different players; the second kill must count."""
    l = world("")
    n = ev(l, "T=T+100 BLOW('Ann Lee') T=T+2 BLOW('Ann Leeson') return DB.kills")
    assert n == 2, "kills counted: %s" % n


def test_radar_row_macro_cannot_be_injected_through_remote_entry_name():
    """Rows run '/targetexact <name>' as a secure macro. For guild-reported (remote) Kill List entries the name comes
    straight from e.f/e.l with no filtering (FindChunks rejects %c | /, the row path does not), so a newline in a name
    adds a second macro line."""
    l = world(NK_ONE % "Guy\\n/cast Evil")
    mt = ev(l, """DB.radar=true DB.enabled=true
        local rf=DezzStreakRadar
        rf._scripts.OnUpdate(rf,2.1)
        NexiumKillListDB.lists.a.entries.x.st=SERVER-5
        rf._scripts.OnUpdate(rf,2.1)
        return tostring(DezzStreakRadarRow1._attr.macrotext)""")
    assert "/cast" not in mt, "row macro became: %r" % mt


def test_distance_band_recovers_after_a_stretch_of_unanswered_checks():
    """IsItemInRange answering nil/secret for a while (combat, restricted unit) must not disable distance for the rest of
    the session. After >20 unanswered calls every item lands in R.bad permanently, so Band/Text return nil forever even
    once the game answers again."""
    l = world("")
    r = ev(l, """local R=DezzStreakRNG
        C_Item={IsItemInRange=function() return nil end}
        for i=1,25 do R.Band('target') end
        C_Item={IsItemInRange=function() return true end}
        return tostring(R.Text('target'))""")
    assert r == "under 5 yd", "Text after the game answers again: %s" % r


def test_remote_kill_list_report_chat_line_respects_pause_button():
    """The pause button pauses the nearby-enemy chat lines; RadarAdd checks DB.radarPaused for its Kill List chat lines.
    The guild-reported 'Kill List target reported' chat line in RadarPoll does not check it."""
    l = world(NK_ONE % "Guy")
    out = ev(l, """DB.radar=true DB.enabled=true DB.radarPaused=true DB.radarChat=true
        local rf=DezzStreakRadar
        rf._scripts.OnUpdate(rf,2.1)
        NexiumKillListDB.lists.a.entries.x.st=SERVER-5
        OUT={}
        rf._scripts.OnUpdate(rf,2.1)
        return table.concat(OUT,' // ')""")
    assert "reported" not in out, "printed while paused: %r" % out


def test_find_button_macro_chunk_never_exceeds_255_characters():
    """The Find button macro must stay within 255 characters. A single Kill List name whose '/targetexact ' line is
    longer than the 228 budget is still appended to an empty chunk, producing a 334 character macro."""
    l = world("NexiumKillListDB={lists={a={entries={x={f=string.rep('A',300),l='Z'}}}},settings={}}")
    n = ev(l, """DezzStreakFind._scripts.PreClick() return #(DezzStreakFind._attr.macrotext or '')""")
    assert n <= 255, "macro length %d" % n


def test_party_kill_foreign_realm_suffix_is_stripped_like_the_honor_path():
    """The honor path strips any '-Realm' from the victim; the PARTY_KILL path (UnitFull) strips only 'Realm%d' or your
    own realm. Same victim, same Kill List entry: honor credits it, PARTY_KILL files 'foelastwhitemane' and gives no
    Kill List kill or bounty."""
    setup = ("NexiumKillListDB={lists={a={entries={x={f='Foe',l='Last',b=100}}}},settings={}} "
             "UnitGUID=function(u) if u=='player' then return 'Player-1-ME' end if u=='target' then return 'Player-1-FOE' end end "
             "UnitName=function(u) if u=='target' then return 'Foe','Last' end return 'Me' end "
             "GetUnitName=function(u) if u=='target' then return 'Foe Last-Whitemane' end return 'Me' end")
    l = world(setup)
    n = ev(l, "FIRE('PARTY_KILL','Player-1-ME','Player-1-FOE') return DB.listKills or 0")
    assert n == 1, "Kill List kills credited via PARTY_KILL: %s (victim key: %s)" % (n, ev(l, "return tostring(next(DB.victims))"))


def test_disabling_addon_puts_back_the_kill_list_settings_it_switched_off():
    """KLCompat's header: when DezzStreak stops doing that job the old value is put back. /dezz off (and the minimap
    right click) never calls KLCompat, so the Kill List's announce and sound stay off while DezzStreak is off too."""
    l = world("NexiumKillListDB={lists={},settings={announce=true,sound=true}}")
    a, s = ev(l, """DB.chGuild=true DB.radar=true DB.radarSound=true
        SlashCmdList.DEZZSTREAK('kl')
        SlashCmdList.DEZZSTREAK('off')
        return NexiumKillListDB.settings.announce, NexiumKillListDB.settings.sound""")
    assert a is True and s is True, "after /dezz off: announce=%s sound=%s" % (a, s)


def test_secret_unit_name_does_not_raise_in_nearby_scan():
    """Values the game marks secret must not be concatenated or compared. ReadUnit expects a hidden name ('name hidden by
    the game') but UnitFull concatenates UnitName's first value with the surname before any issecretvalue check, so the
    radar OnUpdate throws (every 0.5 s while that unit exists). Secret modelled as an object that errors on concat/index."""
    setup = (SEC + "UnitExists=function(u) return u=='target' end UnitIsPlayer=function() return true end "
             "UnitIsUnit=function() return false end UnitIsDeadOrGhost=function() return false end "
             "UnitFactionGroup=function(u) if u=='player' then return 'Horde' end return 'Alliance' end "
             "UnitName=function(u) if u=='target' then return MKSECRET('x'),'Last' end return 'Me' end")
    l = world(setup)
    e = ev(l, "local rf=DezzStreakRadar local a,b=pcall(rf._scripts.OnUpdate,rf,0.6) if a then return 'OK' end return tostring(b)"); ok = e == "OK"
    assert ok, "radar tick raised: %s" % e


def test_death_recap_first_name_shared_by_two_known_players_is_not_guessed():
    """The code says the killer is never guessed. When the recap only gives 'Ann' and two different 'Ann ...' players are
    known (victims table), FullFromSeen returns whichever pairs() yields first, so the death is blamed on a specific
    full name. Expected: keep 'Ann'."""
    l = world(REC + " RECAP={{sourceGUID='Player-1-X',sourceName='Ann',timestamp=5}}")
    names = ev(l, """T=T+100 BLOW('Ann Lee') T=T+100 BLOW('Ann Bee')
        FIRE('PLAYER_DEAD') RUN_TIMERS()
        local k={} for _,r in pairs(DB.killedBy) do k[#k+1]=r.name end return table.concat(k,',')""")
    assert names == "Ann", "death attributed to %r" % names





def test_remote_report_with_future_timestamp_ages_out():
    """Remote Kill List sightings expire after REMOTE_TTL (180 s). A report whose st is in the future (clock skew or a bad
    sender) gets t = GetTime() + (st - now), so it never ages out and sits in the list (sorted first) long past the TTL."""
    l = world("NexiumKillListDB={lists={a={entries={x={f='Evil',l='Guy',st=SERVER+5000,sb='Other',b=0}}}},settings={}}")
    mt = ev(l, """DB.radar=true DB.enabled=true DB.radarChat=false
        local rf=DezzStreakRadar
        rf._scripts.OnUpdate(rf,2.1)
        NexiumKillListDB.lists.a.entries.x.st=SERVER+5001
        rf._scripts.OnUpdate(rf,2.1)
        T=T+1000
        rf._scripts.OnUpdate(rf,0.6)
        return tostring(DezzStreakRadarRow1._attr.macrotext)""")
    assert mt == "", "row still bound 1000 s after the report: %r" % mt




def test_honor_message_alone_is_an_assist_not_a_kill():
    """You get an honor message when you only helped. That must never count as a kill, add to the streak, or create a
    victim record; only your own killing blow (PARTY_KILL) does."""
    l = world("")
    r = ev(l, "ASSIST('Helped Kill') RUN_TIMERS() return DB.kills..'|'..(next(DB.victims) and 'v' or '-')")
    assert r == "0|-", "assist counted: %s" % r
    r = ev(l, "BLOW('Real Kill') RUN_TIMERS() return DB.kills..'|'..(next(DB.victims) and 'v' or '-')")
    assert r == "1|v", "killing blow not counted: %s" % r


def test_one_chat_line_per_input_instant():
    """One key press reaches several hooks at once. The game refuses a second chat send in the same input (blocked from
    UNKNOWN(), the line never posts), so with a yell and a guild line waiting, two flushes at the same instant must send
    only the first; the guild line goes with the next input."""
    l = world("IsInGuild=function() return true end")
    r = ev(l, """DB.chYell=true DB.chGuild=true T=T+100 BLOW('Some Body')
        FLUSH() FLUSH()
        local a=#SENT
        T=T+0.5 FLUSH()
        return a..'|'..#SENT..'|'..SENT[#SENT].ch""")
    assert r == "1|2|GUILD", "sent per instant / after next input / last channel: %s" % r



def test_hated_guild_player_is_flagged_on_the_radar():
    """An enemy player in a hated guild (default Olympus) raises a banner and a chat line naming the guild, and the row shows it."""
    setup = (SEC + "UnitExists=function(u) return u=='target' end UnitIsPlayer=function() return true end "
             "UnitIsUnit=function() return false end UnitIsDeadOrGhost=function() return false end "
             "UnitFactionGroup=function(u) if u=='player' then return 'Horde' end return 'Alliance' end "
             "UnitName=function(u) if u=='target' then return 'Evil','' end return 'Me' end "
             "GetGuildInfo=function(u) return 'Olympus Rising' end")
    l = world(setup)
    r = ev(l, """DB.radar=true DB.enabled=true DB.radarChat=true
        local rf=DezzStreakRadar rf._scripts.OnUpdate(rf,0.6)
        local n=0 for _,o in ipairs(OUT) do if o:find('OLYMPUS RISING') then n=n+1 end end
        return n .. '|' .. tostring(DezzStreak_Hated('Olympus Rising')) .. '|' .. tostring(DezzStreak_Hated('Other'))""")
    assert str(r).startswith("1|Olympus Rising|"), r


if __name__ == "__main__":
    bad = 0
    for n in [k for k in list(globals()) if k.startswith("test_")]:
        try:
            globals()[n](); print("PASS", n)
        except AssertionError as e:
            bad += 1; print("FAIL", n, "-", e)
    print(bad, "failing")

