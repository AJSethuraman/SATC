"""What the archive says about each item: how many sell a day, how often sellers take listings down and put them back
up, how many sell it, and its price lately.

    items(store, market=None) -> { id: { sold, days, hrs, takedowns, reups, sellers, low, typ[, h][, usual, udays] } }

`usual` is its usual price, worked out as Marketwright works out its own (History.lua): each day's typical price, a
14-day exponential average, a step a day; but when its last 2 days are both under what it was before them, or both
over, it's those 2 days' middle. `udays` how many days it's from. From every copy's full scans, so every copy
is sent the same figure: each PC's own came from its own scans, and the owner's two PCs disagreed (6 Dec 2026: "isnt
the forge making the reports?? why would either pc not have the right info").

`h` is (t0, [168 counts]): the sales counted in each UTC hour of the last 7 days, oldest first, t0 the first hour's
start; only for an item that sells 1 or more a day (see HOURS below).

The rules, kept simple on purpose:

Sales come from full scans only (ours and guildmates', every 15 minutes each). Sweeps give prices, not sales: the
count a sweep reads for an item is the browse list's total, and it wobbles. On 6 Dec 2026 Runecloth read 19,772,
20,540, 21,352, 22,124, 22,538, 19,849 a minute apart while, by our full scans either side, no listing left at all;
counting each fall as sold made 3,663 sales out of none. A full scan's totals matched its listings exactly.

Searches (one item, listing by listing, with the sellers' names): what changed between two searches of an item.
  * Listings are grouped by price (a commodity's row holds every seller at its price, and the names the game
    gives for it change from search to search); your own ("player") are left out.
  * Units gone from a group at or under the cheapest that stayed are sold: buyers take the cheapest first.
  * Units gone from a group above a cheaper one that stayed were taken down by the seller, unless they were about
    to run out anyway (a commodity with under EXPIRY seconds left, an item in the game's shortest band, 0): then
    neither.
  * A seller who took one down and lists the same item again within REUP seconds has re-upped it (cancelled and
    posted again, usually at a new price).
  * Where no listing stayed at all, everything gone counts as sold.
"""
from collections import defaultdict
from fractions import Fraction
import statistics

EXPIRY = 600          # seconds left on a commodity listing: running out, not taken down
REUP = 2 * 3600       # seconds after a takedown in which the same seller listing it again is a re-up
DAY = 86400


# ---------------------------------------------------------------------------------------------------------------
# Searches

def parse_listings(text):
    """'price:qty:owners:left;...' -> [(price, qty, owners, left)]"""
    out = []
    for part in (text or '').split(';'):
        p = part.split(':')
        if len(p) < 2:
            continue
        try:
            price, qty = int(float(p[0])), int(float(p[1]))
        except (ValueError, OverflowError):   # "inf" reads as a float and not an int
            continue
        owners = p[2] if len(p) > 2 else ''
        try:
            left = int(float(p[3])) if len(p) > 3 and p[3] != '' else None
        except (ValueError, OverflowError):
            left = None
        out.append((price, qty, owners, left))
    return out


def _own(owners):
    return 'player' in (owners or '').split('/')


def _expiring(kind, left):
    if left is None:
        return False
    return left < EXPIRY if kind == 'c' else left == 0


def _by_price(listings):
    """A search's listings by price: { price: units }, { price: {seller names} }, { price: its time left }, and
    {prices you're listed at}. By price, not by seller: a commodity's row holds every seller at its price, and the
    names the game gives for it change between searches while its units don't (6 Dec 2026: 1,567 at 7.50s read "Kawka
    Bloodrage/Orsi..." and then "Bot Man/Groknar...", and by seller 1,569 were counted sold when 45 had gone).
    A row you're in is left out of the units, and its price is in the last set: a commodity's row is everyone's at
    its price, yours among them, and how many are yours isn't given, so a row you joined mustn't be read as its units
    gone (_read). On 7 Dec 2026 the owner listed 6,000 Mithril Gyro-Shot at 25c beside four others' 6,000, and those
    were counted sold."""
    units, names, left, mine = defaultdict(int), defaultdict(set), {}, set()
    for price, qty, owners, l in listings:
        if _own(owners):
            mine.add(price)
            continue
        units[price] += qty
        names[price] |= {o for o in (owners or '').split('/') if o}
        if l is not None:
            left[price] = l if price not in left else min(left[price], l)
    return units, names, left, mine


ROWS_MAX = 60   # the listings the game keeps of one search, cheapest first (Record.ROWS_MAX)


def _cut_above(after):
    """The dearest price a search can tell about: a search that kept ROWS_MAX listings may have cut dearer ones, so
    a listing dearer than its dearest isn't known gone. None when nothing was cut."""
    if len(after) < ROWS_MAX:
        return None
    return max(p for p, _, _, _ in after)


CLOCK_SLACK = 15         # seconds a price's time left may be off between two searches and still be the same listings'
CLOCK_MAX = 48 * 3600    # a time left over this isn't one (the game has given 1,193,046 hours)


def _joined(kind, before_left, after_left, dt):
    """A listing joined this price between two searches dt seconds apart: its time left, which is its newest
    listing's (8 Dec 2026: of 47,742 rows with the same units in two searches, 47,715 had run down by the seconds
    between them, within 15), is more than it could have run down to. Not known without both times and dt."""
    if kind != 'c' or dt is None or before_left is None or after_left is None:
        return False
    if after_left > CLOCK_MAX:      # (one before reads as not joined by the sum below)
        return False
    return after_left > before_left - dt + CLOCK_SLACK


