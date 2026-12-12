# The guild add-ons and the money they make: a brief for the next agent

Written 5 Dec 2026, from the code on branch `addons-release` and the owner's own saved data.

**What you're being asked to do:** come up with new ways for these add-ons to make the owner (and the guild) gold
in WoW Forever. This brief says what the game is, what's already built, how the money side works today, what it has
actually earned, and what we learned changing it. Read it, then propose ideas. Section 9 says what a useful
proposal looks like here.

---

## 1. WoW Forever, as far as we know it

Keep two kinds of fact apart. **Observed** means our code or the owner's saved data shows it. **Reported** means
community posts said it (Nov 2026) and we haven't tested it.

| Fact | Status |
|---|---|
| A third version of World of Warcraft, beside the current game and Classic. Launched 4 Nov 2026. | Reported |
| The world and items are the original (vanilla-era) game: Linen Cloth, Raptor Hide, Mithril Spurs, Booty Bay. Professions level 1 to 300 the vanilla way, trainers and recipes included. | Observed |
| The client is the modern one (a Midnight 12.x client, add-on interface 16001). Add-ons get the modern API: `C_AuctionHouse`, `C_Container`, `C_Item`. Lua 5.1. | Observed |
| The modern auction house: **commodities** (stackables, bought by quantity at a unit price across many listings) and **item auctions** (gear, bought one listing at a time). Searching, buying and posting are rate-limited, and the game says "You're doing that too fast". | Observed |
| A full scan (`C_AuctionHouse.ReplicateItems`) returns every auction, about **300,000** on the owner's faction. The game allows one about every 15 minutes per account. | Observed |
| Faction auction houses, plus neutral ones in Booty Bay, Gadgetzan and Everlook that are a separate market. | Observed |
| Buying needs a real click or key press (a hardware event). An add-on can't buy on its own. Some buys need a second click to confirm the price. | Observed |
| Add-ons can't read the combat log, and some values are "secret" (Midnight's restrictions). | Observed (DezzStreak) |
| Every chat line an add-on sends needs a hardware event, one line per press. A lone `|` in a chat line makes the game drop it silently. | Observed (Service Inviter) |
| Characters have no realm. A character is a name and a surname. | Reported |
| Add-ons can't reach the network. Data leaves the game only through saved variables (written on logout or `/reload`) or guild add-on messages. | Observed |
| The auction house keeps 5% of a sale (our profit math assumes this), and a listing's deposit is lost when it expires. | Assumed in code, not confirmed for Forever |
| Level cap, the "Legacy" system, how gold rewards differ from vanilla. | Unknown. Don't assume. |

**Why this matters for ideas:** prices are vanilla-scale (most trade goods sell for copper to a few silver, a gold is
real money early on), the auction house is huge and deep, and the tools that work are the ones that turn a full
picture of the market into one click for the owner.

---

## 2. The add-ons

All live in this repository, branch `addons-release`. Each AddOns folder in the game is a link to its folder here,
so an edit is in the game after `/reload`. The guild's Discord bot hands them out to guildies from the pushed branch.

| Add-on | What it does | Money role |
|---|---|---|
| **Marketwright** (`/mw`) | Auction house data: full scans, browse prices, sweeps, sales estimates, price history, guild sharing of scans, an item page with graphs, "Your sales" with profit. Several guildies run it. | The market's memory. Everything else prices from it. |
| **Craftwright** (`/craft`) | The owner's planner: the cheapest route to level a profession, "Crafts that make money", the auction house buy flow, and vendor flips. Only the owner runs it. Needs Marketwright and two third-party add-ons, Hammerprice and Hammerprice_Crafting (recipe data; not in this repository). | Turns the data into what to make, buy and sell. |
| **Service Inviter** (`/si`) | Sells summons and portals: posts ads in city channels, matches the cheapest rival's price per city, invites whispering buyers. | A service business, not goods. |
| **All At Once** (`/allatonce`) | Hold Alt and right-click an item: every stack of it is sold to a vendor, banked, or moved to or from the guild bank. | Cuts clicks when selling flips and moving stock. |
| **DezzStreak** (`/dezz`) | PvP kill streak announcer. | None. |

Paths for reading: `craftwright-marketwright/README.md` (where everything is), `service-inviter/HANDOVER.md`,
`all-at-once/README.md`, `guild-addons/CLAUDE.md` (how changes and releases work).

---

## 3. Where the data comes from

Marketwright collects prices four ways. Each has a cost in auction house calls, which are the scarce resource.

1. **Full scan**: every auction at once, about every 15 minutes, started on its own when you open the auction
   house. Kept compressed in `MarketwrightDB` as CSV rows `id,count,buyout,minBid,timeLeft,owner`. Sales are
   estimated by comparing scans: a listing that vanished before it expired was probably bought. Over gaps of 2 to
   11 hours that guess gets weaker, and the item page says when a sales figure rests on thin evidence.
