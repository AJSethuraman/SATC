"""Found by an adversarial review (7 Dec 2026: another model, told to break the Forge, writing only tests), each red
against the code then and fixed since. Kept here so nothing puts them back. Two of its findings are not here: a
client whose time left runs 0-3 (the owner's runs 1-4), and items with no sales figure left out of the brain (a
design call): both wait on the owner.
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
FORGE = os.path.dirname(HERE)
for p in (FORGE, os.path.join(FORGE, 'tests')):
    if p not in sys.path:
        sys.path.insert(0, p)

import analyze  # noqa: E402
import brain  # noqa: E402
import export  # noqa: E402
import fixtures as fx  # noqa: E402
from store import Store  # noqa: E402

DAY = 86400
H = fx.MARKET


def _store(tmp_path, batches, name='Marketwright-ACC-1.lua', st=None, **saved):
    st = st or Store(str(tmp_path / 'a.sqlite'))
    st.ingest(str(fx.write(tmp_path / name, fx.saved(batches, **saved))), 'ACC')
    return st


def _brain_fields(text, market, item):
    """One item's line of the brain, under one market, as { field: text }; None when the item isn't there."""
    head = '[%s] = {' % brain._lua_value(market)
    if head not in text:
        return None
    block = text.split(head, 1)[1].split('\n    },', 1)[0]
    for line in block.splitlines():
        if line.strip().startswith('[%d] = ' % item):
            return {k: v.strip() for k, v in re.findall(r'(\w+) = ("[^"]*"|[^,}]+)', line.split('= {', 1)[1])}
    return None


# ---------------------------------------------------------------------------------------------------------------
# 1. export.supply(store, market): one of our scans is counted twice in a day's middle

def test_a_days_middle_counts_each_scan_once_ours_included(tmp_path):
    """A day's `listed` in the brain's `d` is "the middle of that day's full scans" (docs/forge-link.md), and the
    docs call it "the same figures the `market` job sends". Three full scans of one house on one day: ours (10
    listed) and two guildmates' (20 and 30). The middle of 10, 20, 30 is 20, and the market job says 20.

    The brain says 15. Each of our scans is in the archive as two rows of `scans` with the same (by, t): its prices
    (kind s) and its listings (kind p), as the game records it (Record.Scanned: both `by = MW.Me()`). supply() joins
    scan_items to scans on (by, t) without `kind = 's'` (analyze.items has it), so with a market every line of ours
    comes back twice and the middle is of 10, 10, 20, 30. The existing test has only our own scans in the day, where
    doubling every value leaves the middle alone."""
    t0 = 10 * DAY
    b = (fx.our_scan(1, t0, [(2589, 5, 305, 4)] * 2)                                  # ours: 10 listed, s + p
         + [fx.batch(3, 's', t0 + 100, fx.snapshot(t0 + 100, [(2589, 61, 20, 61)], by='Ann-Realm')),
            fx.batch(4, 's', t0 + 200, fx.snapshot(t0 + 200, [(2589, 61, 30, 61)], by='Bob-Realm')),
            fx.all_sold(5, t0 - 100)])
    st = _store(tmp_path, b)
    job = export.market(st, now=t0 + DAY)['items']['2589']['daily']
    assert job == [[10, 61, 20]]                                   # the market job: the middle of 10, 20, 30
    d = _brain_fields(brain.text(st, 'ACC', now=t0 + DAY), H, 2589)['d']
    assert d == '"10:61:20"', 'the brain and the market job disagree about the same store: %s' % d


# ---------------------------------------------------------------------------------------------------------------
# 2. store.ingest: our newest scan is kept twice, once under the character and once under the account

def test_our_newest_scan_is_one_scan_not_two(tmp_path):
    """"A scan [is new] by (kind, whose scan, scan time), so a guildmate's scan that came in twice ... is kept once"
    (store.py). Our own newest scan reaches the Forge twice in every saved file: as an `s` batch in the outbox, whose
    header names the character (Record.SnapshotText: MW.Me()), and as MarketwrightDB.markets[..].items, where the
    game has `m.from = nil` for a scan of our own (Marketwright.lua) so ingest files it under the ACCOUNT name. Same
    house, same second, same lines: one scan. The archive keeps two, so `scans` in the brain's head counts it twice
    and that scan weighs double in every day's middle. The existing tests never give `items`/`scanAt` the time of a
    scan that is also in the outbox."""
    t0 = 10 * DAY
    b = [fx.batch(1, 's', t0, fx.snapshot(t0, [(2589, 61, 10, 61)], by='Me-Realm')),
         fx.batch(2, 's', t0 + 100, fx.snapshot(t0 + 100, [(2589, 61, 30, 61)], by='Ann-Realm'))]
    # the saved file as the game leaves it after our scan at t0 + 200: in the outbox and in markets[..].items
    b.append(fx.batch(3, 's', t0 + 200, fx.snapshot(t0 + 200, [(2589, 61, 50, 61)], by='Me-Realm')))
    st = _store(tmp_path, b, items=[(2589, 61, 50, 61)], scan_at=t0 + 200)
    n = st.db.execute("SELECT COUNT(*) FROM scans WHERE kind = 's' AND t = ?", (t0 + 200,)).fetchone()[0]
    assert n == 1, 'one scan of ours is in the archive %d times: %s' % (
        n, st.db.execute("SELECT by FROM scans WHERE t = ?", (t0 + 200,)).fetchall())


def test_our_newest_scan_weighs_once_in_the_days_middle(tmp_path):
    """The same, seen in a figure the owner reads: three scans in a day with 10, 30 and 50 listed have a middle of
    30. With ours (50) kept twice the middle is of 10, 30, 50, 50: 40."""
    t0 = 10 * DAY
    b = [fx.batch(1, 's', t0, fx.snapshot(t0, [(2589, 61, 10, 61)], by='Ann-Realm')),
         fx.batch(2, 's', t0 + 100, fx.snapshot(t0 + 100, [(2589, 61, 30, 61)], by='Bob-Realm')),
         fx.batch(3, 's', t0 + 200, fx.snapshot(t0 + 200, [(2589, 61, 50, 61)], by='Me-Realm'))]
    st = _store(tmp_path, b, items=[(2589, 61, 50, 61)], scan_at=t0 + 200)
    assert export.market(st, now=t0 + DAY)['items']['2589']['daily'] == [[10, 61, 30]]


# ---------------------------------------------------------------------------------------------------------------
# 3. export.market: two auction houses blended into one figure

def _two_houses(tmp_path):
    a = 'Realm-Alliance'
    t0 = 10 * DAY
    # the Horde's scans are the newer by two seconds; the Alliance's key sorts last
    b = (fx.our_scan(1, t0 + 2, [(2589, 5, 305, 4)] * 4) + fx.our_scan(3, t0 + 62, [(2589, 5, 305, 4)] * 3)
         + fx.our_scan(5, t0, [(2589, 10, 7500, 4)] * 90, market=a)
         + fx.our_scan(7, t0 + 60, [(2589, 10, 7500, 4)] * 50, market=a)
         + [fx.all_sold(9, t0 - 500), fx.all_sold(10, t0 - 499, market=a)])
    return _store(tmp_path, b), a, t0


def test_the_market_job_never_blends_two_auction_houses(tmp_path):
    """"Horde, Alliance and a neutral house are each their own" (docs/forge-link.md), and the brain keeps them
    apart (test_markets.py). The `market` job (export.market) does not: it asks analyze.items and supply() for
    every market at once and keys the answer by item alone. With the Horde house holding 15-20 of an item at 61
    each and the Alliance house 500-900 at 750, the job's one line for the item must be one house's figures. It is
    neither: `daily` is the middle of both houses' scans mixed. Every existing export test has one market."""
    st, a, t0 = _two_houses(tmp_path)
    got = export.market(st, now=t0 + DAY)['items']['2589']
    per_house = {mk: export.supply(st, mk)[2589][2] for mk in (H, a)}
    assert got['daily'] in per_house.values(), (
        'the job says %s; the Horde house is %s and the Alliance house %s' % (got['daily'], per_house[H], per_house[a]))


