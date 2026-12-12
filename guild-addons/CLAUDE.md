# Guild add-ons: how they are changed and released

Read this before changing any of the owner's guild WoW add-ons. One session owns all of them. The owner plays and
tests on their primary computer, and the guild's Discord bot hands the add-ons out to guildies (`/addons`).
More add-ons will be added over time ("Adding an add-on" below).

Gauntlet (`fps-addon/`) and Dread (`dread-addon/`) are **not** part of this. The owner does not work on them.

## The add-ons

`addons.json` is the list. Everything here reads it, and so does the guild bot, straight from the
`addons-release` branch: an add-on in that file on the pushed branch is offered by `/addons`.

| Add-on | Repository folder | Tests run in | In game | Notes to read first |
|---|---|---|---|---|
| Marketwright | `craftwright-marketwright/Marketwright` | `craftwright-marketwright` | `/mw` | `craftwright-marketwright/README.md` |
| Craftwright | `craftwright-marketwright/Craftwright` | `craftwright-marketwright` | `/craft` | same, and `docs/redesign-handoff.md` |
| DezzStreak | `dezzstreak/DezzStreak` | `dezzstreak` | `/dezz` | `dezzstreak/HANDOFF.md` |
| Service Inviter | `service-inviter/ServiceInviter` | `service-inviter` | `/si` | `service-inviter/HANDOVER.md`, `docs/DESIGN.md` |
| All At Once | `all-at-once/AllAtOnce` | `all-at-once` | `/allatonce` | `all-at-once/CLAUDE.md`, `all-at-once/README.md` |

Each add-on's own notes hold its hard-won gotchas (the lone `|` that silently drops a chat line, the 200-local
limit, protected frames in combat, Marketwright's guild-sharing format that older copies still speak). Read the
notes for the add-on you are changing before you change it.

## Make sure it is the right add-on

The owner works on several at once, and a request often does not name one. Before editing, be sure which add-on
it is about. "The minimap button", "themes", "the settings window", "the scan" and "the price" can each mean
more than one add-on. If it is not clear from the request or the last few messages, ask in one line ("Marketwright
or Craftwright?") before touching anything. Every commit names one add-on in its prefix. A change that really does
span several gets one commit per add-on, unless it is the shared kit (see below).

## Where you work

- The repository checkout on the owner's primary computer, `C:\Users\AJ\source\repos\SATC`, on the branch
  **`addons-release`**. Never `main`.
- Each `...\_forever_\Interface\AddOns\<Name>` folder is a **junction** (a Windows folder link) to the add-on's
  folder in this checkout. An edit here is in the game after `/reload`; there is nothing to copy. The owner never
  needs to restart the game.
- Start every session with `git pull --ff-only origin addons-release`.
- **Never switch branches in this checkout.** The game reads it: a `git switch` swaps every add-on under WoW. Work on
  any other branch (the bot, `main`) in a separate worktree, for example
  `git worktree add ..\SATC-bot forever-bot-bench`.
- Never edit an add-on from another branch or another machine. Two places changing it means one overwrites the
  other. If it happens, stop and tell the owner.

## Every change

1. Read the file from disk right before editing it. The owner, or another tool, may have saved since you looked.
2. Make the change. Run `python guild-addons/run_tests.py <name>` (or with no name for all). Red means it is not
   done. Windows-only test failures are still failures: fix the test harness, never skip the test.
3. Bump `## Version` in the add-on's `.toc` for anything a player would notice, by the rules in "Versions" below (Service Inviter also keeps it on
   line 1 of `ServiceInviter.lua`, and rebuilds its installer with `python build.py`).
4. Commit at once (other sessions and a full disk lose uncommitted work), on `addons-release`.
5. **The commit message is what guildies read** under "What's new" and in their update message. Write it for a
   player: `Marketwright: prices in the tooltip show how old they are`, not `Marketwright: refactor tooltip`.
   The `<Name>: ` prefix is dropped when shown. A commit no player would notice says so plainly:
   `DezzStreak: tests for the range ladder`.