2. **Browse**: whatever the auction house's own list shows when you type a name or open a category records each
   item's lowest price and count.
3. **Sweep** (`AH.Sweep`): Marketwright pages through the auction house's whole browse list by itself, about 14
   pages in 8 seconds, every 10 seconds while you stand there. Cheap and wide: lowest price and count per item.
4. **Search**: one item's full list of listings. Exact but one call per item.

Guildies running Marketwright share scans over the guild channel, so the owner's market data is fresher than one
account could make it. Sharing's message format can't change: older copies still speak it.

Craftwright adds its own measurements: how long each craft, purchase, listing and trip takes **you** (running
median of the last 15, after 3), and how each item's supply moves over 3 days (draining, piling up, price
direction).

---

## 4. The money features today

### 4.1 Crafts that make money (Craftwright)

A table of every craft you, your characters or guildmates can make, with: cost from current prices (green when
you hold the materials), profit, margin, how many sell a day, how many are up, spend for a day's sales, profit a
day, and with your timings, gold an hour. A "To learn" list shows recipes your characters could learn and what
they'd make. Prices assume a sale at 95% of the lowest listing, and never below what a vendor pays. Deposits lost
to expiry are counted from how fast it sells.

### 4.2 The leveling route (Craftwright)

The cheapest path from your skill to a target, by real current prices, buying or crafting the materials. It walks
you through the auction house buys and the crafts step by step. "Craft my own materials" and "recipes I can still
learn" are options.

### 4.3 Vendor flips (Craftwright, the most worked-on part)

The idea: anything listed for less than a vendor pays for it is free money. Buy it, sell it to a vendor.

How it runs:

1. **Find.** After each full scan, every item whose lowest listing is under its vendor price is a candidate. Each
   listing is checked: a stack counts by the whole buy, gear by each piece.
