"""The owner's question, 11 Dec 2026: something makes DezzStreak announce just the tier title ("FIRST BLOOD") alone.

Four paths were traced; each test below failed before its fix.
  1. a Bounty token (%g) in the streak or multi-kill message dropped the whole sentence around it on an ordinary kill;
  2. the message editor saves every keystroke and Escape put back nothing, so a half-deleted line ("%s!") stuck;
  3. "Post tiers to party" sent a second tier line to a party that had just been sent the streak line;
  4. CAPS ran the game's upper() over the player's name too.
Harness: tests/test_adversarial_findings.py's (controls first, so a red test is red for its own reason)."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import test_adversarial_findings as A  # noqa: E402

world, ev = A.world, A.ev

# the message editor's edit box and its "Looks like:" line, found by what they do (the harness has no names for them)
EDITOR = r'''
function OPEN() SlashCmdList["DEZZSTREAK"]("settings") end
function MSGBOX()
  local keep = DB.yellText
  for _, fr in ipairs(EVS_ALL) do
    local s = fr._scripts
    if s.OnTextChanged and s.OnEscapePressed and s.OnEnterPressed then
      fr._text = "PROBE" pcall(s.OnTextChanged, fr, true)
      if DB.yellText == "PROBE" then DB.yellText = keep fr._text = keep return fr end
    end
  end
  error("message edit box not found")
end
function TYPE(box, text) box._text = text box._scripts.OnTextChanged(box, true) end
function LOOKS()
  for _, fr in ipairs(EVS_ALL) do
    for _, f in ipairs(rawget(fr, "_fs") or {}) do
      if type(f._text) == "string" and f._text:find("Looks like:", 1, true) then return f._text end
    end
  end
  return ""
end
'''


def test_a_bounty_token_in_the_streak_message_keeps_the_rest_of_the_sentence():
    l = world()
    msg = ev(l, "DB.chYell=true DB.tierText='%s! %p is on a %n kill streak, %g so far!' T=T+100 BLOW('Some Body') FLUSH() return SENT[1].msg")
    assert msg == "First Blood! Me is on a 1 kill streak!", msg  # the clause goes whole (test_fix_bounty_clause.py)
    l = world()
    msg = ev(l, "DB.chYell=true DB.tierText='%s! %p is on a %n kill streak%g!' T=T+100 BLOW('Some Body') FLUSH() return SENT[1].msg")
    assert msg == "First Blood! Me is on a 1 kill streak!", msg


def test_a_bounty_token_in_the_multi_kill_message_keeps_the_rest_of_the_sentence():
    l = world()
    sent = ev(l, "DB.chYell=true DB.yellTier=false DB.multiText='%m! %p strikes again for %g!' "
                 "T=T+100 BLOW('A B') T=T+1 BLOW('C D') FLUSH() T=T+1 FLUSH() return ALL_SENT()")
    assert sent == "YELL: Double Kill! Me strikes again!", sent


def test_a_kill_list_kill_still_fills_the_bounty_in_and_still_drops_a_0g_sentence():
    """The sentence drop stays for what it was written for: a Kill List kill with no bounty."""
    nk = "NexiumKillListDB={lists={a={entries={x={f='Foe',l='Last'%s}}}},settings={}}"
    l = world(nk % ",b=1500")
    msg = ev(l, "DB.klYell=false DB.chYell=true DB.tierText='%s! %g bounty!' T=T+100 BLOW('Foe Last') FLUSH() return SENT[1].msg")
    assert msg == "First Blood! 1,500g bounty!", msg
    l = world(nk % "")
    msg = ev(l, "T=T+100 BLOW('Foe Last') FLUSH() return SENT[1].msg")
    assert msg == "Foe Last was on the Kill List!", msg


def test_the_editor_preview_shows_an_ordinary_kill_not_a_1500g_bounty():
    l = world()
    l.execute(EDITOR)
    looks = ev(l, "OPEN() local b = MSGBOX() TYPE(b, '%n kills and counting') return LOOKS()")
    assert "7 kills and counting" in looks, looks  # control: the preview is found and follows the box
    looks = ev(l, "local b = MSGBOX() TYPE(b, '%n kills, %g so far!') return LOOKS()")
    assert "7 kills!" in looks and "1,500g" not in looks, looks


def test_escape_in_the_message_editor_puts_the_line_back():
    l = world()
    l.execute(EDITOR)
    r = ev(l, "OPEN() local b = MSGBOX() b._scripts.OnEditFocusGained(b) TYPE(b, '%n') return DB.yellText")
    assert r == "%n", r  # control: typing is saved as you type
    r = ev(l, "local b = MSGBOX() b._scripts.OnEscapePressed(b) return DB.yellText .. '|' .. b._text")
    want = "%n kills and still standing! Who is next?"
    assert r == want + "|" + want, r


def test_enter_in_the_message_editor_keeps_what_was_typed():
    l = world()
    l.execute(EDITOR)
    r = ev(l, "OPEN() local b = MSGBOX() b._scripts.OnEditFocusGained(b) TYPE(b, 'New line %n') b._scripts.OnEnterPressed(b) return DB.yellText")
    assert r == "New line %n", r


GROUP = "IsInGroup=function() return true end"
DRAIN = "for i=1,6 do T=T+1 FLUSH() end return ALL_SENT()"


def test_post_tiers_to_party_does_not_repeat_a_streak_line_the_party_was_just_sent():
    l = world(GROUP)
    sent = ev(l, "DB.say=true DB.chYell=false DB.chGroup=true T=T+100 BLOW('Some Body') " + DRAIN)
    assert sent == "PARTY: First Blood! Me is on a 1 kill streak!", sent


def test_post_tiers_to_party_still_posts_when_the_streak_line_went_elsewhere():
    l = world(GROUP)
    sent = ev(l, "DB.say=true DB.chYell=true T=T+100 BLOW('Some Body') " + DRAIN)
    assert sent == "YELL: First Blood! Me is on a 1 kill streak! // PARTY: Me: FIRST BLOOD (1 kill)", sent
    l = world(GROUP)  # the streak yell switched off: the Group channel sent nothing, so the party line still goes
    sent = ev(l, "DB.say=true DB.chYell=false DB.chGroup=true DB.yellTier=false DB.yell=false T=T+100 BLOW('Some Body') " + DRAIN)
    assert sent == "PARTY: Me: FIRST BLOOD (1 kill)", sent


def test_caps_never_touches_the_bytes_of_an_accented_name():
    """A game whose upper() changes bytes above 127 (any non-C locale) would break the name right after the title."""
    bad = ("local up = string.upper string.upper = function(s) return (up(s):gsub('[\\128-\\255]', "
           "function(c) return string.char(c:byte() - 32 >= 128 and c:byte() - 32 or c:byte() - 1) end)) end "
           "UnitName = function() return 'Zo\\195\\169' end")
    l = world(bad)
    msg = ev(l, "DB.chYell=true DB.capsTier=true T=T+100 BLOW('Some Body') FLUSH() return SENT[1].msg")
    assert msg == "FIRST BLOOD! ZO\u00e9 IS ON A 1 KILL STREAK!", repr(msg)