6. Say what to check in game, and that this test cannot show how it looks. Ask the owner to name anything that
   looks wrong.

## Releasing

Two tracks. Everyone gets the add-ons on `addons-release`. Guildies who pressed **Test new versions** under `/addons`
get each add-on from `addons-test` instead, while that branch has a newer copy of it than release does. The bot
fetches both branches and the tags every 10 minutes.

**Live since 6 Dec 2026.** The bot on the Forge runs `forever-bot-bench` with the test track (merge `d8ff09a0`, then
`627277a1`), deployed by the bot's own session that evening; the branch still waits in PR #489 for `main`. Its install
steps say a `/reload` picks up a new or updated add-on, never to quit WoW: keep any wording here the same way.

- Before a full release, the owner runs the 5-minute check in game: `RELEASE-CHECK.md`.
- **Testers first: `git push origin addons-release:addons-test`.** When the owner has tried a change in game and wants
  the guild's testers on it ("send it to the testers", "test it"). The first push makes the branch. Testers who asked
  get one message a day at most, listing what changed.
- **Then everyone: `git push origin addons-release`**, when the owner says it works ("good", "works", "ship it",
  "send it to the guild"). If they sound happy but said none of those, ask once: "Send this to the guild?" Never
  push to either branch something they have not tried; never wait for them to type a command.
- **A full release (x.y.0) goes out with its tag:** `git push origin addons-release Marketwright-1.2.0`. Guildies on
  the release track hear about full releases only, and the tag's message is the what's new they read. A tag
  pushed with the test branch reaches nobody on release until `addons-release` has it. A patch (x.y.1) needs no tag;
  it reaches release-track guildies through `/addons`, not a message.
- Both branches are pushed from this checkout's `addons-release`, so release is always what testers had, or later.
  A fix that can't wait may go straight to release; testers get the released copy until the next push to
  `addons-test`, which carries the fix.
- Several fixes in one sitting: push once at the end, not after each.
- Something went out broken: fix forward with a new commit and push. Never rewrite or force-push either branch:
  the bot and guildies' "you have the latest" depend on their history.
- To stop testing altogether, delete `addons-test` on GitHub; testers get the released copies at the next fetch.
- Never push to `main`. `main` catches up from `addons-release` through an ordinary pull request.

## Versions

Decided by the owner on 6 Dec 2026 ("good with it, record"). Every add-on's first official release, its launch, is
**1.0.0**: Marketwright, Craftwright and All At Once launched at 1.0.0 that day; DezzStreak and Service Inviter
launched at 1.0.0 the same day, once they had been brought in line with Marketwright and Craftwright (design, themes,
the kit). The owner then counted the rest of that day's work as part of the launch ("we can still call these 1.0 -
but going forward they need to be monitored in accordance with versioning"): vendor flips moved from Craftwright to
Marketwright, and the Marketwright-1.0.0 and Craftwright-1.0.0 tags were moved to that release. **From here on every
change follows the rules below, with no exceptions.**

- **Patch, 1.0.1**: fixes and small changes to what's already there. Goes out when the owner says it works, as above.
- **Full release, 1.1.0**: new features. Tagged in git (an annotated tag, `Marketwright-1.1.0`) whose message is a
  short what's new since the last full release, written for a player. Push the tag with the branch.
- **2.0.0**: only when older copies can no longer share with it, or saved settings change. Everyone has to update.
- Whether a change is a patch or a full release is said when it's made; the owner can overrule it.
- **Keep to patches, and keep sharing working with older copies.** The owner, 6 Dec 2026: "i want to try our best
  at this point to keep to patch changes. If we make changes on our side for data collection for instance my base
  hope is it is compatible with receiving the data still so guild doesn't need to keep track so hard". So a change to
  what's collected or shared is built so copies a version or two behind still send and receive:
  - Each guild-channel format carries a version and **drops anything sent under another one**: `Sync.lua`
    `VERSION`, `Crafters.lua` and `History.lua` `KIND, VERSION`. Raising one cuts every older copy off. Don't;
    add to what's sent in a way the older reader ignores. Check that reader first: `Crafters.lua` reads a line's
    last field as spell ids with `%d+`, so a field added after it would be read as spells.
  - The newer copy reads what older copies send (as with first names from copies before the full-names change).
  - The Forge reads every format still in guildmates' hands (as with `=` search lines, `forge/tests/test_same.py`).
  - If a change truly can't be made that way, it's a 2.0.0: say so to the owner before building it.
