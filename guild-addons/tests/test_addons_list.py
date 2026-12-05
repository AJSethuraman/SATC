"""The add-on list is right: every entry points at a real add-on, with tests, CI and a pointer to the rules.

Run with: cd guild-addons && python -m pytest -q
"""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from addons import ADDONS, HERE, REPO  # noqa: E402

FIELDS = {"name", "title", "folder", "tests", "command", "blurb"}


def test_every_entry_has_exactly_the_fields_the_bot_reads():
    for entry in json.loads((HERE / "addons.json").read_text(encoding="utf-8")):
        assert set(entry) == FIELDS, entry.get("name")
        assert all(isinstance(v, str) and v.strip() for v in entry.values()), entry["name"]


def test_names_are_unique():
    names = [a.name.lower() for a in ADDONS]
    assert len(names) == len(set(names))


def test_each_folder_is_a_wow_addon_named_for_its_toc():
    for a in ADDONS:
        assert ".." not in a.folder and not a.folder.startswith("/"), a.name
        assert Path(a.folder).name == a.name, a.name
        assert (REPO / a.folder / f"{a.name}.toc").is_file(), a.name
        assert a.folder.startswith(a.tests + "/"), a.name


def test_each_addon_has_tests_ci_and_the_pointer_to_the_rules():
    ci = (REPO / ".github" / "ci" / "select_jobs.py").read_text(encoding="utf-8")
    for a in ADDONS:
        assert list((REPO / a.tests / "tests").glob("test_*.py")), f"{a.name}: no pytest file in {a.tests}/tests"
        assert f'"project": "{a.tests}"' in ci, f"{a.name}: {a.tests} is not in .github/ci/select_jobs.py"
        claude = REPO / a.tests / "CLAUDE.md"
        assert claude.is_file() and "guild-addons/CLAUDE.md" in claude.read_text(encoding="utf-8"), a.name


def test_the_command_is_one_the_addon_registers():
    for a in ADDONS:
        word = a.command.lstrip("/").split()[0].lower()
        lua = "\n".join(p.read_text(encoding="utf-8", errors="replace") for p in (REPO / a.folder).glob("*.lua"))
        slashes = {m.lower() for m in re.findall(r'SLASH_\w+\d\s*=\s*"/(\w+)"', lua)}
        assert word in slashes, f"{a.name}: {a.command} not among {sorted(slashes)}"
