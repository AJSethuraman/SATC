"""The Lua suite under pytest, so CI and the guild add-ons runner can run it like every other add-on.

Each file in tests/SUITE.txt runs once in Lua 5.1 (the game's) and once in the newest Lua lupa has, through
run_tests.run, the same function `python run_tests.py` uses. A file fails on any FAIL, RED, ERROR or OVERFLOW line.
"""
import os
import sys

import pytest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT)
import run_tests  # noqa: E402

with open(os.path.join(ROOT, "tests", "SUITE.txt"), encoding="utf-8") as f:
    SUITE = [line.strip() for line in f if line.strip()]
RUNTIMES = run_tests.runtimes()


@pytest.mark.parametrize("label,mod", RUNTIMES, ids=[label for label, _ in RUNTIMES])
@pytest.mark.parametrize("test", SUITE)
def test_lua_file(test, label, mod):
    bad, _ = run_tests.run(mod, test)
    assert not bad, "\n".join(bad[:12])
