# DezzStreak 1.3.1 handoff

WoW Forever (Midnight 12.x client, Interface 16001) PvP kill streak announcer for AJ's buddy. Single file: `DezzStreak/DezzStreak.lua`.
Install: copy the `DezzStreak` folder to `...\_forever_\Interface\AddOns\`. Tests: `pip install lupa`, then `pytest -q` here (Lua 5.1 with a small WoW mock; 20 tests).

## Hard rules of this client
- COMBAT_LOG_EVENT_UNFILTERED is forbidden. Kills come only from PARTY_KILL (attacker is the player or pet, target a player GUID). Honor messages fire for assists too, so they never count a kill.
- Guard secret values with `issecretvalue`. Wrap unit reads in pcall.
- Protected frames cannot be shown, hidden, moved or resized in combat. The secure Find button is anchored to UIParent, never to the settings window.
- Every chat send needs a hardware event and only one chat send per input. `FlushYell` has a 0.15 s guard.
- Targeting is protected: a row click runs `/targetexact Name` from a secure macro (255 character limit).
- Lua 5.1 limits: 200 locals and 60 upvalues per function. Shared pieces are globals (`DezzStreakTheme`, `DezzStreakRNG`, `DezzStreak_PName`, `DezzStreak_Hated`).
- Raid markers: `SetRaidTarget` is protected since 12.0. The only way that works is Blizzard's `/tm N` in a secure macro the player clicks. Never `/run` or `/script` (they carry ForceTaint_Strong, and the game shows its "blocked from an action only available to the Blizzard UI" popup), never addon code. `tests/test_marker.py` fails if any comes back. `GetRaidTargetIndex` can give addon code a secret value, so the add-on cannot tell whether a mark landed: don't add a check that guesses.
- Claude Design's theme system (presets, `DezzStreakTheme.ui.*`, themeTiers) is intentional. Do not revert it.

## Features added in the last stretch
- `%p` first or full name (victims always full); settings close in combat; reset-all warning popup.
- Distance on every enemy row: `DezzStreakRNG` (item range ladder for Classic Era / Forever, harmful spell ranges, interact fallback, `UnitPosition` if the game ever gives it). `/dezz range` shows which checks answer.
- Hated guilds (default Olympus): red tag on the row, banner, sound, voice. Own settings tab; `/dezz hate`.
- Raid marker on the clicked player: the row's macro is `/targetexact Name` then `/tm N`. `/tm N` toggles, so a second click on a marked player takes the marker off. `/tm !N` is reported not to mark at all on 12.x.
- 1.3.1: 1.3.0 checked for the marker after each click, most likely could not read it (secret value), called it a failure and rotated to its methods 3 and 4 (`/script` and `/run SetRaidTarget`), which put up the blocked popup on every click. The owner's save was on method 4. The check and the rotation are gone; the saved `markVariant` is cleared on load.

## Open issues
1. Raid marker with plain `/tm N` not yet confirmed in game on an enemy player (1.3.0's own report of "never lands" came from a check that could not see the marker). If the owner says it still never shows, take the feature out: that is their stated preference.
2. Distance: only the 20 and 30 yard items were confirmed answering in game. 35+ items from the Era list are untested; `/dezz range` after login (wait 40 s) shows what answers.
3. Unconfirmed in game: guild line after the 0.15 s guard fix, the buddy's earlier freeze and Darnassian issues.
