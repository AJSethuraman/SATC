"""Frequent flyers: every Nth summon free (the owner, 12 Dec 2026: "build in options to remember
when someone is on xth visit and they get a free one"). Off unless turned on; then every 10th, or
the number typed on the Warlock tab. A trip is a summon, counted across the team's books."""
from test_group import world, say_trade
from test_team import pair, pump

LOCK = {"player": ("Me", "SHAMAN", 60, "Thunder Bluff"), "party1": ("Grimtotem", "WARLOCK", 60, "Thunder Bluff")}


def book(trips):
    return ('ServiceInviterDB.customers = { Kaldrok = { n = %d, by = { summons = %d }, worth = 0, first = 1, last = 2, '
            'to = { ["Thunder Bluff"] = %d } } }' % (trips, trips, trips))


def buyer(trips, on=True, every=None):
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.opts = { marks = false, loyalty = false' + (', freetrip = true' if on else '') + ' } ' + book(trips))
    if every:
        g.run(f"ServiceInviterDB.freeevery = {every}")
    say_trade(g, "Kaldrok", "WTB summon to TB")
    g.event("CHAT_MSG_SYSTEM", "Kaldrok joins the party.")
    return g


def welcome(g):
    return [m for ch, _, m in g.sent() if ch == "PARTY"][-1]


def price(g):
    return g.eval('(function() local j = ServiceInviter_Test.Jobs.Get("Kaldrok") return ServiceInviter_Test.Jobs.IsFree(j) end)()')


def test_off_by_default_and_ten_when_turned_on():
    g = world(LOCK)
    assert g.eval('ServiceInviter_Test.Opt("freetrip")') is False
    assert g.eval("ServiceInviter_Test.Jobs.FreeEvery()") is None
    g.run("ServiceInviterDB.opts = { freetrip = true }")
    assert g.eval("ServiceInviter_Test.Jobs.FreeEvery()") == 10


def test_off_the_tenth_trip_is_paid():
    g = buyer(9, on=False)
    assert welcome(g) == "Hi Kaldrok! Grimtotem will summon you to TB. 35 silver. Pay Grimtotem when you land."


def test_the_tenth_trip_is_free_and_nobody_is_told_to_pay():
    g = buyer(9)
    assert welcome(g) == "Hi Kaldrok! Grimtotem will summon you to TB. Free."
    assert price(g) is True


def test_the_eleventh_is_paid_again():
    g = buyer(10)
    assert welcome(g) == "Hi Kaldrok! Grimtotem will summon you to TB. 35 silver. Pay Grimtotem when you land."


def test_the_number_can_be_changed():
    g = buyer(4, every=5)
    assert welcome(g).endswith("Free.")
    g = buyer(5, every=5)                                            # the 6th: paid
    assert "35 silver" in welcome(g)


def test_the_free_trip_needs_no_payment_and_is_never_a_didnt_pay():
    g = buyer(9)
    g.run('ServiceInviter_Test.Jobs.Set("Kaldrok", "summoned")')
    g.event("CHAT_MSG_SYSTEM", "Kaldrok leaves the party.")
    g.run("ServiceInviter_Test.Refresh() ServiceInviterJobs:Show() ServiceInviter_Test.Refresh()")
    assert g.eval('ServiceInviter_Test.Jobs.Get("Kaldrok").owes') is None
    assert g.eval("ServiceInviterJobs.rows[1].scam._shown") is False


def test_done_on_the_free_trip_and_the_trip_still_counts():
    g = buyer(9)
    g.run('ServiceInviter_Test.Jobs.Set("Kaldrok", "summoned")')
    g.run("ServiceInviter_Test.Refresh() ServiceInviterJobs:Show() ServiceInviter_Test.Refresh()")
    assert g.eval("ServiceInviterJobs.rows[1].paid:GetText()") == "Done"
    g.run('local b = ServiceInviterJobs.rows[1].paid b._scripts.PostClick(b)')
    assert g.status("Kaldrok") == "done"
    c = g.eval('ServiceInviterDB.customers["Kaldrok"]')
    assert c.by.summons == 10 and c.worth == 0                       # a trip, worth nothing


def test_the_summon_alert_names_nobody_to_pay():
    g = buyer(9)
    g.run('ServiceInviter_Test.OnCast("UNIT_SPELLCAST_START", "party1", 698, "Ritual of Summoning")')
    alerts = [m for ch, _, m in g.sent() if "SUMMONING" in m]
    assert alerts and alerts[-1] == "SUMMONING Kaldrok TO THUNDER BLUFF!"


def test_the_quote_holds_once_given():
    g = buyer(9)
    g.run('ServiceInviterDB.opts.freetrip = false')                  # turned off after the quote
    assert price(g) is True


def test_free_text_says_the_next_one_is_free_on_the_trip_before():
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.opts = { marks = false, loyalty = false, freetrip = true } ' + book(8) +
          ' ServiceInviterDB.welcomemsg = "Hi {name}! {price}. {free}"')
    say_trade(g, "Kaldrok", "WTB summon to TB")
    g.event("CHAT_MSG_SYSTEM", "Kaldrok joins the party.")
    assert welcome(g) == "Hi Kaldrok! 35 silver. Your next summon is free!"
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.opts = { marks = false, loyalty = false, freetrip = true } ' + book(3) +
          ' ServiceInviterDB.welcomemsg = "Hi {name}! {price}. {free}"')
    say_trade(g, "Kaldrok", "WTB summon to TB")
    g.event("CHAT_MSG_SYSTEM", "Kaldrok joins the party.")
    assert welcome(g) == "Hi Kaldrok! 35 silver."                   # not the trip before: nothing


