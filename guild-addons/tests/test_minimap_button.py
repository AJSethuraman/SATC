"""The minimap button is a neat circle, drawn the way the game draws its own: the round dark disc, the gold ring and
the round glow, all art that is already a circle.

Until 7 Dec 2026 it was coloured squares cut round with a mask (TempPortraitAlphaMask), which the game doesn't always
apply, so the buttons could show as squares. The owner: "Re design the map symbols to be neat circular symbols which
is the norm anyway". How it looks is checked in the game; this keeps the square-and-mask way from coming back.

Run with: cd guild-addons && python -m pytest -q
"""
import re
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]
MASTER = HERE / "kit" / "Kit.lua"
ROUND_ART = [
    r'"Interface\\Minimap\\UI-Minimap-Background"',  # as written in the Lua, backslashes doubled
    r'"Interface\\Minimap\\MiniMap-TrackingBorder"',  # as written in the Lua, backslashes doubled
    r'"Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight"',  # as written in the Lua, backslashes doubled
]


def _button():
    s = MASTER.read_text(encoding="utf-8").replace("\r\n", "\n")
    m = re.search(r"\nfunction Kit\.MinimapButton\(o\)\n(.*?)\nend\n", s, re.S)
    assert m, "Kit.MinimapButton is missing from the master kit"
    return m.group(1)


def test_it_is_drawn_on_the_games_round_art():
    body = _button()
    for art in ROUND_ART:
        assert art in body, f"the minimap button no longer uses {art}"


def test_nothing_in_it_is_a_square_cut_round():
    body = _button()
    assert "SetMask" not in body and "TempPortraitAlphaMask" not in body
    assert "SetColorTexture" not in body and "Kit.Tex(" not in body and "Kit.Fill(" not in body


def test_the_letter_sits_on_the_disc():
    body = _button()
    assert re.search(r'SetPoint\("CENTER", b\.bg, "CENTER"', body), "the letter isn't centred on the round disc"
