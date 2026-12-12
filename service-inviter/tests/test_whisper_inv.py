"""A whisper of "inv" invites, no ad needed and no switch (the owner, 15 Nov 2026: "when someone
whispers inv can it just auto invite no ask for confirmation")."""
from test_group import world, say_trade

LOCK = {"player": ("Me", "WARLOCK", 60, "Thunder Bluff")}


def test_a_whispered_inv_invites():
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.opts = { marks = false }')   # Auto-invite off, no ad
    g.event("CHAT_MSG_WHISPER", "inv", "Kaldrok", "", "", "", "", "", "", "")
    assert list(g.g.INVITED.values()) == ["Kaldrok"]


def test_inv_in_trade_still_needs_auto_invite():
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.opts = { marks = false }')
    say_trade(g, "Kaldrok", "inv")
    assert list(g.g.INVITED.values()) == []


def test_not_while_selling_is_off():
    """Off means off, even within 10 minutes of an ad (the owner, 11 Dec 2026, item 29)."""
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.opts = { marks = false }')
    g.run("ServiceInviter_Test.PostAd()")
    assert [m for ch, to, m in g.sent() if ch == "CHANNEL"], "the ad must have gone out for this test to mean anything"
    g.run('ServiceInviterDB.opts.enabled = false')
    g.event("CHAT_MSG_WHISPER", "inv", "Kaldrok", "", "", "", "", "", "", "")
    assert list(g.g.INVITED.values()) == []
def test_with_selling_off_a_keyword_invite_is_not_counted_as_an_ad_answer():
    """Keywords on, selling off: "inv" still invites as a keyword, but is not an answer to the ad (item 29)."""
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.opts = { marks = false, kwon = true }')
    g.run("ServiceInviter_Test.PostAd()")
    assert [m for ch, to, m in g.sent() if ch == "CHANNEL"], "the ad must have gone out for this test to mean anything"
    g.run('ServiceInviterDB.opts.enabled = false')
    g.event("CHAT_MSG_WHISPER", "inv", "Kaldrok", "", "", "", "", "", "", "")
    assert list(g.g.INVITED.values()) == ["Kaldrok"]
    assert "answered your ad" not in g.eval('ServiceInviter_Test.Jobs.Get("Kaldrok").why')
