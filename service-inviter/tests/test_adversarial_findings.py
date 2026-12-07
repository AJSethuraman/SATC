"""The adversarial review's findings (6 Dec 2026), fixed. Each test failed against the add-on
before that day's fixes; the docstring says what went wrong. One finding is not here: a rival
ad with two prices ("TB 30s, UC 40s") is the owner's call and waits in findings/.

Built from the suite's own helpers (Game, world, pair) rather than fixtures, as they were written.
"""
from conftest import Game
from test_group import world, say_trade, whisper
from test_team import pair, pump

# Me (not a warlock) grouped with one warlock standing in Thunder Bluff.
HELPER = {"player": ("Me", "SHAMAN", 60, "Thunder Bluff"), "party1": ("Grimtotem", "WARLOCK", 60, "Thunder Bluff")}
# Me as the warlock, alone.
LOCK_ME = {"player": ("Me", "WARLOCK", 60, "Thunder Bluff")}
# Me in Orgrimmar with two warlocks, one in each city.
TWO_CITIES = {"player": ("Me", "SHAMAN", 60, "Orgrimmar"), "party1": ("Grimtotem", "WARLOCK", 60, "Thunder Bluff"),
              "party2": ("Yeet Lock", "WARLOCK", 60, "Undercity")}


def invited(g):
    return list(g.g.INVITED.values())


def join(g, unit, name, zone="Thunder Bluff", cls="MAGE"):
    g.run(f'UNITS.{unit} = {{ "{name}", "{cls}", 44, "{zone}" }} GROUP["{name}"] = true')
    g.event("CHAT_MSG_SYSTEM", f"{name} joins the party.")


def press(g, button):
    """One physical press of a button registered for AnyUp and AnyDown: the game runs
    the click scripts once for the down half and once for the up half."""
    g.run(f'''local b = {button}
        for _, down in ipairs({{ true, false }}) do
            if rawget(b._scripts, "PreClick") then b._scripts.PreClick(b, "LeftButton", down) end
            if rawget(b._scripts, "PostClick") then b._scripts.PostClick(b, "LeftButton", down) end
        end''')


def click_invite(g, button):
    """One click of an invite button as the game does it: the button's own /invite
    macro runs first (which reaches C_PartyInfo.InviteUnit), then PostClick."""
    g.run(f'''local b = {button}
        local who = (b:GetAttribute("macrotext") or ""):match("^/invite (.+)$")
        if who then C_PartyInfo.InviteUnit(who) end
        b._scripts.PostClick(b)''')


def show(g):
    g.run("ServiceInviter_Test.Refresh() ServiceInviterJobs:Show() ServiceInviter_Test.Refresh()")


def arrive(g, name):
    g.run(f'ServiceInviter_Test.Jobs.Set("{name}", "summoned") ServiceInviter_Test.Jobs.Set("{name}", "arrived")')


def trade(g, copper):
    g.run(f"TRADEMONEY = {copper}")
    g.event("TRADE_SHOW")
    g.event("TRADE_ACCEPT_UPDATE", 1, 1)
    g.event("TRADE_CLOSED")


def price(g, dest=None):
    d = f', "{dest}"' if dest else ""
    return g.eval(f'ServiceInviterCore.Setting(ServiceInviterDB, "summons"{d}).price')

# ---------------------------------------------------------------- reading chat

def test_follow_up_line_does_not_undo_a_too_low_offer():
    """A buyer who offers 20s for a 35s summon is not invited. Saying "anyone?" five
    seconds later must not get them invited either: nothing about the offer changed.
    The two lines are joined to find the request, but the price is read from the last
    line only, so the refusal is forgotten."""
    g = world(HELPER, "summons = { price = 35 }")
    whisper(g, "Kaldrok", "wtb summon to TB 20s")
    assert invited(g) == []
    g.run("CLOCK = CLOCK + 5")
    whisper(g, "Kaldrok", "anyone?")
    assert invited(g) == [], g.plain()


def test_follow_up_line_does_not_undo_a_group_of_two():
    """Same root as the test above, for head count: "for 2" is not auto-invited (one
    invite cannot serve two people), and a second line from the same buyer must not
    turn that into an invite."""
    g = world(HELPER, "summons = { price = 35 }")
    whisper(g, "Kaldrok", "wtb summon to TB for 2")
    assert invited(g) == []
    g.run("CLOCK = CLOCK + 5")
    whisper(g, "Kaldrok", "anyone?")
    assert invited(g) == [], g.plain()