def test_the_market_job_gives_one_houses_sales_with_that_houses_price(tmp_path):
    """The same store, the same item: the job's `sold` and `typ` must come from one house together. They don't:
    analyze.items(market=None) lets each market overwrite the last, field by field, and then takes `typ` from the
    newest scan of any house, so the item's line can carry one house's sales beside the other's price."""
    st, a, t0 = _two_houses(tmp_path)
    got = export.market(st, now=t0 + DAY)['items']['2589']
    houses = {mk: analyze.items(st, mk, now=t0 + DAY)[2589] for mk in (H, a)}
    pairs = {(e['sold'], e['typ']) for e in houses.values()}
    assert (got['sold'], got['typ']) in pairs, 'job: sold %s at %s; the houses: %s' % (got['sold'], got['typ'], pairs)


# ---------------------------------------------------------------------------------------------------------------
# 4. brain.text: the usual price is not kept to the last 60 days

def test_the_brains_usual_price_is_from_the_last_60_days(tmp_path):
    """`usual` is "from the last 60 days" (docs/forge-link.md; analyze.USUAL_KEEP, as History.lua forgets an item
    after 60 days), and "every copy gets the same figure". An item scanned 100 days ago at 1,000 and today at 100:
    the usual is 100, from 1 day. The market job says so. The brain blends in the 100-day-old price and says 2
    days: brain.text calls analyze.items(store, mk) without `now`, so usual() is given no today and keeps every day
    there is. test_usual_from_the_last_60_days_only passes `today` to usual() by hand; nothing checks the brain."""
    t0 = 200 * DAY
    b = [fx.batch(1, 's', t0 - 100 * DAY, fx.snapshot(t0 - 100 * DAY, [(2589, 1000, 20, 1000)], by='Ann-Realm')),
         fx.batch(2, 's', t0, fx.snapshot(t0, [(2589, 100, 20, 100)], by='Ann-Realm')),
         fx.all_sold(3, t0 - 100)]
    st = _store(tmp_path, b)
    job = export.market(st, now=t0 + 60)['items']['2589']
    assert (job['usual'], job['udays']) == (100, 1)
    e = _brain_fields(brain.text(st, 'ACC', now=t0 + 60), H, 2589)
    assert (e['usual'], e['udays']) == ('100', '1'), 'the brain: usual %s from %s days' % (e['usual'], e['udays'])


