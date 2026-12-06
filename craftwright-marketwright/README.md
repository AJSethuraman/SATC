# Craftwright and Marketwright

Two WoW Forever addons (Interface 16001, Lua 5.1). These are the exact files installed on 2026-12-05 at 5:14 PM ET.

- **Craftwright 0.8.15**: crafting, leveling and money planner. Only the owner (AJ) uses it. Needs Hammerprice, Hammerprice_Crafting and Marketwright. Loads `Bindings.xml, Core.lua, Time.lua, Movement.lua, Profit.lua, UI.lua, GearSets.lua`. Saved variables: `CraftwrightDB`.
- **Marketwright 0.7.15**: auction house scans, prices, sales counting, guild sharing. A few guildmates also run it, some on older builds. Loads `Marketwright.lua, Restore.lua, Kit.lua, AH.lua, Inventory.lua, Sync.lua, Recipes.lua, Crafters.lua, History.lua, Repair.lua, Charts.lua, Settings.lua`. Saved variables: `MarketwrightDB`.

Install folder: `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\`. The owner reloads with `/reload`. Adding a new file to a TOC has also worked with `/reload` on this client.

## Layout
- `Craftwright/`, `Marketwright/`: the addons.
- `tests/`: a fake WoW API (`stubs.lua`) and 68 test files. `tests/SUITE.txt` lists the suite.
- `run_tests.py`: runs the suite in Lua 5.1 and the newest Lua lupa has. Needs `pip install lupa`. All 52 pass in both, in New York time and in UTC. Run it before and after every change.
- `docs/redesign-handoff.md` and `../guild-addons/DESIGN-PRINCIPLES.md`: the owner's redesign brief and rulebook. The redesign in them is done (see below).

## Where things are
- **Shared look** (`Marketwright/Kit.lua`): the color table `Kit.T`, 10 themes plus Custom, and the widgets both addons build from. Colors set through `Kit.Paint` and `Kit.Ink` are remembered and repainted when the theme changes. Keep all UI colors going through them.
- **Craftwright**:
  - `Core.lua`: planning, the route, the AH buy flow, vendor flips, the master switch (`CW.SetOn`) and `/cw`.
  - `Time.lua`: how long things take you (`CW.Time`): a recipe's cast time from the game, replaced by your own timing
    after 3 runs (running median of the last 15, `CraftwrightDB.times`); auction house purchases and listings, and
    trips by kind, timed the same way. Nothing is guessed: what isn't timed yet is left out and the tooltip says so.
    Also a route's total (`Tm.Plan`) and the optional "My time is worth N gold an hour" (`DB.timeRate`, off by default).
  - `Movement.lua`: how a money list item's market moves (`CW.Move`): listed and lowest at each look, kept 3 days in
    `CraftwrightDB.supply`; draining, piling up, price direction, and listed on average for the TURN column.
  - `Profit.lua`: the "Crafts that make money" figures, including recipes to learn, each row's time, gold an hour,
    time to craft, wait to sell (in the tooltip) and turn (`P.Timing`), and the cost of each craft you make, for Marketwright's sales profit.
  - `UI.lua`: every window: main window, settings (`CraftwrightSettings`), planner, money list, the AH list, log, arrow and minimap button.
- **Marketwright**:
  - `Marketwright.lua`: scans and sales counting (`Sold`, long-gap rules), prices (`MW.Item`, `MW.NoteBrowse`, `MW.OnLook`), how far a sales figure can be trusted (`MW.SalesEvidence`), the scan bar, the master switch (`MW.SetOn`) and `/mw`. Neutral auction houses (Booty Bay, Gadgetzan, Everlook: `MW.NEUTRAL`, by zone name, town name or map) are a market of their own, `<realm>-Neutral`, from opening one until you leave its zone: `MW.MarketKey()` is the market in use, `MW.HomeKey()` your faction's, which characters, lots, sales and the guild bank always use. Each visit is kept (`MarketwrightDB.neutralVisits`, 60 days), and Hammerprice's notes or an older guildmate's scan from one stay out of your faction's market (`MW.NeutralVisit`). The log is kept across sessions (`MarketwrightDB.log`, last 2000 lines).
  - `AH.lua`: one item's search, buying, posting, and sweeps of the whole auction house's list (`AH.Sweep`), a page at a time, paused while you browse yourself. Gear is searched by the exact item key the list last showed cheapest (`MW.S.keys`, from `MW.NoteBrowse`, not saved): gear with a random suffix ("of the Monkey") shares one item ID but each suffix is its own key, and a search by the plain ID found none of them, so gear flips were dropped as gone (fixed in 0.7.15).
  - `Charts.lua`: an item's page (price now, supply, yours, to sell, to buy, the sales caveat), then its graphs (the week or the last 3 days, each labeled with a key, a price scale and each day's lowest) or its days as a table; and Your sales.
  - `Settings.lua`: the `/mw` window and the minimap button.
  - `Inventory.lua`: bank, mailbox, guild bank, your sales from the auction house's mail, and what you paid
    (`Inventory.Lots`: purchases from the mail, and crafts Craftwright reports), matched to sales oldest first for
    the profit in Your sales (`Charts.lua`, `C.MyWeek`).
  - `Sync.lua`: guild sharing. **Do not change its message format, version check, pacing or queue.** Guildmates run older copies.
  - `Restore.lua`: a one-time data fix on the owner's copy. It has run. Leave it, and leave it second in the TOC, unless the owner says otherwise.
  - `Repair.lua`: one-time repairs on every copy (`MW.REPAIRS`, run once each, `MarketwrightDB.repaired`). The first takes the Dec 5 Booty Bay scan (7:47 PM) out of the Horde's market: scan, sales, prices, searches, deposits. Checked against the owner's saved data from before it: every price history entry and the day's sales match. Safe to delete once every copy has run it.

## Done on 2026-12-05 after the handoff was written
- Quick buy (Craftwright 0.8.8): a button at the bottom of the "At the auction house" list does the next flip (`CW.FlipNext`, `CW.FlipQuick`): the most profit ready first, else the next on the list, which a click checks. It's checked every frame it's shown and lit the moment the house can take the next one (`AH.Ready`, nothing pending); dim, and a click does nothing, while it can't. Craftwright 0.8.9: a key for it (`CRAFTWRIGHT_QUICKBUY`, `Craftwright_QuickBuy`), and the flip sound (`CW.FlipPing`) plays on the Master channel, also each time the button lights with a buy, at most once a second. Craftwright 0.8.10: sweeps and background searches wait while the auction house's Sell tab is open (`CW.Selling`, `CW.BgWait`) and for 10 s after the game's "You're doing that too fast", so posts go through; and `CW.StackSize` counts anything worn as one to a bag slot when the game hasn't loaded its stack size yet (`GetItemInfoInstant`'s equip slot), so gear at a few copper under a vendor's price no longer adds up into a flip. Craftwright 0.8.11: two typed-in minimums in the settings (`CW.ParseMoney`): stacks by the whole buy (`flipMin`, 1s) and gear by each one (`flipMinGear`, 10s); either can be off (`CW.FlipFloor(single)` is nil, `CW.FlipsOn()`); saves with flips off keep gear off. Craftwright 0.8.12: how many go to a bag slot is kept once seen (`DB.stackSizes`), and an item the game hasn't loaded waits for it (counted with the unknown vendor prices) instead of being counted as a stack, which had summed recipes, librams and keys at a few copper each into flips; a checked row with nothing left worth a click reads "too high", not "gone". Craftwright 0.8.13: the big button takes a click anywhere on it; with no crafting step it moved up under the step's icon and cost hover spots, which took its clicks (they hide with no step, and the button sits above them). Craftwright 0.8.14: the flip watch skips a stackable your last full scan says can't make the stack minimum (`CW.FlipReach`): its biggest listing at 15% under today's lowest, or what was under a vendor's price then, whichever is more; read with the flips (`S.reach`), so a newer scan that says it could puts it back, and an item the scan didn't have stays watched. On the 5 Dec 21:00 scan it dropped 62 of 274. Craftwright 0.8.15: a route's money is worked out once (`CW.PlanMoney`, each step's `st.bd`, the plan's `plan.money`) and every place shows it: the planner's rows and four figures, the main window's rows, step line and total, and a step's tooltip, which now gives one Earns or Costs line at the bottom. Whole crafts; what you hold is used by the first step that needs it; buying the rest at today's prices; AH sales at your share (`ahTrust`). The planner still picks recipes with its own per-point math (`CW.Build`). The tooltip used to show the planner's figures (fractions of a craft, what you hold at its vendor price) above a shopping list with a "Net" that read as a loss.
- The "At the auction house" list stays open the whole time you're at the AH, with or without the main window. Its status line shows what's being checked between full scans and the countdown to the next one.
- Between full scans, single-item searches keep two things current: likely vendor flips, and the money list's on-screen rows. They run one every few seconds and take turns.
- Vendor flips, fast (Craftwright 0.8.4): a sweep of the whole auction house's list every 10 seconds at the AH; anything under a vendor's price is searched at once, then sits on top of the list marked green, ready, with a sound. Craftwright's next-step key buys the best ready one. Gear: each press bids on the next one without waiting for the last to be confirmed. The watch list has no 40 cap and includes gear. Craftwright's log is kept across sessions (`CraftwrightDB.log`, last 3000 lines).
- The redesign: shared kit and themes, Craftwright settings in their own 600 x 420 two-column window, the Marketwright settings window, ON/OFF switches, and minimap buttons. Bare `/mw` opens the window, and `/mw status` prints the old status block. A before/after check of every click, tooltip, command, binding, saved setting and on-screen string found nothing removed.

## The owner's standing rules
- Text must fit inside its button or box, and nothing may run off screen. Tests check for "..." cuts and overflow. Keep doing that.
- Short, plain replies with no em dashes. Don't open with "you're right".
- Finish the whole job, test, deploy and verify. Don't hand work back.
- Never tell him to restart the game. `/reload` works.
- Verify numbers: compute them or look them up.