def _read(kind, before, after, dt=None):
    """Two searches of one item, dt seconds apart, by price. Returns (cheap, taken, unknown, ctx):
      cheap    [(price, units gone)] at or under the cheapest price still there: sold, or its seller's doing
      taken    { price: units gone } dearer than a price that held: taken down, since the game sells cheapest first
      unknown  units gone that can't be told either way
      ctx      (a, na, b, nb): the two searches by price, units and names
    A price "held" only if it's the same listings: units of others' before and after, you not at it, and no listing
    joined it since (_joined). A commodity's price you're at after is there, but how many of it are others' isn't
    given: nothing is counted gone from it. (One at a time, each row is one seller's: yours are just left out.) One that's there after but can't be shown to be the same may have been bought
    out and listed again: on 8 Dec 2026 13 Silk Cloth sat at 2s 00c "still there" while 800 left 2s 04c and 2s 05c,
    posted five seconds before the search; of what two searches up to 20 minutes apart called taken down, half
    stood under a price a listing had joined. Units gone between such a price and the cheapest that did hold are not
    known; dearer than one that held, taken down. Without dt, or without the times left, every price there in both
    is taken to have held, as before."""
    a, na, left, ma = _by_price(before)
    b, nb, left_b, mb = _by_price(after)
    if kind != 'c':
        ma = mb = set()
    there = [p for p in set(a) | ma if b.get(p, 0) > 0 or p in mb]     # there before, there after
    held = [p for p in there if p in a and p not in mb and not _joined(kind, left.get(p), left_b.get(p), dt)]
    lowest, floor = (min(there) if there else None), (min(held) if held else None)
    top = _cut_above(after)
    cheap, taken, unknown = [], {}, 0
    for p, q in sorted(a.items()):
        gone = q - b.get(p, 0)
        # cut: dearer than the dearest kept; and at it, one at a time, where each listing is a row and some of the
        # rows at that price may be the ones cut (a commodity's row is the whole price, so its dearest is whole)
        if gone <= 0 or p in mb or _expiring(kind, left.get(p)) or (
                top is not None and (p > top or (kind != 'c' and p == top))):
            continue
        if lowest is None or p <= lowest:
            cheap.append((p, gone))
        elif floor is not None and p > floor:
            taken[p] = gone
        else:
            unknown += gone
    return cheap, taken, unknown, (a, na, b, nb)


def search_changes(kind, before, after, dt=None):
    """Two searches of one item, dt seconds apart. Returns (sold units, [sellers who took one down])."""
    cheap, taken, _, (a, na, b, nb) = _read(kind, before, after, dt)
    down = []
    for p in sorted(taken):
        # who: the names gone from that price; with none (the game hadn't named them), one unnamed seller
        who = sorted(na.get(p, set()) - nb.get(p, set())) or sorted(na.get(p, set()))[:1] or ['?']
        down.extend(who)
    return sum(g for _, g in cheap), down


def search_stats(rows):
    """rows: [(t, kind, listings text)] for one item, any order. Returns (sold, takedowns, reups, sellers).
    Sold and takedowns only from two searches SEARCH_GAP or less apart, as search_split: further apart, a dearer
    listing gone is as likely sold or reposted as taken down. A re-up is still seen by a later search than that:
    it needs only the seller back at a new price within REUP of a takedown that was seen."""
    rows = sorted(rows)
    sold = takedowns = reups = 0
    sellers = set()
    pending = {}    # seller -> when they last took one down
    prev = None
    for t, kind, text in rows:
        ls = parse_listings(text)
        _, names, _, _ = _by_price(ls)
        for ns in names.values():
            sellers |= ns
        if prev is not None:
            s, down = search_changes(kind, prev[1], ls, t - prev[0]) if t - prev[0] <= SEARCH_GAP else (0, [])
            sold += s
            for o in down:
                takedowns += 1
                if o != '?':
                    pending[o] = t
            # a seller at a price they weren't at before, who took one down lately (or just now): a re-up
            _, before, _, _ = _by_price(prev[1])
            for p, ns in names.items():
                for o in ns - before.get(p, set()):
                    at = pending.pop(o, None)
                    if at is not None and t - at <= REUP:
                        reups += 1
        prev = (t, ls)
    return sold, takedowns, reups, len(sellers)


# ---------------------------------------------------------------------------------------------------------------
# Sales, from full scans (the owner, 6 Dec 2026, once the sweeps were checked against them: "This will work
# hopefully").
#
#   * Between two of our own full scans (any gap up to LONG_MAX) each listing is read: one gone whose time left said it
#     couldn't have run out in the gap was sold or taken down, and the share taken down is what the searches saw for
#     that item (or all items). Full scans don't name sellers; searches do, which is why the split comes from them.
#   * Between any other two full scans (a guildmate's: item totals only), the drop counts at the share of drops that
#     were sales between our own scans, for that item or all.
#   * Your own auction house buys (Marketwright keeps them; the buys table) leave the house as sales do but are not
#     the market's: they come off what left between two scans and between two searches.
#   * With nothing to learn those shares from, nothing is counted.
#   * Sales a day are weighed by how busy each hour of the day is (from scans SHORT_GAP or less apart), so evening
#     hours don't speak for the whole day.
#   * `est` is the share of sales that wasn't read listing by listing 15 minutes apart: long gaps and guildmates'.

SHORT_GAP = 20 * 60   # scans come every 15 minutes; a little late shouldn't break the chain
LONG_MAX = 2 * DAY    # further apart than this: not counted at all
WINDOW = 14 * DAY     # the last two weeks, as Marketwright's own count
SHARE_MIN = 10        # units of searched sales and takedowns an item's own share is drawn toward all items' by
SEARCH_GAP = SHORT_GAP   # two searches of an item further apart than this aren't compared (search_split)
RATE_CLOSE = 6 * 3600    # hours of scans SHORT_GAP or less apart before sales a day come from those alone
SEARCH_CLOSE = 7 * 60    # two searches of an item this close or closer: its sales between them come from the searches
SEARCH_CLOSE_ONE = 30 * 60   # ... and this close for an item sold one at a time (the game's watch list, every 20 minutes)
SEARCHED_ONE = 6 * 3600  # hours of such searches of an item sold one at a time before its sales a day come from those alone
GLOBAL_MIN = 50       # ... and across all items before any share is
WEIGH_MIN = 50        # units sold in close looks before the hours of the day are weighed
HOURS = 168           # sales each hour for the item page's charts: the last 7 days, ending with the newest look's hour
HOURS_MIN = 1         # ... only for an item that sells this many a day or more, to keep the brain small
PAID_HOURS = 24       # `paid`: the highest price that really sold, over the last this many hours of `h`
PAID_SHARE = 0.10     # ... "really": at least this share of those hours' sales went at it or higher
PAID_MIN = 1          # ... and none at all under this many units counted sold in those hours (owner, 11 Dec 2026)
USUAL_ALPHA = 2 / (14 + 1)   # the usual price: as Marketwright's (History.lua ALPHA), a step a day
USUAL_KEEP = 60       # days of typical prices it's from, at most (History.lua forgets an item after 60 days)
USUAL_DAYS_MAX = 99   # the day count as Marketwright caps it
# The least time a listing can have left in each band (warcraft.wiki.gg Enum.AuctionHouseTimeLeftBand: Short 30
# minutes, Medium 2 hours, Long 12 hours, Very long 2 days). Band 0 is Short.
BAND_LEAST = {0: 0, 1: 30 * 60, 2: 2 * 3600, 3: 12 * 3600}