def test_known_non_payer_talking_about_something_else_prints_nothing():
    """A name on the didn't-pay list should only be mentioned when that player asks to
    buy. Here they are forming a dungeon group in Trade. The "skipped X: didn't pay
    last time" line prints for every line they say in a watched channel."""
    g = world(HELPER, "summons = { price = 35 }")
    g.run('ServiceInviterDB.scammers = { ["Momma Lovesme"] = { n = 1, owed = 35 } }')
    say_trade(g, "Momma Lovesme", "LF2M UBRS need tank and healer")
    assert not any("didn't pay last time" in p for p in g.printed()), g.plain()


def test_player_name_containing_mute_is_not_a_mute_warning():
    """"Mutenroshi joins the party." is an ordinary join line. It must not print the
    warning that the game has muted or suspended my chat. The check looks for the
    letters "mute" anywhere in any system line."""
    g = world(HELPER, "summons = { price = 35 }")
    g.event("CHAT_MSG_SYSTEM", "Mutenroshi joins the party.")
    assert not any("muted or suspended" in p for p in g.plain()), g.plain()


def test_summon_request_with_the_word_min_is_still_a_summon():
    """With a paladin giving blessings by invite, "wtb summon to TB, might take me a
    min" is a summon sale at 35s. It is recorded as a free blessing customer, because
    blessing words are matched before summon words and "min" is one of them."""
    g = world({"player": ("Me", "PALADIN", 60, "Thunder Bluff"), "party1": ("Grimtotem", "WARLOCK", 60, "Thunder Bluff")},
              "summons = { price = 35 }, blessing = { on = true, invite = true }")
    whisper(g, "Kaldrok", "wtb summon to TB, might take me a min")
    assert invited(g) == ["Kaldrok"]
    assert g.eval('ServiceInviter_Test.Jobs.Get("Kaldrok").service') == "summons"


def test_zone_with_an_apostrophe_can_be_asked_for_by_name():
    """My warlock stands in Un'Goro Crater, so that is a place we sell. A buyer who
    types the zone's name exactly must be matched. The buyer's text has its apostrophe
    stripped and the zone name does not, so they never match: "no place named"."""
    g = world(HELPER, "summons = { price = 35 }")
    g.run('UNITS.party1[4] = "Un\'Goro Crater"')
    whisper(g, "Kaldrok", "wtb summon to Un'Goro Crater")
    assert invited(g) == ["Kaldrok"], g.plain()


def test_asked_buyer_who_then_says_inv_keeps_what_they_asked_for():
    """A buyer asks in Trade for Undercity and sits in the list as Asked (auto-invite
    from channels is off). Twenty seconds later they whisper "inv". They are invited,
    and the row must still say Undercity. The row is rebuilt from the "inv" line alone
    and loses the place and the service."""
    g = world(TWO_CITIES, "summons = { price = 35 }")
    g.run("ServiceInviterDB.chanauto = nil")
    say_trade(g, "Kaldrok", "WTB summon to UC")
    assert g.status("Kaldrok") == "asked"
    g.run("CLOCK = CLOCK + 20")
    whisper(g, "Kaldrok", "inv")
    assert invited(g) == ["Kaldrok"]
    assert g.eval('ServiceInviter_Test.Jobs.Get("Kaldrok").dest') == "Undercity"


# ------------------------------------------------------------------- money

def test_decimal_gold_offer_is_read_as_gold():
    """"0.25g" is 25 silver, and `/si price 0.25g` already reads it that way. A buyer's
    offer of "0.25g" is read as 25 GOLD (the "0." is dropped), so an offer below the
    price passes as far above it."""
    g = Game()
    assert g.eval('ServiceInviterCore.OfferedPrice("wtb summon tb 0.25g")') == 25


def test_floor_above_my_price_never_raises_the_price():
    """My price is 25s and my floor was left at 40s. A rival ad at 30s must never push
    my price above the 25s I set as the most I charge. It becomes 40s."""
    g = world(HELPER, 'summons = { price = 25, floor = 40, mode = "undercut", undercut = 5 }')
    say_trade(g, "Rival", "WTS summons to TB 30s")
    assert price(g, "Thunder Bluff") <= 25, price(g, "Thunder Bluff")


# --------------------------------------------------- the buyer's life: paying