def test_free_text_is_never_said_when_the_option_is_off_or_the_box_empty():
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.opts = { marks = false, loyalty = false } ' + book(8) +
          ' ServiceInviterDB.welcomemsg = "Hi {name}! {free}"')
    say_trade(g, "Kaldrok", "WTB summon to TB")
    g.event("CHAT_MSG_SYSTEM", "Kaldrok joins the party.")
    assert welcome(g) == "Hi Kaldrok!"
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.opts = { marks = false, loyalty = false, freetrip = true } ' + book(8) +
          ' ServiceInviterDB.welcomemsg = "Hi {name}! {free}" ServiceInviterDB.freemsg = ""')
    say_trade(g, "Kaldrok", "WTB summon to TB")
    g.event("CHAT_MSG_SYSTEM", "Kaldrok joins the party.")
    assert welcome(g) == "Hi Kaldrok!"


def test_the_team_counts_the_trips_in_every_book():
    """Five trips in your book and four in a teammate's: the 10th is free on either copy."""
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.opts = { marks = false, loyalty = false, freetrip = true } ' + book(5) +
          ' ServiceInviterDB.teambooks = { ["Bone Charms"] = { rev = 4, customers = { kaldrok = '
          '{ n = 4, by = { summons = 4 }, to = { ["Thunder Bluff"] = 4 } } }, scammers = {}, an = {} } }')
    say_trade(g, "Kaldrok", "WTB summon to TB")
    g.event("CHAT_MSG_SYSTEM", "Kaldrok joins the party.")
    assert welcome(g).endswith("Free.")


def test_the_point_of_contacts_book_reaches_the_team_and_they_agree():
    me, bone = pair()
    for g in (me, bone):
        g.run('ServiceInviterDB.opts.freetrip = true')
    bone.run(book(9).replace("ServiceInviterDB.customers", "ServiceInviterDB.customers") + " ServiceInviterDB.bookrev = nil")
    bone.run('ServiceInviter_Test.Jobs.SayHi(false)')
    for _ in range(6):
        pump(bone, me, "Bone Charms")
        me.run("CLOCK = CLOCK + 3 ServiceInviter_Test.Tick(1)")
        bone.run("CLOCK = CLOCK + 3 ServiceInviter_Test.Tick(1)")
        pump(me, bone, "Me")
    j = '{ name = "Kaldrok", service = "summons", dest = "Thunder Bluff" }'
    assert me.eval(f"ServiceInviter_Test.Jobs.IsFree({j})") is True
    assert bone.eval(f"ServiceInviter_Test.Jobs.IsFree({j})") is True


def test_setup_saves_the_switch_and_the_number_and_old_settings_keep_working():
    g = world(LOCK)
    assert g.eval("ServiceInviterDB.freeevery") is None             # an old saved setup: nothing new in it
    g.run("S = ServiceInviter_Test.BuildSetup() S:Show() S.Load()")
    assert g.eval("ServiceInviter_Test.SetupChecks().freetrip:GetChecked()") is False
    assert g.eval("ServiceInviter_Test.SetupBoxes().freeevery:GetText()") == "10"
    assert g.eval("ServiceInviter_Test.SetupBoxes().freemsg:GetText()") == "Your next summon is free!"
    g.run('local c = ServiceInviter_Test.SetupChecks().freetrip c:SetChecked(true) ServiceInviter_Test.SetupBoxes().freeevery:SetText("6") S.Save()')
    assert g.eval('ServiceInviter_Test.Opt("freetrip")') is True and g.eval("ServiceInviterDB.freeevery") == 6
    g.run('ServiceInviter_Test.SetupBoxes().freeevery:SetText("1") S.Save()')   # 1 would make every summon free
    assert g.eval("ServiceInviterDB.freeevery") == 6
    g.run('ServiceInviter_Test.SetupBoxes().freeevery:SetText("10") S.Save()')
    assert g.eval("ServiceInviterDB.freeevery") is None
    assert g.eval("ServiceInviterDB.freemsg") is None                # the default text isn't stored


def test_the_team_setup_carries_the_free_trip_settings():
    g = world(LOCK)
    g.run('ServiceInviterDB.opts = { freetrip = true } ServiceInviterDB.freeevery = 6 ServiceInviterDB.freemsg = "next free"')
    paths = g.eval('(function() local t = {} for _, e in ipairs(ServiceInviter_Test.Jobs.SetupEntries()) do t[#t+1] = e[1] .. "=" .. e[2] end return table.concat(t, ";") end)()')
    assert "o:freetrip=b1" in paths and "s:freeevery=n6" in paths and "s:freemsg=snext free" in paths


def test_preview_shows_the_free_trip_when_it_is_on():
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.opts = { marks = false, loyalty = false }')
    lines = lambda: " ".join(g.eval(f"ServiceInviter_Test.Preview('Warlock')[{i}]") for i in range(1, g.eval("#ServiceInviter_Test.Preview('Warlock')") + 1))
    assert "free trip" not in lines()
    g.run('ServiceInviterDB.opts.freetrip = true')
    assert "Their free trip (10th)" in lines() and "Grimtotem will summon you to TB. Free." in lines()


def test_a_saved_one_never_makes_every_summon_free():
    g = buyer(0, every=1)
    assert "35 silver" in welcome(g)
