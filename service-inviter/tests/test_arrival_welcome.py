"""The arrival welcome (the owner, 12 Dec 2026: "i want that to somehow be able to be configured to
say something like Welcome [back] to Thunder Bluff! [This is your nth trip here)"). A box on the
Messages tab with Whisper / Party / Off like the others; Off until you pick, because the pay
reminder already opens with "Welcome to {here}"."""
import pytest

from test_group import world, say_trade
from test_team import pair

LOCK = {"player": ("Me", "SHAMAN", 60, "Thunder Bluff"), "party1": ("Grimtotem", "WARLOCK", 60, "Thunder Bluff")}


def book(total, here):
    return ('ServiceInviterDB.customers = { Kaldrok = { n = %d, by = { summons = %d }, worth = 0, first = 1, last = 2, '
            'to = { ["Thunder Bluff"] = %d, Orgrimmar = %d } } }' % (total, total, here, total - here))


def land(g, quote_first=True):
    if quote_first:
        say_trade(g, "Kaldrok", "WTB summon to TB")
    else:   # a row nobody quoted: joined on someone else's invite, then summoned
        g.run('ServiceInviter_Test.Jobs.New("Kaldrok", "(joined your group)", "invited by someone else", "-") '
              'ServiceInviter_Test.Jobs.Get("Kaldrok").service = "summons" ServiceInviter_Test.Jobs.Get("Kaldrok").dest = "Thunder Bluff"')
    g.run('''local J = ServiceInviter_Test.Jobs J.Joined("Kaldrok") J.Set("Kaldrok", "summoned")
             UNITS.party2 = { "Kaldrok", "MAGE", 44, "Thunder Bluff" } GROUP["Kaldrok"] = true
             CLOCK = CLOCK + 2 ServiceInviter_Test.CheckArrivals()''')


def arrival(total=0, here=0, route="group", text=None, extra="", quote_first=True):
    g = world(LOCK, "summons = { price = 35 }", extra=extra)
    g.run('ServiceInviterDB.opts = { marks = false } ServiceInviterDB.paymsg = "" ServiceInviterDB.offermsg = "" ' + book(total, here))
    if route:
        g.run(f'ServiceInviterDB.route = {{ place = "{route}" }}')
    if text is not None:
        g.run(f"ServiceInviterDB.placemsg = {text!r}".replace("'", '"'))
    land(g, quote_first)
    return [(ch, to, m) for ch, to, m in g.sent() if ch != "PARTY" or "Hi Kaldrok" not in m]


def test_off_until_you_pick_where_it_goes():
    g = world(LOCK)
    assert g.eval('ServiceInviter_Test.Jobs.RouteOf("place")') == "off"
    assert arrival(route=None) == []


def test_the_first_trip_there():
    assert arrival() == [("PARTY", None, "Welcome to Thunder Bluff! This is your 1st trip here.")]


def test_back_again():
    assert arrival(5, 3) == [("PARTY", None, "Welcome back to Thunder Bluff! This is your 4th trip here.")]


def test_back_counts_this_place_not_every_trip():
    """Five trips, all to Orgrimmar: Thunder Bluff is new to them."""
    assert arrival(5, 0, text="Welcome {back} to {place}! Trip {trips}, {here} here.") == \
        [("PARTY", None, "Welcome to Thunder Bluff! Trip 6th, 1st here.")]


@pytest.mark.parametrize("before,word", [(0, "1st"), (1, "2nd"), (2, "3rd"), (3, "4th"), (9, "10th"), (10, "11th"),
                                         (11, "12th"), (12, "13th"), (20, "21st"), (21, "22nd"), (110, "111th")])
def test_ordinals(before, word):
    sent = arrival(before, before, text="{here} {trips}")
    assert sent == [("PARTY", None, f"{word} {word}")]


def test_name_and_whisper():
    assert arrival(2, 2, route="whisper", text="Hi {name}, welcome {back} to {place}.") == \
        [("WHISPER", "Kaldrok", "Hi Kaldrok, welcome back to Thunder Bluff.")]