# ---------------------------------------------------------------------------------------------------------------
# 5. store._batch (q): "=" after a search that found nothing brings back listings that had sold

def _q(n, rows):
    lines = ['%d,%d,c,%s' % r for r in rows]
    return fx.batch(n, 'q', rows[-1][0], '\t'.join([H, str(rows[0][0]), str(rows[-1][0])]) + '\n' + '\n'.join(lines))


def _sold_out_then_same(tmp_path):
    b = [_q(1, [(1000, 7, '100:5:Bob:40000')]),
         _q(2, [(2000, 7, ''), (2100, 7, '='), (2200, 7, '120:3:Al:40000')])]
    return _store(tmp_path, b)


def test_same_after_an_empty_search_is_still_empty(tmp_path):
    """"=" is "a search line whose listings hadn't changed since that item's last search". When the last search found
    nothing (the game writes the line with nothing after the last comma: Record.RowsText({}) is ""), "=" means still
    nothing. store._batch keeps the batch's last listings in `last` and tests `last.get(i) or ...`: an empty string
    is false, so it goes to the archive for the listings before, and finds the ones from an earlier batch that had
    sold. The 5 that sold are listed again a minute later. tests/test_same.py never has "=" follow an empty
    search."""
    st = _sold_out_then_same(tmp_path)
    rows = st.db.execute('SELECT t, listings FROM searches WHERE id = 7 ORDER BY t').fetchall()
    assert rows[2] == (2100, ''), 'the search at 2100 found nothing; the archive has %r' % (rows[2][1],)


def test_same_after_an_empty_search_sells_nothing_twice(tmp_path):
    """The same, in the figure: 5 were listed and 5 sold. analyze.search_stats over what the archive kept says 10,
    the 5 brought back being "sold" again when the next real listing comes at another price."""
    st = _sold_out_then_same(tmp_path)
    rows = st.db.execute('SELECT t, kind, listings FROM searches WHERE id = 7').fetchall()
    assert analyze.search_stats(rows)[0] == 5


