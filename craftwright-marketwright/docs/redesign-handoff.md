# Craftwright and Marketwright redesign: handoff (rev 2)

For the agent that built and maintains Craftwright and Marketwright. Owner: AJ. Written 2026-12-05, revised the same day at 4:45 PM ET after Craftwright 0.7.12 and Marketwright 0.7.5 landed. Section 3.1 lists what changed between the two revisions.

Read `WoW_Addon_Design_Principles.md` (in this bundle) first. It is the owner's rulebook from the DezzStreak redesign. This file applies it to these two addons and adds the one thing the owner stressed for this job: **nothing about usability may be lost.** Section 6 is the contract for that. It is the part to take most seriously.

## 1. The job

Restyle both addons into one flat, themed look, group the settings, add a settings window to Marketwright, and add three small things from the principles file. Every existing feature, setting, slash command, key binding, tooltip and click behavior stays and keeps working the way it does today.

Apply the changes directly to the live files. A mockup already exists (section 5). Do not leave anything for someone else to implement. Test it, deploy it, then report.

## 2. Standing rules from the owner

1. Read each file from disk before every edit. Both addons changed several times on 2026-12-05 (the last save before this revision was 21:43 UTC), so they are still being edited. If a file changed, rebase on the new copy. Never write back an older one.
2. Back up first: `Core.lua.pre-redesign.bak`, `UI.lua.pre-redesign.bak`, and the same for every file you change. Keep SavedVariables working (`CraftwrightDB`, `MarketwrightDB`). Defaults only fill missing values, so old saves carry over.
3. Do not remove features or settings. Do not add features beyond the three in section 4.
4. Finish the whole job. Do not stop at "I haven't confirmed X" or "want me to check Y". Do the check.
5. Text must fit inside its button or box, on every page, and nothing may run off screen or past a footer. The owner says this is the thing that goes wrong most.
6. Keep replies short and plain. No em dashes.
7. The owner reloads with `/reload`. Never tell him a full game restart is needed.

## 3. Starting state (baseline to rebase against)

Read on 2026-12-05 at 21:45 UTC (4:45 PM ET). Times are the files' modified times in UTC.

| File | Lines | Bytes | Saved | Top-level locals |
|---|---|---|---|---|
| Craftwright/Core.lua | 5446 | 236283 | 2026-12-05 21:43 UTC | 95 |
| Craftwright/UI.lua | 3496 | 148061 | 2026-12-05 21:43 UTC | 123 |
| Craftwright/Profit.lua | 525 | 22900 | 2026-12-05 21:43 UTC | 7 |
| Craftwright/GearSets.lua | 323 | 11948 | 2026-12-05 19:42 UTC | 28 |
| Marketwright/Marketwright.lua | 1609 | 69975 | 2026-12-05 21:43 UTC | 68 |
| Marketwright/Restore.lua | 5 | 25249 | 2026-12-05 21:02 UTC | 0 |
| Marketwright/Charts.lua | 781 | 30561 | 2026-12-05 18:58 UTC | 41 |
| Marketwright/AH.lua | 362 | 16174 | 2026-12-05 21:32 UTC | 28 |
| Marketwright/Sync.lua | 460 | 20092 | 2026-12-05 21:02 UTC | 54 |
| Marketwright/Inventory.lua | 332 | 13372 | 2026-12-05 18:58 UTC | 19 |
| Marketwright/Crafters.lua | 283 | 11329 | 2026-12-05 00:44 UTC | 22 |
| Marketwright/History.lua | 251 | 9529 | 2026-12-04 23:11 UTC | 17 |
| Marketwright/Recipes.lua | 22 | 30972 | 2026-12-04 23:11 UTC | 1 |

TOC versions: Craftwright 0.7.12 (interface 16001, 11507), Marketwright 0.7.5 (16001). Craftwright loads `Bindings.xml, Core, Profit, UI, GearSets` and declares `Dependencies: Hammerprice, Hammerprice_Crafting, Marketwright`. Marketwright loads `Marketwright, Restore, AH, Inventory, Sync, Recipes, Crafters, History, Charts` and has no dependencies.

The Lua limit is 200 locals per chunk. UI.lua is at 123 and Core.lua at 95, so put new code in `(function() ... end)()` or a table.

Today each addon keeps its own copy of the color table `T`, `Fit`, `SmallButton`, `Text`, `Fill` and `Border` (near the top of UI.lua and in the middle of Charts.lua). The colors are the same values in both.

