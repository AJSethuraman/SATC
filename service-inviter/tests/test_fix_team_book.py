"""The team's customer book keeps syncing: a lost line is retried in later sessions too, and no
book line is ever longer than the game sends (250 bytes), however many cities a warlock sold to."""
from test_team import pair, pump

ZONES = ["Thunder Bluff", "Orgrimmar", "Undercity", "Booty Bay", "Gadgetzan", "Everlook", "Ratchet", "Crossroads",
         "Eastern Plaguelands", "Western Plaguelands", "Stranglethorn Vale", "Burning Steppes", "Searing Gorge",
         "Blasted Lands", "Swamp of Sorrows", "Dustwallow Marsh", "Thousand Needles", "Un'Goro Crater"]
TO = ", ".join('["%s"] = %d' % (z, 10 + i) for i, z in enumerate(ZONES))
T = "ServiceInviter_Test.Jobs"
BOOK = 'ServiceInviterDB.teambooks["Me"]'


def one_customer(me, extra=""):
    me.run('ServiceInviterDB.customers = { Kal = { n = 1, by = { summons = 1 }, worth = 35, first = 5, last = 5,'
           ' to = { ["Thunder Bluff"] = 1 } } } ' + extra + ' ServiceInviterDB.bookrev = nil')


def round_(me, bone, drop=None):
    """Me says hello, Bone asks for the book, Me sends it. drop: which sent line (from 1) is lost."""
    bone.run("CLOCK = CLOCK + 70")                       # a hello comes a minute or so after the last
    me.run(f"CLOCK = CLOCK + 70 {T}.SayHi(false)")
    pump(me, bone, "Me")
    pump(bone, me, "Bone Charms")
    me.run(f"CLOCK = CLOCK + 3 {T}.BookTick() while #{T}.outbox > 0 do CLOCK = CLOCK + 2 {T}.Drain() end")
    out = me.g.ADDON_OUT
    lines = [out[i][2] for i in range(1, len(out) + 1)]
    if drop and len(lines) >= drop:
        me.run(f"table.remove(ADDON_OUT, {drop})")
    pump(me, bone, "Me")
    return lines


def lossy_three_times(me, bone):
    for i in range(3):
        me.run(f'ServiceInviterDB.customers.New{i} = {{ n = 1, worth = 35, first = 5, last = {10 + i}, rev = {T}.Bump() }}')
        assert round_(me, bone, drop=1)


def test_giving_up_is_for_this_session_only_and_is_not_saved():
    me, bone = pair()
    one_customer(me)
    lossy_three_times(me, bone)
    assert any("Stopped asking until you log in again" in l for l in bone.plain())
    assert bone.eval(f"{BOOK}.giveUp") is None and bone.eval(f"{BOOK}.gaps") is None
    assert round_(me, bone) == []                       # this session: no more asking


def test_a_copy_already_stuck_asks_again_after_logging_in():
    me, bone = pair()
    one_customer(me)
    bone.run(f'{T}.TeamBook("Me").giveUp = true {T}.TeamBook("Me").gaps = 3')   # saved by 1.0.1
    bone.event("PLAYER_LOGIN")
    assert bone.eval(f"{BOOK}.giveUp") is None and bone.eval(f"{BOOK}.gaps") is None
    me.run(f'{T}.Scam("Deadbeat")')
    round_(me, bone)
    assert bone.eval(f'{T}.Scammer("Deadbeat") ~= nil')
    assert bone.eval(f"{BOOK}.customers.Kal.n") == 1


def test_a_clean_send_starts_the_count_again():
    me, bone = pair()
    one_customer(me)
    for i in range(4):                                   # lost, lost, clean, lost, lost: never three in a row
        me.run(f'ServiceInviterDB.customers.A{i} = {{ n = 1, worth = 35, first = 5, last = {10 + i}, rev = {T}.Bump() }}')
        round_(me, bone, drop=1)
        if i == 1:
            round_(me, bone)
    assert not any("Stopped asking" in l for l in bone.plain())
    round_(me, bone)
    assert bone.eval(f"{BOOK}.customers.A3.n") == 1