# ---------------------------------------------------------------------------------------------------------------
# 7. store.newest_outbox: a PC whose name begins another PC's name gets the other's receipt

def test_a_pc_is_told_only_about_its_own_outbox_even_when_another_pcs_name_starts_with_its(tmp_path):
    """"each PC is told only about its own" (store.newest_outbox). The files are Marketwright-<account>~<pc>-<time>
    .lua and a PC's name may hold "-" (forge.NAME: [A-Za-z0-9-]+; Windows names like DESKTOP-8EA9HST). The files of
    PC "den" are found by `name.startswith('Marketwright-ACC~den-')`, which is also how every file of PC "den-2"
    starts. With den-2's file the newer, den is told den-2's outbox and batch number. The game compares the id
    before dropping, so nothing is lost; but den's own outbox is never acknowledged while den-2 keeps playing, and
    fills to its 12 MB cap. test_one_account_on_two_pcs_each_gets_its_own_receipt names them "desk" and "laptop"."""
    st = Store(str(tmp_path / 'a.sqlite'))
    one = fx.saved([fx.batch(7, 'w', 100, fx.sweep(100, [(1, 2, 3)]))], outbox_id=111)
    two = fx.saved([fx.batch(3, 'w', 200, fx.sweep(200, [(1, 2, 4)]))], outbox_id=222)
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC~den-1000.lua', one)), 'ACC', mtime=1000)
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC~den-2-2000.lua', two)), 'ACC', mtime=2000)
    assert st.newest_outbox('ACC', 'den-2') == (222, 3)
    assert st.newest_outbox('ACC', 'den') == (111, 7)


# ---------------------------------------------------------------------------------------------------------------
# 9. analyze: a listing pushed past the 60 the game keeps of a search is counted as taken down

def _pushed_off():
    before = [(100 + k, 5, 'S%d' % k, 40000) for k in range(60)]              # 60 rows: 100 .. 159
    after = [(99, 5, 'New', 40000)] + before[:59]                              # 60 rows: 99 .. 158; 159 cut off
    return before, after


def test_a_listing_pushed_off_the_end_of_a_search_is_not_a_takedown():
    """The game keeps the cheapest 60 listings of a search (Record.ROWS_MAX) and nothing in the line says the rest
    were cut. When someone lists under the market, the dearest of the 60 drops off the end of the next search: it is
    still in the house. analyze reads "gone from a group above a cheaper one that stayed" as a takedown by its
    seller, so one new cheap listing makes a takedown out of nothing, and takedowns come off sales for every item
    (the share). A listing dearer than everything a full later search could hold is "cannot tell", which must not
    read as "taken down". No existing search test has more than three listings."""
    before, after = _pushed_off()
    assert analyze.search_units('c', before, after) == (0, 0)


def test_a_listing_pushed_off_the_end_of_a_search_names_no_seller():
    """The same through search_changes, which is where `takedowns` (and from them `reups`) in the brain come from."""
    before, after = _pushed_off()
    assert analyze.search_changes('c', before, after) == (0, [])


# ---------------------------------------------------------------------------------------------------------------
# 10. analyze.market_items: a guildmate's scan between two of ours stops ours being read listing by listing

def _ours_15_minutes_apart(tmp_path, name, between):
    t0 = 10 * DAY
    b = (fx.our_scan(1, t0, [(2589, 5, 305, 4)] * 6) + fx.our_scan(3, t0 + 900, [(2589, 5, 305, 4)] * 4)
         + [fx.all_sold(5, t0 - 100, item=99)])
    if between:
        b.append(fx.batch(6, 's', t0 + 450, fx.snapshot(t0 + 450, [(2589, 61, 30, 61)], by='Ann-Realm')))
    st = Store(str(tmp_path / (name + '.sqlite')))
    st.ingest(str(fx.write(tmp_path / ('Marketwright-ACC-%s.lua' % name), fx.saved(b))), 'ACC')
    return analyze.items(st, H).get(2589, {})