def test_capitals_stay_capitals():
    assert arrival(1, 1, text="WELCOME {back} TO {place}! {here} TRIP!") == [("PARTY", None, "WELCOME BACK TO THUNDER BLUFF! 2ND TRIP!")]


def test_the_count_is_right_for_a_row_nobody_quoted():
    """The trip is in the book by the time they land; it isn't counted twice."""
    assert arrival(3, 3, quote_first=False) == [("PARTY", None, "Welcome back to Thunder Bluff! This is your 4th trip here.")]


def test_free_text_on_the_trip_before_the_free_one():
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.opts = { marks = false, freetrip = true } ServiceInviterDB.paymsg = "" ServiceInviterDB.offermsg = "" '
          'ServiceInviterDB.route = { place = "group" } ServiceInviterDB.placemsg = "Welcome {back} to {place}! {free}" ' + book(8, 8))
    land(g)
    assert ("PARTY", None, "Welcome back to Thunder Bluff! Your next summon is free!") in g.sent()


def test_an_empty_box_says_nothing():
    assert arrival(text="") == []


def test_test_mode_shows_it_to_you_instead():
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.opts = { marks = false } ServiceInviterDB.paymsg = "" ServiceInviterDB.offermsg = "" '
          'ServiceInviterDB.route = { place = "group" } ServiceInviterDB.dryrun = true')
    g.run('ServiceInviter_Test.Jobs.New("Kaldrok", "x", "whispered", "Whisper") '
          'local j = ServiceInviter_Test.Jobs.Get("Kaldrok") j.service = "summons" j.dest = "Thunder Bluff"')
    g.run('''local J = ServiceInviter_Test.Jobs J.Joined("Kaldrok") J.Set("Kaldrok", "summoned")
             UNITS.party2 = { "Kaldrok", "MAGE", 44, "Thunder Bluff" } GROUP["Kaldrok"] = true
             CLOCK = CLOCK + 2 ServiceInviter_Test.CheckArrivals()''')
    assert g.sent() == []
    assert any("TEST" in l and "Welcome to Thunder Bluff! This is your 1st trip here." in l for l in g.plain())


def test_on_a_team_only_the_point_of_contact_says_it():
    me, bone = pair()
    for g in (me, bone):
        g.run('ServiceInviterDB.route = { place = "group" } ServiceInviterDB.paymsg = "" ServiceInviterDB.offermsg = ""')
        g.run('ServiceInviter_Test.Jobs.New("Kaldrok", "x", "whispered", "Whisper") '
              'local j = ServiceInviter_Test.Jobs.Get("Kaldrok") j.service = "summons" j.dest = "Thunder Bluff"')
        g.run('''local J = ServiceInviter_Test.Jobs J.Joined("Kaldrok") J.Set("Kaldrok", "summoned")
                 UNITS.raid3 = { "Kaldrok", "MAGE", 44, "Thunder Bluff" } GROUP["Kaldrok"] = true
                 CLOCK = CLOCK + 2 ServiceInviter_Test.CheckArrivals()''')
    assert me.sent() == []
    assert bone.sent() == [("RAID", None, "Welcome to Thunder Bluff! This is your 1st trip here.")]


def test_the_messages_tab_has_it_with_its_tokens_and_off_and_saves_a_pick():
    g = world(LOCK)
    g.run("S = ServiceInviter_Test.BuildSetup() S:Show() S.Load()")
    assert g.eval("ServiceInviter_Test.SetupBoxes().placemsg:GetText()") == "Welcome {back} to {place}! This is your {here} trip here."
    assert g.eval("ServiceInviter_Test.SetupChecks().route_place_off:GetChecked()") is True
    g.run('local c = ServiceInviter_Test.SetupChecks().route_place_group c._scripts.OnClick(c) S.Save() S.Load()')
    assert g.eval("ServiceInviterDB.route.place") == "group" and g.eval("ServiceInviterDB.placemsg") is None
    import re
    from conftest import ADDON
    src = ADDON.read_text(encoding="utf-8")
    chips = re.search(r'Msg\("placemsg", "Welcome to the city", \{([^}]*\}[^)]*)\}, "place"', src).group(1)
    assert set(re.findall(r'"(\{\w+\})"', chips)) == {"{name}", "{back}", "{place}", "{here}", "{trips}", "{free}"}