### 3.1 What changed since the first revision of this handoff (0.7.0 to 0.7.12 and 0.7.5)

Marketwright was diffed line by line against the 0.7.0 copy in `AddOns/Claude outputs/Marketwright-0.7.0-no-autoscan.zip`. Craftwright had no saved copy, so its changes come from reading the current code against what the first revision recorded.

**Craftwright**
- **Vendor flips** (Core.lua "Vendor flips" and "What vendor flips have made" sections, about 600 lines). Auctions listed under what a vendor pays are found from Marketwright's scans, shown in the At the auction house list, bought with a click (one row, or all of them with the Vendor flips line), sold at any vendor, and tracked in `DB.flipBook` (this session and all time). Likely flips are watched between scans while the window is open at the AH (`CW.PumpFlipWatch` on the 1-second ticker), and sales of held flips are counted at a merchant (`CW.FlipWatchStart`, `FlipWatch`, `FlipWatchEnd` on merchant events and `PLAYER_MONEY`).
- New setting **Vendor flips worth**: Off, 1s, 10s, 1g (`DB.flipMin`, default 100 copper = 1s, false = off). Each button has a tooltip.
- New command **`/craft flips`** (also `/craft flip`): lists flips in chat anywhere, and brings back the AH list if you closed it.
- **Crafts that make money** gained a **To learn** button (`DB.moneyLearn`, its own list of recipes your characters could learn, with a tooltip), a **SPEND** column (`dayCost`, with tooltip "Spend for a day's sales"), and a **totals row** at the bottom ("A day of everything listed", with its own tooltip).
- Commodity buys can fall back to a click when the game blocks an addon call: `DB.startByClick` and `DB.confirmByClick` are set from the "Interface action failed" event, with the message "The game wants a click for the price. Click to buy." Keep this path. It is easy to break when restyling the action button or the AH list.
- Craftwright listens to `Marketwright.OnLook` so the money list refreshes when you browse or search at the AH.
- `DB.version` 7 clears `DB.intraday` and `DB.watch`. Leave that migration alone.
- GearSets.lua grew. `/craft sets` and `/craft sets check` are unchanged.

**Marketwright**
- **Browse prices**: the AH's own list (typing a name, opening a category) now records each item's lowest and count (`MW.NoteBrowse`, `m.browsed`), used by `MW.Item` until a newer scan. New public API `MW.OnLook(fn)` that Craftwright uses.
- **Sales over long gaps**: scans 2 hours or more apart now count a gone listing by how likely it was bought (`BoughtIfGone`, `StillUp`, `LONG_GAP`, `MAX_GAP` = 11 hours, also used in Sync.lua).
- **Restore.lua**: a one-time data fix on AJ's copy that puts back the sales 0.7.1 dropped. It says "Safe to delete once it's run." Do not delete it or move it in the TOC. That is the owner's call.
- **Auto scan default is now on** (`AUTO_SCAN_DEFAULT = true`), and while you stand at the AH it now asks for the next scan as soon as the wait runs out, not only when the AH opens. `DB.autoScanChosen` still keeps an owner's explicit choice. Some guildmates may run the "no-autoscan" 0.7.0 build, so expect mixed versions on the guild channel.
- No UI was added. Charts.lua and Inventory.lua are byte for byte the same.

**What this changes in the plan**
- The settings panel does not fit any more. It is 300 x 510 today, overlaid inside the 560-tall main window. With the grouped layout and every existing row it needs about 690 px in one column. The plan now uses a **separate two-column settings window, 600 x 420**, that opens beside the main window (section 5).
- The first revision missed three existing rows: **Skipped recipes N / Bring back**, **Window size S M L**, and **Show debug log**. They are in now.
- The AH list and the money window both changed, so both are now drawn in the mockup.
- Master OFF has more to stop (section 5, Master ON/OFF).

## 4. Decisions

The owner was asked these three and had not answered when this was written. The recommended option is what the plan assumes. If he has answered by the time you start, follow him.

1. **One shared UI kit, living in Marketwright** (recommended), versus a separate copy in each addon. Craftwright already depends on Marketwright, so it can use the kit. Marketwright must still load and look right alone, because guildmates run Marketwright without Craftwright.
2. **Add three things the addons do not have today** (recommended: all three), all taken from the principles file:
   - a theme system (10 themes plus Custom),
   - a master ON/OFF switch in each addon,
   - a minimap button for each addon.