def test_a_guildmates_scan_between_two_of_ours_does_not_lose_the_sales_ours_saw(tmp_path):
    """`sold`: "between two of the collector's own scans, the listings gone before their time could run out"
    (docs/forge-link.md). Two of our scans 15 minutes apart with two stacks of 5 gone: 10 sold, 960 a day. That is
    what the Forge says, until a guildmate's scan lands between them (every copy scans every 15 minutes, so with
    one guildmate online this is the usual case). The pairs are made of scans next to each other in time whoever
    made them, so ours are no longer a pair: (ours, theirs) and (theirs, ours) are both "other" pairs, there is no
    own pair left to learn a share from, and the item has no sales figure at all. Every test in test_meld.py puts
    the guildmate's scans after all of ours."""
    alone = _ours_15_minutes_apart(tmp_path, '1', between=False)
    assert alone.get('sold') == 960.0                                   # the control: ours alone
    got = _ours_15_minutes_apart(tmp_path, '2', between=True)
    assert got.get('sold') == 960.0, 'with a guildmate\'s scan between ours: sold %r' % (got.get('sold'),)


# ---------------------------------------------------------------------------------------------------------------
# 11. A number that reads as infinity. NOT SHOWN REACHABLE: I found no line of the game that writes one. Kept
#     because the code's own intent is plain (an unreadable number is skipped) and what follows if one ever arrives
#     is out of proportion: see each test.

def test_a_line_with_inf_in_it_does_not_stop_the_file_being_read(tmp_path):
    """store._int turns what it can't read into None (it catches TypeError and ValueError) and the line is skipped.
    "inf" is the one text float() reads and int() can't: OverflowError, not caught, and the whole saved file fails.
    forge.once logs "could not read" and goes on, but the batch stays in the game's outbox (nothing acknowledged
    it), so every later saved file carries it and fails the same way: the Forge takes nothing more from that PC
    until the batch falls off the outbox's 12 MB end. Lua writes math.huge as "inf", and luasv reads `inf` on
    purpose."""
    st = Store(str(tmp_path / 'a.sqlite'))
    b = [fx.batch(1, 'w', 100, fx.sweep(100, [(2589, 50, 20)], full=True) + '\n4306,inf,5'),
         fx.batch(2, 'w', 160, fx.sweep(160, [(2589, 50, 15)]))]
    got = st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    assert got['batches'] == 2 and st.counts()['sweeps'] == 2


def test_a_listing_with_inf_in_it_is_left_out_like_any_other_it_cannot_read():
    """analyze.parse_listings skips a listing whose price or count isn't a number (`except ValueError`). "inf" gets
    past float() and int() raises OverflowError. Searches are read from the archive every time the brain is
    written, so one such row stored would stop every brain from then on."""
    assert analyze.parse_listings('100:5:Bob:40000;inf:2:Al:40000') == [(100, 5, 'Bob', 40000)]


def test_an_archive_with_our_scans_kept_twice_keeps_them_once_when_opened(tmp_path):
    """The archive on the Forge from before the fix has each of our latest scans twice, once under the account; opened
    now, the account's copy goes (with its lines) and the outbox's stays. A guildmate's scan, one of a kind, stays."""
    import sqlite3
    path = str(tmp_path / 'a.sqlite')
    st = Store(path)
    t0 = 10 * DAY
    for by in ('Me-Realm', 'ACC'):
        st.db.execute("INSERT INTO scans VALUES ('s', ?, ?, ?, 1, 1, NULL, NULL)", (by, t0, H))
        st.db.execute('INSERT INTO scan_items VALUES (?, ?, 2589, 61, 10, 61)', (by, t0))
    st.db.execute("INSERT INTO scans VALUES ('s', 'Ann-Realm', ?, ?, 1, 1, NULL, NULL)", (t0 + 100, H))
    st.db.execute("INSERT INTO files VALUES ('Marketwright-ACC-1.lua', 'ACC', 1, 1, 'x', 1, 1)")
    st.db.execute('PRAGMA user_version = 2')
    st.db.commit()
    st.close()
    st = Store(path)
    assert st.db.execute("SELECT by FROM scans ORDER BY t, by").fetchall() == [('Me-Realm',), ('Ann-Realm',)]
    assert st.db.execute("SELECT COUNT(*) FROM scan_items WHERE by = 'ACC'").fetchone()[0] == 0
