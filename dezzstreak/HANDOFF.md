# DezzStreak 1.3.2 handoff

WoW Forever (Midnight 12.x client, Interface 16001) PvP kill streak announcer for AJ's buddy. Single file: `DezzStreak/DezzStreak.lua`.
Install: copy the `DezzStreak` folder to `...\_forever_\Interface\AddOns\`. Tests: `pip install lupa`, then `pytest -q` here (Lua 5.1 with a small WoW mock; 22 tests).

## Hard rules of this client
- COMBAT_LOG_EVENT_UNFILTERED is forbidden. Kills come only from PARTY_KILL (attacker is the player or pet, target a player GUID). Honor messages fire for assists too, so they never count a kill.
- Guard secret values with `issecretvalue`. Wrap unit reads in pcall.
- Protected frames cannot be shown, hidden, moved or resized in combat. The secure Find button is anchored to UIParent, never to the settings window.
- Every chat send needs a hardware event and only one chat send per input. `FlushYell` has a 0.15 s guard.
- Targeting is protected: a row click runs `/targetexact Name` from a secure macro (255 character limit).
- Lua 5.1 limits: 200 locals and 60 upvalues per function. Shared pieces are globals (`DezzStreakTheme`, `DezzStreakRNG`, `DezzStreak_PName`, `DezzStreak_Hated`).
- No raid markers, by the owner's call (below). `SetRaidTarget` is protected since 12.0; `/run` and `/script` lines carry ForceTaint_Strong, and the game shows its "blocked from an action only available to the Blizzard UI" popup. `tests/test_no_marker.py` fails if `/tm`, `/targetmarker`, `SetRaidTarget`, `/run` or `/script` comes back, and if any settings control points at a value the add-on does not fill in.
- Text never ends in "...": `Fit` measures with `GetUnboundedStringWidth`. `GetStringWidth` on a box with a set width measures the text already cut, so the old `Fit` never shrank anything. `Fit` also takes a list of parts and drops the least important ones when even 8 point is too wide. `tests/test_layout.py` measures text the way the game does (character widths checked against the owner's screenshot).
- Claude Design's theme system (presets, `DezzStreakTheme.ui.*`, themeTiers) is intentional. Do not revert it.

## Features added in the last stretch
- `%p` first or full name (victims always full); settings close in combat; reset-all warning popup.
- Distance on every enemy row: `DezzStreakRNG` (item range ladder for Classic Era / Forever, harmful spell ranges, interact fallback, `UnitPosition` if the game ever gives it). `/dezz range` shows which checks answer.
- Hated guilds (default Olympus): red tag on the row, banner, sound, voice. Own settings tab; `/dezz hate`.
- Raid marker: removed in 1.3.2. History: 1.3.0 rotated through four methods and its check (most likely unable to read the marker, a secret value) walked into `/script` and `/run SetRaidTarget`, the cause of the blocked popup. 1.3.1 used only `/tm N` from the row's click. The owner tried it, 5 Dec 2026: "it does not mark just remove it". The setting, the Marker slider and the saved `clickMark`, `markIcon` and `markVariant` are gone (cleared on load). Rows and the Find button only target.
- 1.3.2 nearby list: 260 wide (was the counter's 240), each row `[GUILD] [LIST] Name  L48  35-40 yd`. "under 28 yd" shows as "<28 yd"; no fresh reading shows "? yd" (a row keeps its distance 3 s after the last reading). The hated-guild tag is the guild's first word. Owner, 5 Dec 2026, on "Tommygun Goboom L48 35-40...": "look at the list it just weirdly cuts off".

## Open issues
1. Distance: only the 20 and 30 yard items were confirmed answering in game. 35+ items from the Era list are untested; `/dezz range` after login (wait 40 s) shows what answers.
2. Unconfirmed in game: guild line after the 0.15 s guard fix, the buddy's earlier freeze and Darnassian issues.
