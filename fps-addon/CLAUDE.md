# Gauntlet: how changes are made and released

Read this before changing anything in `fps-addon/`. The owner plays and tests on their primary computer, and the
guild's Discord bot hands the add-on out to guildies (`/addons`). This file is what joins the two, so the owner
never has a manual step.

## Where you work
- The repository checkout on the owner's primary computer, on the branch **`addons-release`**. Never `main`.
- WoW's `Interface\AddOns\Gauntlet` folder is a **junction** (a Windows folder link) to `fps-addon\Gauntlet` in that
  checkout. So an edit here is in the game after `/reload`; there is nothing to copy.
- Start every session with `git pull --ff-only origin addons-release`.

### First time on a machine (once)
1. Find or make the checkout: `git clone https://github.com/AJSethuraman/SATC.git` if there is none, then
   `git switch addons-release`.
2. If `...\_forever_\Interface\AddOns\Gauntlet` is an ordinary folder, the owner's latest work may be in it and
   not in git. Compare it with `fps-addon\Gauntlet`; copy anything newer into the checkout and commit it
   (`Gauntlet: bring in the changes made in the AddOns folder`). Show the owner the list before overwriting
   anything, and keep the old folder as `Gauntlet.bak` until they have played the new setup.
3. Replace it with the junction, in a terminal opened as administrator (WoW lives under Program Files):
   `mklink /J "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\Gauntlet" "<checkout>\fps-addon\Gauntlet"`
4. Tests need Python with `pip install lupa pytest` once.

## Every change
1. Make it, then run `python -m pytest -q tests` in `fps-addon/`. Red means it is not done.
2. Commit at once (other sessions and a full disk lose uncommitted work), on `addons-release`.
3. **The commit message is what guildies read** under "What's new" and in their update message. Write it for
   a player: `Gauntlet: bolts fly faster and pass through the first enemy`, not
   `Gauntlet: refactor projectile update loop`. The `Gauntlet: ` prefix is dropped when shown. A commit no
   player would notice (tests, notes) should say so plainly: `Gauntlet: tests for the door logic`.

## Releasing
- Releasing is `git push origin addons-release`. The bot checks every 10 minutes; guildies who opted in get one
  message a day at most, listing every change since their download.
- **Push when the owner says it works in game**: "good", "works", "ship it", "send it to the guild". If they
  have played it and sound happy but said none of those, ask once: "Send this to the guild?" Never push
  something they have not tried; never wait for them to type a command.
- Several fixes in one sitting: push once at the end, not after each.
- Something went out broken: fix forward with a new commit and push. Do not rewrite or force-push the branch:
  the bot and guildies' "you have the latest" depend on its history.

## Don'ts
- Never push to `main` and never force-push. `main` catches up from `addons-release` through an ordinary
  pull request, opened from the Forge (the owner's server) every week or so.
- Don't change `Gauntlet` from another branch or another machine: two places changing the add-on means one
  overwriting the other. If it happens, stop and tell the owner.
- `dist/` (the `.bat` installer) is built by `python build_installer.py`; only rebuild it when its own
  scripts change. Guildies get the add-on from the bot, not from the installer.
