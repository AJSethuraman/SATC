# Before a full release: a 5-minute check in game

Run this on your own character before tagging a full release (1.1.0, 1.2.0 and so on) and pushing it to the guild.
The tests can't see the game: this is the part only you can do. Each step says what a pass looks like. If a step
fails, stop and say which one and what you saw.

1. **`/reload`.**
   Pass: no error window and no red text in chat. The minimap buttons are there.

2. **Clear old errors so you only see new ones: `/mw errors clear`.**
   Pass: it says how many it cleared.

3. **Open the settings: `/mw` and `/craft settings`.**
   Pass: the version at the bottom of Marketwright's window is the one you're releasing. Every word fits its box,
   nothing is cut off with "..." and nothing runs past the edge.

4. **Open a profession window (any of yours), wait 5 seconds, then `/craft check`.**
   Pass: a line like "Tailoring, just now: 212 checked, all match the book". A few "differ" lines are worth a look
   but don't stop a release unless they are recipes you level with.

5. **Look at a route: `/craft`, pick a profession, read the Route list.**
   Pass: the steps make sense, the costs look like today's prices, and the big button names the next step.

6. **Open the auction house.**
   Pass: the scan bar shows above it and fills, or says when the next scan can start. The "At the auction house"
   list opens beside it.

7. **Buy one cheap thing** (a stack of thread, a few copper).
   Pass: it buys once, the gold you expect leaves, and nothing else is bought.

8. **`/mw errors`.**
   Pass: nothing with your name on it. Step 2 cleared yours, so anything under your name happened during this
   check: note it. Lines with only guildmates' names are from their copies (see below).

9. **`/mw log`, and scroll the last few lines.**
   Pass: no "error" lines from the last few minutes.

For DezzStreak, Service Inviter or All At Once, do steps 10 to 12 for the one you're releasing.

10. **`/reload`.**
    Pass: no error window and no red text in chat.

11. **Type its command on its own: `/dezz`, `/si` or `/allatonce`.**
    Pass: `/dezz` opens its settings window, `/si` opens its jobs window. All At Once has no window: `/allatonce`
    prints its help lines in chat. Every word fits its box.

12. **Check the version. Paste this, with the add-on's folder name (`DezzStreak`, `ServiceInviter` or `AllAtOnce`):**
    `/run print(((C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata)("DezzStreak", "Version"))`
    Pass: it prints the version you're releasing.

All steps pass: release it. On your own copy, `/mw errors` also shows what guildmates' copies have caught since the
last release, the same error from several people as one line.
