"""Marketwright's own Kit.lua (shared with Craftwright) is not a copy of the master yet (test_kit_copies.NOT_YET), so
nothing stopped the two growing apart function by function: a fix made in one was silently missing from the other.

Until Marketwright moves onto the master, every Kit function is in one of two lists here:

  SAME      word for word in both files. A change to one must be made in the other in the same sitting.
  DIFFERENT known to differ today, with what differs. Nothing may join this list without a reason written beside it,
            and a function that has been brought back in line must be moved to SAME so it stays there.

Functions only one file has are listed too, so a new one is a decision and not an accident.

Run with: cd guild-addons && python -m pytest -q
"""
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from addons import HERE, REPO  # noqa: E402

MASTER = HERE / "kit" / "Kit.lua"
MARKETWRIGHT = REPO / "craftwright-marketwright" / "Marketwright" / "Kit.lua"

SAME = {
    "Kit.Accent", "Kit.Border", "Kit.Check", "Kit.Derive", "Kit.Fill", "Kit.Glyph", "Kit.Ink", "Kit.Link",
    "Kit.MinimapButton", "Kit.Paint", "Kit.Section", "Kit.SetBorder", "Kit.ShowThemes", "Kit.SyncThemes", "Kit.Tex",
    "Kit.Text", "Kit.Tip", "Kit.Window",
}
DIFFERENT = {
    # text fitting: the master shrinks a point at a time to Kit.MIN_SIZE before cutting; Marketwright's cuts at once
    "Kit.Fit": "master shrinks before cutting; Marketwright's goes straight to '...'",
    "Kit.FitShrink": "follows Kit.Fit",
    "Kit.Width": "master is safe when GetFont or the width is not a number; Marketwright's is not",
    "Kit.Button": "master has the ghost and danger kinds",
    # where the theme is kept: the master asks its host (Kit.Bind), Marketwright's reads MarketwrightDB by name
    "Kit.Current": "host (Kit.Bind) against MarketwrightDB",
    "Kit.Load": "host (Kit.Bind) against MarketwrightDB",
    "Kit.SetTheme": "host (Kit.Bind) against MarketwrightDB",
    "Kit.OnTheme": "follows the theme store",
    "Kit.Repaint": "follows the theme store",
    "Kit.ThemesShown": "follows the theme picker's own frame",
}
MASTER_ONLY = {"Kit.Bind", "Kit.Confirm", "Kit.Tab"}
MARKETWRIGHT_ONLY = {"Kit.ScaleGrip"}  # wired to MarketwrightDB.scales by name


def functions(src):
    """each top-level `function Kit.X(...) ... end`, by name (its `end` is the first one at column 0)"""
    src = src.replace("\r\n", "\n")
    out = {}
    for m in re.finditer(r"^function (Kit[.:]\w+)\(", src, re.M):
        out[m.group(1)] = src[m.start():src.index("\nend\n", m.start()) + 4]
    return out


def drift(master_src, mw_src):
    """the complaints, as a list of lines; empty when the two files stand as the lists above say"""
    a, b = functions(master_src), functions(mw_src)
    said = SAME | set(DIFFERENT) | MASTER_ONLY | MARKETWRIGHT_ONLY
    bad = []
    for name in sorted((set(a) | set(b)) - said):
        bad.append(f"{name}: new, and in no list here. In both files word for word? Add it to SAME.")
    for name in sorted(said - set(a) - set(b)):
        bad.append(f"{name}: listed here but in neither file")
    for name in sorted(SAME):
        if name in a and name in b and a[name] != b[name]:
            bad.append(f"{name}: differs between guild-addons/kit/Kit.lua and Marketwright/Kit.lua. "
                       "Make the same change in both.")
        elif (name in a) != (name in b):
            bad.append(f"{name}: in one file only")
    for name in sorted(DIFFERENT):
        if name in a and name in b and a[name] == b[name]:
            bad.append(f"{name}: now the same in both. Move it from DIFFERENT to SAME so it stays that way.")
    for name in sorted(MASTER_ONLY):
        if name in b:
            bad.append(f"{name}: Marketwright has it now. Move it out of MASTER_ONLY.")
    for name in sorted(MARKETWRIGHT_ONLY):
        if name in a:
            bad.append(f"{name}: the master has it now. Move it out of MARKETWRIGHT_ONLY.")
    return bad


def _read(p):
    return p.read_text(encoding="utf-8")


def test_the_lists_do_not_overlap():
    groups = [SAME, set(DIFFERENT), MASTER_ONLY, MARKETWRIGHT_ONLY]
    assert sum(len(g) for g in groups) == len(set().union(*groups))
    assert all(why.strip() for why in DIFFERENT.values())


def test_shared_kit_functions_have_not_drifted_apart():
    bad = drift(_read(MASTER), _read(MARKETWRIGHT))
    assert not bad, "\n".join(bad)


def test_the_check_sees_a_one_sided_change():
    """the checker checked: change one shared function in one file only, and it must say which"""
    mw = _read(MARKETWRIGHT).replace("\r\n", "\n")
    body = functions(mw)["Kit.Tex"]
    bad = drift(_read(MASTER), mw.replace(body, body.replace('"BACKGROUND"', '"BORDER"')))
    assert len(bad) == 1 and bad[0].startswith("Kit.Tex: differs"), bad


def test_the_check_sees_a_new_function_and_a_healed_one():
    master = _read(MASTER).replace("\r\n", "\n")
    mw = _read(MARKETWRIGHT).replace("\r\n", "\n")
    bad = drift(master + "\nfunction Kit.Brand(x)\n  return x\nend\n", mw)
    assert bad == ["Kit.Brand: new, and in no list here. In both files word for word? Add it to SAME."], bad
    healed = mw.replace(functions(mw)["Kit.Width"], functions(master)["Kit.Width"])
    bad = drift(master, healed)
    assert len(bad) == 1 and bad[0].startswith("Kit.Width: now the same"), bad