def test_trade_from_someone_else_does_not_mark_my_customer_paid():
    """One customer has arrived and owes 35s. A guildmate who is not a customer trades
    me 50s for something else. The customer must still owe. When the trade partner is
    not a customer and exactly one customer is waiting to pay, the money is credited
    to that customer."""
    g = world(HELPER, "summons = { price = 35 }")
    g.run('ServiceInviterDB.payee = { mode = "me" }')
    whisper(g, "Kaldrok", "wtb summon to TB")
    join(g, "party2", "Kaldrok")
    arrive(g, "Kaldrok")
    g.run('UNITS.NPC = { "Friendo", "WARRIOR", 60, "Thunder Bluff" }')
    trade(g, 5000)
    assert g.status("Kaldrok") == "arrived"


def test_paying_in_two_trades_adds_up():
    """JUDGMENT. The price is 35s. The buyer trades 20s, is told it is short, then
    trades the other 15s. They have paid in full and should be Paid. Each trade is
    judged alone, so they stay unpaid and one click from the didn't-pay list."""
    g = world(HELPER, "summons = { price = 35 }")
    g.run('ServiceInviterDB.payee = { mode = "me" }')
    whisper(g, "Kaldrok", "wtb summon to TB")
    join(g, "party2", "Kaldrok")
    arrive(g, "Kaldrok")
    g.run("UNITS.NPC = UNITS.party2")
    trade(g, 2000)
    trade(g, 1500)
    assert g.status("Kaldrok") == "paid", g.plain()[-2:]


def test_tip_after_paying_is_not_called_a_short_payment():
    """JUDGMENT. The buyer pays the full 35s, then trades a 5s tip. The row stays Paid
    (it does), and the add-on must not print that the 5s was "less than the price. Not
    marked Paid", which reads as if the sale were unpaid."""
    g = world(HELPER, "summons = { price = 35 }")
    g.run('ServiceInviterDB.payee = { mode = "me" }')
    whisper(g, "Kaldrok", "wtb summon to TB")
    join(g, "party2", "Kaldrok")
    arrive(g, "Kaldrok")
    g.run("UNITS.NPC = UNITS.party2")
    trade(g, 3500)
    trade(g, 500)
    assert g.status("Kaldrok") == "paid"
    assert not any("Not marked Paid" in p for p in g.plain()), g.plain()[-2:]


def test_marked_didnt_pay_then_pays_in_full_comes_off_the_list():
    """JUDGMENT. I mark a slow buyer as didn't-pay, and a moment later they trade the
    full 35s. The row becomes Paid (it does), and the name should come off the
    didn't-pay list, or their next request is skipped for a debt they settled."""
    g = world(HELPER, "summons = { price = 35 }")
    g.run('ServiceInviterDB.payee = { mode = "me" }')
    whisper(g, "Kaldrok", "wtb summon to TB")
    join(g, "party2", "Kaldrok")
    arrive(g, "Kaldrok")
    g.run('ServiceInviter_Test.Jobs.Scam("Kaldrok")')
    g.run("UNITS.NPC = UNITS.party2")
    trade(g, 3500)
    assert g.status("Kaldrok") == "paid"
    assert g.eval('ServiceInviter_Test.Jobs.Scammer("Kaldrok") == nil')


def test_didnt_pay_button_pressed_in_combat_counts_once():
    """One press of a row's didn't-pay button records one debt of 35s. In combat the
    list cannot redraw, so the button stays up for the second half of the same press
    (the row buttons take both halves and the handler ignores which half it is) and
    the debt is recorded twice: 2 times, 70s owed."""
    g = world(HELPER, "summons = { price = 35 }")
    whisper(g, "Kaldrok", "wtb summon to TB")
    join(g, "party2", "Kaldrok")
    arrive(g, "Kaldrok")
    show(g)
    assert g.eval("ServiceInviterJobs.rows[1].scam._shown") is True
    g.run("function InCombatLockdown() return true end")
    press(g, "ServiceInviterJobs.rows[1].scam")
    e = g.eval('ServiceInviterDB.scammers["Kaldrok"]')
    assert (e.n, e.owed) == (1, 35), (e.n, e.owed)


# ------------------------------------------- the buyer's life: invite to arrival