def search_split(rows, bought=None, cheap_only=False):
    """One item's searches [(t, kind, listings)]: (units sold, units taken down), from searches next to each other and
    SEARCH_GAP or less apart. Further apart, a dearer listing gone while a cheaper one stayed is as likely sold once
    the cheaper ones ran out, or reposted, as taken down: a pair across a night's gap set Mechanical Repair Kit's
    share to nine in ten taken down, and its sales to 45 a day from 419 (8 Dec 2026). bought(a, b): your own buys
    between two searches, taken off what they saw sold."""
    s = d = 0
    prev = prev_t = None
    for t, kind, text in sorted(rows):
        ls = parse_listings(text)
        if prev is not None and t - prev_t <= SEARCH_GAP:
            a, b = search_units(kind, prev, ls, cheap_only, t - prev_t)
            s, d = s + max(0, a - (bought(prev_t, t) if bought else 0)), d + b
        prev, prev_t = ls, t
    return s, d


def search_looks(rows, bought=None):
    """One item's searches [(t, kind, listings)]: [(t0, t1, units sold)] for each two next to each other and
    SEARCH_CLOSE or less apart. For those seconds the searches are the count of the item's sales and the full scans
    aren't (market_items): two scans 15 minutes apart never see what was posted and bought between them, and against
    searches this close the scans' count was a third of what sold for the middle item (8 Dec 2026: Thick Spider's
    Silk, searched closely for 7.2 hours, 19,600 a day by its searches and 8,700 by the scans). bought(a, b): your
    own buys between the two, taken off.

    An item sold one at a time (gear, recipes, a Darkmoon deck) is given longer, SEARCH_CLOSE_ONE: it sells slowly, so
    little is posted and bought inside 20 minutes, and its searches are the only look that sees who sells each one. A
    full scan has no names, so a seller relisting a few gold lower reads as a sale: Lionheart Helm, 112 sold a day
    by the scans on 8 Dec 2026, when 66 of the 73 that left between them came back cheaper. Marketwright searches its
    watch list every 20 minutes for this (Demand.lua); the 30 is that with room for a search that had to wait. Not
    measured against anything yet: there were 5 such items with searches when it was set."""
    out = []
    prev = prev_t = None
    for t, kind, text in sorted(rows):
        ls = parse_listings(text)
        if prev is not None and 0 < t - prev_t <= (SEARCH_CLOSE if kind == 'c' else SEARCH_CLOSE_ONE):
            sold, _ = search_units(kind, prev, ls, dt=t - prev_t)
            out.append((prev_t, t, max(0, sold - (bought(prev_t, t) if bought else 0))))
        prev, prev_t = ls, t
    return out


def _overlaps(looks, a, b):
    """The parts of a to b that an item's looks [(t0, t1, ...)] cover: [(from, to)]."""
    return [(max(a, x[0]), min(b, x[1])) for x in looks if min(b, x[1]) > max(a, x[0])]


def item_share(s, d, share_all):
    """An item's share of what left that was taken down, from its searches' s sold and d taken down: its own, drawn
    toward the share across all items by SHARE_MIN units' worth of it, so a handful of units can't swing it from one
    end to the other. With no share across all items yet: its own once it has SHARE_MIN units, else None."""
    if share_all is None:
        return d / (s + d) if s + d >= SHARE_MIN else None
    if s + d <= 0:
        return None
    return (d + SHARE_MIN * share_all) / (s + d + SHARE_MIN)


def search_shares(per, bought=None):
    """The share of what left between two full scans that was taken down, as the searches saw it. per: { id: [(t,
    kind, listings)] }; bought(i, a, b): your own buys of i between two searches. Returns ({ id: share }, the share
    across all items or None, { id: (sold, taken down) }). Only what a full scan can't tell from a sale (cheap_only):
    the dearer ones gone are out of its count already. One place, so the backtest checks the share the Forge uses."""
    per_sd, sold_all, down_all = {}, 0, 0
    for i, rows in per.items():
        s, d = search_split(rows, (lambda a, b, i=i: bought(i, a, b)) if bought else None, cheap_only=True)
        per_sd[i] = (s, d)
        sold_all, down_all = sold_all + s, down_all + d
    share_all = down_all / (sold_all + down_all) if sold_all + down_all >= GLOBAL_MIN else None
    share_item = {}
    for i, (s, d) in per_sd.items():
        sh = item_share(s, d, share_all)
        if sh is not None:
            share_item[i] = sh
    return share_item, share_all, per_sd


def search_units(kind, before, after, cheap_only=False, dt=None):
    """Two searches of one item, dt seconds apart: (units sold, units taken down), by price (see _read: units gone
    under a price that may not be the same listings are in neither). cheap_only: taken down
    counts only those relisted lower from among the cheapest gone, the one kind a full scan can't tell from a sale
    (listing_gap's cheapest rule takes the dearer ones out itself).

    Gone at or under the cheapest price still there: sold; gone dearer than one still there: taken down. Two
    exceptions, both from sellers who list short and relist (the owner, 8 Dec 2026: "based was listing things for 2
    hours so they wouldn't be stuck on the AH when it dropped in price, which is basically a de-list re-list", "i'm
    sure others do similar stuff"):
      * one running out (EXPIRY) is neither: a 2-hour listing left to lapse was counted sold when it was the cheapest.
      * units posted since, cheaper, by a seller who had one of the gone cheap ones: that seller relisting lower, so
        that many count as taken down, not sold. Matched by name, as a row's units are by price: someone else
        undercutting while the cheap ones sell is still sales (6 Dec 2026, item 4337: 21 posted under 7.50s by
        another seller while 45 at 7.50s went). A name the game hadn't loaded matches nothing: counted as before."""
    cheap, taken, _, (a, na, b, nb) = _read(kind, before, after, dt)
    sold, down = 0, 0 if cheap_only else sum(taken.values())
    if cheap:
        gone = sum(g for _, g in cheap)
        # posted since, under the dearest of them, by one of their sellers: those relisted lower
        dearest = max(p for p, _ in cheap)
        sellers = set().union(*(na[p] for p, _ in cheap))
        fresh = sum(n - a.get(pb, 0) for pb, n in b.items()
                    if pb < dearest and n > a.get(pb, 0) and nb[pb] & sellers)
        relisted = min(gone, fresh)
        sold, down = sold + gone - relisted, down + relisted
    return sold, down


