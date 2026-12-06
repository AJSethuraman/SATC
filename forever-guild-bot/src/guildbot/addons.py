"""The guild's own WoW add-ons, handed out by /addons.

The copy guildies get is the one on the `addons-release` branch (REF), read straight from git: a patch is
released when it is pushed there (see fps-addon/CLAUDE.md), and the bot picks it up at its next fetch without a
restart. `main` catches up from that branch by pull request. The build label is git's own hash
of the add-on's folder, so the same files give the same build and any change gives a new one. With ref=None
the files are read from the folder on disk instead (tests, and a fallback if git is unavailable).

Which add-ons are offered: every entry of guild-addons/addons.json on the released branch (LIST), re-read at
each fetch. So a new guild add-on is offered once it is pushed there, with no restart.
That file is data (names and paths), checked entry by entry; an entry that fails a check is skipped and logged.

Two tracks (the owner, 6 Dec 2026: make sure changes work in game before a full release). The release track is
REF, what everyone gets. The test track is TEST_REF (`addons-test`), pushed to first: a guildie who opted in gets an
add-on from there when that branch carries a newer copy of it than release does (`newer_on_test`), and the released
copy otherwise. Players see the `.toc`'s `## Version`. Release-track players are messaged about full releases only:
the newest `<Name>-x.y.0` tag reachable from REF (`full_release`); testers about any change on their track.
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
TEST_REF = "origin/addons-test"             # the test track: pushed there first, for guildies who opted in to test
RELEASE, TEST = "release", "test"           # track names, as stored with each download
TRACK_REF = {RELEASE: "released", TEST: "testing"}
LIST ="guild-addons/addons.json"           # the guild add-ons on that branch (see guild-addons/CLAUDE.md there)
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


# Add-ons offered whatever the guild list says. None: the owner, 5 Dec 2026, "i said do not share dread or
# gauntlet". Everything /addons offers comes from guild-addons/addons.json on the released branch.
CATALOG: tuple[Addon, ...] = ()
_listed: tuple[Addon, ...] = ()            # from LIST at the last successful refresh()
_listed_test: tuple[Addon, ...] = ()       # from LIST on TEST_REF: add-ons only testers are offered yet


def _where(root, ref):
    """Defaults read at call time (so tests can point REPO, REF and TEST_REF elsewhere): "released" means REF,
    "testing" means TEST_REF."""
    return (REPO if root is None else root), {"released": REF, "testing": TEST_REF}.get(ref, ref)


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


def refresh(root: Path | None = None, ref: str | None = "released", test_ref: str = "testing") -> bool:
    """Re-read LIST on both tracks. If the released one can't be read (not pushed yet, git trouble, bad JSON), keep
    the last good list and return False. No test branch means no test-only add-ons."""
    global _listed, _listed_test
    ok = True
    try:
        _listed = listed(root, ref)
    except (subprocess.SubprocessError, OSError, ValueError) as exc:
        log.warning("couldn't read %s (keeping the last list of %d): %s", LIST, len(_listed), exc)
        ok = False
    try:
        _listed_test = listed(root, test_ref) if exists(root, test_ref) else ()
    except (subprocess.SubprocessError, OSError, ValueError) as exc:
        log.warning("couldn't read %s on the test track (keeping the last): %s", LIST, exc)
    return ok


def catalog(testing: bool = False) -> tuple[Addon, ...]:
    """Every add-on /addons offers right now: the built-in ones, then the guild list. A tester is also offered
    add-ons that so far are listed only on the test track."""
    out = tuple(CATALOG) + _listed
    if testing:
        keys = {a.key for a in out}
        out += tuple(a for a in _listed_test if a.key not in keys)
    return out


def by_key(text: str | None) -> Addon | None:
    """The add-on a player picked or typed: its key or its title, in any case (either track's list)."""
    want = (text or "").strip().lower()
    return next((a for a in catalog(testing=True) if want in (a.key, a.title.lower())), None)


def exists(root: Path | None = None, ref: str = "testing") -> bool:
    """Whether ref names a commit here (the test branch exists only once the owner has pushed to it)."""
    root, ref = _where(root, ref)
    return subprocess.run(["git", "-C", str(root), "rev-parse", "--verify", "-q", f"{ref}^{{commit}}"],
                          capture_output=True, timeout=120).returncode == 0


def heads(root: Path | None = None) -> tuple[str, str]:
    """The commits the two tracks point at now ("" for one that isn't there): what a track decision depends on."""
    root = REPO if root is None else root
    out = []
    for ref in (REF, TEST_REF):
        p = subprocess.run(["git", "-C", str(root), "rev-parse", "--verify", "-q", f"{ref}^{{commit}}"],
                           capture_output=True, timeout=120)
        out.append(p.stdout.decode().strip() if p.returncode == 0 else "")
    return out[0], out[1]


def fetch(root: Path | None = None) -> None:
    """Bring both tracks and the version tags up to date from GitHub. Moves only remote branches and tags, never
    the bot's own files. Raises only if the release branch can't be fetched; the rest is logged."""
    root, ref = _where(root, "released")
    remote, branch = ref.split("/", 1)
    _git(root, "fetch", "-q", remote, branch)
    try:            # a plain branch fetch brings no tags; forced, because a launch tag has been moved once
        _git(root, "fetch", "-q", remote, "+refs/tags/*:refs/tags/*")
    except subprocess.SubprocessError as exc:
        log.warning("couldn't fetch the add-on version tags: %s", exc)
    t_remote, t_branch = TEST_REF.split("/", 1)
    try:
        _git(root, "fetch", "-q", t_remote, t_branch)
    except subprocess.SubprocessError as exc:
        gone = subprocess.run(["git", "-C", str(root), "ls-remote", "--exit-code", t_remote, f"refs/heads/{t_branch}"],
                              capture_output=True, timeout=120).returncode == 2
        if gone:        # deleted on GitHub (or never pushed): testers get the released copies again
            subprocess.run(["git", "-C", str(root), "update-ref", "-d", f"refs/remotes/{TEST_REF}"],
                           capture_output=True, timeout=120)
        else:
            log.warning("couldn't fetch the test track (keeping the last fetched): %s", exc)


def _last(root: Path, ref: str, folder: str) -> str:
    """The newest commit on ref that changed folder, or "" if none did."""
    return _git(root, "log", "-1", "--format=%H", ref, "--", folder).decode().strip()


def newer_on_test(addon: Addon, root: Path | None = None) -> bool:
    """Whether the test track carries a newer copy of this add-on than release does: its files differ there, and
    the release copy's last change is already in the test branch. A test branch left behind (release was pushed
    past it, or fixed directly) is not ahead until release is merged into it, so testers never get an older copy
    than everyone else."""
    root = REPO if root is None else root
    if not exists(root, "testing") or not _last(root, TEST_REF, addon.folder):
        return False
    r = _last(root, REF, addon.folder) if exists(root, "released") else ""
    if not r:
        return True                                         # only on the test track so far
    if build_of(addon, root, "testing") == build_of(addon, root, "released"):
        return False
    return subprocess.run(["git", "-C", str(root), "merge-base", "--is-ancestor", r, TEST_REF],
                          capture_output=True, timeout=120).returncode == 0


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


_VERSION = re.compile(r"(\d+)\.(\d+)\.(\d+)")


def version_key(text: str | None) -> tuple[int, int, int] | None:
    """"1.1.0" as (1, 1, 0) for comparing, or None if it isn't a version number."""
    m = _VERSION.fullmatch((text or "").strip())
    return (int(m[1]), int(m[2]), int(m[3])) if m else None


@dataclass(frozen=True)
class FullRelease:
    tag: str                  # e.g. Marketwright-1.1.0
    version: str              # 1.1.0
    notes: list               # the tag's message, one line each: what's new since the last full release
    builds: tuple             # the add-on folder's hash at the tag and at every release commit built on top of it


def full_release(addon: Addon, root: Path | None = None, ref: str = "released") -> FullRelease | None:
    """The newest full release of the add-on that is out: the highest `<Name>-x.y.0` tag reachable from ref (a tag
    pushed with the test branch counts only once release has it). None if it has never had one."""
    root, ref = _where(root, ref)
    pat = re.compile(rf"{re.escape(addon.name)}-(\d+)\.(\d+)\.0")
    tags = _git(root, "tag", "--merged", ref, "--list", f"{addon.name}-*").decode().split()
    best = max((((int(m[1]), int(m[2])), t) for t in tags if (m := pat.fullmatch(t))), default=None)
    if best is None:
        return None
    tag = best[1]
    commit = _git(root, "rev-parse", f"{tag}^{{commit}}").decode().strip()
    # Only commits descended from the tagged one: a side branch forked before the release and merged after it
    # brings commits into the range that never had the release (Codex, PR #500). Every such commit, not only
    # those that changed the folder, so a merge's own result is counted whatever git's history simplification does.
    later = _git(root, "rev-list", "--ancestry-path", f"{commit}..{ref}").decode().split()
    found = subprocess.run(["git", "-C", str(root), "cat-file", "--batch-check"], capture_output=True, check=True,
                           timeout=120, input="".join(f"{c}:{addon.folder}\n" for c in (commit, *later)).encode())
    builds = tuple(dict.fromkeys(line.split()[0] for line in found.stdout.decode().splitlines()
                                 if line.split()[1:2] == ["tree"]))
    kind, _, text = _git(root, "for-each-ref", "--format=%(objecttype)%00%(contents)",
                         f"refs/tags/{tag}").decode("utf-8", "replace").partition("\0")
    notes = []
    if kind.strip() == "tag":                                  # an annotated tag: its message is the what's new
        for line in text.split("-----BEGIN PGP SIGNATURE-----")[0].splitlines():
            line = line.strip().lstrip("-*").strip()
            if line:
                notes.append(line)
    return FullRelease(tag, f"{best[0][0]}.{best[0][1]}.0", notes, builds)


def has_release(full: FullRelease, build: str | None, version: str | None) -> bool:
    """Whether someone who took `build` (labelled `version`) already has this full release: their copy is the
    tagged one or a later release-branch one, or (a test copy, say) its version is at least the release's."""
    if build and any(b.startswith(build) for b in full.builds):
        return True
    mine = version_key(version)
    return mine is not None and mine >= version_key(full.version)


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
