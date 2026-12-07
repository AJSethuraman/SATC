"""guild-addons/setup: the package a new gaming PC runs. Built with make_setup.py, unzipped, and setup_gamepc.py run
from inside it against a stand-in WoW folder, a stand-in Tailscale and a stand-in PowerShell.

Run with: cd guild-addons && python -m pytest -q
"""
import io
import json
import os
import sys
import zipfile
from pathlib import Path

import pytest

SETUP = Path(__file__).resolve().parents[1] / 'setup'
sys.path.insert(0, str(SETUP))
import make_setup  # noqa: E402

ADDONS = [a['name'] for a in json.loads((SETUP.parent / 'addons.json').read_text(encoding='utf-8'))]


@pytest.fixture
def pkg(tmp_path):
    out = tmp_path / 'MarketwrightSetup.zip'
    names = make_setup.build(str(out), worktree=True)
    with zipfile.ZipFile(out) as z:
        z.extractall(tmp_path / 'unzipped')
    return tmp_path / 'unzipped' / 'MarketwrightSetup', names, out


def fresh_setup(pkg_dir):
    """setup_gamepc as it runs from the unzipped package, its forge\\ first on the path."""
    for m in ('setup_gamepc', 'gamepc', 'link', 'brain', 'analyze'):
        sys.modules.pop(m, None)
    sys.path.insert(0, str(pkg_dir))
    try:
        import setup_gamepc
    finally:
        sys.path.remove(str(pkg_dir))
    return setup_gamepc


def test_the_package_holds_every_addon_the_setup_and_the_link(pkg):
    d, names, _ = pkg
    for a in ADDONS:
        assert (d / 'AddOns' / a / (a + '.toc')).exists(), a
    for f in ('Setup.bat', 'setup.ps1', 'setup_gamepc.py', 'forge/gamepc.py', 'forge/link.py', 'forge/brain.py',
              'forge/analyze.py', 'forge/export.py'):
        assert (d / f).exists(), f
    assert not any(n.endswith('.bak') or '/tests/' in n for n in names)
    # nothing that signs: the Forge's code and jobs stay on the owner's PC
    assert not any(Path(n).name in ('remote.py', 'signing.py', 'key') for n in names)


def test_batch_files_have_windows_line_ends(pkg):
    d, _, _ = pkg
    for f in ('Setup.bat', 'setup.ps1'):
        b = (d / f).read_bytes()
        assert b.count(b'\n') == b.count(b'\r\n') > 3, f


def test_refuses_a_key(tmp_path, monkeypatch):
    real = make_setup._from_disk
    monkeypatch.setattr(make_setup, '_from_disk', lambda paths: {**real(paths),
                                                                'craftwright-marketwright/Marketwright/forge.key': b'x'})
    with pytest.raises(SystemExit, match='key'):
        make_setup.build(str(tmp_path / 'x.zip'), worktree=True)


def test_from_head_builds(tmp_path):
    # what ships is what is committed: the same add-ons, whatever is on disk
    names = make_setup.build(str(tmp_path / 'head.zip'))
    assert {n.split('/')[2] for n in names if n.split('/')[1] == 'AddOns'} == set(ADDONS)


def make_wow(root):
    wow = root / 'World of Warcraft' / '_forever_'
    (wow / 'Interface' / 'AddOns').mkdir(parents=True)
    (wow / 'Wow.exe').write_bytes(b'')
    return wow


class Tailscale:
    def __init__(self, state='Running', forge=True, targets=None):
        self.st = {'BackendState': state, 'Self': {'DNSName': 'New-PC.tail1.ts.net.'},
                   'Peer': {'a': {'DNSName': 'satc-forge.tail1.ts.net.', 'Online': True}} if forge else {}}
        self.t = {'satc-forge': ''} if targets is None else targets

    def status(self):
        return self.st

    def targets(self):
        return self.t

    # the real readers of what Tailscale says, from the package's own link.py
    def me(self, st):
        import link
        return link.me(st)

    def peer(self, st, name):
        import link
        return link.peer(st, name)


class PowerShell:
    def __init__(self, state='Running', code=0):
        self.scripts, self.state, self.code = [], state, code

    def __call__(self, cmd, **kw):
        self.scripts.append(cmd[-1])
        return type('R', (), {'returncode': self.code, 'stdout': self.state + '\n', 'stderr': 'Access is denied.'})()


def run_setup(pkg_dir, tmp_path, argv=(), ts=None, ps=None, answers=()):
    sg = fresh_setup(pkg_dir)
    sys.path.insert(0, str(pkg_dir / 'forge'))
    said = []
    sg.say = lambda m='': said.append(m)
    answers = list(answers)
    code = sg.main(list(argv), link=ts or Tailscale(), run=ps or PowerShell(), ask=lambda p: answers.pop(0),
                   drives=[str(tmp_path / 'C')], home=str(tmp_path / 'home'), python=str(tmp_path / 'py' / 'python.exe'))
    sys.path.remove(str(pkg_dir / 'forge'))
    return code, '\n'.join(said)


