# WoW addon design principles (from the DezzStreak redesign)

Hand this to the agent redesigning another addon. Apply it to the addon's existing features. Do not add or restore features the owner removed.

## Working rules

1. Read the current file from disk before every edit. Another agent may have saved since you last looked. If the file changed, rebase your work on the new copy. Never write back an older copy.
2. Back up the original first (`Addon.lua.pre-redesign.bak`) and keep saved settings working. Defaults only fill missing values, so old saves carry over.
3. Do not remove features or settings during a redesign. If the owner removed something on purpose, never put it back.
4. Apply changes directly to the addon. Do not leave a mockup for someone else to implement.
5. Finish the whole job. Test it, deploy it, then report. Do not hand work back.
6. Keep replies short and plain. No em dashes.

## Layout and text

7. Text must fit inside its button or box. Every label gets a max width and shrinks to fit (a `Fit` helper that lowers the font size until the text fits). Check this on every page.
8. Nothing may run off screen or past the footer. Add up the vertical space of every page before adding a control.
9. Keep each label to one line. Shorten the words before shrinking the font.
10. Group related controls under small muted section labels (for example "ON SCREEN" and "SOUND AND CHAT"). Do not leave one long grid of 12 loose checkboxes.
11. Use the empty space. A side rail with only tabs wastes room, so put a live score panel under the tabs.
12. Use short, plain labels. "Group" beats "Group chat (auto)".

## Visual style

13. Flat and sleek: solid dark panels, 1px hairline borders at low white opacity, one 3px accent bar. No Blizzard backdrops or gold frames.
14. Use a tight type scale. One condensed font for big numbers and titles, one for body text, small muted caps for section labels.
15. Large numbers carry the meaning (streak, bests). Labels stay small and muted.
16. Build one small UI kit and reuse it everywhere: flat button, tab, checkbox, number field, text field, slider, label. Every window then looks consistent.
17. Show state clearly. A selected button is filled with the accent color, with dark ink-colored text on it.

## Color system

18. A theme is two colors: a MAIN color (only its hue and tint are used, for the dark backgrounds) and an ACCENT (the highlight). Everything else is derived from those two.
19. Derive five surface levels from the main color at fixed lightness: window, rail, card, raised control, and ink (text on accent). Keep the tint low so the backgrounds read as near neutral dark.
20. Keep every surface and accent in the theme table. No hardcoded colors in the UI code. Every colored element registers a repaint function so a theme switch repaints everything at once.
21. Ship about 10 considered themes, each with its own character (for example navy with amber, plum with coral). Cut the plain ones. Soften neon accents into cleaner jewel tones.
22. Offer a Custom theme: two hex fields (main and accent) plus a row of quick-pick color chips for each. It applies instantly. A bad hex is rejected and the old color is restored. Lift very dark accents so they stay readable.
23. Map removed theme names to the nearest current one so old saves do not break.

## Things players actually use

24. A master ON/OFF switch in the settings header, `/addon on|off|toggle`, and a minimap button. Left click opens settings, right click toggles on/off, shift click previews, drag moves it around the edge. The tooltip shows the key numbers and click hints. Add a checkbox and a slash command to hide the button.
25. Test buttons that preview everything without sending real chat messages.
26. Reset buttons that say exactly what they keep ("Reset session" keeps all-time stats).
27. Keep chat and channel options simple. A channel is one "Send to" button row (Yell, Say, Group, Raid warning, Guild), not a separate tab with its own custom messages.
28. Always show the session number and the all-time number side by side.

## Performance and safety

29. Do not poll all 40 nameplate slots every half second. Ask for the plates that exist.
30. Do nothing in per-frame handlers when the feature is off. Return early before allocating any closures.
31. Lua allows 200 local variables per chunk. Large addons hit it. Put new self-contained features in `(function() ... end)()` or in a global table.
32. Guard every API that may be missing (`Minimap`, `C_NamePlate`, `GetMinimapShape`) and wrap risky calls in `pcall`.
33. Throttle anything that sends chat (guild posts 4 seconds apart). Yell and Say need a key press or click, so queue them and cap the queue.

## How to test without the game

34. Run the addon in a fake WoW API (Lua with stub frames). Load the file, build every window, trigger every handler, click every button, switch every theme, and simulate kills. Fix every error before deploying.
35. Say plainly that this test cannot show how it looks. Ask the owner to name any tab or theme that looks wrong.

## Deploy checklist

- Re-stage the live file and confirm its modified time has not changed.
- Commit with the modified-time guard so a newer save is never overwritten.
- Confirm the final size and that the new strings are present in the deployed file.
- Tell the owner to type `/reload`.
