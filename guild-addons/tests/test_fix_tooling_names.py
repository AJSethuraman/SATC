"""run_tests.py and link_addons.ps1 take an add-on by the name a person types: its folder name, its title ("Service
Inviter") or its tests folder. A name that matches nothing says so and fails; link_addons.ps1 used to print nothing
and exit 0, which read as success. run_tests.py also shows why a folder went red when pytest itself could not run.

Nothing here links anything: link_addons.ps1 is only ever run with a name that is not an add-on, or with a stand-in
python that lists none.

Run with: cd guild-addons && python -m pytest -q
"""
import os
import shutil
import subprocess
import sys
import types
from pathlib import Path

import pytest

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE))
import run_tests  # noqa: E402

POWERSHELL = shutil.which('powershell.exe') if os.name == 'nt' else None
needs_powershell = pytest.mark.skipif(not POWERSHELL, reason='link_addons.ps1 is run with Windows PowerShell')


@pytest.fixture
def ran(monkeypatch):
    """run_tests.main with pytest stood in for: returns the folders it would have run, in order"""
    answer = types.SimpleNamespace(returncode=0, stdout='3 passed in 0.01s\n', stderr='')
    folders = []

    def fake(cmd, cwd=None, **kw):
        folders.append(Path(cwd).name)
        return answer

    monkeypatch.setattr(run_tests.subprocess, 'run', fake)
    return folders, answer


@pytest.mark.parametrize('typed, folder', [
    (['Service Inviter'], 'service-inviter'),
    (['service', 'inviter'], 'service-inviter'),
    (['ServiceInviter'], 'service-inviter'),
    (['service-inviter'], 'service-inviter'),
    (['All At Once'], 'all-at-once'),
    (['allatonce'], 'all-at-once'),
    (['DezzStreak'], 'dezzstreak'),
    (['marketwright'], 'craftwright-marketwright'),
    (['Craftwright'], 'craftwright-marketwright'),
])
def test_an_addon_is_found_by_title_name_or_folder(ran, typed, folder):
    folders, _ = ran
    assert run_tests.main(typed) == 0
    if typed == ['service', 'inviter']:
        assert folder in folders
    else:
        assert folders == [folder, 'guild-addons']


def test_no_words_still_runs_every_folder_once(ran):
    folders, _ = ran
    assert run_tests.main([]) == 0
    assert folders == ['craftwright-marketwright', 'dezzstreak', 'service-inviter', 'all-at-once', 'guild-addons']


@pytest.mark.parametrize('typed', [['nosuchaddon'], ['-'], [' ']])
def test_a_word_that_matches_nothing_still_fails(ran, typed):
    folders, _ = ran
    with pytest.raises(SystemExit) as e:
        run_tests.main(typed)
    assert 'no add-on matches' in str(e.value)
    assert folders == []


def test_a_run_with_no_summary_shows_what_pytest_said(ran, capsys):
    _, answer = ran
    answer.returncode, answer.stdout = 1, ''
    answer.stderr = 'C:\\Python\\python.exe: No module named pytest\n'
    assert run_tests.main(['dezzstreak']) == 1
    out = capsys.readouterr().out
    assert 'No module named pytest' in out
    assert 'no summary (exit 1)' in out and 'RED: dezzstreak' in out


def test_a_crash_before_the_summary_shows_the_end_of_both_streams(ran, capsys):
    _, answer = ran
    answer.returncode = 4
    answer.stdout = '\n'.join('line %d' % i for i in range(40)) + '\nImportError while loading conftest\n'
    answer.stderr = 'ERROR: usage: pytest [options]\n'
    assert run_tests.main(['dezzstreak']) == 1
    out = capsys.readouterr().out
    assert 'ImportError while loading conftest' in out and 'usage: pytest' in out
    assert 'line 39' in out and 'line 5\n' not in out  # the end of it, not all of it


def test_a_green_run_stays_quiet(ran, capsys):
    _, answer = ran
    answer.stderr = 'some warning on the error stream\n'
    assert run_tests.main(['dezzstreak']) == 0
    out = capsys.readouterr().out
    assert 'some warning' not in out and 'all green' in out


def test_an_ordinary_failure_is_not_printed_twice(ran, capsys):
    _, answer = ran
    answer.returncode = 1
    answer.stdout = 'E   assert 1 == 2\nFAILED tests/test_x.py::test_y - assert 1 == 2\n1 failed, 2 passed in 0.1s\n'
    assert run_tests.main(['dezzstreak']) == 1
    out = capsys.readouterr().out
    assert out.count('FAILED tests/test_x.py::test_y') == 2  # once for each folder run: the add-on's and the list's
    assert '   | ' not in out


def link(tmp_path, *names, path_first=None):
    env = dict(os.environ)
    if path_first:
        env['PATH'] = str(path_first) + os.pathsep + env['PATH']
    return subprocess.run([POWERSHELL, '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File',
                           str(HERE / 'link_addons.ps1'), *names], env=env, capture_output=True, text=True,
                          timeout=120, cwd=str(tmp_path))


@needs_powershell
def test_linking_a_name_that_is_no_addon_says_so_and_fails(tmp_path):
    r = link(tmp_path, 'NoSuchAddon')
    assert 'no add-on named NoSuchAddon' in r.stdout, (r.stdout, r.stderr)
    assert r.returncode == 1
    assert 'linked' not in r.stdout


@needs_powershell
def test_every_wrong_name_is_listed(tmp_path):
    r = link(tmp_path, 'NoSuchAddon', 'Nor This One', 'Third,Fourth')
    assert 'no add-on named Third' in r.stdout and 'no add-on named Fourth' in r.stdout, r.stdout
    assert 'no add-on named NoSuchAddon' in r.stdout and 'no add-on named Nor This One' in r.stdout, r.stdout
    assert r.returncode == 1


@needs_powershell
def test_linking_fails_when_the_list_cannot_be_read(tmp_path):
    bin_ = tmp_path / 'bin'
    bin_.mkdir()
    (bin_ / 'python.cmd').write_text('@exit /b 1\r\n')
    r = link(tmp_path, path_first=bin_)
    assert 'could not read the add-on list' in r.stdout, (r.stdout, r.stderr)
    assert r.returncode == 1


def test_link_addons_matches_names_the_way_run_tests_does():
    """runs everywhere: the title is accepted, and an unmatched name is an error"""
    src = (HERE / 'link_addons.ps1').read_text(encoding='utf-8')
    assert 'no add-on named' in src and 'a.title' in src


def test_a_title_unlike_the_folder_name_still_finds_it(ran, monkeypatch):
    folders, _ = ran
    one = run_tests.ADDONS[0]
    monkeypatch.setattr(run_tests, 'ADDONS', (type(one)(name='Zq', title='Big Ledger', folder='zq/Zq', tests='zq',
                                                         command='/zq', blurb='x'),))
    assert run_tests.main(['big ledger']) == 0
    assert folders == ['zq', 'guild-addons']