2. **Minimums the owner types in.** "Stack flips worth" (default 1s, the whole buy, since it's one click) and
   "Gear flips worth, each" (default 10s, since each piece is its own click). The owner's words: *"i dont mind
   buying 100 things to make 2 silver because it is one click"*. Either can be off.
3. **Watch.** Between scans, up to 300 likely items are searched one at a time (a search every few seconds, taking
   turns with the money list's own refresh). Stackables are watched when their lowest is under vendor or within
   15% of it, and (since 0.8.14) only if the last full scan says a buy could ever make the minimum. Gear is
   watched when it's already under by a click's worth.
4. **Sweep.** Every 10 seconds the whole browse list is swept. Anything under vendor by enough is searched at once.
5. **Ready.** A search that confirms a flip puts it on top of the "At the auction house" list, green, with a sound
   on the Master channel.
6. **Buy.** One Quick buy button (and a key) buys the best ready flip. It lights up the instant the auction house
   can take the next buy. Gear: each press bids on the next piece without waiting for the last to confirm.
7. **Sell.** At any vendor. All At Once sells every stack of an item with one Alt + right-click.
8. **Book.** Every flip's cost and sale is tracked (`CraftwrightDB.flipBook`) and shows in Marketwright's Your sales
   with its profit.

Background searches and sweeps pause while the Sell tab is open, and for 10 seconds after "You're doing that too
fast", so the owner's own listings go through.

---

## 5. What it has actually made

From the owner's saved data, 5 Dec 2026:

| | |
|---|---|
| Flips bought, all time | 2,870 items |
| Paid | 64g 92s 68c |
| Got from vendors | 65g 55s 48c |
| **Profit** | **62s 80c** |

And the full scan at 21:00 that day: 300,018 auctions, 291 items with something under vendor price, most of those
a few copper per item. One example: 131 pantaloons under vendor, worth 13s in total, which is 131 separate buys.

**Read that honestly.** Vendor flipping works and is safe, but at today's prices it is thin: about 2 copper an item
on average, before the time it takes. (A stack is one click for many items, so a click earns more than that, but
the flip book doesn't count clicks.) Most of the effort since has gone into making each click worth more
(minimums, gear priced per piece) and wasting fewer auction house calls (watch list cuts, pauses). The bigger
money is probably elsewhere, and that is what you're being asked to find.

---

## 6. What we changed on 5 Dec 2026, and why

Each change came from the owner playing and reporting. In order:

| Problem the owner hit | Change | Economic reason |
|---|---|---|
| Flips were found only after a full scan, 15 minutes apart. | Sweeps every 10 s, a hit searched at once, ready on top with a sound, one key to buy. | Speed: underpriced listings get bought by others within minutes. |
| "it's sort of inefficient to have to move to click back on the CW window" | Quick buy button and key, lit the moment a buy is possible; sound each time. | Clicks per minute is the throughput limit. |
| Gear never showed up as a flip. | Gear with a random suffix ("of the Monkey") shares one item ID but has its own key. Search by the key the list showed. | A whole class of flips was being dropped as "gone". |
| "You're doing that too fast" when listing. | Background searches pause while selling and for 10 s after the error. | The owner's own sales matter more than a copper flip. |
| 131 pantaloons summed into one "flip". | Gear counts per piece. Separate typed minimums for stacks and gear. | Value per click, not value per list. |
| Recipes, librams and keys a few copper under vendor became flips. | Stack size is learned and kept; an item the game hasn't loaded waits instead of being guessed. | Unknown is not "stackable". |
| Every buy said "gone". | Rows that were checked and are now too high say "too high". | The owner could see the listings were still there. |
| The watch list searched items that could never pay. | 0.8.14: an item stays watched only if the last full scan's biggest listing at 15% under today's lowest, or what was under vendor then, makes the minimum. A newer scan can put it back. Dropped 62 of 274. | Auction house calls are the scarce resource. |
| Selling and banking dozens of stacks one by one. | All At Once joined the guild add-ons. | Clicks again. |

Also earlier that day: Your sales counts flips with profit, bought stacks keep what you paid so resale shows a real
profit, Booty Bay's neutral market is kept apart from the faction one, and an item's page says what to decide in
short lines.

### Lessons that should shape any new idea

1. **Auction house calls are the budget.** Every search, sweep page, buy and post comes out of one rate limit.
   An idea that needs more calls has to pay for them.
2. **A click is the unit of cost.** The owner will click a lot if each click pays. Measure ideas in profit per
   click and per minute.
3. **The full scan is the cheap, complete picture.** Use it to decide where to spend calls, not as live truth.
4. **Unknown is its own answer.** Don't guess a stack size, a vendor price or a sale. Wait for the game or say so.
5. **Check against the owner's real data** before claiming a number. The saved variables are there to read.

---

## 7. Rules for anything you propose

- **Nothing buys, posts or sends chat on its own.** The game needs a click for each, and the owner wants it that
  way. Propose one-click flows, not automation. Anything that would break Blizzard's add-on rules is out.
- **Don't remove features or settings.** Add, or make better.
- **In-game text: short lines, one fact each, and it must fit its box.**
- **The owner reloads with `/reload`.** Never propose something that needs a game restart.
- **Marketwright runs on guildies' machines too**, some on older versions. Changes to sharing must stay compatible.
- **The owner's saved data is read-only** for agents. Copy it somewhere else to read it.
- Gauntlet and Dread are other add-ons in the repository and are not part of this work.

---

## 8. Data you can mine

All in the owner's `WTF\Account\<account>\SavedVariables\` (read a copy, never the original):

| File | What's in it |
|---|---|
| `Marketwright.lua` | The last full scan (every auction, compressed), price history per item, estimated sales per day, guildies' shared scans, your sales and purchases, the guild bank, what each guildie can craft. |
| `Craftwright.lua` | Vendor prices and stack sizes seen, the flip book, 3 days of supply movement per watched item, your timings for crafts and trips, recipes known per character, settings. |
| `Hammerprice.lua` | The third-party add-on's own prices. |

A useful first step for any idea: compute it from the last scan and the owner's sales before writing code. That's
how the 0.8.14 watch list cut was sized (62 of 274).

---

## 9. What a useful proposal looks like

For each idea, give:

1. **The idea in one line**, and which add-on it belongs in.
2. **Where the gold comes from**: who is paying, and why they'd keep paying.
3. **A number from real data**: what the owner's last scan or sales say it's worth, a day or an hour. If you
   can't compute it, say what you'd need to.
4. **Its cost**: clicks per gold, auction house calls, time standing at the auction house, gold tied up.
5. **The risk**: what happens if the price moves, the market is thin, or others copy it.
6. **How we'd know it worked**: what it would add to Your sales or the flip book.

Ideas already on the table, so you don't repeat them:

- **Teammates' Service Inviter copies sharing the rival ads they hear**, so the whole team holds one price.
  Offered, not built.
- **Fewer full scans, or scans timed so they don't block buying.** Raised with the owner, not decided.
- **Craftwright's money list** already ranks crafts by profit a day and gold an hour. An idea that improves it
  (better sales estimates, materials bought cheaper, timing the posting) is welcome; one that duplicates it isn't.

Directions nobody has looked at yet, offered only as starting points: buying under the market (not just under
vendor) and relisting; neutral auction house versus faction price gaps; what sells fast after a reset or on
weekends; materials guildies keep in the guild bank that sell for more than they're worth to the guild;
recipes worth learning only for their profit; and services beyond summons and portals.
