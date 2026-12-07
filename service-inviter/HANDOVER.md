# Service Inviter: hand-over (6 Dec 2026)

**Version 1.0.0**, the first official release (versions before it, up to 3.9.34, were its own count). The source
is in the repository `ajsethuraman/satc`, folder `service-inviter/`, on the branch `addons-release`; how it is
changed and released is `guild-addons/CLAUDE.md`. What 1.0.0 changed: the last section of `docs/DESIGN.md`.

## Where things are

- **The addon:** `ServiceInviter/ServiceInviter.lua` (most of it) and `ServiceInviter/Services.lua`, after
  `ServiceInviter/Kit.lua`, the guild add-ons' shared kit (a copy of `guild-addons/kit/Kit.lua`: change the master).
- **The installer:** `Install-ServiceInviter.bat` is **built** from the source by `python build.py`.
  Never edit it by hand.
- **Tests:** `pytest -q`, 498 tests, offline (Lua 5.1 through `lupa`, the game faked in
  `tests/stubs.lua`).
- **Layout photos:** `python tools/layout/check.py` draws every window from the real code. Run it
  after any change to a window.
- **Why things are the way they are:** `docs/DESIGN.md`, one section per version, each quoting the
  owner.

## Each release, the owner's way

1. Bump `## Version` in `ServiceInviter/ServiceInviter.toc` and line 1 of `ServiceInviter.lua`.
2. Run `python build.py`, then `pytest -q`.
3. Add a section to `docs/DESIGN.md`.
4. Commit and push.
5. Send the owner `Install-ServiceInviter-X.Y.Z.zip` holding the `.bat`.

## Rules the owner set

- **No fixed text to customers.** Every customer message comes from an editable box.
- **Blessings are never charged for.**
- **Only a whisper invites by itself.** A buyer in a channel gets an Asked row with an Invite
  button.
- **One price per city in every channel.** The cheapest rival anywhere sets it, and a whisper gets
  it too.
- **The ad never switches itself off.** It reports problems and keeps going.
- **The guild is the team.** One point of contact does all the talking.

## Gotchas that cost real time

- **A lone `|` in anything sent to chat makes the game drop the line silently.** `Jobs.ChatSafe`
  doubles every bar. This was why no ad posted for days.
- **A secure (protected) button inside a window protects the whole window.** In combat the window
  then can't hide, move or switch tabs. The Setup window must have none.
- **Lua's 200-local limit.** Put new helpers on `Jobs.*`. Code early in the file can't see locals
  defined later.
- **The test stubs return functions for missing fields.** Use `rawget` to test whether a field
  exists.

## Still open (not confirmed in the game)

- **The main window's Post ad button (secure macro).** It never posted before the bar fix (3.9.22)
  and hasn't been confirmed since. The Setup tab's Post ad button is a plain one (3.9.27).
- **"Ad off: no lock" with Yeet Lock in the group.** 3.9.34 names the reason for each warlock, but
  we're still waiting on what it says.
- **The regulars line (3.9.30/3.9.31).** It should go to the group, as a raid warning when you're
  leader or assist, and never in a whisper. Not yet seen in the game.
- **Offered, not built:** teammates' copies sharing the rival ads they hear, so the whole team
  holds one price.
