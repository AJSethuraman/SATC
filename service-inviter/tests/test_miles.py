"""!miles (the owner, 12 Dec 2026: "we want a command where they can type !miles and see how many
trips they have taken", "including where they took the trip to"). Answered the way it was asked;
on a team only by the point of contact; once a minute per person."""
from test_group import world, whisper
from test_team import pair

LOCK = {"player": ("Me", "WARLOCK", 60, "Thunder Bluff")}
BOOK = ('ServiceInviterDB.customers = { Kaldrok = { n = 8, by = { summons = 7, blessing = 1 }, worth = 0, first = 1, last = 2, '
        'to = { ["Thunder Bluff"] = 4, Orgrimmar = 2, Undercity = 1, ["?"] = 1 } } }')
REPLY = "7 trips: Thunder Bluff 4, Orgrimmar 2, Undercity 1."


def solo(extra="", free=False):
    g = world(LOCK, "summons = { price = 35 }", extra=extra)
    g.run(BOOK + (" ServiceInviterDB.opts = { freetrip = true }" if free else ""))
    return g


def test_a_whisper_is_whispered_back_with_trips_and_places():
    g = solo()
    whisper(g, "Kaldrok", "!miles")
    assert g.sent() == [("WHISPER", "Kaldrok", REPLY)]


def test_with_free_trips_on_it_says_which_is_free():
    g = solo(free=True)
    whisper(g, "Kaldrok", "!MILES ")
    assert g.sent() == [("WHISPER", "Kaldrok", REPLY + " 10th is free.")]
    g.run('ServiceInviterDB.customers.Kaldrok.by.summons = 10 ServiceInviter_Test.Jobs.milesAt = {}')
    whisper(g, "Kaldrok", "!miles")
    assert g.sent()[-1][2].endswith("20th is free.")             # the 10th was the free one


def test_party_and_raid_are_answered_there():
    g = solo()
    g.event("CHAT_MSG_PARTY", "!miles", "Kaldrok")
    assert g.sent() == [("PARTY", None, REPLY)]
    g = solo()
    g.event("CHAT_MSG_RAID_LEADER", "!miles", "Kaldrok")
    assert g.sent() == [("RAID", None, REPLY)]


def test_nobody_with_no_trips_gets_no_trips_yet():
    g = solo()
    whisper(g, "Stranger", "!miles")
    assert g.sent() == [("WHISPER", "Stranger", "No trips yet.")]


def test_once_a_minute_per_person():
    g = solo()
    whisper(g, "Kaldrok", "!miles")
    whisper(g, "Kaldrok", "!miles")
    g.event("CHAT_MSG_PARTY", "!miles", "Kaldrok")
    assert len(g.sent()) == 1
    whisper(g, "Stranger", "!miles")                               # someone else is answered
    assert len(g.sent()) == 2
    g.run("CLOCK = CLOCK + 61")
    whisper(g, "Kaldrok", "!miles")
    assert len(g.sent()) == 3


def test_only_the_word_itself_counts():
    g = solo()
    whisper(g, "Kaldrok", "what is !miles")
    assert not any(m.startswith("7 trips") for _, _, m in g.sent())


def test_test_mode_shows_it_to_you_instead():
    g = solo()
    g.run("ServiceInviterDB.dryrun = true")
    whisper(g, "Kaldrok", "!miles")
    assert g.sent() == []
    assert any("TEST" in l and "whisper to Kaldrok" in l and REPLY in l for l in g.plain())


def test_on_a_team_only_the_point_of_contact_answers():
    me, bone = pair()
    for g in (me, bone):
        g.run(BOOK)
    whisper(me, "Kaldrok", "!miles")
    me.event("CHAT_MSG_RAID", "!miles", "Kaldrok")
    assert me.sent() == []
    assert not me.eval("ServiceInviter_Test.Jobs.milesAt and next(ServiceInviter_Test.Jobs.milesAt)")   # not even counted
    bone.event("CHAT_MSG_RAID", "!miles", "Kaldrok")
    assert bone.sent() == [("RAID", None, REPLY)]


def test_a_long_list_of_places_is_cut_to_fit_one_chat_line():
    g = solo()
    places = ", ".join(f'["Some Very Long Place Name {i:02d}"] = {i}' for i in range(1, 30))
    g.run(f"ServiceInviterDB.customers.Kaldrok.to = {{ {places} }}")
    whisper(g, "Kaldrok", "!miles")
    text = g.sent()[0][2]
    assert len(text) <= 255 and text.startswith("7 trips: Some Very Long Place Name 29 29, ") and " more." in text


