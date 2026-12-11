"""setup.ps1 runs under Windows PowerShell 5.1 with $ErrorActionPreference = 'Stop'. There, a program that writes to
its error stream while that stream is redirected (2>$null) stops the script. So the py launcher with no Python behind
it killed Setup before it could install Python, and a Tailscale warning made a signed-in PC look signed out.

The two functions are lifted out of setup.ps1 and run in the real powershell.exe against stand-in programs.

Run with: cd guild-addons && python -m pytest -q
"""
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

PS1 = Path(__file__).resolve().parents[1] / 'setup' / 'setup.ps1'
POWERSHELL = shutil.which('powershell.exe') if os.name == 'nt' else None
needs_powershell = pytest.mark.skipif(not POWERSHELL, reason='Windows PowerShell 5.1 is what Setup.bat runs')


def function(name):
    """the text of `function <name> ... }` in setup.ps1 (its closing brace is the first one at column 0)"""
    src = PS1.read_text(encoding='utf-8').replace('\r\n', '\n')
    m = re.search(r'^function ' + re.escape(name) + r'\b.*?^\}', src, re.M | re.S)
    assert m, name
    return m.group(0)


def run(tmp_path, body, path_dirs):
    script = tmp_path / 'probe.ps1'
    script.write_text("$ErrorActionPreference = 'Stop'\n" + body, encoding='utf-8')
    system = os.path.join(os.environ['SystemRoot'], 'System32')
    env = dict(os.environ, PATH=os.pathsep.join([str(d) for d in path_dirs] + [system]),
               LOCALAPPDATA=str(tmp_path / 'nothing-here'))
    return subprocess.run([POWERSHELL, '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File',
                           str(script)], env=env, capture_output=True, text=True, timeout=120)


def test_every_native_call_that_hides_its_errors_is_in_a_function_that_turns_stop_off():
    """runs everywhere: the rule the two fixes follow, so a third call can't bring the fault back"""
    src = PS1.read_text(encoding='utf-8').replace('\r\n', '\n')
    blocks = re.findall(r'^function .*?^\}', src, re.M | re.S)
    outside = src
    for b in blocks:
        outside = outside.replace(b, '')
    assert '2>$null' not in outside, 'a 2>$null outside a function: under Stop it throws in PowerShell 5.1'
    for b in blocks:
        if '2>$null' in b:
            assert "$ErrorActionPreference = 'Continue'" in b, b.splitlines()[0]
            assert b.index("$ErrorActionPreference = 'Continue'") < b.index('2>$null'), b.splitlines()[0]


@needs_powershell
def test_a_py_launcher_with_no_python_behind_it_means_no_python_not_a_crash(tmp_path):
    bin_ = tmp_path / 'bin'
    bin_.mkdir()
    (bin_ / 'py.cmd').write_text('@echo No suitable Python runtime found 1>&2\r\n@exit /b 103\r\n')
    r = run(tmp_path, function('Find-Python') + "\n$p = Find-Python\nif ($null -eq $p) { 'NONE' } else { \"GOT $p\" }\n",
            [bin_])
    assert r.stdout.strip() == 'NONE', (r.stdout, r.stderr)
    assert r.returncode == 0, r.stderr


@needs_powershell
def test_a_working_py_launcher_is_still_found(tmp_path):
    bin_ = tmp_path / 'bin'
    bin_.mkdir()
    (bin_ / 'py.cmd').write_text('@echo a note on the error stream 1>&2\r\n@echo C:\\Stand\\In\\python.exe\r\n')
    r = run(tmp_path, function('Find-Python') + "\n$p = Find-Python\n\"GOT $p\"\n", [bin_])
    assert r.stdout.strip() == 'GOT C:\\Stand\\In\\python.exe', (r.stdout, r.stderr)


@needs_powershell
def test_a_tailscale_warning_does_not_make_a_signed_in_pc_look_signed_out(tmp_path):
    fake = tmp_path / 'tailscale.cmd'
    fake.write_text('@echo Warning: client version differs 1>&2\r\n@echo {"BackendState": "Running"}\r\n')
    r = run(tmp_path, "$tailscale = '" + str(fake) + "'\n" + function('Get-TailscaleState')
            + "\n\"STATE=$(Get-TailscaleState)\"\n", [])
    assert r.stdout.strip() == 'STATE=Running', (r.stdout, r.stderr)


@needs_powershell
def test_tailscale_not_answering_is_still_no_state(tmp_path):
    fake = tmp_path / 'tailscale.cmd'
    fake.write_text('@echo failed to connect to local tailscaled 1>&2\r\n@exit /b 1\r\n')
    r = run(tmp_path, "$tailscale = '" + str(fake) + "'\n" + function('Get-TailscaleState')
            + "\n\"STATE=$(Get-TailscaleState)\"\n", [])
    assert r.stdout.strip() == 'STATE=', (r.stdout, r.stderr)
    assert r.returncode == 0, r.stderr
