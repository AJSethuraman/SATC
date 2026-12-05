"""The guild's own WoW add-ons, handed out by /addons.

Each add-on is zipped from its folder in this repository when someone asks for it, so a guildie always gets the
copy the bot is running beside. The zip is built the same way every time (sorted names, fixed dates), so its hash
is a fair "build" label: the same files give the same build, and any change gives a new one.
"""
from __future__ import annotations

import hashlib
import io
import zipfile
from dataclasses import dataclass
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]  # src/guildbot/addons.py -> the SATC repository root
SHIPPED = {".lua", ".toc", ".xml", ".tga", ".blp", ".ogg", ".mp3", ".ttf"}  # what WoW loads; tests and notes stay


@dataclass(frozen=True)
class Addon:
    key: str
    title: str
    folder: str  # relative to the repository root; its last part is the folder name WoW needs
    blurb: str
    start: str  # what to type in game


CATALOG = (
    Addon("gauntlet", "Gauntlet", "fps-addon/Gauntlet",
          "A first-person shooter inside WoW: five levels of rooms, keys and locked doors, four guns, a boss at the end.",
          "/gaunt"),
    Addon("dread", "Dread", "dread-addon/Dread",
          "An action RPG in a window (beta): play a Mage with a three-tree skill system, clear a moor of monsters, "
          "then the boss in its cave.",
          "/dread play"),
)
BY_KEY = {a.key: a for a in CATALOG}


def toc(addon: Addon, root: Path = REPO) -> dict[str, str]:
    """The `## Key: value` lines of the add-on's .toc file (Interface, Title, Version...)."""
    path = root / addon.folder / (Path(addon.folder).name + ".toc")
    out = {}
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if line.startswith("##") and ":" in line:
            k, v = line[2:].split(":", 1)
            out[k.strip()] = v.strip()
    return out


def pack(addon: Addon, root: Path = REPO) -> tuple[bytes, str]:
    """(zip bytes, build label). The zip holds one top folder named as WoW expects, e.g. Gauntlet/Gauntlet.toc."""
    src = root / addon.folder
    name = src.name
    files = sorted(p for p in src.rglob("*") if p.is_file() and p.suffix.lower() in SHIPPED)
    if not any(p.suffix.lower() == ".toc" for p in files):
        raise FileNotFoundError(f"{addon.title}: no .toc file in {src}")
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        for p in files:
            info = zipfile.ZipInfo(f"{name}/{p.relative_to(src).as_posix()}", date_time=(2026, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(info, p.read_bytes())
    digest = hashlib.sha256()
    for p in files:
        digest.update(p.relative_to(src).as_posix().encode() + b"\0" + p.read_bytes() + b"\0")
    return buf.getvalue(), digest.hexdigest()[:7]


def install_steps(addon: Addon, interface: str | None) -> str:
    folder = Path(addon.folder).name
    steps = [
        "1. Quit WoW completely (new add-ons are only picked up when the game starts).",
        f"2. Unzip **{folder}.zip** into `World of Warcraft\\_forever_\\Interface\\AddOns\\`. "
        f"You should end up with `AddOns\\{folder}\\{folder}.toc`. If you see `AddOns\\{folder}\\{folder}\\`, "
        "move the inner folder up one level: that is the usual reason an add-on doesn't show.",
        f"3. Start WoW. At character select click **AddOns** and tick **{addon.title}**. If it says *out of date*, "
        "tick **Load out of date AddOns**.",
        f"4. In game type `{addon.start}`.",
    ]
    if interface:
        steps.append(f"-# Built for game version {interface}.")
    return "\n".join(steps)
