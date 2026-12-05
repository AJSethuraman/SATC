"""The guild's own WoW add-ons, handed out by /addons.

The copy guildies get is the one on the `addons-release` branch (REF), read straight from git: a patch is
released when it is pushed there (see fps-addon/CLAUDE.md), and the bot picks it up at its next fetch without a
restart. `main` catches up from that branch by pull request. The build label is git's own hash
of the add-on's folder, so the same files give the same build and any change gives a new one. With ref=None
the files are read from the folder on disk instead (tests, and a fallback if git is unavailable).

Which add-ons are offered: the two built in below, plus every entry of guild-addons/addons.json on the released
branch (LIST), re-read at each fetch. So a new guild add-on is offered once it is pushed there, with no restart.
That file is data (names and paths), checked entry by entry; an entry that fails a check is skipped and logged.
"""
from __future__ import annotations

import io
import json
import logging
import re
import subprocess
import tarfile
import zipfile
from dataclasses import dataclass
from pathlib import Path

log = logging.getLogger(__name__)

REPO = Path(__file__).resolve().parents[3]  # src/guildbot/addons.py -> the SATC repository root
REF = "origin/addons-release"               # what counts as released: pushed there when the owner says ship it
LIST = "guild-addons/addons.json"           # the guild add-ons on that branch (see guild-addons/CLAUDE.md there)
SHIPPED = {".lua", ".toc", ".xml", ".tga", ".blp", ".ogg", ".mp3", ".ttf"}  # what WoW loads; tests and notes stay


@dataclass(frozen=True)
class Addon:
    key: str
    title: str
    folder: str  # relative to the repository root; its last part is the folder name WoW needs
    blurb: str
    start: str  # what to type in game

    @property
    def name(self) -> str:
        return Path(self.folder).name


CATALOG = (
    Addon("gauntlet", "Gauntlet", "fps-addon/Gauntlet",
          "A first-person shooter inside WoW: five levels of rooms, keys and locked doors, four guns, a boss at the end.",
          "/gaunt"),
    Addon("dread", "Dread", "dread-addon/Dread",
          "An action RPG in a window (beta): play a Mage with a three-tree skill system, clear a moor of monsters, "
          "then the boss in its cave.",
          "/dread play"),
)
_listed: tuple[Addon, ...] = ()            # from LIST at the last successful refresh()


def _where(root, ref):
    """Defaults read at call time (so tests can point REPO and REF elsewhere): "released" means REF."""
    return (REPO if root is None else root), (REF if ref == "released" else ref)


def _git(root: Path | None, *args: str) -> bytes:
    root = REPO if root is None else root
    return subprocess.run(["git", "-C", str(root), *args], capture_output=True, check=True, timeout=120).stdout


_NAME = re.compile(r"[A-Za-z][A-Za-z0-9_]{0,40}")
_PART = re.compile(r"[A-Za-z0-9_.-]+")


def _from_entry(e: dict) -> Addon:
    """One addons.json entry as an Addon, or ValueError saying what is wrong with it."""
    name, title, folder, blurb, command = (e.get(k) for k in ("name", "title", "folder", "blurb", "command"))
    if not all(isinstance(v, str) and v.strip() for v in (name, title, folder, blurb, command)):
        raise ValueError("needs name, title, folder, blurb and command")
    if not _NAME.fullmatch(name):
        raise ValueError(f"name {name!r} is not a plain add-on folder name")
    parts = folder.split("/")
    if not all(_PART.fullmatch(p) and p not in (".", "..") for p in parts) or parts[-1] != name:
        raise ValueError(f"folder {folder!r} must be a plain path inside the repository ending in {name}")
    if not command.startswith("/"):
        raise ValueError(f"command {command!r} must start with /")
    return Addon(name.lower(), title.strip()[:80], folder, blurb.strip()[:300], command.strip()[:60])


def listed(root: Path | None = None, ref: str | None = "released") -> tuple[Addon, ...]:
    """The add-ons in LIST at ref (on disk with ref=None). A bad entry, or one reusing a built-in's key, is skipped."""
    root, ref = _where(root, ref)
    raw = (root / LIST).read_bytes() if ref is None else _git(root, "show", f"{ref}:{LIST}")
    out, keys = [], {a.key for a in CATALOG}
    for e in json.loads(raw.decode("utf-8")):
        try:
            a = _from_entry(e if isinstance(e, dict) else {})
        except ValueError as exc:
            log.warning("%s: skipping an entry: %s", LIST, exc)
            continue
        if a.key in keys:
            log.warning("%s: skipping %s: that name is already offered", LIST, a.key)
            continue
        keys.add(a.key)
        out.append(a)
    return tuple(out)


def refresh(root: Path | None = None, ref: str | None = "released") -> bool:
    """Re-read LIST. If it can't be read (not pushed yet, git trouble, bad JSON), keep the last good list."""
    global _listed
    try:
        _listed = listed(root, ref)
        return True
    except (subprocess.SubprocessError, OSError, ValueError) as exc:
        log.warning("couldn't read %s (keeping the last list of %d): %s", LIST, len(_listed), exc)
        return False


