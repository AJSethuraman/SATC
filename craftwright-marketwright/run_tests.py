#!/usr/bin/env python3
"""Runs the Craftwright and Marketwright tests in a fake WoW API (tests/stubs.lua), in Lua 5.1 (the game's) and in
the newest Lua lupa has. Needs: pip install lupa

    python3 run_tests.py                 every test in tests/SUITE.txt
    python3 run_tests.py unit_flips.lua  one test

A test prints a line ending in OK when it passes, and FAIL lines when it doesn't; the adversarial suites print
FINDING ...: GREEN, RED or BROKEN (RED and BROKEN fail). Exit code 1 on any failure.
"""
import importlib
import os
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))
TESTS = os.path.join(ROOT, "tests")


def runtimes():
    out = []
    for name in ("lupa.lua51", "lupa"):
        try:
            out.append((name, importlib.import_module(name)))
        except ImportError:
            pass
    if not out:
        sys.exit("needs lupa: pip install lupa")
    return out


def run(mod, test):
    lua = mod.LuaRuntime()
    lua.execute('TEST_ROOT = %r ADDON_ROOT = %r MW_ROOT = %r' % (
        TESTS, os.path.join(ROOT, "Craftwright"), os.path.join(ROOT, "Marketwright")))
    lines = []
    lua.globals().print = lambda *a: lines.append(" ".join(str(x) for x in a))
    # tests/stubs.lua replaces print with one that writes through io.write, so catch that too: until 5 Dec 2026
    # a test's FAIL lines went straight to the screen and the file still counted as passing
    written = []
    lua.globals().io.write = lambda *a: written.append("".join(str(x) for x in a))
    try:
        lua.execute('dofile(%r)' % os.path.join(TESTS, test))
    except Exception as e:  # a Lua error is a failure
        lines.append("ERROR " + str(e).splitlines()[0])
    lines += "".join(written).splitlines()
    # a finding whose own setup didn't hold (BROKEN) proves nothing either way, so it isn't a pass: until 6 Dec 2026
    # it counted as one, and the check that a step's tooltip gives one answer had quietly stopped checking
    bad = [l for l in lines if "FAIL" in l or ": RED" in l or ": BROKEN" in l or l.startswith("ERROR")
           or "OVERFLOW" in l]
    return bad, [l for l in lines if l.endswith(" OK") or "DONE" in l]


def main():
    names = sys.argv[1:] or [l.strip() for l in open(os.path.join(TESTS, "SUITE.txt")) if l.strip()]
    failed = 0
    for label, mod in runtimes():
        version = mod.LuaRuntime().eval("_VERSION")
        n_ok = 0
        for t in names:
            bad, ok = run(mod, t)
            if bad:
                failed += 1
                print("%s %s:" % (version, t))
                for l in bad[:12]:
                    print("   " + l)
            else:
                n_ok += 1
        print("%s: %d of %d test files pass" % (version, n_ok, len(names)))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
