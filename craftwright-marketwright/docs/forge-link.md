# The Forge link: what Marketwright records, and how it reaches the Forge and comes back

The owner, 5 Dec 2026: *"if i can get all my friends to send their data over to each other including me and i am
also scanning i would certainly like to save as much info as we can about these without being ridiculous for
storage size"*, and *"Limit theirs to enough to hold like 10 scans and then it can start dumping old ones at that
point. As it shares with me it purges from theirs"*.

Marketwright in game keeps only the latest of everything. The Forge (the owner's always-on PC, `satc-forge` on
their Tailscale network) keeps all of it and works out what needs weeks of data. Three parts:

1. **In game** (`Marketwright/Record.lua`): the collector's copy writes what it sees into `MarketwrightDB.outbox`.
   Guildmates' copies hold their own last 10 scans (`MarketwrightDB.held`) and send them to the collector over
   guild sync; each one sent is dropped from theirs when the collector says it has it.
2. **The gaming PC** (`forge/gamepc.py`): when the game saves `Marketwright.lua` (every /reload and logout), a copy
   goes to the Forge with Taildrop (`tailscale file cp`). A brain file the Forge sends back is put in place as its
   own small add-on, `Interface\AddOns\MarketwrightBrain`, outside this repository.
3. **The Forge** (`forge/forge.py`): archives each saved file, reads the outbox into a database, works out
   sales, takedowns and re-ups, and sends back `MarketwrightBrain` with what it has (so the game can drop it).

The saved file in `WTF\...\SavedVariables` is only ever read, never written, by anything here.

## Who collects