def scan_listings(text, very_long=4):
    """A full scan of ours, listing by listing ('key,count,buyout,minBid,timeLeft,owner'):
    { id: { (count, buyout): [band, ...] } }. Band 0 is Short; the game's numbers run to very_long."""
    out = defaultdict(lambda: defaultdict(list))
    shift = (very_long or 4) - 3
    for line in (text or '').split('\n')[1:]:
        p = line.split(',')
        if len(p) < 5:
            continue
        try:
            i, n, buy, tl = int(p[0]), int(p[1]), int(float(p[2])), int(p[4])
        except ValueError:
            continue
        out[i][(n, buy)].append(max(0, min(3, tl - shift)))
    return out


def _match(before, after):
    """(bands of the listings in `before` that no listing in `after` can be, bands of those in `after` that none in
    `before` can be): a listing's time left only falls, so one in `after` can be the same as one in `before` only if
    its band is no longer. As many matched as can be, each later listing to the longest-lived earlier one, so those
    left over before are the shortest-lived."""
    a, b = sorted(before, reverse=True), sorted(after, reverse=True)
    left, new, i, j = [], [], 0, 0
    while i < len(a):
        if j < len(b) and a[i] >= b[j]:
            i, j = i + 1, j + 1
        elif j < len(b):
            new.append(b[j])     # longer than any left before it: posted since
            j += 1
        else:
            left.append(a[i])
            i += 1
    return left, new + b[j:]


def _unmatched(before, after):
    """The bands of the listings in `before` that no listing in `after` can be (_match)."""
    return _match(before, after)[0]


def _bought_down(gone, new, gap, whole=True):
    """Units sold of one item at one price each. gone: [(count, band)] of listings no longer there whole; new: [(count,
    band)] of listings there after that weren't before. A commodity auction partly bought stays listed at its price each
    with fewer units and no more time left, so a new one smaller than one gone, and no longer-lived, is what's left of
    it: only the difference was sold, and none of it ran out. Gold Power Core, 8 Dec 2026: a 508 became a 507 and a
    59 a 57, and all 567 were counted sold for 3. A gone listing not matched counts whole, as before, unless it could
    have run out. Each new listing is what's left of one gone listing at most, matched largest first to the one that
    counts the fewest units: never more counted than could be. whole=False: only what was bought of the listings
    partly bought; a gone listing not matched counts nothing (listing_gap: one dearer than a listing still there)."""
    count_whole = whole
    whole = [n if BAND_LEAST[band] >= gap else 0 for n, band in gone]
    used = [False] * len(gone)
    units = 0
    for m, mb in sorted(new, reverse=True):
        best = None
        for k, (n, band) in enumerate(gone):
            if not used[k] and n > m and band >= mb and (best is None or n - m - whole[k] < best[0]):
                best = (n - m - whole[k], k)
        if best is not None:
            k = best[1]
            used[k] = True
            units += gone[k][0] - m
    return units + (sum(w for w, u in zip(whole, used) if not u) if count_whole else 0)


def _remnant(gone, new):
    """Whether a listing in `new` is what's left of one in `gone` partly bought, at one price each ([(count, band)]
    both): the test _bought_down matches them by. Such a price is still listed, though no listing at it is whole."""
    return any(n > m and band >= mb for m, mb in new for n, band in gone)


def listing_gap(a, b, gap, banded=False, cheapest=True):
    """Two of our full scans `gap` seconds apart (scan_listings): per item, units gone that couldn't have run out
    (sold or taken down); with `cheapest`, of an item listed more than one at a time, only those that could have been
    sold: the game sells it cheapest first, so units gone dearer than a listing there in both scans were taken down.
    The Forge's gaps job (backtest.gaps_text) found 17% of what left between 8 Dec 2026's scans was that: Small Egg's
    659 at 6s 24c went while 18 at 6s 00c stayed, and were reposted at 6s 00c and 5s 90c. Of a group of the same count and price, the ones gone are taken to be the shortest-lived:
    never more counted than could be. banded: a listing in the later scan with more time left than one in the
    earlier is a new one, not that one still there (_match); without it, one sold and one of the same count and
    price posted since cancel out. A smaller listing at the same price each is what's left of one partly bought
    (_bought_down): each, since a scan's buyout is the whole auction's (508 at 25s 70c: 1,305,560). Its price is
    still listed, so a listing gone whole dearer than it was taken down too."""
    out = {}
    for i, groups in a.items():
        later = b.get(i, {})
        gone, new, stayed = defaultdict(list), defaultdict(list), []
        for key in set(groups) | set(later):
            bands, after = groups.get(key, ()), later.get(key, ())
            if banded:
                g, f = _match(bands, after)
            else:
                n = len(bands) - len(after)
                g = sorted(bands)[:n] if n > 0 else []
                f = sorted(after)[:-n] if n < 0 else []
            each = Fraction(key[1], key[0]) if key[0] else key[1]   # a scan's buyout is the whole auction's
            if len(bands) > len(g):
                stayed.append(each)
            gone[each] += [(key[0], band) for band in g]
            new[each] += [(key[0], band) for band in f]
        # one at a time (gear): a buyer picks which, so nothing's ruled out by price
        many = cheapest and any(n > 1 for n, _ in groups)
        floor = min(stayed) if many and stayed else None
        # A price whose listing was partly bought is there in both scans too: it's the cheapest's usual state, and
        # a listing gone whole above it was taken down like any above one that stayed (508 at 10c became 507, and
        # the 100 at 12c that left were counted sold). What was bought of another partly bought above it still
        # counts: Gold Power Core, 8 Dec 2026, a 508 at 25s 70c became a 507 while a 59 at 25s 60c became a 57,
        # three sold.
        part = [p for p, g in gone.items() if g and new.get(p) and _remnant(g, new[p])] if many else []
        low = min(part) if part else None
        units = sum(_bought_down(g, new[p], gap, low is None or p <= low)
                    for p, g in gone.items() if g and (floor is None or p <= floor))
        if units:
            out[i] = units
    return out


