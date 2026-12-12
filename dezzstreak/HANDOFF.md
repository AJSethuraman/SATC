# DezzStreak 1.0.0 handoff

WoW Forever (Midnight 12.x client, Interface 16001) PvP kill streak announcer for AJ's buddy. Two files: `DezzStreak/Kit.lua` (the guild add-ons' shared kit, a byte-for-byte copy of `guild-addons/kit/Kit.lua`; never edit the copy) and `DezzStreak/DezzStreak.lua`.
Install: copy the `DezzStreak` folder to `...\_forever_\Interface\AddOns\`. Tests: `pip install lupa`, then `pytest -q` here (Lua 5.1 with a small WoW mock; 47 tests).

## Hard rules of this client
- COMBAT_LOG_EVENT_UNFILTERED is forbidden. Kills come only from PARTY_KILL (attacker is the player or pet, target a player GUID). Honor messages fire for assists too, so they never count a kill.
- Guard secret values with `issecretvalue`. Wrap unit reads in pcall.
- Protected frames cannot be shown, hidden, moved or resized in combat. The secure Find button is anchored to UIParent, never to the settings window.
- Every chat send needs a hardware event and only one chat send per input. `FlushYell` has a 0.15 s guard.
- Targeting is protected: a row click runs `/targetexact Name` from a secure macro (255 character limit).
- Lua 5.1 limits: 200 locals and 60 upvalues per function. Shared pieces are globals (`DezzStreakTheme`, `DezzStreakRNG`, `DezzStreak_PName`, `DezzStreak_Hated`).
- No raid markers, by the owner's call (below). `SetRaidTarget` is protected since 12.0; `/run` and `/script` lines carry ForceTaint_Strong, and the game shows its "blocked from an action only available to the Blizzard UI" popup. `tests/test_no_marker.py` fails if `/tm`, `/targetmarker`, `SetRaidTarget`, `/run` or `/script` comes back, and if any settings control points at a value the add-on does not fill in.
- Text never ends in "...": `Fit` measures with `GetUnboundedStringWidth`. `GetStringWidth` on a box with a set width measures the text already cut, so the old `Fit` never shrank anything. `Fit` also takes a list of parts and drops the least important ones when even 8 point is too wide. `tests/test_layout.py` measures text the way the game does (character widths checked against the owner's screenshot).
- Themes come from the kit since 1.0.0 (6 Dec 2026): the owner's ten picks plus Custom, each with its exact colours. `DezzStreakTheme` keeps the shape the painters read (`cur.a`, `bg`, `rail`, `card`, `raised`, `ink`, `ui.*`, the tier palette and themeTiers) and follows the kit through `Kit.OnTheme`. `DB.theme` is the theme's name (`"Custom"` for your own colours in `DB.customMain` / `DB.customAccent`); old ids (`crimson`, `frost`, `custom`, ...) load as the nearest pick (`Kit.RENAMED`).
- Buttons, tabs, checkboxes, the minimap button, the close glyph and the confirm box are the kit's. `FlatButton`, `TabButton` and `CheckBox` only keep DezzStreak's way of placing them. The minimap button still saves to `DB.mmAngle` and `DB.mmShow`.
- Every reset asks first through `Kit.Confirm` and says what it keeps: Reset all stats, Reset session (button and `/dezz resetsession`), Defaults (keeps stats, records, streak names, theme and colours, positions), the streak editor's Reset to defaults, and the message editor's Default (one line).

## 1.0.3 (11 Dec 2026)
The owner's answers to items 26 to 28 of `guild-addons/OPEN-QUESTIONS-2026-12-11.md` (`tests/test_owner_answers_dec11.py`). "Post tiers to party" (`DB.say`) is retired: a saved `say=true` turns the Group channel (`chGroup`) on once at load and `say` is cleared, so unticking Group afterwards sticks. The old `Name: FIRST BLOOD (n kills)` party line is gone with it.
The message editor has a Default button right of the edit box (box 360 wide, button 62): it asks, then puts the line on screen back to its built-in text. A line saved short by an older copy is never repaired on load, so this is the way back.
The Bounty (`%g`) token button shows only on the Kill List line (`E.LayTokens` re-flows the others on every line change); a streak, multi-kill, milestone or high-score line already holding `%g` still works by the no-bounty rule. `tests/test_owner_answers_dec11.py` checks the editor for overlaps on both tabs, with frames shown until hidden as in the game.

## 1.0.2 (8 Dec 2026)
The owner: "it has 4 nearby on the thing when i see legit 10". The list counts every nameplate it is given (`tests/test_scan_saved.py` puts 8 on screen and all fill rows), so the missing ones had no nameplate or were refused by `ReadUnit`. `/dezz scan` now also says how many nameplates the game lists against how many are on the nearby list, and keeps its lines in `DB.lastScan` (`at`, `lines`) so they can be read from the saved file after a /reload. Not yet known which it is.

## 1.0.1 (6 Dec 2026)
Fixes from an adversarial review (`tests/test_adversarial_findings.py`, one test a finding). Every chat line goes out through `ChatLine` in `FlushYell`: each `|` doubled, then cut to 250 bytes never inside a letter or a `||`. `Cut` is the one byte cut (the 250-byte yell, the 10-byte hated-guild tag). `Title` keeps accented letters inside the word. A killing blow on a player the game cannot name still counts (as "someone"); the 6 s count-it-once rule compares GUIDs when it has them; a kill confirmed after you died counts in the totals but not the next streak. `%g` with no bounty drops its sentence. An empty streak or multi-kill message no longer marks the tier as yelled. `RadarPoll` stamps the once-a-minute alert on `GetTime()`, the clock `RadarAdd` reads. Left alone on purpose: names differing only by a space (unreachable), keeping the streak across `/reload` (the owner's call), and every Kill List channel off silencing the streak yell (a judgment call).

## 1.0.0 (6 Dec 2026)
The first official release: the shared kit and house conventions above. The footer's Test buttons are now Preview, Preview 10 and Preview list (same previews). Versions before this were 1.x.y on DezzStreak's own count; from here they follow `guild-addons/CLAUDE.md` "Versions".

## Features added in the last stretch
- `%p` first or full name (victims always full); settings close in combat; reset-all warning popup.
- Distance on every enemy row: `DezzStreakRNG` (item range ladder for Classic Era / Forever, harmful spell ranges, interact fallback, `UnitPosition` if the game ever gives it). `/dezz range` shows which checks answer.
- Hated guilds (default Olympus): red tag on the row, banner, sound, voice. Own settings tab; `/dezz hate`.
- Raid marker: removed in 1.3.2. History: 1.3.0 rotated through four methods and its check (most likely unable to read the marker, a secret value) walked into `/script` and `/run SetRaidTarget`, the cause of the blocked popup. 1.3.1 used only `/tm N` from the row's click. The owner tried it, 5 Dec 2026: "it does not mark just remove it". The setting, the Marker slider and the saved `clickMark`, `markIcon` and `markVariant` are gone (cleared on load). Rows and the Find button only target.
- 1.3.2 nearby list: 260 wide (was the counter's 240), each row `[GUILD] [LIST] Name  L48  35-40 yd`. "under 28 yd" shows as "<28 yd"; no fresh reading shows "? yd" (a row keeps its distance 3 s after the last reading). The hated-guild tag is the guild's first word. Owner, 5 Dec 2026, on "Tommygun Goboom L48 35-40...": "look at the list it just weirdly cuts off".

## Open issues
1. Distance: only the 20 and 30 yard items were confirmed answering in game. 35+ items from the Era list are untested; `/dezz range` after login (wait 40 s) shows what answers.
2. Unconfirmed in game: guild line after the 0.15 s guard fix, the buddy's earlier freeze and Darnassian issues.