3. **Default theme: Forge** (recommended). It matches today's colors exactly (orange accent on dark blue-gray), so an owner who changes nothing sees the same colors as now.

Nothing else is new. Everything else is existing features, regrouped and restyled.

## 5. What to build, window by window

The mockup is the visual target. Open it at https://claude.ai/artifact/PNQQALRJbUR5tnUqRiTeEo (private to the owner). The same boards are in `mockup/` as plain HTML files you can open in a browser. Sizes are 1:1 with the game, so a width that fits in the mockup is the width you have in game.

**The mockup is simplified. The existing code is the spec.** Section 6.3 lists what the mockup leaves out.

### Look (both addons)
- Flat solid panels, 1px hairline borders at low white opacity, one 3px accent bar down the left edge of each header. No Blizzard backdrops.
- Type: one condensed font for titles and big numbers, one body font, small muted caps for section labels. In game use the closest installed fonts (the existing `GameFont*` objects are fine).
- A selected button is filled with the accent and carries dark ink text. Unselected is a raised dark fill with dim text.
- Checkbox: 14px square, hairline border, accent fill and a dark check when on.
- Every color comes from the theme table. No hardcoded color in UI code. Every colored element registers a repaint function so a theme change repaints everything at once.

### Craftwright main window (360 x 560, same size as now)
- Header: icon, profession name with the picker chevron, "Skill N" and "Target N" beneath, then an ON/OFF button, gear, fold, close.
- Skill bar, NEXT STEP block, material table, action button, hint and Skip step, ROUTE list, footer with price freshness and Search now. Same content and order as today.
- Labels are one line. Shorten the words before shrinking the font. `UI.Fit` and `UI.FitShrink` stay and every label still gets a width.

### Craftwright settings
Today: a 300 x 510 panel overlaid on the main window, with one run of ten checkboxes, five rows of buttons, a skipped-recipes row, a window-size row and a debug-log link. After: its own window, 600 x 420, two columns of 282 px.

Placement: it opens to the right of the main window, or to the left when there is no room on the right (the same rule the AH list uses today), clamped to the screen. It follows Window size (`DB.scale`) like the main window. The gear button and the clickable "Target" text still open and close it, and Esc closes it. Hiding the main window still hides it, as `OnHide` does today.