- **Tag names never start with "v"**: in this repository a `v*` tag builds the SATC desktop app
  (`.github/workflows/build-desktop-app.yml`). Name tags `<Name>-<version>`, the `.toc`'s folder name.
- The bot shows each add-on's `## Version` in `/addons` and in its messages (since 6 Dec 2026, above).
  Release-track guildies are messaged only for a full release, a new `<Name>-x.y.0` tag on `addons-release`; testers
  for every change on their track. So a full release whose tag isn't pushed reaches nobody's messages.

## The owner's standing rules

- Short, plain replies. No em dashes. Don't open with "you're right".
- Finish the whole job: change, test, and verify. Don't hand work back.
- Never tell them to restart the game. `/reload` works.
- Verify numbers: compute them or look them up.
- Text must fit inside its button or box, and nothing may run off screen.
- Don't remove a feature or setting unless the owner asks. If they removed something, never put it back.
- Old saved settings keep working: defaults only fill in what is missing.

## One way of working across the add-ons (where this is heading)

The owner wants the add-ons to feel the same to use, even where their purposes differ. The design rulebook is
`DESIGN-PRINCIPLES.md` (it came out of the DezzStreak redesign). Decided on 5 Dec 2026:

- **One UI kit**: buttons, tabs, checkboxes, text fitting and themes. There is one master copy here in
  `guild-addons/`, and a copy goes into each add-on, so every add-on works on its own. A test fails if a copy
  drifts. A kit change is the one commit that may touch several add-ons.
- **One theme list**, picked by the owner on 5 Dec 2026 from the twenty the add-ons had
  (`docs/theme-picker.html`): Forge (the default), Oxblood and sand, Slate and ice, Ink and violet, Jade, Midnight,
  Sunset, Aurora, Champagne, Noir, plus Custom. Each keeps the exact colors it was picked by (fixed in the kit, not
  worked out again). A saved theme that was dropped maps to the nearest pick (`Kit.RENAMED`). Done in all four:
  Marketwright and Craftwright (Marketwright/Kit.lua), DezzStreak and Service Inviter (their own Kit.lua copies),
  6 Dec 2026.
- **The bare command opens the add-on's main window.** That is settings, for add-ons whose main window is
  settings. Every add-on also has `settings` and `on|off|toggle`.
- **ON/OFF sits in the settings header.**
- **The minimap button works the same everywhere.** Left click opens the main window, right click turns the
  add-on on or off, shift-click previews, and drag moves it. There is an option to hide it.
- **Text shrinks to fit before it is ever cut.**
- **Every add-on has a Preview button.** Every reset asks first and says what it keeps.

Until the kit lands in an add-on, that add-on still follows its own conventions. Don't half-convert one in passing.

## Adding an add-on

1. Put it in its own top-level folder, `<name>/<Name>/`, with its tests beside it (`<name>/tests/`, runnable with
   `pytest -q` from `<name>/`) and a short `README.md` or hand-off note.
2. Add one entry to `addons.json`, one entry to `.github/ci/select_jobs.py` (`PYTEST`), and the new folder to
   the `guild-addons` entry's `reads` there.
3. Add a `CLAUDE.md` in its folder pointing here (copy one of the others).
4. Run `python guild-addons/run_tests.py`. The list checks fail until steps 1 to 3 are all done.
5. Link the AddOns folder: `powershell -File guild-addons\link_addons.ps1 <Name>`.
6. Give it the shared kit and the house conventions above.
7. Once the owner has played it, push. The bot offers it from then on; it needs no change of its own.