def test_a_send_whose_every_line_was_lost_is_not_taken_as_complete():
    me, bone = pair()
    one_customer(me)
    lines = round_(me, bone, drop=1)
    assert len(lines) == 2                               # one line of customers, then END: only END arrived
    assert bone.eval(f"{BOOK}.rev") == 0
    round_(me, bone)
    assert bone.eval(f"{BOOK}.customers.Kal.n") == 1


def synced(me, bone):
    return bone.eval(f"{BOOK}.rev") == me.eval("ServiceInviterDB.bookrev")


def test_many_cities_in_the_stats_still_arrive():
    me, bone = pair()
    one_customer(me, 'ServiceInviterDB.analytics = { n = 300, worth = 9000, since = 1, to = { %s },'
                     ' by = { summons = 300 }, hour = {}, day = {} }' % TO)
    lines = round_(me, bone)
    assert lines and max(len(l) for l in lines) <= 250
    assert all(l.split("\t")[-1].isdigit() for l in lines)          # every line still ends in its number
    assert synced(me, bone)
    for i, z in enumerate(ZONES):
        assert bone.eval(f'{BOOK}.an.to["{z}"]') == 10 + i
    # sent again after a change: the list is replaced, not added to
    me.run(f'ServiceInviterDB.analytics.to["Ratchet"] = nil {T}.Bump() ServiceInviterDB.analytics.rev = ServiceInviterDB.bookrev')
    round_(me, bone)
    assert synced(me, bone)
    assert bone.eval(f'{BOOK}.an.to["Ratchet"]') is None
    assert bone.eval(f'{BOOK}.an.to["Un\'Goro Crater"]') == 27


def test_many_near_miss_reasons_still_arrive():
    me, bone = pair()
    why = ", ".join('["offers %d silver, under your 35 silver"] = %d' % (i, i) for i in range(1, 31))
    nto = TO
    one_customer(me, 'ServiceInviterDB.analytics = { n = 3, worth = 90, since = 1, to = {}, by = {}, hour = {}, day = {},'
                     ' near = { n = 30, worth = 900, why = { %s }, to = { %s } } }' % (why, nto))
    lines = round_(me, bone)
    assert max(len(l) for l in lines) <= 250
    assert synced(me, bone)
    assert bone.eval(f'{BOOK}.an.near.why["offers 30 silver  under your 35 silver"]') == 30
    assert bone.eval(f'{BOOK}.an.near.why["offers 1 silver  under your 35 silver"]') == 1
    assert bone.eval(f'{BOOK}.an.near.to["Un\'Goro Crater"]') == 27


def test_a_customer_summoned_to_many_cities_still_arrives():
    me, bone = pair()
    me.run('ServiceInviterDB.customers = { Kal = { n = 300, by = { summons = 300 }, worth = 9000, first = 5, last = 5,'
           ' to = { %s } } } ServiceInviterDB.bookrev = nil' % TO)
    lines = round_(me, bone)
    assert max(len(l) for l in lines) <= 250
    assert synced(me, bone)
    assert bone.eval(f"{BOOK}.customers.Kal.n") == 300
    assert bone.eval(f'{BOOK}.customers.Kal.to["Un\'Goro Crater"]') == 27   # the most-used cities are the ones kept


STATS = ('ServiceInviterDB.analytics = { n = 300, worth = 9000, since = 1, to = { %s },'
         ' by = { summons = 300 }, hour = {}, day = {} }' % TO)


def test_a_send_that_lost_its_end_is_not_mixed_into_the_next_one():
    me, bone = pair()
    one_customer(me, STATS)
    n = len(round_(me, bone))                            # how many lines this book takes, END included
    assert n > 3
    me, bone = pair()
    one_customer(me, STATS)
    round_(me, bone, drop=n)                             # the END is lost
    assert bone.eval(f'{BOOK}.an.to["Ratchet"]') == 16
    assert not synced(me, bone)
    # a city is gone from the stats, and the next send loses its line 1
    me.run(f'ServiceInviterDB.analytics.to["Ratchet"] = nil {T}.Bump() ServiceInviterDB.analytics.rev = ServiceInviterDB.bookrev')
    assert len(round_(me, bone, drop=1)) > 3
    assert bone.eval(f'{BOOK}.an.to["Ratchet"]') is None   # replaced, not added to the old send's list
    assert not synced(me, bone)                            # and its lost line 1 is known to be missing
    round_(me, bone)
    assert synced(me, bone)
