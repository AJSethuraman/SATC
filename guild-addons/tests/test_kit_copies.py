"""The shared UI kit: one master copy (guild-addons/kit/Kit.lua), and a byte-for-byte copy in each add-on that uses it.

A copy that drifts is an add-on that looks or behaves differently from the others without anyone deciding so. Change
the master, then copy it into every add-on listed in COPIES (a kit change is the one commit that may touch several).

Marketwright and Craftwright share Marketwright/Kit.lua, which the master was made from. It is wired to Marketwright
by name, so it is not a copy yet; until it is, its theme list must still match the master's word for word.

Run with: cd guild-addons && python -m pytest -q
"""
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from addons import ADDONS, HERE, REPO  # noqa: E402

MASTER = HERE / "kit" / "Kit.lua"

# the add-ons carrying a copy of the master, by name in addons.json
COPIES = {"DezzStreak", "ServiceInviter"}
# not on the master yet, and why
NOT_YET = {
    "Marketwright": "its own Kit.lua, the master's source; still wired to Marketwright by name",
    "Craftwright": "uses Marketwright's kit (it needs Marketwright loaded)",
    "AllAtOnce": "no window of its own",
}


def test_every_addon_is_either_on_the_kit_or_says_why_not():
    names = {a.name for a in ADDONS}
    assert COPIES <= names, COPIES - names
    assert not (COPIES & set(NOT_YET)), COPIES & set(NOT_YET)
    missing = names - COPIES - set(NOT_YET)
    assert not missing, f"new add-on(s) {missing}: give them the kit (COPIES) or say why not (NOT_YET)"


def _lf(data):
    return data.replace(bytes([13, 10]), bytes([10]))


def test_each_copy_is_the_master_byte_for_byte():
    # line endings aside: git may write either on checkout, and the game reads both
    master = _lf(MASTER.read_bytes())
    for a in ADDONS:
        if a.name not in COPIES:
            continue
        copy = REPO / a.folder / "Kit.lua"
        assert copy.is_file(), f"{a.name}: no Kit.lua (copy {MASTER.relative_to(REPO)} into {a.folder})"
        assert _lf(copy.read_bytes()) == master, (
            f"{a.name}'s Kit.lua has drifted from the master. Change guild-addons/kit/Kit.lua, then copy it over.")


def test_each_copy_loads_before_the_addon_uses_it():
    for a in ADDONS:
        if a.name not in COPIES:
            continue
        files = [l.strip() for l in (REPO / a.folder / f"{a.name}.toc").read_text(encoding="utf-8").splitlines()
                 if l.strip() and not l.startswith("#")]
        assert files and files[0] == "Kit.lua", f"{a.name}.toc must list Kit.lua first: {files}"


def _block(src, start):
    """the Lua table literal assigned at `start` (e.g. 'Kit.THEMES = {'), whitespace-insensitive"""
    i = src.index(start)
    depth, j = 0, src.index("{", i)
    for k in range(j, len(src)):
        depth += {"{": 1, "}": -1}.get(src[k], 0)
        if depth == 0:
            return re.sub(r"\s+", " ", src[j:k + 1])
    raise AssertionError(start)


def test_the_master_offers_exactly_marketwrights_themes():
    """The owner's picks of 5 Dec 2026 live in two places until Marketwright moves onto the master."""
    master = MASTER.read_text(encoding="utf-8")
    mw = (REPO / "craftwright-marketwright" / "Marketwright" / "Kit.lua").read_text(encoding="utf-8")
    for start in ("Kit.THEMES = {", "Kit.RENAMED = {", "Kit.CHIPS_MAIN = {", "Kit.CHIPS_ACCENT = {"):
        assert _block(master, start) == _block(mw, start), start
    assert 'Kit.DEFAULT = "Forge"' in master and 'Kit.DEFAULT = "Forge"' in mw


def test_the_theme_list_is_the_one_the_owner_picked():
    names = re.findall(r'\{ name = "([^"]+)"', _block(MASTER.read_text(encoding="utf-8"), "Kit.THEMES = {"))
    assert names == ["Forge", "Oxblood and sand", "Slate and ice", "Ink and violet", "Jade", "Midnight", "Sunset",
                     "Aurora", "Champagne", "Noir"]


def test_the_master_names_no_addon():
    src = MASTER.read_text(encoding="utf-8")
    code = "\n".join(l.split("--")[0] for l in src.splitlines())
    for a in ADDONS:
        assert a.name not in code, f"the master kit names {a.name} in code; add-ons bind through Kit.Bind"
