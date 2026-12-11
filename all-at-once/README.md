# All At Once

Hold Alt (or Ctrl or Shift: `/allatonce key ctrl`) and right-click an item:

- at a vendor, every stack of it in your bags is sold (never an epic or better);
- at the bank, a bag item: every stack goes into the bank; a bank item: every stack comes out;
- at the guild bank, a bag item: every stack goes into the tab on screen; a guild bank item: every stack of it on
  that tab comes out.

`/allatonce log` shows what it did, in a box you can copy from. `/allatonce debug` turns debug lines on or off.

## How it works, and the gotchas

- **The click is caught twice.** Alt, Ctrl and Shift clicks are "modified clicks", so the game may never call
  `UseContainerItem` for them. All At Once notes what the tooltip shows when the right button goes down
  (`GLOBAL_MOUSE_DOWN`) and acts at the button-up. A plain use that does reach `UseContainerItem` is hooked too.
- **Moving items isn't protected**, so the later stacks go on a timer, a few at a time, each checked to have
  landed. A move that doesn't land is sent again (up to 4 times) and then counted as failed. A bag stack that is
  still locked is still with the server, so it is waited for up to 10 seconds before it is sent again.
- **Guild bank deposits go strictly one at a time**, each after the tab has refreshed: the game picks the target
  slot from its own copy of the tab, and a stale copy sends two deposits to the same slot.
- **A withdrawal has landed when the bag count rises**, which comes faster than the guild bank's own copy.
  The clicked stack is sent first. With no room in the bags the run stops with "No room." instead of sending
  every stack to be refused.

## Tests

`python -m pytest -q` here. `tests/game.py` is a small stand-in game (bags, bank, one guild tab, a vendor) that
runs the real `AllAtOnce/AllAtOnce.lua` in Lua 5.1 through lupa. A right-click is played the way the game does it:
tooltip, button down, button up. `tests/test_adversarial_findings.py` lays a closer copy of the game over it: moves
land late with the stack locked meanwhile, a soul bag or quiver refuses the item, a guild stack can be stuck.
