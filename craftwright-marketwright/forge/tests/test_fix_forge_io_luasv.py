"""Names that start like a number, the infinities a Windows build writes, and a file cut off part way."""
import math

import pytest

import fixtures as fx  # noqa: F401  (the path)
import luasv


def test_a_name_starting_inf_or_nan_is_a_name():
    assert luasv.loads('X = { info = 2, nancy = 3, inf_x = 4, }') == {'X': {'info': 2, 'nancy': 3, 'inf_x': 4}}
    assert luasv.loads('nanDB = 3\ninfoDB = { 1, }') == {'nanDB': 3, 'infoDB': {1: 1}}


def test_inf_and_nan_alone_are_still_numbers():
    t = luasv.loads('X = { inf, -inf, nan, ["a"] = inf, }')['X']
    assert t[1] == math.inf and t[2] == -math.inf and math.isnan(t[3]) and t['a'] == math.inf


def test_the_windows_spellings_are_read():
    t = luasv.loads('X = { 1.#INF, -1.#INF, -1.#IND, 1.#QNAN, ["n"] = 1.#INF, 7, }')['X']
    assert t[1] == math.inf and t[2] == -math.inf and math.isnan(t[3]) and math.isnan(t[4])
    assert t['n'] == math.inf and t[5] == 7


@pytest.mark.parametrize('text', ['X = {', 'X = { ["a"] = ', 'X = { ["a"', 'X = { 1, { 2,', 'X =', 'X = { ["a"] = 1'])
def test_a_file_cut_off_is_a_parse_error(text):
    with pytest.raises(luasv.ParseError):
        luasv.loads(text)