The copy that has `MarketwrightBrain` loaded is a collector (the Forge's own file says so: `MarketwrightBrain.collector
= true`). Only a collector records sweeps and searches. Anyone can be one; today it's the owner.

## `MarketwrightDB.outbox` (the collector's)

```lua
MarketwrightDB.outbox = {
  v = 1,
  id = 1796400000,     -- when this outbox was made: the Forge's acknowledgement names it
  seq = 41,            -- the last batch number given out; never goes back
  bytes = 123456,      -- the size of every batch's data, kept as batches come and go
  b = {                -- oldest first
    { n = 40, k = "w", t = 1796500000, by = "Name-Realm", enc = "deflate+base64", data = "..." },
    ...
  },
}
```

`enc` and `data` are Marketwright's own packing (`I.Pack`): `deflate+base64` is `C_EncodingUtil.CompressString`
then `EncodeBase64`; `csv` is the text as it is. Every batch's text is lines; the first line is a header of
tab-separated fields.

| `k` | What | Header (tab-separated) | Each line after |
|---|---|---|---|
| `s` | A scan's prices: yours, or a guildmate's that came in | market key, scan time, auctions, items, whose scan | `id,lowest,listed,typical` (Marketwright's snapshot lines) |
| `p` | One of your full scans, listing by listing | in the batch's own `h` field, since the text is stored as the scan kept it (not packed again): market key, scan time, very-long band (3 or 4). The text's first line is the columns' names | `key,count,buyout,minBid,timeLeft,owner` (the scan's own rows, as kept in `m.prev`) |
| `w` | A sweep of the auction house's list: what changed since the sweep before | market key, sweep end time, `full`, `changes` or `part`, pages, version (`2`; the Forge leaves out a sweep without it) | `id,lowest,listed`; listed `0` is gone since the last sweep (only in `full` and `changes`, which reached the end of the list). `full`: every item seen (the first sweep after loading). `part`: a sweep that stopped part way; only the items it reached, nothing gone. No lines: nothing changed, and that time was still watched |
| `q` | Single searches whose listings changed since that item's last search | market key, first time, last time | `time,id,c` or `i` (commodity or item), then `;`-separated listings `price:qty:owners:left`. `owners` is `/`-joined names (`player` is you); `left` is seconds for a commodity, the game's time-left band 0-3 for an item |
| `v` | What a vendor pays, read from the game at one of your scans (`Flips.lua` `F.ScanVendor`) | market key, scan time | `id,copper`. Only what's already known or listed under what the game says a vendor pays, and only what the game has loaded. What changed since last sent, and all of them once a day |

The outbox is capped at `OUTBOX_MAX` bytes (12 MB); past that the oldest batches go. The collector's copy drops
every batch numbered at or below `MarketwrightBrain.acked` when it loads, if `MarketwrightBrain.outbox` is its `id`:
the Forge has them. (A wiped saved file starts a new outbox, which an old acknowledgement doesn't touch.)

## `MarketwrightDB.held` (everyone else's)

```lua
MarketwrightDB.held = { { t = 1796500000, enc = "deflate+base64", data = "..." }, ... }   -- oldest first, at most 10
```

Each is the same text as a guild sync scan (`S`): header then `id,lowest,listed,typical` lines.

## Guild sync, five new kinds

Old copies ignore kinds they don't know.

- `K` (collector, small): "I collect". Sent a moment after logging in and every 10 minutes while online. Text: market key.
- `X` (guildmate, a held scan): the same text as `S`. Sent oldest first after a `K`, one at a time.
- `x` (collector, small): "got it". Text: `name-realm\tscan time`. The named guildmate drops that held scan.

A guildmate's live scan (`S`) that reaches the collector is recorded in the outbox too, and acknowledged with `x`.

- `f` (guildmate, small): "my Forge figures are from". Sent on hearing `K`. Text: `market key\tbrain time` (0 for none).
- `F` (collector, ahead of the prices and sales counts waiting and behind what's small and wanted now, `Sync.SendSoon`; `/mw log` says "the Forge's figures sent to the guild" when they're queued and "are out to the guild, all of them" once the last message is sent): the Forge's figures, when its brain is newer than the asker's. Text:
  `market key\tbrain time`, then `id,sold,hrs[,est[,usual,udays]]` for each item watched `MW.FORGE_HRS` (2) hours or more
  (`est` written as 0 when there's a usual price and no `est`, so a copy from before it reads the line as before).
  Every guildmate who hears it keeps it if newer: `MarketwrightDB.forge[market key] = { at, items, from }`.
  `MW.ForgeItems` reads it when there is no brain of your own, and sets it aside once 3 days old.

## `MarketwrightBrain` (the Forge's answer)

`Interface\AddOns\MarketwrightBrain\MarketwrightBrain.toc` and `Brain.lua`:

```lua
MarketwrightBrain = {
  v = 1, at = 1796500000, collector = true,
  outbox = 1796400000,  -- the outbox it's about (its id)
  acked = 40,           -- every batch of it up to this one is on the Forge
  scans = 312, days = 9, -- what it's from
  markets = {           -- by market key (Horde, Alliance and a neutral house are each their own), then by item
    ["Forever-Horde"] = {
      [2589] = { sold = 412.5, days = 9, hrs = 31.5, hrs_close = 20, est = 0.3, takedowns = 3, reups = 11,
                 sellers = 14, low = 52, typ = 61, usual = 58, udays = 9, h = "1795899600:0,2.5,3,...,12",
                 listed = 340, d = "20792:58:410,20793:60:380,20794:61:340" },
    },
  },
  covers = { ["Forever-Horde"] = "1795899600:000112222100..." },  -- each market's hours, how they were watched
  watched = { ["Forever-Horde"] = "1795899600:0,0,0,900,3600,..." },  -- ... and the seconds of each read as they went
  busy = { ["Forever-Horde"] = "1.4,1.47,1,...,0.71" },              -- how busy each UTC hour of the day is, 1 the usual
}
```

`sold` is sales a day, weighed by the hour of day. For the seconds between two searches of the item 7 minutes or less apart, or 30 for an item sold one at a time, which Marketwright's watch list searches every 20 minutes (`analyze.SEARCH_CLOSE`, `analyze.SEARCH_CLOSE_ONE`, `analyze.search_looks`) it is what those searches saw sold, and the full scans' count keeps only the rest of its pair's seconds' worth: two scans 15 minutes apart never see what was posted and bought between them, and on 8 Dec 2026 the scans' figure was a third of the searches' for the middle item (Thick Spider's Silk, searched closely for 7.2 hours: 8,700 a day by the scans, 19,600 by the searches). A search outside any pair of scans that counts adds its seconds and its sales. An item sold one at a time with `analyze.SEARCHED_ONE` (6) hours of such searches behind it reads from them alone: its full scans' sales and hours are left out, because a scan has no seller names and a seller relisting a few gold lower reads there as a sale (how busy each hour is still counts them, so no other item's figure moves). `hrs_srch` is the hours of `hrs` the searches looked through (left out under 0.05), and the tooltip says it from half an hour ("14 hours, 7.2 of them by search"). Everywhere else it is from full scans: between two of the collector's own scans, the listings gone before their time could run out (a commodity partly bought counts only the units bought), and of an item listed more than one at a time only those gone at or under the cheapest listing there in both scans: the game sells it cheapest first, so one gone dearer was taken down (`analyze.listing_gap`, since 8 Dec 2026, when the Forge's `gaps` job found 17% of what left was that). Less the item's share of what's left that searches saw relisted lower by a seller of the cheapest gone, the one takedown a full scan can't see (none taken off until one is learned); between other full scans, the drop at the share learned from the collector's. Since 8 Dec 2026, once `analyze.RATE_CLOSE` (6) hours of scans 20 minutes or less apart are behind it, `sold` is from those hours alone: a long gap counts as watched but sees few of its sales, and 48 of the 55 hours behind Mechanical Repair Kit's 45 a day were long gaps. The takedown share compares only searches 20 minutes or less apart (`analyze.search_split`), and an item's own share is drawn toward all items' by 10 units' worth (`analyze.item_share`), so a handful of units can't swing it: one pair of searches across a night had made the kit's nine in ten taken down. Between two searches, one running out is neither sold nor taken down, and units posted cheaper since by a seller of the gone cheapest ones are that seller relisting, taken down rather than sold (`analyze.search_units`). A dearer one gone counts as taken down only under a cheaper price that is the same listings in both searches: a price's time left is its newest listing's and runs down by the seconds between, so one that hasn't run down had a listing join it, what was there may have been bought, and what left above it is neither sold nor taken down (`analyze._read`, since 8 Dec 2026: 13 Silk Cloth "still there" at 2s 00c had been posted five seconds before, and 800 that left above them were read as taken down). A commodity's price you are listed at is left out of both searches: its units are everyone's, and 6,000 Mithril Gyro-Shot were counted sold when the owner listed beside them. Sweeps give prices only: their count of an item wobbles by itself. `hrs` the hours `sold` is from (all the hours watched, or the close ones alone as above, with the item's searched seconds in place of the scans' over the same seconds), `hrs_close` how many of them were pairs of scans under 20 minutes apart; `est` the share of `sold` that came from long gaps or guildmates' totals. A full scan can't see a sale replaced by a new listing of the same size and price, so `sold` is a floor; `forge/backtest.py` checks it against the searches and your own sales. Marketwright reads it at login (`MW.Brain`). A new add-on folder is picked up on /reload (warcraft.wiki.gg,
TOC_format: "Newly created/added files (and even complete addons) are detected when doing a /reload").

`h` is the sales counted in each UTC hour of the last 7 days, for the item page's charts: `"T0:n1,n2,...,n168"`, `T0` the first hour's start in epoch seconds (a whole hour), then 168 counts oldest first, the last the hour holding the newest full scan. Each count is to 1 decimal with a trailing `.0` dropped (`3`, `2.5`, `0`). They are the sales `sold` comes from that were read as they went, unweighed: each pair of scans 20 minutes or less apart, its sales spread evenly over the seconds between them, and what the item's searches saw (a longer gap's are left out: `watched`, below). Only for items that sell 1 or more a day (`analyze.HOURS_MIN`), to keep the brain small. Marketwright reads it with `MW.ForgeHours(id)` (`t0`, and an array of the 168 counts; nil when there is none or it doesn't read right). The guild's copy (`F`, above) doesn't carry it: a guildmate's `MW.ForgeHours` is nil. `MW.ForgeHours` also gives `hrs`, so the page leaves the hours before the watching blank rather than 0.

`covers` is each market's last 168 hours, the same hours as `h`, as they were watched: `"T0:dd..."`, a digit an hour, oldest first, `2` when a pair of scans 20 minutes or less apart covers part of it, `1` when only a longer gap does, `0` when none does (`analyze.coverage`, `brain.cover_text`). It's the market's, not an item's: every item was watched the same hours. `MW.ForgeCover()` reads it; the item page counts only the `2` hours' sales, marks a day or block with only `1` hours "?", and leaves one with only `0` hours blank, where it drew 0 for all three. An older game ignores it; without it the page reads `h` as before.

`watched` is the seconds of each of those hours that pairs of scans 20 minutes or less apart cover (`analyze.watched`), `"T0:s1,...,s168"`, 0 to 3600 each. An item the Forge's searches watched at other times than the scans did has its own in `hw`, the same shape: the scans' close seconds and its searches', counted once where they overlap, or its searches' alone for one that reads by them (`analyze.SEARCHED_ONE`). `busy` is how busy each UTC hour of the day is, 24 from midnight, 1 the usual (the weights `sold` is weighed by; 1 for an hour of the day not yet watched for an hour in all, so a night nobody has scanned counts as a usual hour). Since 9 Dec 2026 `h` holds only what was read as it went: sales between scans 20 minutes or less apart and what the item's searches saw. A longer gap's sales stay in `sold` and are left out of the hours, where they had no watched seconds beside them. With the three the item page draws a whole day, or a whole 3 hours, worked out from the part that was watched (`C.ForgeSeries`): what sold in the watched seconds, over the share of the span's usual sales those seconds hold. The hours watched go under each day ("7 of 24h"). A span watched for under a quarter of itself (`C.WATCH_SHARE`) or under 15 minutes (`C.WATCH_MIN`) says "?". The day still filling runs as far as the Forge's hours go. Before this the bars were what sold while watching: Mageweave Cloth's Monday read 2k beside Sunday's 19k (8 Dec 2026), when Monday was 46 minutes of close scans and Sunday 6.6 hours. `MW.ForgeWatched(id)` and `MW.ForgeBusy()` read them; without them the page counts the `2` hours as before. The resell list's "Hours with sales" counts an hour as watched when it has any of those seconds.

`listed` is how many were listed in the newest full scan that had the item, and `d` its days: `"day:typical:listed,..."`, oldest first, the last 8 (`brain.DAYS_TEXT`), `day` a UTC day number (epoch seconds / 86400), `typical` and `listed` the middle of that day's full scans, either left empty when there were none (`forge/export.py` `supply`, the same figures the `market` job sends). Sweeps are left out: their count wobbles. The market window (`Index.lua`) reads them with `MW.ForgeDays(id)` (an array of `{ day, typical, listed }`, and `listed`) for its supply and since-yesterday figures and its signals. The guild's copy (`F`) doesn't carry them yet, so a guildmate's market window says it hasn't the day-by-day figures.

`s` is the item's price at every full scan of today and yesterday (`forge/export.py` `scans`, the newest 96 at most): `"t0:p,m:p,m:,..."`, oldest first, `t0` the first scan's time in seconds, `m` each later one's minutes after it, and `p` its typical price, left empty when it's the same as the scan before. The market window (`MW.ForgeScans`, `X.Path`) shows from it today's range, how many scans, how long the last price has held, and when the last scan is one scan's reading (alone at its price and over 25% off the scan before); the item page draws each of them on its last 3 days. An older game ignores the field; an older Forge doesn't send it, and the window says so.

`sn` is how many were listed at each of `s`'s scans (`forge/export.py` `scan_listed`): `"n1,n2,,n4"`, one for each scan in `s`, in the same order, left empty when it's the same as the scan before or the scan didn't say. Sent only when some scan said. `MW.ForgeScans` gives it as each scan's third figure, and the item page draws it under the price as the supply every few hours (the owner, 8 Dec 2026: "show graphs like we would every few hours where we can with the supply side too"). An older game ignores it.

`vp` is what a vendor pays for it as the latest scan read it, `vps` the first scan that read that price and `vpo` the price before, when one was seen (`forge/store.py` keeps every price with the first and last scan that read it, in `vendor`). Vendor flips buy nothing on a price higher than `vp` (`F.Doubt`): on 7 Dec 2026 Forever cut Bottled Screams from 2g 50s to 50s and a copy kept buying on the old figure.

`paid` is the highest price the item really sold at in the last 24 of those hours (`analyze.paid`, since 9 Dec 2026): each hour's sales in `h` taken to have gone at the lowest listed in that hour (sweeps, scans and searches; the game sells the cheapest first), and the highest price at or over which 1 in 10 of them went. Of 1,500 sold, 10 at 2s and 90 at 1s 75c say nothing, 400 at 1s 65c or more do: 1s 65c. Marketwright's resell shows it beside the relist price (`MW.ForgePaid`), in yellow when the relist is over it, and since 10 Dec 2026 relists no more than 10% over it. To guildmates it goes as lines of its own after the items', `p<id>,<paid>`, which a copy from before it doesn't read.

`usual` is the item's usual price, worked out as Marketwright works out its own (`History.lua`): each day's middle typical price from every copy's full scans, a 14-day exponential average a step a day, from the last 60 days, except that when the last 2 days are both under what it was before them, or both over, it's their middle (since 8 Dec 2026: Heavy Kodo Stew at 65s, 50s, 33s and 25s a day read 54s 51c); `udays` how many days it's from (`analyze.usual`). Every copy gets the same figure, the collector's from its brain and a guildmate's in `F`. `MW.History.Get` gives it in place of the copy's own once it's from as many days as the copy's own, or two weeks (`H.FORGE_ENOUGH`).

## Taildrop

`tailscale file cp <file> <device>:` sends between the owner's own devices; on Windows a received file lands in the
receiver's Downloads folder (tailscale.com/kb/1106/taildrop, Tailscale 1.34 and later). Tried from the gaming PC
to `satc-forge` on 5 Dec 2026: sent.