Left column:
- **PLAN**: Target skill stepper with "cap N" after it, "Plan with recipes I can still learn", "Craft my own materials", and "Skipped recipes: N" (or "No skipped recipes") with **Bring back**, which is disabled when there are none.
- **CRAFTS**: Crafts go to (Vendor, AH, Keep), Vendor if under N listed, On the AH list (A day's sales, All of them), Count sales at (Half, 3/4, All), Your share (Auto, 1/4, 1/2, All), "Offer to sell crafts at vendors". **Keep today's rule:** unless Crafts go to is AH, the four rows Vendor if under, On the AH list, Count sales at and Your share go to 40% and stop taking clicks.

Right column:
- **AUCTION HOUSE**: search prices when the AH opens, buy for the next steps too, **Vendor flips worth** (Off, 1s, 10s, 1g).
- **AUTOMATIC**: open with the profession window, point me to the next place, learn at trainers on their own, take what I need from the mailbox.
- **LOOK**: Theme button that opens the theme panel, **Window size** S, M, L.
- **DEBUG**: print debug lines to chat, **Show debug log** link.

The long label text moves to a tooltip only where it is not already there. Every control that has a tooltip today keeps it, word for word.

### At the auction house list (`CraftwrightShop`, 320 wide)
Same window, same placement beside the main window, same behavior. Header "At the auction house" and close (which sets `S.shopClosed`). A summary line ("N to do · about X", or "N vendor flips · +X", or "All done here") with the **Update** link. Rows grouped under muted headings: each route step ("187-197  Mithril Spurs", or "To sell: <recipe>"), "To list", "Bought, not needed now: sell back", then **Vendor flips** with its total and "click to buy all" or "buying: click to stop". The Vendor flips heading is the only clickable heading, and it turns accent while buying. Row columns: icon, name (accent for the next one or the flip ready to buy), count (warn color when few are up), cost (or "none", "to list", "vendor", "+profit" in green, "gone"), and a done check. Click a row to do just that one. Wheel scrolls (15 rows visible). Footer: "Flips made +X this session, +Y in all" in green once something has sold, else "Click a row to do just that one."

### Crafts that make money (`CraftwrightMoney`, 672 x 580)
Same window, same columns and same widths. Header and close. Control row: You, Your characters, Guild, the profession picker, the Whose crafts picker (hidden for You, and To learn takes its place), **To learn**. Detail line ("N crafts make money · N crafters · N hours of sales", or "N to learn now, N not yet (grey)") and the prices line on the right ("Your scan, 12 min ago", "Searching prices N of M"). The how line under it. Column headings CRAFT, MADE BY, HAVE, COST, PROFIT, MARGIN, SELLS, UP, **SPEND**, A DAY, each with its tooltip. Click to sort, **Shift-click for a second sort** (the sort column turns accent, the second blue, and rows group in quarters). Rows keep their colors: names green for you, white for your other characters, blue for guildmates; orange profit from materials you have; green cost when you have the materials. Grey rows in the To learn list are not learnable yet. Right-click a row opens its chart. Wheel scroll. **Totals row** "A day of everything listed" with its tooltip. Footer text (making N, leftovers, or the color key) and the **Your sales** link.

### Marketwright settings (new window, opens with `/mw` and the minimap button)
Today there is no window. Each of these is a slash command. After, each is a control, and **every slash command keeps working exactly as before**:
- Header: name, "Last full scan N min ago", ON/OFF, close. Three big numbers: auctions, items known, guildmates sharing (the same figures `/mw` prints today).
- SCANNING: "Scan when the auction house opens" (`/mw auto`), a Scan now button (`/mw scan`) and the "next full scan in N min" line the scan bar shows.
  Auto scan now defaults to on, and the checkbox must show the effective value (`DB.autoScan`, with the default applied when `DB.autoScanChosen` is not set). Ticking it sets `DB.autoScanChosen = true`, the same as `/mw auto`.
- TOOLTIPS: show my prices in item tooltips (`/mw tip`), keep Hammerprice's tooltip too (`/mw hp`).
- GUILD: share scans with guildmates (`/mw sync`), and who is sharing.
- CHAT: the chat tab name field (`/mw chat <tab>`).
- LOOK IT UP: item link or name plus a Price button (`/mw price`), Your sales (`/mw sales`), Log (`/mw log`), print debug lines (`/mw debug`).
- Footer: version and "/mw opens this window".

Open question you must settle without asking: what does bare `/mw` do? Today it prints a status block to chat. After, it opens the window. Keep the status block reachable (for example `/mw status`) and show the same sentences in the window, so no information is lost. Say this in your report.

### Marketwright chart and scan bar
Same chart, same data, same Week and 3 days buttons, same hover and right-click behavior. Only the look changes. The scan bar keeps all five states (waiting on the server, reading with percent, done, next scan in N min, error). Its state colors come from the theme: busy and waiting use the blue, done the green, error the red, idle a muted fill.

### Minimap buttons
- Left click: open settings (Marketwright) or the plan window (Craftwright, same as `Craftwright_Toggle`).
- Right click: turn the addon on or off.
- Drag: move around the minimap edge. Position saved.
- The tooltip shows the key numbers and the click hints.
- Add a checkbox and a slash command (`/craft minimap`, `/mw minimap`) to hide the button.
- Guard `Minimap`, `GetMinimapShape` and wrap risky calls in `pcall`.

### Themes
Ten themes plus Custom. Each theme is two colors, MAIN and ACCENT. Surfaces are derived from MAIN: take its hue only, fixed saturation 0.20, lightness 0.075 (window), 0.105 (rail), 0.14 (card), 0.19 (raised), and ink (text on accent) at lightness 0.07, saturation 0.35. Fixed text colors are `#EEEEF3` text, `#B0B3C0` dim, `#9195A4` faint. Status colors: good `#6BDB7E`, bad `#FF6B61`, blue `#84BBFF`, warn `#FFCC4D`.

| Theme | Main | Accent | Window | Rail | Card | Raised | Ink |
|---|---|---|---|---|---|---|---|
| Forge | #3B4263 | #FF8C26 | #0F1117 | #151720 | #1D1F2B | #272A3A | #0C0E18 |
| Navy and amber | #1E3A6E | #F5B83D | #0F1217 | #151920 | #1D222B | #272E3A | #0C1018 |
| Plum and coral | #4A2B5E | #FF7A6B | #140F17 | #1C1520 | #251D2B | #33273A | #130C18 |
| Deep teal | #1D4E52 | #4FD1B5 | #0F1617 | #151F20 | #1D2A2B | #27393A | #0C1718 |
| Moss and gold | #2F4A2B | #D9B44A | #10170F | #172015 | #1E2B1D | #293A27 | #0D180C |
| Oxblood and sand | #5A2229 | #E7C9A0 | #170F10 | #201517 | #2B1D1E | #3A2729 | #180C0D |
| Slate and ice | #35424F | #7CC4F0 | #0F1317 | #151B20 | #1D242B | #27303A | #0C1218 |
| Ink and violet | #2B2B5A | #9D8CFF | #0F0F17 | #151520 | #1D1D2B | #27273A | #0C0C18 |
| Cocoa and copper | #4A3326 | #E08A4E | #17120F | #201915 | #2B221D | #3A2E27 | #18100C |
| Graphite and lime | #3A3D3A | #A6D65A | #0F170F | #152015 | #1D2B1D | #273A27 | #0C180C |

Custom: two hex fields (main and accent) and a row of six quick-pick chips under each. It applies as you type. A bad hex is refused and the old color is put back. A very dark accent is lifted so it stays readable. Map any removed theme name to the nearest current one so old saves do not break.

The theme is saved once and used by both addons. If Marketwright is the owner of the kit, store it in `MarketwrightDB`, and let Craftwright read it.

### Master ON/OFF: define it precisely
This is the one new behavior that can break things, so define it in code comments and in your report.
- **Craftwright OFF**: the window hides, and everything automatic stops: auto open, auto price search at the AH, auto travel pointer and nameplate marker, auto learn, auto mail, the "At the auction house" list window, **flip watching at the AH and the flip sale tracking at a merchant**, and the `OnLook` refresh. The 1-second ticker returns early. The tabs on the profession and AH windows stay, but their tooltip says it is off. Flips already bought stay in `DB.flipBook`, and when it is turned back on, a flip sold to a vendor while it was off is not counted. Say so in the ON/OFF tooltip. The key bindings and `/craft` still work and say plainly "Craftwright is off. /craft on to turn it on." Do not clear any saved data.
- **Marketwright OFF**: no scan starts (including the new retry while standing at the AH), no browse prices recorded and no `OnLook` callbacks fired, no tooltip lines (Hammerprice's tooltip comes back), no chart hooks, no sharing out. The Restore.lua one-time fix still runs at login, because it only repairs saved data. Saved prices stay readable so Craftwright still plans from them. The ON/OFF tooltip says guildmates will not get this character's scans while it is off.
- Both: `/craft on|off|toggle` and `/mw on|off|toggle`. Default ON for every existing save. The ON/OFF button and the minimap right click do the same thing.
- This is separate from `Craftwright_Toggle`, which only shows or hides the window and is bound to a key. Do not change that binding or its meaning.

## 6. The usability contract

### 6.1 How to prove nothing was lost
1. **Before editing**, generate the inventory from the current code and keep it:
   - every `SetScript(` and `HookScript(` call, by frame and event, in UI.lua and Charts.lua,
   - every `RegisterForClicks`, `IsShiftKeyDown`, `IsControlKeyDown` and `OnMouseWheel` use,
   - every `GameTooltip:SetText` title, with its lines,
   - every `SLASH_`, `Bindings.xml` entry and `DB().` or `DB.` key,
   - every window name from `CreateFrame("Frame", "Name"`.
2. **After editing**, regenerate the same lists and diff them. Every line that disappeared must have a named replacement in your report. A missing line with no replacement is a bug you fix before deploying.
3. Walk the checklists in 6.2 in the fake WoW API (section 7) and tick each one.
4. Report the counts: items checked, items changed, items removed (target: zero).

### 6.2 Checklists

**Craftwright windows and parts**
- [ ] Main window: draggable by its header, position saved (`DB.pos`), clamped to screen, closes with Esc (it is in `UISpecialFrames`), strata HIGH and raised on show.
- [ ] Hiding the window ends the route, closes quiet, closes settings and the profession menu, as `OnHide` does today.
- [ ] Profession picker: clicking the name opens the menu (`ShowMenu`) and picks a profession.
- [ ] "Target" text is clickable and opens settings. Keep that click even though it is a small link.
- [ ] Gear opens or closes settings. Fold toggles compact mode (`DB.compact`) and the compact layout still works. Close hides.
- [ ] Skill bar: fill, current marker, route recipes shown along the bottom edge in their difficulty colors, slide and flash on each skill gain, left and right numbers, middle text.
- [ ] NEXT STEP: recipe icon tooltip (`TipRecipe`), cost line hover shows the breakdown (`UI.Breakdown`), difficulty text, material table with MATERIAL, HAVE, EACH, TO BUY and the per-row hover tooltips.
- [ ] The big action button and every state it has today (learn, buy, craft, sell, travel, info, "After combat"). **It is a `SecureActionButtonTemplate` (`CraftwrightUseButton`).** Do not recreate it, reparent it carelessly, or change it in combat. Restyle only. It must still work with `Craftwright_Next` and its key binding, and keep its press animation, `FitShrink` on the label, and its tooltip lines.
- [ ] Commodity buy fallback: when the game blocks the start or the confirm, `DB.startByClick` or `DB.confirmByClick` is set, the warning "The game wants a click for the price. Click to buy." shows, and the next click buys.
- [ ] Hint line and the Skip step link. While making something it reads "Stop making it". Both tooltips.
- [ ] ROUTE: total line, empty state, row per step, left click and right click on a row (right click is `CW.PreviewSkip`), the row tooltip (`StepTip`), mouse wheel scroll with the thumb, skipped rows.
- [ ] Footer: freshness dot color logic, text, Search now button and its tooltip, which changes when the AH is closed.
- [ ] Planner (`/craft plan [skill]`): skill picker, "from" and "to" boxes (Tab moves between them), Plan button, settings summary and its tooltip, un-skip link, list with columns name, range, crafts, spend, back, net, Search prices.
- [ ] Crafts that make money (`/craft money`, `/craft profit`): title, scope buttons You, Your characters, Guild, profession picker, Whose crafts picker, **To learn** (`DB.moneyLearn`, its tooltip, it takes the picker's place for You, grey rows for not yet), prices line including "Searching prices N of M", detail line, how line, every column header with its tooltip including **SPEND**, sorting by click, **Shift-click secondary sort** with accent and blue headings, row tooltips, click a To learn row to go learn it, **right-click a row opens its chart**, wheel scroll, empty text, **totals row** and its tooltip, footer, "Your sales" link. Rows keep the green, white, blue and orange meanings. The list refreshes on `Marketwright.OnLook`.
- [ ] At the auction house list (`CraftwrightShop`): title, summary (three wordings), Update link and tooltip, grouped headings, rows with tooltips (`ShopTip`, including the flip row and flip heading tooltips), click a row does that one (`CW.AHDo`), **click the Vendor flips heading starts or stops buying all** (`CW.FlipRun`), flip rows: accent when ready, "gone", "+profit" in green, done check, wheel scroll, footer with flips made, close sets `S.shopClosed`, `/craft flips` brings it back. Position beside the main window, left or right.
- [ ] Vendor flips end to end: found from Marketwright's scan at the chosen floor, watched between scans at the AH, bought by click, sold at a vendor and counted in `DB.flipBook`, totals for this session and all time.
- [ ] Debug log (`/craft log`): selectable and copyable text, Ctrl+A and Ctrl+C work, Esc closes.
- [ ] World pieces: pointer arrow to the next place (`UI.ShowArrow`), nameplate marker (`UI.MarkPlate`), the Craftwright tab on the profession window and the AH window with its tooltip.
- [ ] Gear set marks in bags and bank (`GearSets.lua`).

**Craftwright settings values** (all must read from and write to the same saved keys, and call `CW.Replan()` where they do today)
- [ ] Target skill (minus, number box with Enter and Esc, plus, step of 5, min rank + 1, max 450, "of N" text)
- [ ] `resale` vendor, ah, keep, each with its two-line tooltip including the live "hours of scans" line
- [ ] Outside AH mode, the minListed, listAll, ahTrust and marketShare rows dim to 40% and take no clicks
- [ ] `minListed` stepper and its tooltip "Too few listed: no market", and the "listed" unit
- [ ] `listAll` false or true
- [ ] `ahTrust` 0.5, 0.75, 1
- [ ] `marketShare` false (Auto), 0.25, 0.5, 1
- [ ] `flipMin` false (Off), 100, 1000, 10000, each with its tooltip
- [ ] Skipped recipes count and **Bring back** (`CW.Unskip`), disabled at zero
- [ ] Window size S 0.85, M 1, L 1.15 (`DB.scale`), applied at once to the main window, and to the settings and AH list windows
- [ ] Show debug log link
- [ ] Toggles: `learn`, `makeOwn`, `sellCrafts`, `autoRefresh`, `buyAhead` (also calls `CW.RebuildAHList()`), `autoOpen`, `autoTravel`, `autoLearn`, `autoMail`, `debug`
- [ ] `UI.SyncOpts()` still syncs every control from the saved values when settings open
- [ ] Defaults unchanged: `learn` true, `resale` "vendor", `minListed` 20, `makeOwn` true, `buyAhead` true, `ahTrust` 0.75, `autoTravel` true, `autoLearn` true, `autoMail` true, `sellCrafts` true, `autoRefresh` true, `autoOpen` false, `flipMin` 100, `compact` false, `scale` 1, `debug` false

**Craftwright commands and bindings**
- [ ] `/craft` and `/craftwright` toggle the window. `/craft next`, `log`, `debug`, `reset` (resets position and scale), `money`, `profit`, `flips`, `flip`, `chat` and `chat <tab>`, `stop`, `plan` and `plan <profession prefix>`, `sets`, `sets check`.
- [ ] New: `on`, `off`, `toggle`, `minimap`.
- [ ] Bindings `CRAFTWRIGHT_NEXT` ("Do the next step (the big button)") and `CRAFTWRIGHT_TOGGLE` ("Show or hide Craftwright") still appear in the key bindings list under CRAFTWRIGHT, with the same names.
- [ ] The not-ready message "needs Hammerprice and Hammerprice Crafting loaded" still appears when `CW.ready` is false.

**Marketwright**
- [ ] `/mw`, `/marketwright` and every subcommand: `scan`, `price <item>` and `chart <item>`, `sales`, `chat` and `chat <tab>`, `auto` with `on` and `off`, `tip` with `on` and `off`, `hp`, `sync`, `log`, `debug`, and the bare status output.
- [ ] `auto` still sets `DB.autoScanChosen = true`. The settings checkbox must do the same, because the default depends on whether the owner ever chose.
- [ ] `tip` and `hp` still call `QuietHammerprice()` after the change.
- [ ] Right-click an item in the AH window (Blizzard's or Hammerprice's) opens its chart. Ctrl+right-click an item link anywhere opens it (`SetItemRef` hook). The chart opens under the frame that asked, beside the AH, or centered.
- [ ] Chart: title, Week and 3 days toggles, line under the title, SOLD A DAY bars with orange for everyone and green for yours, PRICE EACH lines with lowest, typical and materials cost, summary line, note line, the list of six, your-sales view. Esc closes. Drag by the header.
- [ ] Item tooltip lines (`TooltipLines`) and the Hammerprice tooltip switch.
- [ ] Scan bar over the AH: all five states, 12 second "done" display, pulse while waiting, positions above the AH window or top of screen.
- [ ] Auto scan when the AH opens, about every 15 minutes, and the new ask-again while standing at the AH. `MW.CanScan` rules unchanged. Default on, `DB.autoScanChosen` respected.
- [ ] Browse prices from the AH's own list (`MW.NoteBrowse`) and the `MW.OnLook` callbacks, including the "search" kind.
- [ ] Restore.lua untouched, still second in the TOC, and its one-time chat line still shows on the copy it applies to.
- [ ] Long-gap sales counting (`BoughtIfGone`, `StillUp`, `MAX_GAP`): no change. This is data logic, not UI.
- [ ] Guild sharing (`Sync.lua`): **do not touch the message format, version check, pacing or queue.** Guildmates run older and newer copies and Sync already refuses to count sales from an older one. Redesign the UI only.
- [ ] Crafters, History, Inventory and Recipes: no UI change. Their public functions (`Marketwright.Crafters.*`, `.History.*`, `.Inventory.*`, `.Charts.*`, `MW.Item`, `MW.NoteBrowse`, `MW.OnLook`, `MW.Money`, `MW.SoldPerDay`, `MW.PriceOn`, `MW.SalesDay`, `MW.OnUpdate`, `MW.Status`) keep their names and return shapes, because Craftwright calls them.
- [ ] `Marketwright.Charts.Show(id, opts)` and its opts (`mode`, `line1`, `ids`, `cost`, `anchor`) keep working. Craftwright passes `anchor`, `ids`, `cost` and `line1`, with the mode as the third argument, and shows "Charts come with Marketwright 0.5: update it." when `Charts` is missing. Keep that contract.

### 6.3 Where the mockup shows less than the real thing
- The skill bar has route markers, a slide and a flash. The mockup draws a plain fill and two markers.
- The big action button has many states. The mockup shows Buy.
- Route rows have difficulty colors, skipped styling, hover and right-click. The mockup shows the current row and the rest plain.
- The compact (folded) layout is not drawn.
- The Planner, the log window, the pointer arrow and the nameplate marker are not drawn. They have not changed since the first revision. They must adopt the same kit, colors, header bar and button styles, keep their layouts, and pass the same fit checks.
- Sample numbers, item names and guildmate names are made up.
- The settings Look row shows a button. Build the theme panel from the Themes board.
- The money board shows sample rows in the Guild scope. It does not show To learn mode, the grouped quarters of a second sort, or the picker menus.
- The AH list board shows one of each row kind. Its tooltips are not drawn.

### 6.4 Easy ways to lose usability here
- **Smaller click targets.** Today's small buttons are 18 to 22 px high. Do not go below 18 high or 22 wide, and keep the whole row clickable where a row is clickable now.
- **Shorter labels that change meaning.** Shortening is encouraged (principle 9), but a shortened label must still say what it says today, and the full wording stays in the tooltip. Example: "Vendor if under N listed" must still tell the owner that N is the minimum number listed for a market to count.
- **Tooltips dropped in a rebuild.** Every `OnEnter` tooltip in the inventory must exist after.
- **Layouts that only fit at default scale.** Keep `DB.scale` working.
- **Load order.** The kit must load before any file that uses it. Marketwright's TOC order puts it first. Craftwright already depends on Marketwright, so it loads later.
- **Marketwright alone.** Test it with Craftwright and Hammerprice missing. It must load, open its window, and not error.
- **Missing Marketwright when Craftwright loads.** Craftwright already declares it as a dependency. Keep it that way, and guard `rawget(_G, "Marketwright")` calls as they are now.
- **Taint.** Do not touch protected frames in combat. The action button is secure. Use `InCombatLockdown()` guards for anything that reparents or resizes it.
- **Flips buying by click.** The flip buy runs through the same quote, confirm and click fallback as the route's buys. A restyled row or heading must still pass the hardware click through, so do not put a new frame over the row that takes the mouse.
- **Idle cost.** No per-frame work when the addon is off. Return early before allocating closures. Do not poll all 40 nameplate slots (principle 29).
- **Chat spam.** Anything that sends chat is throttled. The new settings window sends none.

## 7. Testing without the game

Run both addons in a fake WoW API (Lua with stub frames): load every file in TOC order, build every window, fire every event handler, click every button and checkbox, switch every theme, enter a bad hex, turn each addon off and on, run every slash command from section 6.2, load an old `CraftwrightDB` and `MarketwrightDB` from before the change and confirm the values carry over, and run Marketwright alone. Fix every error before deploying.

Say plainly in your report that this test cannot show how it looks, and ask the owner to name any window or theme that looks wrong. Do not claim a visual check you did not do.

## 8. Deploy checklist
- Re-stage each live file and confirm its modified time has not changed since you last read it.
- Commit with the modified-time guard so a newer save is never overwritten.
- Confirm the final size and that the new strings are present in each deployed file.
- Leave the TOC version numbers alone (Marketwright's sync and sales-counting checks are the reason to be careful) and keep the `SavedVariables` names.
- Tell the owner to type `/reload`.

## 9. Report format (short, plain, no em dashes)
1. What changed, one line per window, including the settings window, the AH list and Crafts that make money.
2. Usability check: items inventoried, items changed, items removed (should be zero), any tooltip or click you could not preserve and why.
3. How master ON/OFF behaves in each addon, in two lines.
4. What `/mw` with no argument does now.
5. Which windows to look at first in game.
6. `/reload`.

## 10. In this bundle
- `HANDOFF.md`: this file.
- `WoW_Addon_Design_Principles.md`: the owner's rulebook.
- `mockup/`: the nine boards as plain HTML (open in a browser) and `themes.json` with every derived color.