def _hour(t):
    return (t % DAY) // 3600


def _spread(a, b, w):
    """Seconds from a to b, each weighed by its hour's weight w[h]."""
    total, t = 0.0, a
    while t < b:
        nxt = min(b, (t // 3600 + 1) * 3600)
        total += (nxt - t) * w[_hour(t)]
        t = nxt
    return total


def _hourly(a, b, s, h0, out):
    """s sales between a and b, spread evenly over the seconds between: each UTC hour's share added to out[k], k
    counted in hours from the hour starting at h0. Hours outside out are left out."""
    t = a
    while t < b:
        nxt = min(b, (t // 3600 + 1) * 3600)
        k = (t - h0) // 3600
        if 0 <= k < len(out):
            out[k] += s * (nxt - t) / (b - a)
        t = nxt


def coverage(pairs, h0, hours=HOURS):
    """How each of `hours` hours from h0 was watched, by the pairs of scans that count: 2 when a pair SHORT_GAP or less
    apart covers any of it (sales read as they went), 1 when only a longer gap does (sales mostly unseen), 0 when no
    pair does (nobody scanning). The item page draws a number, "?" and nothing for them, where it drew 0 for all
    three (8 Dec 2026: "these times that show literally 0 sales are probably just wrong")."""
    out = [0] * hours
    for a, b in pairs:
        mark = 2 if b - a <= SHORT_GAP else 1
        t = a
        while t < b:
            k = (t - h0) // 3600
            if 0 <= k < hours and out[k] < mark:
                out[k] = mark
            t = (t // 3600 + 1) * 3600
    return out


def _seconds(a, b, h0, out, sign=1):
    """The seconds from a to b added to (sign -1: taken from) each hour's out[k], k in hours from h0."""
    t = a
    while t < b:
        nxt = min(b, (t // 3600 + 1) * 3600)
        k = (t - h0) // 3600
        if 0 <= k < len(out):
            out[k] += sign * (nxt - t)
        t = nxt


def watched(pairs, h0, hours=HOURS):
    """The seconds of each of `hours` hours from h0 that pairs of scans SHORT_GAP or less apart cover: how much of
    the hour its sales were read as they went. The item page works a whole day out from them (8 Dec 2026: Mageweave
    Cloth's Monday read 2k beside Sunday's 19k, when Monday was 46 minutes of scans close together and Sunday 6.6
    hours. The owner: "how does this have 2k sales monday? that would be a giant fluctuation")."""
    out = [0] * hours
    for a, b in pairs:
        if b - a <= SHORT_GAP:
            _seconds(a, b, h0, out)
    return out


def _p_scans(db, mk, since):
    """Our full scans listing by listing, newest last: [(t, text, very_long)]."""
    import pack
    out = []
    for t, enc, data in db.execute("SELECT t, enc, data FROM scans WHERE kind = 'p' AND market = ? AND t >= ? "
                                   "ORDER BY t", (mk, since)):
        out.append((t, enc, data))
    return out


GAP_RULES = 5   # the version of listing_gap's rules: a pair worked out under another is worked out again. 2: partial buys; 3: by price each; 4: cheapest first (8 Dec 2026); 5: a partly bought listing is still there


def _listing_gaps(store, mk, pairs, p_times, banded=False):
    """{ (a, b): { id: units } } for pairs of our own full scans. Kept in the archive once worked out: reading two
    scans of 260,000 listings takes a second or two, and a pair of scans never changes. A pair whose scans can't be
    read is left out. banded: listing_gap's banded rule, kept apart (gaps_banded)."""
    import pack
    db = store.db
    g = 'gaps_banded' if banded else 'gaps'
    db.execute('CREATE TABLE IF NOT EXISTS %s (market TEXT, a INTEGER, b INTEGER, id INTEGER, units INTEGER, '
               'PRIMARY KEY (market, a, b, id))' % g)
    db.execute('CREATE TABLE IF NOT EXISTS %s_done (market TEXT, a INTEGER, b INTEGER, v INTEGER, '
               'PRIMARY KEY (market, a, b))' % g)
    done = {(a, b) for a, b, v in db.execute('SELECT a, b, v FROM %s_done WHERE market = ?' % g, (mk,))
            if v == GAP_RULES}
    parsed = {}

    def read(t):
        if t not in parsed:
            if len(parsed) >= 2:       # pairs come in time order: the later scan of one is the earlier of the next
                parsed.pop(min(parsed))
            text = pack.unpack(*p_times[t])
            parsed[t] = scan_listings(text) if text else None
        return parsed[t]

    with db:
        for a, b in sorted(pairs):
            if (a, b) in done:
                continue
            la, lb = read(a), read(b)
            if la is None or lb is None:
                continue
            db.execute('DELETE FROM %s WHERE market = ? AND a = ? AND b = ?' % g, (mk, a, b))
            db.executemany('INSERT INTO %s VALUES (?,?,?,?,?)' % g,
                           [(mk, a, b, i, u) for i, u in listing_gap(la, lb, b - a, banded).items()])
            db.execute('INSERT OR REPLACE INTO %s_done VALUES (?,?,?,?)' % g, (mk, a, b, GAP_RULES))
            done.add((a, b))
    out = {p: {} for p in pairs if p in done}
    if out:
        lo = min(a for a, _ in out)
        for a, b, i, u in db.execute('SELECT a, b, id, units FROM %s WHERE market = ? AND a >= ?' % g, (mk, lo)):
            if (a, b) in out:
                out[(a, b)][i] = u
    return out


def own_buys(db, mk):
    """Your own auction house buys in a market, from the saved files (store.py): { id: [(t, n)] }."""
    out = defaultdict(list)
    try:
        for i, t, n in db.execute('SELECT id, t, n FROM buys WHERE market = ?', (mk,)):
            out[i].append((t, n))
    except Exception:      # an archive made before buys were kept
        pass
    return out


def market_items(store, mk, now=None, info=None):
    db = store.db
    buys = own_buys(db, mk)

    def bought(i, a, b):
        """Units of i you bought after a, up to b: they left the house as sales do, but aren't the market's."""
        return sum(n for t, n in buys.get(i, ()) if a < t <= b)

    if now is None:
        now = max([r[0] or 0 for r in db.execute(
            'SELECT MAX(t) FROM sweeps WHERE market = ? UNION SELECT MAX(t) FROM scans WHERE market = ?', (mk, mk))]
            + [0])
    since = now - WINDOW
    days = defaultdict(set)
    out = {}
    lows_at = defaultdict(list)     # id -> [(t, lowest listed)]: what a sale then went at (`paid`)

    # --- sweeps: prices only (each item's newest lowest, and its lowests for a typical price)
    for t, i, low, listed in db.execute('SELECT t, id, low, listed FROM sweep_rows WHERE market = ? AND t >= ? '
                                        'ORDER BY t', (mk, since)):
        days[i].add(t // DAY)
        if low and listed:
            e = out.setdefault(i, {'lows': []})
            e['low'], e['low_t'] = low, t
            e['lows'].append(low)
            lows_at[i].append((t, low))

    # --- full scans, ours and guildmates': each item's total at each (one a scan doesn't have is 0 at it)
    scans = db.execute("SELECT by, t FROM scans WHERE kind = 's' AND market = ? AND t >= ? ORDER BY t",
                       (mk, since)).fetchall()
    looks = sorted({t for _, t in scans})
    total = defaultdict(dict)           # id -> { t: listed }
    for by, t in scans:
        for i, low, listed in db.execute('SELECT id, low, listed FROM scan_items WHERE by = ? AND t = ?', (by, t)):
            total[i][t] = listed or 0
            days[i].add(t // DAY)
            if low and listed:
                lows_at[i].append((t, low))
    # our own full scans, listing by listing
    p_times = {}
    for t, enc, data in _p_scans(db, mk, since):
        p_times[t] = (enc, data)
    # the pairs: scans next to each other in time, whoever made them; except that two of ours SHORT_GAP or less
    # apart are one pair, read listing by listing, and a guildmate's scan between them is passed over (with one
    # in between, ours were no pair and their sales were lost: the adversarial review, 7 Dec 2026)
    pairs, k = [], 0
    while k < len(looks) - 1:
        a = looks[k]
        if a in p_times:
            j = next((j for j in range(k + 1, len(looks)) if looks[j] in p_times or looks[j] - a > SHORT_GAP), None)
            if j is not None and j > k + 1 and looks[j] in p_times and looks[j] - a <= SHORT_GAP:
                pairs.append((a, looks[j]))
                k = j
                continue
        if looks[k + 1] - a <= LONG_MAX:
            pairs.append((a, looks[k + 1]))
        k += 1

    # --- the share of gone that was taken down, from the searches
    per = defaultdict(list)
    for t, i, kind, text in db.execute('SELECT t, id, kind, listings FROM searches WHERE market = ? AND t >= ?',
                                       (mk, since)):
        per[i].append((t, kind, text))
        ls = [x[0] for x in parse_listings(text) if not _own(x[2])]
        if ls:
            lows_at[i].append((t, min(ls)))
    share_item, share_all, _ = search_shares(per, bought)
    looked, alone = {}, set()
    for i, rows in per.items():
        ls = search_looks(rows, lambda a, b, i=i: bought(i, a, b))
        if ls:
            looked[i] = ls
            # Sold one at a time (as its newest search has it) and searched for SEARCHED_ONE: its searches alone
            # are its sales a day, and the scans' hours of it are left out. A scan has no seller names, so the
            # sellers undercutting each other read as sales (Lionheart Helm, 112 a day on 8 Dec 2026), and those
            # hours stayed in the figure for the 14 days however much searching followed. As RATE_CLOSE does for
            # long gaps: once there's enough of the look that can be trusted, the other isn't mixed in.
            if max(rows)[1] != 'c' and sum(t1 - t0 for t0, t1, _ in ls) >= SEARCHED_ONE:
                alone.add(i)

    def down_share(i):
        # none learned yet: none taken off. The cheapest rule (listing_gap) already took out the dearer ones gone,
        # most of what was taken down; until 8 Dec 2026 a market without 50 searched units counted no sales at all
        return share_item.get(i, share_all) or 0.0

    # --- our own scans, listing by listing: units gone that couldn't have run out, per pair
    own = _listing_gaps(store, mk, [(a, b) for a, b in pairs if a in p_times and b in p_times], p_times)

    # --- the share of a drop in an item's total that was sales: learned between our own scans
    ratio_num, ratio_den = defaultdict(float), defaultdict(float)
    if own:
        for (a, b), units in own.items():
            for i, at in total.items():
                drop = at.get(a, 0) - at.get(b, 0)
                if drop <= 0:       # most items in most pairs: no need to sum its buys
                    continue
                mine = bought(i, a, b)
                drop -= mine
                if drop > 0:
                    ratio_num[i] += max(0, units.get(i, 0) - mine) * (1 - down_share(i))
                    ratio_den[i] += drop
    rn, rd = sum(ratio_num.values()), sum(ratio_den.values())
    ratio_all = min(1.0, rn / rd) if rd >= GLOBAL_MIN else None

    def ratio(i):
        if ratio_den.get(i, 0) >= SHARE_MIN:
            return min(1.0, ratio_num[i] / ratio_den[i])
        return ratio_all

    # the pairs that can be counted: ours with a takedown share to take off, others with a ratio learned
    usable = [(a, b) for a, b in pairs if (a, b) in own or ratio_all is not None]

    # --- each item, pair by pair
    hour_sold = defaultdict(float)
    h0 = (looks[-1] // 3600 - (HOURS - 1)) * 3600 if looks else 0   # the first of the last 168 hours
    for i in set(total) | {i for u in own.values() for i in u} | set(looked):
        at = total.get(i, {})
        srch = looked.get(i, ())    # this item's searches close together: [(t0, t1, units sold)]
        measured = estimated = close_est = 0.0
        hourly = [0.0] * HOURS
        for a, b in usable:
            if (a, b) in own:
                s = max(0, own[(a, b)].get(i, 0) - bought(i, a, b)) * (1 - down_share(i))
            else:
                drop = at.get(a, 0) - at.get(b, 0) - bought(i, a, b)
                s = drop * ratio(i) if drop > 0 else 0
            if not s:
                continue
            if b - a <= SHORT_GAP:
                hour_sold[_hour(a)] += s    # how busy the hour is, from the scans alone: every item the same way
            if i in alone:
                continue                    # its searches alone (above)
            # the seconds of the pair this item's searches looked through are theirs to count (below): the pair
            # keeps the rest of its seconds' worth
            s *= 1 - sum(y - x for x, y in _overlaps(srch, a, b)) / (b - a)
            if not s:
                continue
            if (a, b) in own and b - a <= SHORT_GAP:
                measured += s
            else:
                estimated += s
                if b - a <= SHORT_GAP:
                    close_est += s      # a guildmate's scans close together: totals only
            if b > h0 and b - a <= SHORT_GAP:
                _hourly(a, b, s, h0, hourly)    # the hours' counts: only what was read as it went (`watched`)
        for t0, t1, n in srch:
            if n and t1 > h0:
                _hourly(t0, t1, n, h0, hourly)
        e = out.setdefault(i, {'lows': []})
        e['measured'], e['estimated'], e['close_est'] = measured, estimated, close_est
        e['searched'] = sum(n for _, _, n in srch)
        e['hourly'] = (h0, hourly)
        # the highest price that really sold lately: each hour's sales at the lowest seen in that hour
        hour_low = {}
        for t, p in lows_at.get(i, ()):
            k = (t - h0) // 3600
            hour_low[k] = min(hour_low.get(k, p), p)
        e['paid'] = paid([(hourly[k], hour_low.get(k)) for k in range(HOURS - PAID_HOURS, HOURS)])
    close_secs = watched(usable, h0)
    if info is not None:
        info['cover'] = (h0, coverage(usable, h0))
        info['watched'] = (h0, close_secs)

    # --- how busy each hour of the day is, from the pairs close together
    hour_cov = defaultdict(float)
    for a, b in usable:
        if b - a > SHORT_GAP:
            continue
        t = a
        while t < b:
            nxt = min(b, (t // 3600 + 1) * 3600)
            hour_cov[_hour(t)] += nxt - t
            t = nxt
    w = defaultdict(lambda: 1.0)
    if sum(hour_sold.values()) >= WEIGH_MIN:
        rates = {h: hour_sold[h] / hour_cov[h] for h in hour_cov if hour_cov[h] >= 3600}
        if rates:
            mean = sum(rates.values()) / len(rates)
            if mean > 0:
                for h, r in rates.items():
                    w[h] = max(0.2, r / mean)
    if info is not None:
        info['busy'] = [round(w[h], 2) for h in range(24)]    # each UTC hour of the day, 1 the usual

    # Sales a day: from the scans close together alone, once there are RATE_CLOSE of them. A long gap counts as
    # watched but sees few of its sales (a listing of ours counts only if its time left proves it couldn't have run
    # out; a guildmate's only as a drop in the total, which a restock hides), so it pulled every item's rate down:
    # 48 of the 55 hours behind Mechanical Repair Kit's 45 a day were long gaps (8 Dec 2026). `hrs` is the hours the
    # figure is from.
    c_close = sum(b - a for a, b in usable if b - a <= SHORT_GAP)
    c_all = sum(b - a for a, b in usable)
    close_only = c_close >= RATE_CLOSE
    counted = [(a, b) for a, b in usable if not close_only or b - a <= SHORT_GAP]
    weighed = sum(_spread(a, b, w) for a, b in counted)
    for i, e in out.items():
        e['days'] = days[i]
        if 'measured' not in e:
            continue
        # the item's own seconds: the scans', with those its searches looked through taken out and the searches'
        # put in (so a search outside any pair of scans that counts adds its seconds and its sales)
        srch = looked.get(i, ())
        w_i, c_i = weighed, c_close if close_only else c_all
        if srch:
            c_s = sum(t1 - t0 for t0, t1, _ in srch)
            if i in alone:
                w_i, c_i = 0.0, 0
            else:
                for a, b in counted:
                    for x, y in _overlaps(srch, a, b):
                        w_i, c_i = w_i - _spread(x, y, w), c_i - (y - x)
            w_i, c_i = w_i + sum(_spread(t0, t1, w) for t0, t1, _ in srch), c_i + c_s
            if round(c_s / 3600, 1) > 0:
                e['hrs_srch'] = round(c_s / 3600, 1)     # the hours of `hrs` its searches looked through
        if w_i > 0:
            est = e['close_est'] if close_only else e['estimated']
            sold = e['measured'] + est + e['searched']
            e['sold'] = round(sold * DAY / w_i, 1)
            e['hrs'] = round(c_i / 3600, 1)
            e['hrs_close'] = round(c_close / 3600, 1)
            e['est'] = round(est / sold, 2) if sold else 0
            if e['sold'] >= HOURS_MIN:
                e['h'] = e['hourly']
                if srch:
                    # the seconds of each hour this item was read as it went: the scans close together, and its
                    # searches (once each where the two overlap; its searches alone for one that reads by them)
                    secs = [0] * HOURS if i in alone else list(close_secs)
                    for t0, t1, _ in srch:
                        _seconds(t0, t1, h0, secs)
                    if i not in alone:
                        for a, b in usable:
                            if b - a <= SHORT_GAP:
                                for x, y in _overlaps(srch, a, b):
                                    _seconds(x, y, h0, secs, -1)
                    if secs != close_secs:
                        e['hw'] = (h0, secs)
    for i in days:
        out.setdefault(i, {'lows': []}).setdefault('days', days[i])
    return out


def paid(sales):
    """[(units sold, the lowest price listed then)] -> the highest price at or over which PAID_SHARE of the units sold,
    or None with under PAID_MIN units sold. The game sells the cheapest first, so what sold in an hour went at that hour's lowest or
    near it. A relist is held to this (Marketwright's resell): the owner, 9 Dec 2026, of SAF-T Dynamite suggested at
    1s 99c after days at 1s 56c to 1s 65c, "the suggested relisting price does not appear like i would sell", and of
    holding it to the usual price instead, "this is too dependent on the typical price". One stray buy at a high
    price isn't a price: 10 of 1,500 at 2s say nothing, 400 at 1s 65c or more do."""
    sales = [(n, p) for n, p in sales if n > 0 and p]
    total = sum(n for n, _ in sales)
    if total < PAID_MIN - 1e-9:     # a fifth of one estimated unit at 9s set it (OPEN-QUESTIONS 11 Dec 2026, #15)
        return None
    got = 0
    for n, p in sorted(sales, key=lambda x: -x[1]):
        got += n
        if got >= total * PAID_SHARE - 1e-9:
            return int(p)
    return None


def usual(day_typicals, today=None):
    """{day: [typical, ...]} -> (usual, days): each day's middle typical, oldest first, averaged a step a day. When the
    last 2 days are both under the average of the days before them, or both over, it's the middle of those 2: the
    average moves a seventh of the way a day, and Heavy Kodo Stew at 65s, 50s, 33s and 25s a day, 20s listed, was
    "usual 54s 51c" (8 Dec 2026). The owner: "there is no way a typical price on this can be 54s ... even if it was
    obviously it is not now". One day off isn't a move: the average stands. Days more than USUAL_KEEP before `today`
    left out (None, 0 when that's all of them)."""
    days = sorted(d for d in day_typicals if today is None or d > today - USUAL_KEEP)[-USUAL_KEEP:]
    if not days:
        return None, 0
    vs = [statistics.median(day_typicals[d]) for d in days]
    a = None
    for v in vs[:-2]:
        a = v if a is None else a + (v - a) * USUAL_ALPHA
    x, y = vs[-2:] if len(vs) >= 2 else (None, None)
    if a is not None and ((x < a and y < a) or (x > a and y > a)):
        a = (x + y) / 2
    else:
        for v in vs[-2:]:
            a = v if a is None else a + (v - a) * USUAL_ALPHA
    return int(round(a)), min(len(days), USUAL_DAYS_MAX)


def items(store, market=None, now=None, info=None):
    db = store.db
    where, args = ('WHERE market = ?', (market,)) if market else ('', ())
    markets = sorted({r[0] for r in db.execute(
        'SELECT market FROM sweeps ' + where + ' UNION SELECT market FROM scans ' + where +
        ' UNION SELECT market FROM searches ' + where, args * 3) if r[0]})
    out = {}
    days = defaultdict(set)
    for mk in markets:
        for i, e in market_items(store, mk, now, info).items():
            o = out.setdefault(i, {})
            o.update({k: v for k, v in e.items() if k not in ('days',)})
            days[i] |= e['days']

    # searches: takedowns, re-ups, sellers, and the lowest when it's newest. The three counts are of the last WINDOW,
    # as the sales are (counted back from now, or with no now from the newest scan or sweep, as market_items does):
    # over every search ever kept they only grew, and took longer to work out each day
    since = (now or max([r[0] or 0 for r in db.execute(
        'SELECT MAX(t) FROM sweeps ' + where + ' UNION SELECT MAX(t) FROM scans ' + where, args * 2)] + [0])) - WINDOW
    per = defaultdict(list)
    for t, i, kind, text in db.execute('SELECT t, id, kind, listings FROM searches ' + where, args):
        per[i].append((t, kind, text))
        days[i].add(t // DAY)
    for i, rows in per.items():
        sold, takedowns, reups, sellers = search_stats([r for r in rows if r[0] >= since])
        e = out.setdefault(i, {})
        e['takedowns'], e['reups'], e['sellers'] = takedowns, reups, sellers
        t_last = max(r[0] for r in rows)
        ls = [l for l in parse_listings(max(rows)[2]) if not _own(l[2])]
        if ls and t_last >= e.get('low_t', 0):
            e['low'], e['low_t'] = min(l[0] for l in ls), t_last

    # scans: the typical price, and the lowest when it's newest
    q = 'SELECT si.by, si.t, si.id, si.low, si.typical FROM scan_items si'
    if market:
        q += " JOIN scans s ON s.kind = 's' AND s.by = si.by AND s.t = si.t WHERE s.market = ?"
    typ_days = defaultdict(lambda: defaultdict(list))
    for by, t, i, low, typical in db.execute(q, args):
        e = out.setdefault(i, {})
        days[i].add(t // DAY)
        if typical and typical > 0:
            typ_days[i][t // DAY].append(typical)
        if typical and t >= e.get('typ_t', 0):
            e['typ'], e['typ_t'] = typical, t
        if low and t >= e.get('low_t', 0):
            e['low'], e['low_t'] = low, t

    # the usual price's 60 days count back from now, or with no now from the newest day any item has: without one,
    # a price from months ago went on counting (the adversarial review, 7 Dec 2026)
    newest = max((max(d) for d in typ_days.values() if d), default=None)
    today = now // DAY if now else newest
    final = {}
    for i, e in out.items():
        r = {}
        for k in ('sold', 'hrs', 'hrs_close', 'hrs_srch', 'est', 'takedowns', 'reups', 'sellers', 'low', 'h', 'hw',
                  'paid'):
            if e.get(k) is not None:
                r[k] = e[k]
        if e.get('typ'):
            r['typ'] = e['typ']
        elif e.get('lows'):
            r['typ'] = int(statistics.median(e['lows']))
        r['days'] = len(days[i])
        if typ_days.get(i):
            u, ud = usual(typ_days[i], today)
            if u:
                r['usual'], r['udays'] = u, ud
        # only what the game can't work out itself: sales, takedowns, re-ups or sellers (a scan's prices it has)
        if any(k in r for k in ('sold', 'takedowns', 'reups', 'sellers')):
            final[i] = r
    return final
