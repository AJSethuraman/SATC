"""'for 40' is not forty people, and a buyer whose invite was declined or ran out can whisper again."""
import conftest
from test_group import world, say_trade, whisper, invited, job

LOCK = {"player": ("Me", "WARLOCK", 60, "Thunder Bluff")}


def lock():
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.opts = { marks = false }')
    return g


def test_for_40_is_not_a_head_count():
    g = lock()
    size = lambda t: g.eval('ServiceInviterCore.PartySize("%s")' % t)
    assert size("wtb summon to TB for 40") is None
    assert size("wtb summon to TB for 25") is None
    assert size("wtb summon to TB for 2") == 2
    assert size("wtb summon to TB for 5") == 5
    assert size("wtb summons to TB for 10 ppl") == 10
    assert size("wtb summons to TB for 10 people") == 10
    assert size("wtb summon to TB for 2 gold") is None


def test_a_whisper_for_40_is_invited():
    g = lock()
    whisper(g, "Kaldrok", "wtb summon to TB for 40")
    assert invited(g) == ["Kaldrok"]
    assert not any("people" in l for l in g.plain())


def test_decline_then_whisper_again_is_invited_again_with_the_same_request():
    g = lock()
    whisper(g, "Kaldrok", "wtb summon to TB")
    g.event("CHAT_MSG_SYSTEM", "Kaldrok declines your group invitation.")
    assert g.status("Kaldrok") == "declined"
    g.run("CLOCK = CLOCK + 30 ServiceInviterDB.services.summons.price = 50")   # the price moved since
    whisper(g, "Kaldrok", "inv")
    assert invited(g) == ["Kaldrok", "Kaldrok"]
    assert g.status("Kaldrok") == "invited"
    assert job(g, "Kaldrok", "dest") == "Thunder Bluff" and job(g, "Kaldrok", "price") == 35


def test_no_answer_then_whisper_again_is_invited_again():
    g = lock()
    g.run("ServiceInviterDB.cooldown = 600")
    whisper(g, "Kaldrok", "wtb summon to TB")
    g.run('CLOCK = CLOCK + 200 ServiceInviter_Test.Jobs.Expire(CLOCK)')
    assert g.status("Kaldrok") == "noanswer"
    whisper(g, "Kaldrok", "inv")
    assert invited(g) == ["Kaldrok", "Kaldrok"]


def test_a_channel_line_after_a_decline_still_waits():
    g = lock()                                            # auto-invite from channels is on in these tests
    say_trade(g, "Kaldrok", "wtb summon to TB")
    assert invited(g) == ["Kaldrok"]
    g.event("CHAT_MSG_SYSTEM", "Kaldrok declines your group invitation.")
    g.run("CLOCK = CLOCK + 30")
    say_trade(g, "Kaldrok", "wtb summon to TB")
    assert invited(g) == ["Kaldrok"]


def test_a_whisper_while_still_invited_waits():
    g = lock()
    whisper(g, "Kaldrok", "inv")
    g.run("CLOCK = CLOCK + 30")
    whisper(g, "Kaldrok", "inv")
    assert invited(g) == ["Kaldrok"]
