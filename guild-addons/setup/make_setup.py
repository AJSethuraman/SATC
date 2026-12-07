"""Builds MarketwrightSetup.zip: everything a new gaming PC needs, run with Setup.bat inside it.

    python guild-addons/setup/make_setup.py [--out MarketwrightSetup.zip] [--worktree]

From what is committed on this branch (HEAD), so a half-finished edit never ships; --worktree takes the files as
they are on disk instead (the tests use it). The zip holds one folder, MarketwrightSetup\\:

    Setup.bat, setup.ps1, setup_gamepc.py    the setup (setup_gamepc.py says what it does)
    AddOns\\<Name>\\                            every add-on in guild-addons/addons.json
    forge\\                                    the Forge link: gamepc.py and what it reads

No key goes in it: the gaming PC only sends saved files and takes brains, which needs no key. Sending the Forge
code or jobs (remote.py) stays on the owner's own PC.
"""
import argparse
import io
import json
import os
import subprocess
import sys
import tarfile
import zipfile

SETUP = os.path.dirname(os.path.abspath(__file__))
GUILD = os.path.dirname(SETUP)
REPO = os.path.dirname(GUILD)
TOP = 'MarketwrightSetup'
SETUP_FILES = ('Setup.bat', 'setup.ps1', 'setup_gamepc.py')
LINK_FILES = ('gamepc.py', 'link.py', 'brain.py', 'analyze.py', 'export.py')
CRLF = ('.bat', '.ps1')          # cmd.exe misreads a .bat with bare LF line ends
NEVER = ('key', '.key', '.pem')  # a name ending so is refused, whatever it is


def wanted():
    """[(path in the repository, path in the zip under TOP)] for every file, folders as prefixes."""
    addons = json.loads(open(os.path.join(GUILD, 'addons.json'), encoding='utf-8').read())
    out = [('guild-addons/setup/' + f, f) for f in SETUP_FILES]
    out += [('craftwright-marketwright/forge/' + f, 'forge/' + f) for f in LINK_FILES]
    out += [(a['folder'] + '/', 'AddOns/' + a['name'] + '/') for a in addons]
    return out


def _from_head(paths):
    """{repository path: bytes} for every file under paths, as committed at HEAD."""
    tar = subprocess.run(['git', 'archive', '--format=tar', 'HEAD', '--'] + paths, cwd=REPO, capture_output=True)
    if tar.returncode != 0:
        raise SystemExit('git archive: %s' % tar.stderr.decode(errors='replace').strip())
    files = {}
    with tarfile.open(fileobj=io.BytesIO(tar.stdout)) as t:
        for m in t.getmembers():
            if m.isfile():
                files[m.name] = t.extractfile(m).read()
    return files


def _from_disk(paths):
    files = {}
    for p in paths:
        full = os.path.join(REPO, p)
        if os.path.isfile(full):
            files[p] = open(full, 'rb').read()
            continue
        for root, _, names in os.walk(full):
            for n in names:
                f = os.path.join(root, n)
                files[os.path.relpath(f, REPO).replace(os.sep, '/')] = open(f, 'rb').read()
    return files


def build(out, worktree=False):
    """Writes the zip. Returns the names in it."""
    pairs = wanted()
    files = (_from_disk if worktree else _from_head)([src for src, _ in pairs])
    entries = {}
    for src, dest in pairs:
        if src.endswith('/'):
            got = {p: b for p, b in files.items() if p.startswith(src)}
            if not got:
                raise SystemExit('nothing at %s' % src)
            for p, b in got.items():
                rel = p[len(src):]
                if rel.endswith('.bak') or '/.' in '/' + rel:
                    continue
                entries[dest + rel] = b
        else:
            if src not in files:
                raise SystemExit('missing %s (committed?)' % src)
            entries[dest] = files[src]
    for name in entries:
        if name.lower().endswith(NEVER) or os.path.basename(name).lower() == 'key':
            raise SystemExit('refusing to package %s: it looks like a key' % name)
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
        for name in sorted(entries):
            data = entries[name]
            if name.endswith(CRLF):
                data = data.replace(b'\r\n', b'\n').replace(b'\n', b'\r\n')
            z.writestr(TOP + '/' + name, data)
    return sorted(TOP + '/' + n for n in entries)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--out', default='MarketwrightSetup.zip')
    ap.add_argument('--worktree', action='store_true', help='the files on disk, not what is committed')
    a = ap.parse_args(argv)
    names = build(a.out, a.worktree)
    addons = sorted({n.split('/')[2] for n in names if n.split('/')[1] == 'AddOns'})
    print('%s: %d files; add-ons %s' % (a.out, len(names), ', '.join(addons)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
