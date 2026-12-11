"""A long hand-off still says it was heard in a channel, so the point of contact offers it and
does not invite (the owner, 15 Nov 2026: only a whisper invites by itself)."""
import conftest
from test_group import world, invited
from test_team import pump, COMMS

Z = "Eastern Plaguelands"
TR = ("", "2. Trade (Services) - English 50", "", "", "", "", "Trade (Services)")


def test_a_long_channel_hand_off_is_offered_not_invited(monkeypatch):
    monkeypatch.setattr(conftest, "CHANAUTO", False)
    me_u, poc_u, lock_u = ("Me", "SHAMAN", 60, Z), ("Bonny Charms", "PRIEST", 60, Z), ("Yeet Lock", "WARLOCK", 60, Z)
    me = world({"player": me_u, "raid1": poc_u, "raid2": lock_u}, "summons = { price = 35 }", extra=COMMS)
    bone = world({"player": poc_u, "raid1": me_u, "raid2": lock_u}, "summons = { price = 35 }", extra=COMMS)
    for g in (me, bone):
        g.run('ServiceInviterDB.opts = { marks = false } SlashCmdList.SERVICEINVITER("team add Me, Bonny Charms, Yeet Lock")')
        g.run('SlashCmdList.SERVICEINVITER("team poc Bonny Charms")')
    pump(me, bone, "Me")
    pump(bone, me, "Bonny Charms")
    me.event("CHAT_MSG_CHANNEL", "looking for a mage port please, anyone around at the moment?", "Twelveletter", *TR)
    me.event("CHAT_MSG_CHANNEL", "to eastern plaguelands if possible, can pay whatever the going rate is", "Twelveletter", *TR)
    out = me.g.ADDON_OUT
    buys = [out[i][2] for i in range(1, len(out) + 1) if out[i][2].startswith("BUY")]
    assert len(buys) == 1
    f = buys[0].split("\t")
    assert len(buys[0]) <= 250 and len(f) == 13 and f[12] == "0"
    assert f[11].startswith("to eastern plaguelands")            # what they said is still there
    pump(me, bone, "Me")
    assert invited(bone) == []
    assert bone.status("Twelveletter") == "asked"
