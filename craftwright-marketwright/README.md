# Craftwright and Marketwright

Two WoW Forever addons (Interface 16001, Lua 5.1). These are the exact files installed on 2026-12-05 at 5:14 PM ET.

- **Craftwright 0.7.12**: crafting, leveling and money planner. Only the owner (AJ) uses it. Needs Hammerprice, Hammerprice_Crafting and Marketwright. Loads `Bindings.xml, Core.lua, Profit.lua, UI.lua, GearSets.lua`. Saved variables: `CraftwrightDB`.
- **Marketwright 0.7.5**: auction house scans, prices, sales counting, guild sharing. A few guildmates also run it, some on older builds. Loads `Marketwright.lua, Restore.lua, Kit.lua, AH.lua, Inventory.lua, Sync.lua, Recipes.lua, Crafters.lua, History.lua, Charts.lua, Settings.lua`. Saved variables: `MarketwrightDB`.

Install folder: `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\`. The owner reloads with `/reload`. Adding a new file to a TOC has also worked with `/reload` on this client.

## Layout
- `Craftwright/`, `Marketwright/`: the addons.
- `tests/`: a fake WoW API (`stubs.lua`) and 50 test files. `tests/SUITE.txt` lists the suite.
- `run_tests.py`: runs the suite in Lua 5.1 and the newest Lua lupa has. Needs `pip install lupa`. All 50 pass in both, in New York time and in UTC. Run it before and after every change.
- `docs/redesign-handoff.md` and `../guild-addons/DESIGN-PRINCIPLES.md`: the owner's redesign brief and rulebook. The redesign in them is done (see below).

## Where things are
- **Shared look** (`Marketwright/Kit.lua`): the color table `Kit.T`, 10 themes plus Custom, and the widgets both addons build from. Colors set through `Kit.Paint` and `Kit.Ink` are remembered and repainted when the theme changes. Keep all UI colors going through them.
- **Craftwright**:
  - `Core.lua`: planning, the route, the AH buy flow, vendor flips, the master switch (`CW.SetOn`) and `/cw`.
  - `Profit.lua`: the "Crafts that make money" figures, including recipes to learn.
  - `UI.lua`: every window: main window, settings (`CraftwrightSettings`), planner, money list, the AH list, log, arrow and minimap button.
- **Marketwright**:
  - `Marketwright.lua`: scans and sales counting (`Sold`, long-gap rules), prices (`MW.Item`, `MW.NoteBrowse`, `MW.OnLook`), the scan bar, the master switch (`MW.SetOn`) and `/mw`.
  - `Settings.lua`: the `/mw` window and the minimap button.
  - `Sync.lua`: guild sharing. **Do not change its message format, version check, pacing or queue.** Guildmates run older copies.
  - `Restore.lua`: a one-time data fix on the owner's copy. It has run. Leave it, and leave it second in the TOC, unless the owner says otherwise.

## Done on 2026-12-05 after the handoff was written
- The "At the auction house" list stays open the whole time you're at the AH, with or without the main window. Its status line shows what's being checked between full scans and the countdown to the next one.
- Between full scans, single-item searches keep two things current: likely vendor flips, and the money list's on-screen rows. They run one every few seconds and take turns.
- The redesign: shared kit and themes, Craftwright settings in their own 600 x 420 two-column window, the Marketwright settings window, ON/OFF switches, and minimap buttons. Bare `/mw` opens the window, and `/mw status` prints the old status block. A before/after check of every click, tooltip, command, binding, saved setting and on-screen string found nothing removed.

## The owner's standing rules
- Text must fit inside its button or box, and nothing may run off screen. Tests check for "..." cuts and overflow. Keep doing that.
- Short, plain replies with no em dashes. Don't open with "you're right".
- Finish the whole job, test, deploy and verify. Don't hand work back.
- Never tell him to restart the game. `/reload` works.
- Verify numbers: compute them or look them up.