def test_the_messages_tab_still_fits_above_the_footer():
    g = world(LOCK)
    g.run("S = ServiceInviter_Test.BuildSetup()")
    # every box on the tab is placed TOPLEFT at (x, y); the last one must end above the footer (820 - 64)
    src = __import__("conftest").ADDON.read_text(encoding="utf-8")
    body = src[src.index("Section(\"Send on invite\")"):src.index("-- Warlock ----")]
    msgs, sections = body.count("Msg(\""), body.count("Section(\"")
    bottom = 84 + 26 * sections + 4 * (sections - 1) + 58 * msgs - 4
    assert bottom <= 820 - 64, bottom


def test_preview_shows_it():
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.opts = { marks = false } ServiceInviterDB.route = { place = "whisper" }')
    n = g.eval("#ServiceInviter_Test.Preview('Warlock')")
    lines = " ".join(g.eval(f"ServiceInviter_Test.Preview('Warlock')[{i}]") for i in range(1, n + 1))
    assert "When they land, whisper: Welcome to Thunder Bluff! This is your 1st trip here." in lines.replace("|cff999999", "").replace("|r", "")
    g.run('ServiceInviterDB.route = nil PRINTED = {} ServiceInviter_Test.PrintPreview("Messages")')
    out = " ".join(g.plain())
    assert "Off: pick Whisper or Party" in out and "4th trip: Welcome back to Thunder Bluff! This is your 4th trip here." in out


def test_old_saved_routes_without_it_keep_working():
    g = world(LOCK)
    g.run('ServiceInviterDB.route = { welcome = "whisper", thanks = "group" }')   # saved by 1.0.x
    assert g.eval('ServiceInviter_Test.Jobs.RouteOf("place")') == "off"
    assert g.eval('ServiceInviter_Test.Jobs.RouteOf("welcome")') == "whisper"


def test_said_once_even_if_they_leave_and_come_back_before_landing_again():
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.opts = { marks = false } ServiceInviterDB.paymsg = "" ServiceInviterDB.offermsg = "" '
          'ServiceInviterDB.route = { place = "group" }')
    land(g)
    g.run('ServiceInviter_Test.Jobs.Get("Kaldrok").status = "summoned" ServiceInviter_Test.CheckArrivals()')
    assert len([m for _, _, m in g.sent() if "trip here" in m]) == 1


def test_no_place_on_record_says_nothing_and_the_rest_still_happens():
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.opts = { marks = false } ServiceInviterDB.route = { place = "group" }')
    g.run('ServiceInviter_Test.Jobs.New("Kaldrok", "x", "whispered", "Whisper") ServiceInviter_Test.Jobs.Get("Kaldrok").service = "summons"')
    g.run('''local J = ServiceInviter_Test.Jobs J.Joined("Kaldrok") J.Set("Kaldrok", "summoned")
             UNITS.party2 = { "Kaldrok", "MAGE", 44, nil } GROUP["Kaldrok"] = true
             CLOCK = CLOCK + 2 ServiceInviter_Test.CheckArrivals()''')
    assert g.status("Kaldrok") == "arrived"
    assert not any("trip here" in m for _, _, m in g.sent())
    assert not any("error" in l for l in g.plain())


def test_test_mode_lists_it_with_the_other_lines():
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.opts = { marks = false } ServiceInviterDB.route = { place = "group" } SlashCmdList.SERVICEINVITER("test") ' + book(3, 3))
    say_trade(g, "Kaldrok", "wtb summon to TB")
    out = " ".join(g.plain())
    assert "3 lands -> Kaldrok (party chat): Welcome back to Thunder Bluff! This is your 4th trip here." in out