def test_setup_end_to_end(pkg, tmp_path):
    d, _, _ = pkg
    wow = make_wow(tmp_path / 'C' / 'Program Files (x86)')
    old = wow / 'Interface' / 'AddOns' / 'Marketwright'
    old.mkdir()
    (old / 'old.lua').write_text('old')
    ps = PowerShell()
    code, out = run_setup(d, tmp_path, ps=ps)
    assert code == 0, out
    for a in ADDONS:
        assert (wow / 'Interface' / 'AddOns' / a / (a + '.toc')).exists(), a
    assert not (wow / 'Interface' / 'AddOns' / 'Marketwright' / 'old.lua').exists()
    backups = list((wow / 'Interface' / 'AddOns-backup').glob('*/Marketwright/old.lua'))
    assert len(backups) == 1, "the old copy kept, out of the game's sight"
    assert (tmp_path / 'home' / 'gamepc.py').exists() and (tmp_path / 'home' / 'analyze.py').exists()
    assert 'collector = true' in (wow / 'Interface' / 'AddOns' / 'MarketwrightBrain' / 'Brain.lua').read_text()
    # the task: watches every account, names this PC, runs from the copied link, survives a laptop on battery
    s = ps.scripts[0]
    assert "Register-ScheduledTask -TaskName 'Marketwright to Forge'" in s and '-Force' in s
    assert '--me new-pc' in s and '--forge satc-forge' in s and '--account' not in s
    assert '"%s"' % (tmp_path / 'home' / 'gamepc.py') in s and '--wow "%s"' % wow in s
    assert '-AllowStartIfOnBatteries' in s and 'ExecutionTimeLimit ([TimeSpan]::Zero)' in s
    assert '-User "$env:USERDOMAIN\\$env:USERNAME"' in s
    assert 'Start WoW, log in, and type /reload once' in out
    # again: safe, the add-ons updated and the same task replaced
    code, out = run_setup(d, tmp_path, ps=ps)
    assert code == 0 and 'already on' in out and len(ps.scripts) == 2


def test_setup_leaves_a_linked_addon_alone(pkg, tmp_path):
    d, _, _ = pkg
    wow = make_wow(tmp_path / 'C' / 'Program Files (x86)')
    sg = fresh_setup(d)
    target = tmp_path / 'checkout' / 'Marketwright'
    target.mkdir(parents=True)
    (target / 'mine.lua').write_text('mine')
    live = wow / 'Interface' / 'AddOns' / 'Marketwright'
    try:
        os.symlink(target, live, target_is_directory=True)
    except OSError:
        import subprocess
        if subprocess.run(['cmd', '/c', 'mklink', '/J', str(live), str(target)], capture_output=True).returncode:
            pytest.skip('cannot make a link here')
    done = dict(sg.install_addons(str(d), str(wow)))
    assert 'left alone' in done['Marketwright'] and (target / 'mine.lua').exists()
    assert not (target / 'Marketwright.toc').exists(), "nothing written into the checkout"


def test_setup_asks_where_wow_is(pkg, tmp_path):
    d, _, _ = pkg
    wow = make_wow(tmp_path / 'Elsewhere')
    code, out = run_setup(d, tmp_path, answers=['"%s"' % wow.parent])
    assert code == 0 and str(wow) in out
    code, out = run_setup(d, tmp_path, answers=['C:\\nowhere'])
    assert code == 1 and '--wow' in out


def test_setup_without_tailscale_signed_in_does_the_addons_and_says_what_is_left(pkg, tmp_path):
    d, _, _ = pkg
    wow = make_wow(tmp_path / 'C' / 'Program Files (x86)')
    ps = PowerShell()
    code, out = run_setup(d, tmp_path, ts=Tailscale(state='NeedsLogin'), ps=ps)
    assert code == 1 and "isn't signed in" in out and 'Not finished' in out
    assert (wow / 'Interface' / 'AddOns' / 'Craftwright' / 'Craftwright.toc').exists()
    assert ps.scripts == [], 'no task until Tailscale can name this PC'


@pytest.mark.parametrize('ts, says', [
    (Tailscale(forge=False), "can't see satc-forge"),
    (Tailscale(targets={}), 'Turn on Send Files'),
])
def test_setup_says_what_is_wrong_with_the_forge(pkg, tmp_path, ts, says):
    d, _, _ = pkg
    make_wow(tmp_path / 'C' / 'Program Files (x86)')
    code, out = run_setup(d, tmp_path, ts=ts)
    assert code == 1 and says in out, out


def test_the_forge_switched_off_is_a_note_not_a_failure(pkg, tmp_path):
    d, _, _ = pkg
    make_wow(tmp_path / 'C' / 'Program Files (x86)')
    ps = PowerShell()
    code, out = run_setup(d, tmp_path, ts=Tailscale(targets={'satc-forge': 'offline; last seen 2h ago'}), ps=ps)
    assert code == 0 and 'satc-forge is offline' in out and len(ps.scripts) == 1, out


def test_setup_says_when_the_task_fails(pkg, tmp_path):
    d, _, _ = pkg
    make_wow(tmp_path / 'C' / 'Program Files (x86)')
    code, out = run_setup(d, tmp_path, ps=PowerShell(code=1))
    assert code == 1 and 'Access is denied' in out
    code, out = run_setup(d, tmp_path, ps=PowerShell(state='Ready'))
    assert code == 1 and 'Ready, not running' in out


def test_quoting_for_powershell():
    sg = fresh_setup(SETUP)
    assert sg.ps_quote("C:\\Users\\O'Neil") == "'C:\\Users\\O''Neil'"
