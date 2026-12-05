"""The guild's add-ons: one line each. Everything else (tests runner, AddOns links, checks) reads this list.

A new add-on is one more Addon(...) here; see guild-addons/CLAUDE.md, "Adding an add-on".
"""
from dataclasses import dataclass
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


@dataclass(frozen=True)
class Addon:
    name: str    # the folder WoW loads, and the commit prefix ("Marketwright: ...")
    folder: str  # where that folder lives in the repository
    tests: str   # where `pytest -q` runs its tests
    command: str  # what a player types in game
    blurb: str   # one line for a player


ADDONS = (
    Addon("Marketwright", "craftwright-marketwright/Marketwright", "craftwright-marketwright", "/mw",
          "Auction house scans, prices in tooltips, sales counting, and prices shared with the guild."),
    Addon("Craftwright", "craftwright-marketwright/Craftwright", "craftwright-marketwright", "/cw",
          "Plans your profession leveling and finds crafts that make money. Needs Marketwright and Hammerprice."),
    Addon("DezzStreak", "dezzstreak/DezzStreak", "dezzstreak", "/dezz",
          "PvP kill streaks: announces your streak, tracks bests, and shows nearby enemies."),
    Addon("ServiceInviter", "service-inviter/ServiceInviter", "service-inviter", "/si",
          "Sells summons and blessings: finds buyers in chat, invites them, and tracks each one to paid."),
)
BY_NAME = {a.name.lower(): a for a in ADDONS}
