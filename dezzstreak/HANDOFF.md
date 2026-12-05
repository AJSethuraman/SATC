# DezzStreak 1.3.0 handoff

WoW Forever (Midnight 12.x client, Interface 16001) PvP kill streak announcer for AJ's buddy. Single file: `DezzStreak/DezzStreak.lua`.
Install: copy the `DezzStreak` folder to `...\_forever_\Interface\AddOns\`. Tests: `pip install lupa`, then `python3 tests/test_findings.py` (Lua 5.1 with a small WoW mock; 17 tests).

## Hard rules of this client
- COMBAT_LOG_EVENT_UNFILTERED is forbidden. Kills come only from PARTY_KILL (attacker is the player or pet, target a player GUID). Honor messages fire for assists too, so they never count a kill.
- Guard secret values with `issecretvalue`. Wrap unit reads in pcall.
- Protected frames cannot be shown, hidden, moved or resized in combat. The secure Find button is anchored to UIParent, never to the settings window.
- Every chat send needs a hardware event and only one chat send per input. `FlushYell` has a 0.15 s guard.
- Targeting is protected: a row click runs `/targetexact Name` from a secure macro (255 character limit).
- Lua 5.1 limits: 200 locals and 60 upvalues per function. Shared pieces are globals (`DezzStreakTheme`, `DezzStreakRNG`, `DezzStreak_PName`, `DezzStreak_MarkCheck`, `DezzStreak_Hated`).
- Claude Design's theme system (presets, `DezzStreakTheme.ui.*`, themeTiers) is intentional. Do not revert it.

## Features added in the last stretch
- `%p` first or full name (victims always full); settings close in combat; reset-all warning popup.
- Distance on every enemy row: `DezzStreakRNG` (item range ladder for Classic Era / Forever, harmful spell ranges, interact fallback, `UnitPosition` if the game ever gives it). `/dezz range` shows which checks answer.
- Hated guilds (default Olympus): red tag on the row, banner, sound, voice. Own settings tab; `/dezz hate`.
- Raid marker on the clicked player: macro `/tm !N`, rotating through 4 methods when a mark fails.

## Open issues
1. Raid marker never lands on an enemy player (tried `/tm !8`, `/tm 8`, `/script SetRaidTarget`, in solo and party). Probably refused by the game. Untested: marking a creature or marking in a raid as leader. `DezzStreak_MarkCheck` reports and stops after 4 fails.
2. Distance: only the 20 and 30 yard items were confirmed answering in game. 35+ items from the Era list are untested; `/dezz range` after login (wait 40 s) shows what answers.
3. Unconfirmed in game: guild line after the 0.15 s guard fix, the buddy's earlier freeze and Darnassian issues.