def test_no_places_on_record_still_counts_the_trips():
    g = solo()
    g.run('ServiceInviterDB.customers.Kaldrok.to = { ["?"] = 7 }')
    whisper(g, "Kaldrok", "!miles")
    assert g.sent() == [("WHISPER", "Kaldrok", "7 trips.")]


def test_the_team_books_count_too():
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.teambooks = { ["Bone Charms"] = { rev = 1, customers = { Kaldrok = '
          '{ n = 1, by = { summons = 1 }, to = { Orgrimmar = 1 } } }, scammers = {}, an = {} } }')
    whisper(g, "Kaldrok", "!miles")
    assert g.sent() == [("WHISPER", "Kaldrok", "1 trip: Orgrimmar 1.")]


def test_empty_boxes_say_nothing_and_your_own_text_is_used():
    g = solo()
    g.run('ServiceInviterDB.milesmsg = "" ServiceInviterDB.milesnone = ""')
    whisper(g, "Kaldrok", "!miles")
    whisper(g, "Stranger", "!miles")
    assert g.sent() == []
    g = solo()
    g.run('ServiceInviterDB.milesmsg = "{name}, {count} with us"')
    whisper(g, "Kaldrok", "!miles")
    assert g.sent() == [("WHISPER", "Kaldrok", "Kaldrok, 7 trips with us")]


def test_setup_has_both_boxes_with_their_defaults_and_old_settings_keep_working():
    g = solo()
    g.run("S = ServiceInviter_Test.BuildSetup() S:Show() S.Load()")
    b = "ServiceInviter_Test.SetupBoxes()"
    assert g.eval(f"{b}.milesmsg:GetText()") == "{count}: {places}. {freeat} is free."
    assert g.eval(f"{b}.milesnone:GetText()") == "No trips yet."
    g.run("S.Save()")
    assert g.eval("ServiceInviterDB.milesmsg") is None and g.eval("ServiceInviterDB.milesnone") is None
    g.run(f'{b}.milesnone:SetText("") S.Save()')
    assert g.eval("ServiceInviterDB.milesnone") == ""


def test_preview_shows_the_reply():
    g = solo()
    n = g.eval("#ServiceInviter_Test.Preview('Warlock')")
    lines = " ".join(g.eval(f"ServiceInviter_Test.Preview('Warlock')[{i}]") for i in range(1, n + 1))
    assert REPLY in lines and "No trips yet." in lines


def test_the_team_setup_carries_both_texts():
    g = solo()
    g.run('ServiceInviterDB.milesmsg = "M {count}" ServiceInviterDB.milesnone = ""')
    paths = g.eval('(function() local t = {} for _, e in ipairs(ServiceInviter_Test.Jobs.SetupEntries()) do t[#t+1] = e[1] .. "=" .. e[2] end return table.concat(t, ";") end)()')
    assert "s:milesmsg=sM {count}" in paths and "s:milesnone=s;" in paths + ";"


def test_your_own_miles_in_party_is_not_answered_in_the_group():
    g = solo()
    g.event("CHAT_MSG_PARTY", "!miles", "Me")
    g.event("CHAT_MSG_RAID", "!miles", "Me")
    assert g.sent() == []
    g.run("ServiceInviterDB.dryrun = true")                        # test mode: shown to you, to try it
    g.event("CHAT_MSG_PARTY", "!miles", "Me")
    assert any("TEST" in l and "No trips yet." in l for l in g.plain())


def test_a_team_with_no_point_of_contact_answers_once_in_the_group():
    me, bone = pair()
    for g in (me, bone):
        g.run(BOOK + ' SlashCmdList.SERVICEINVITER("team poc none")')
    assert me.eval("ServiceInviter_Test.Jobs.POC()") is None
    me.event("CHAT_MSG_RAID", "!miles", "Kaldrok")
    bone.event("CHAT_MSG_RAID", "!miles", "Kaldrok")
    assert len(me.sent()) + len(bone.sent()) == 1
    whisper(me, "Kaldrok", "!miles")                               # a whisper is only heard by one: answered
    assert me.sent()[-1] == ("WHISPER", "Kaldrok", REPLY)
