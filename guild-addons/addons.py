"""The guild's add-ons, read from addons.json. Everything here (tests runner, AddOns links, checks) reads this.

addons.json is the list, kept as plain data because the guild bot reads it too, straight from the addons-release
branch: a new add-on is one more entry there, and /addons offers it after the next push, with no bot restart.
See guild-addons/CLAUDE.md, "Adding an add-on".
"""
import json
from dataclasses import dataclass
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent


@dataclass(frozen=True)
class Addon:
    name: str     # the folder WoW loads, the .toc's name, and a commit prefix ("Marketwright: ...")
    title: str    # what players see ("Service Inviter"); also accepted as the commit prefix
    folder: str   # where that folder lives in the repository; its last part is `name`
    tests: str    # where `pytest -q` runs its tests
    command: str  # what a player types in game
    blurb: str    # one line for a player


ADDONS = tuple(Addon(**entry) for entry in json.loads((HERE / "addons.json").read_text(encoding="utf-8")))
BY_NAME = {a.name.lower(): a for a in ADDONS}