def test_customer_in_my_group_is_not_dropped_by_thirty_newer_requests():
    """A customer who is in my group and not yet summoned must stay in the list however
    busy Trade gets. The list holds 30 rows and drops the oldest whatever its state,
    so the 30th newer request removes a customer I am in the middle of serving."""
    g = world(HELPER, "summons = { price = 35 }")
    g.run("ServiceInviterDB.chanauto = nil")
    whisper(g, "Kaldrok", "wtb summon to TB")
    join(g, "party2", "Kaldrok", "Orgrimmar")
    assert g.status("Kaldrok") == "joined"
    names = ["Asker" + chr(97 + i % 26) + chr(97 + i // 26) for i in range(30)]
    for n in names[:29]:
        say_trade(g, n, "WTB summon to TB")
    assert g.eval('ServiceInviter_Test.Jobs.Get("Kaldrok") ~= nil')  # control: 29 is fine
    say_trade(g, names[29], "WTB summon to TB")
    assert g.eval('ServiceInviter_Test.Jobs.Get("Kaldrok") ~= nil')


def test_customer_standing_next_to_me_has_not_arrived():
    """I am in Orgrimmar with the buyer; the warlock is in Thunder Bluff. When the
    summon starts the buyer is still in Orgrimmar, and both zones are known. They must
    not be marked Arrived, and must not be asked to pay, until they are in Thunder
    Bluff. Being visible to me counts as arrived even when the zone says otherwise."""
    g = world({"player": ("Me", "SHAMAN", 60, "Orgrimmar"), "party1": ("Grimtotem", "WARLOCK", 60, "Thunder Bluff")},
              "summons = { price = 35 }")
    whisper(g, "Kaldrok", "wtb summon to TB")
    join(g, "party2", "Kaldrok", "Orgrimmar")
    g.run('ServiceInviter_Test.Jobs.Set("Kaldrok", "summoned")')
    g.run("ServiceInviter_Test.CheckArrivals()")
    assert g.status("Kaldrok") == "summoned"


def test_recasting_the_ritual_on_the_same_buyer_does_not_claim_the_next_one():
    """The warlock's first ritual on Kaldrok fails and he casts it again, still
    targeting Kaldrok. Mirasha, who is waiting, has not been summoned and must stay
    waiting. The second cast is credited to the next waiting customer."""
    g = world(HELPER, "summons = { price = 35 }")
    for unit, name in (("party2", "Kaldrok"), ("party3", "Mirasha")):
        whisper(g, name, "wtb summon to TB")
        join(g, unit, name, "Orgrimmar")
    g.run("function UnitIsVisible() return false end UNITS.party1target = UNITS.party2")
    g.event("UNIT_SPELLCAST_START", "party1", "cast-1", 698)
    assert (g.status("Kaldrok"), g.status("Mirasha")) == ("summoned", "joined")
    g.run("CLOCK = CLOCK + 60")
    g.event("UNIT_SPELLCAST_START", "party1", "cast-2", 698)
    assert (g.status("Kaldrok"), g.status("Mirasha")) == ("summoned", "joined"), g.sent()


def test_retry_after_already_in_a_group_is_given_time_to_land():
    """A buyer was in another group, so the invite is retried a few seconds later. The
    retry must get the same wait for the game's answer as a first invite. The timer is
    not restarted, so in the same tick the add-on prints that the buyer "wasn't
    invited" and puts the row back to Asked while the retry invite is still out."""
    g = world(HELPER, "summons = { price = 35 }", extra="NO_INVITE_ECHO = true")
    g.run('ServiceInviterDB.route = { welcome = "whisper" }')
    whisper(g, "Kaldrok", "wtb summon to TB")
    g.event("CHAT_MSG_SYSTEM", "Kaldrok is already in a group.")
    assert g.status("Kaldrok") == "busy"
    g.run("CLOCK = CLOCK + 7 ServiceInviter_Test.Tick(1)")
    assert invited(g) == ["Kaldrok", "Kaldrok"]
    assert not any("wasn't invited" in p for p in g.plain()), g.plain()
    assert g.status("Kaldrok") == "invited"


def test_customer_who_left_and_came_back_is_in_the_group_again():
    """A customer leaves the group, then is back in it twenty seconds later (a
    teammate re-invited them). The row must say they are in the group so they can be
    summoned. It stays "left"."""
    g = world(HELPER, "summons = { price = 35 }")
    whisper(g, "Kaldrok", "wtb summon to TB")
    join(g, "party2", "Kaldrok", "Orgrimmar")
    g.run('UNITS.party2 = nil GROUP["Kaldrok"] = nil')
    g.event("CHAT_MSG_SYSTEM", "Kaldrok leaves the party.")
    assert g.status("Kaldrok") == "left"
    g.run("CLOCK = CLOCK + 20")
    join(g, "party2", "Kaldrok", "Orgrimmar")
    assert g.status("Kaldrok") == "joined"


# ------------------------------------------------------------- the buttons

def test_one_press_of_the_big_button_invites_one_buyer():
    """Two buyers are Asked. One press of the big button invites the first. The second
    must still be Asked. The button takes both halves of a press and its handler does
    not look at which half it is, so the up half marks the second buyer invited with
    no invite sent to them. (Rests on the game running the click script on both
    halves, which the ad button's own code is written around.)"""
    g = world(LOCK_ME, "summons = { price = 35 }")
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.chanauto = nil')
    say_trade(g, "Kaldrok", "WTB summon to TB")
    say_trade(g, "Mirasha", "WTB summon to TB")
    show(g)
    assert g.eval('ServiceInviterNext:GetAttribute("macrotext")') == "/invite Kaldrok"
    press(g, "ServiceInviterNext")
    assert (g.status("Kaldrok"), g.status("Mirasha")) == ("invited", "asked")


def test_one_press_of_the_big_button_does_not_also_summon():
    """Same root as the test above. One buyer is in my group waiting, another is
    Asked. One press invites the Asked buyer. The waiting buyer must not be marked
    summoned: no ritual was cast."""
    g = world(LOCK_ME, "summons = { price = 35 }")
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.chanauto = nil')
    whisper(g, "Mirasha", "wtb summon to TB")
    join(g, "party1", "Mirasha", "Orgrimmar")
    g.run("function UnitIsVisible() return false end")
    say_trade(g, "Kaldrok", "WTB summon to TB")
    show(g)
    assert g.eval('ServiceInviterNext:GetAttribute("macrotext")') == "/invite Kaldrok"
    press(g, "ServiceInviterNext")
    assert (g.status("Kaldrok"), g.status("Mirasha")) == ("invited", "joined")


def test_row_invite_two_minutes_later_keeps_the_sale():
    """A buyer asked in Trade and I click the row's Invite two and a half minutes
    later. The row must still be a 35s summon to Thunder Bluff and the buyer must get
    the summon welcome. The button's own /invite is seen as a hand-typed invite of a
    stranger: the row is replaced by "(manual invite)" with no service, and the buyer
    is whispered the "What can we do for you?" menu."""
    g = world(LOCK_ME, "summons = { price = 35 }")
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.chanauto = nil ServiceInviterDB.route = { welcome = "whisper" }')
    say_trade(g, "Kaldrok", "WTB summon to TB")
    g.run("CLOCK = CLOCK + 150")
    show(g)
    assert g.status("Kaldrok") == "asked"
    click_invite(g, "ServiceInviterJobs.rows[1].reinvite")
    assert g.status("Kaldrok") == "invited"
    assert g.eval('ServiceInviter_Test.Jobs.Get("Kaldrok").service') == "summons"
    assert not any("What can we do for you" in m for _, _, m in g.sent()), g.sent()


def test_offer_macro_escapes_a_bar_like_every_other_line_we_send():
    """A lone "|" in a chat line gets the line refused by the game, which is why
    everything the add-on sends doubles it. The pay line on the big button is built
    into a /p macro without that step, so a pay message with a "|" in it goes out
    with the bar bare."""
    g = world({"player": ("Me", "WARLOCK", 60, "Thunder Bluff"), "party1": ("Pally", "PALADIN", 60, "Thunder Bluff")},
              "summons = { price = 35 }, blessing = { on = true }")
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.paymsg = "Pay {payee} {price} | tips welcome"')
    whisper(g, "Kaldrok", "wtb summon to TB")
    join(g, "party2", "Kaldrok")
    arrive(g, "Kaldrok")
    g.run('ServiceInviter_Test.Jobs.Get("Kaldrok").offered = nil')
    show(g)
    m = g.eval('ServiceInviterNext:GetAttribute("macrotext")')
    assert "|" in m, m
    assert "|" not in m.replace("||", ""), m


# ------------------------------------------------- the team and saved settings

def test_teammate_charges_the_point_of_contacts_default_price():
    """The point of contact has no price set, so sells at the default. Every teammate
    must quote that same price. A blank price from the point of contact falls through
    to the teammate's own saved 45s."""
    me, bone = pair()
    me.run('ServiceInviterDB.services.summons = { price = 45 }')
    bone.run('ServiceInviterDB.services.summons = {}')
    bone.run("ServiceInviter_Test.Jobs.SendPrices()")
    pump(bone, me, "Bone Charms")
    assert price(me) == price(bone), (price(me), price(bone))


def test_teammate_uses_the_point_of_contacts_blank_floor():
    """Same root, the likely case. The point of contact sells at 50s, undercuts by 5,
    and has no floor. I have my own floor of 20s saved. After a rival ad at 30s we
    must both quote the same price. My own floor leaks in where theirs is blank."""
    me, bone = pair()
    me.run('ServiceInviterDB.services.summons = { price = 45, floor = 20, mode = "undercut", undercut = 5 }')
    bone.run('ServiceInviterDB.services.summons = { price = 50, mode = "undercut", undercut = 5 }')
    bone.run("ServiceInviter_Test.Jobs.SendPrices()")
    pump(bone, me, "Bone Charms")
    for g in (me, bone):
        say_trade(g, "Rival", "WTS summons to TB 30s")
    mine, theirs = price(me, "Thunder Bluff"), price(bone, "Thunder Bluff")
    assert mine == theirs, (mine, theirs)


def test_opening_and_saving_setup_does_not_take_the_point_of_contacts_price_as_mine():
    """My price is 35s; the point of contact's is 50s and applies while they lead. If
    I open Setup and press Save without changing anything, my own price must still be
    35s once they are gone. Setup shows their 50s in the box and Save stores it as
    mine."""
    me, bone = pair()
    bone.run('ServiceInviterDB.services.summons = { price = 50 }')
    bone.run("ServiceInviter_Test.Jobs.SendPrices()")
    pump(bone, me, "Bone Charms")
    me.run("S = ServiceInviter_Test.BuildSetup() S:Show() S.Load() S.Save()")
    me.run("CLOCK = CLOCK + 200")
    assert price(me) == 35, price(me)


def test_whisper_command_keeps_a_two_part_name():
    """Names on this server can have a space ("Yeet Lock"). `/si whisper Yeet Lock`
    must save that name. It saves "YeetLock", so the whispers go to nobody. The Setup
    box was fixed for this; the command was not."""
    g = Game()
    g.eval('SlashCmdList.SERVICEINVITER("whisper Yeet Lock")')
    assert g.eval("ServiceInviterDB.whisperto") == "Yeet Lock"


# ------------------------------------- one press acts once, however the game sends it

def press_once(g, button):
    """A press the game reports once, with no half named (older clients, or a button's :Click())."""
    g.run(f'''local b = {button}
        if rawget(b._scripts, "PreClick") then b._scripts.PreClick(b, "LeftButton") end
        if rawget(b._scripts, "PostClick") then b._scripts.PostClick(b, "LeftButton") end''')


def two_asked(g):
    g.run('ServiceInviterDB.role = "lock" ServiceInviterDB.chanauto = nil')
    say_trade(g, "Kaldrok", "WTB summon to TB")
    say_trade(g, "Mirasha", "WTB summon to TB")
    show(g)
    assert g.eval('ServiceInviterNext:GetAttribute("macrotext")') == "/invite Kaldrok"


def test_a_press_sent_once_still_invites():
    """The other side of the fix for both halves: a press the game sends once still acts."""
    g = world(LOCK_ME, "summons = { price = 35 }")
    two_asked(g)
    press_once(g, "ServiceInviterNext")
    assert (g.status("Kaldrok"), g.status("Mirasha")) == ("invited", "asked")


def test_with_cast_on_key_down_a_press_still_acts_once():
    """With "cast on key down" the game runs the macro on the down half, so that half acts
    and the up half does nothing."""
    g = world(LOCK_ME, "summons = { price = 35 }",
              extra="function GetCVarBool(k) return k == 'ActionButtonUseKeyDown' end")
    two_asked(g)
    press(g, "ServiceInviterNext")
    assert (g.status("Kaldrok"), g.status("Mirasha")) == ("invited", "asked")


def test_didnt_pay_pressed_once_in_combat_counts_once():
    g = world(HELPER, "summons = { price = 35 }")
    whisper(g, "Kaldrok", "wtb summon to TB")
    join(g, "party2", "Kaldrok")
    arrive(g, "Kaldrok")
    show(g)
    g.run("function InCombatLockdown() return true end")
    press_once(g, "ServiceInviterJobs.rows[1].scam")
    e = g.eval('ServiceInviterDB.scammers["Kaldrok"]')
    assert (e.n, e.owed) == (1, 35), (e.n, e.owed)
