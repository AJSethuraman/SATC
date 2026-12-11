#!/usr/bin/env python3
"""Run every guild add-on's tests, the same way CI does (`pytest -q` in each add-on's folder).

    python guild-addons/run_tests.py                  all of them
    python guild-addons/run_tests.py marketwright     only the folders whose name contains the word
    python guild-addons/run_tests.py "Service Inviter"   the title works too; spaces and hyphens don't matter

Needs: pip install lupa pytest. Exit code 1 if any add-on fails.
The list is guild-addons/addons.json; a new add-on is added there. The list's own checks always run too.
"""
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from addons import ADDONS, REPO  # noqa: E402


def _plain(s):
    return s.lower().replace(" ", "").replace("-", "")


def main(argv):
    words = [_plain(w) for w in argv]
    folders = []
    for a in ADDONS:
        known = [_plain(a.tests), _plain(a.name), _plain(a.title)]
        if a.tests not in folders and (not argv or any(w and w in k for w in words for k in known)):
            folders.append(a.tests)
    if not folders:
        sys.exit("no add-on matches " + " ".join(argv))
    folders.append("guild-addons")  # the list itself: every entry is a real add-on with tests, CI and rules
    env = dict(os.environ, PYTHONUTF8="1")
    results = []
    for folder in folders:
        print("== " + folder, flush=True)
        r = subprocess.run([sys.executable, "-m", "pytest", "-q", "-p", "no:cacheprovider"],
                           cwd=os.path.join(REPO, folder), env=env, capture_output=True, text=True,
                           encoding="utf-8", errors="replace")
        summary = [l for l in r.stdout.splitlines() if " passed" in l or " failed" in l or " error" in l]
        if r.returncode != 0:
            print("\n".join(l for l in r.stdout.splitlines() if l.startswith(("FAILED", "ERROR", "E "))))
        if r.returncode != 0 and not summary:
            # pytest never got to its summary (not installed, a usage error, a crash): show what it did say
            for stream in (r.stdout, r.stderr):
                print("\n".join("   | " + l for l in (stream or "").splitlines()[-15:] if l.strip()))
        print("   " + (summary[-1] if summary else "no summary (exit %d)" % r.returncode))
        results.append((folder, r.returncode))
    bad = [f for f, code in results if code != 0]
    print("\nall green" if not bad else "\nRED: " + ", ".join(bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
