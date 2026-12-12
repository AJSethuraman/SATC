"""No guild add-on may register a slash command the game already uses.

Craftwright registered "/cw" until 12 Dec 2026. In WoW Forever "/cw" is the game's own whisper (SLASH_WHISPER1), so
clicking a player's name typed "/cw Name" and the chat box read it as a Craftwright command: the whisper never
started. The game's list is game_slash_commands.txt, taken from the client's GlobalStrings (its header says where).

Run with: cd guild-addons && python -m pytest -q
"""
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from addons import ADDONS, REPO  # noqa: E402

GAME = {line.strip().lower() for line in (Path(__file__).with_name("game_slash_commands.txt")).read_text().splitlines()
        if line.strip() and not line.startswith("#")}

# SLASH_NAME1 = "/x"   and   SLASH_A1, SLASH_A2 = "/x", "/y"
ASSIGN = re.compile(r'^\s*((?:SLASH_\w+?\d+\s*,\s*)*SLASH_\w+?\d+)\s*=\s*(.+)$', re.M)


def registered(text):
    out = []
    for names, values in ASSIGN.findall(text):
        out += [v.lower() for v in re.findall(r'"(/[^"]+)"', values)]
    return out


def commands():
    found = {}
    for a in ADDONS:
        for lua in sorted((REPO / a.folder).glob("*.lua")):
            for c in registered(lua.read_text(encoding="utf-8", errors="replace")):
                found.setdefault(c, []).append(f"{a.name}/{lua.name}")
    return found


def test_the_game_list_is_read():
    assert len(GAME) > 600 and "/cw" in GAME and "/w" in GAME and "/reload" in GAME


def test_the_scan_finds_each_addons_commands():
    found = commands()
    for c in ("/craft", "/craftwright", "/mw", "/marketwright", "/dezz", "/ks", "/si", "/allatonce"):
        assert c in found, c
    assert registered('SLASH_X1 = "/cw"') == ["/cw"]
    assert registered('SLASH_A1, SLASH_A2 = "/a1", "/cw"') == ["/a1", "/cw"]


def test_no_addon_takes_a_game_command():
    taken = {c: where for c, where in commands().items() if c in GAME}
    assert not taken, f"these are the game's own commands: {taken}"


def test_every_listed_command_is_registered():
    found = commands()
    for a in ADDONS:
        assert a.command.lower() in found, (a.name, a.command)
        assert a.command.lower() not in GAME, (a.name, a.command)