def catalog() -> tuple[Addon, ...]:
    """Every add-on /addons offers right now: the built-in ones, then the guild list."""
    return tuple(CATALOG) + _listed


def by_key(text: str | None) -> Addon | None:
    """The add-on a player picked or typed: its key or its title, in any case."""
    want = (text or "").strip().lower()
    return next((a for a in catalog() if want in (a.key, a.title.lower())), None)


def fetch(root: Path | None = None) -> None:
    """Bring REF up to date from GitHub. Moves only the remote branch, never the bot's own files."""
    root, ref = _where(root, "released")
    remote, branch = ref.split("/", 1)
    _git(root, "fetch", "-q", remote, branch)


def files(addon: Addon, root: Path | None = None, ref: str | None = "released") -> dict[str, bytes]:
    """{path inside the add-on folder: bytes}, only the kinds of file WoW loads."""
    root, ref = _where(root, ref)
    if ref is None:
        src = root / addon.folder
        found = {p.relative_to(src).as_posix(): p.read_bytes() for p in src.rglob("*") if p.is_file()}
    else:
        tar = tarfile.open(fileobj=io.BytesIO(_git(root, "archive", "--format=tar", f"{ref}:{addon.folder}")))
        found = {m.name: tar.extractfile(m).read() for m in tar.getmembers() if m.isfile()}
    found = {k: v for k, v in found.items() if Path(k).suffix.lower() in SHIPPED}
    if f"{addon.name}.toc" not in found:
        raise FileNotFoundError(f"{addon.title}: no {addon.name}.toc at {ref or 'the folder on disk'}")
    return found


def build_of(addon: Addon, root: Path | None = None, ref: str | None = "released") -> str:
    """Git's hash of the add-on folder at ref (on disk: a hash of its shipped files)."""
    root, ref = _where(root, ref)
    if ref is None:
        import hashlib
        h = hashlib.sha256()
        for k, v in sorted(files(addon, root, None).items()):
            h.update(k.encode() + b"\0" + v + b"\0")
        return h.hexdigest()[:7]
    return _git(root, "rev-parse", "--short=7", f"{ref}:{addon.folder}").decode().strip()


def pack(addon: Addon, root: Path | None = None, ref: str | None = "released") -> tuple[bytes, str]:
    """(zip bytes, build). The zip holds one top folder named as WoW expects, e.g. Gauntlet/Gauntlet.toc."""
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        for path, data in sorted(files(addon, root, ref).items()):
            info = zipfile.ZipInfo(f"{addon.name}/{path}", date_time=(2026, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(info, data)
    return buf.getvalue(), build_of(addon, root, ref)


def changes(addon: Addon, root: Path | None = None, ref: str = "released", since: str | None = None, limit: int = 5) -> list[str]:
    """The latest change notes for the add-on: 'YYYY-MM-DD what changed', newest first (after `since` if given)."""
    root, ref = _where(root, ref)
    args = ["log", f"-{limit}", "--format=%cs %s"] + ([f"--since={since}"] if since else []) + [ref, "--", addon.folder]
    lines = _git(root, *args).decode("utf-8", "replace").splitlines()
    out = []
    for line in lines:
        date, _, subject = line.partition(" ")
        for prefix in (f"{addon.title}: ", f"{addon.name}: "):    # "Gauntlet: fix x" reads as "fix x" under Gauntlet
            subject = subject.removeprefix(prefix)
        out.append(f"{date} {subject[:1].upper()}{subject[1:]}")
    return out


def toc(addon: Addon, root: Path | None = None, ref: str | None = "released") -> dict[str, str]:
    """The `## Key: value` lines of the add-on's .toc file (Interface, Title, Version...)."""
    text = files(addon, root, ref)[f"{addon.name}.toc"].decode("utf-8", "replace")
    out = {}
    for line in text.splitlines():
        if line.startswith("##") and ":" in line:
            k, v = line[2:].split(":", 1)
            out[k.strip()] = v.strip()
    return out


def install_steps(addon: Addon, interface: str | None) -> str:
    folder = addon.name
    steps = [
        "1. Quit WoW completely (new add-ons are only picked up when the game starts).",
        f"2. Unzip **{folder}.zip** into `World of Warcraft\\_forever_\\Interface\\AddOns\\`. "
        f"You should end up with `AddOns\\{folder}\\{folder}.toc`. If you see `AddOns\\{folder}\\{folder}\\`, "
        "move the inner folder up one level: that is the usual reason an add-on doesn't show.",
        f"3. Start WoW. At character select click **AddOns** and tick **{addon.title}**. If it says *out of date*, "
        "tick **Load out of date AddOns**.",
        f"4. In game type `{addon.start}`.",
        "**Updating:** quit WoW, delete the old folder, unzip the new one. Your saved progress is kept (it lives in WTF, not AddOns).",
    ]
    if interface:
        steps.append(f"-# Built for game version {interface}.")
    return "\n".join(steps)
