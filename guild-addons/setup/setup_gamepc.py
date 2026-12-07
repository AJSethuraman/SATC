"""Sets up a gaming PC: the guild add-ons in the game, and the link that sends Marketwright's saved file to the Forge.
Setup.bat runs it, after making sure Python and Tailscale are installed and Tailscale is signed in.

    python setup_gamepc.py [--wow "D:\\Games\\World of Warcraft\\_forever_"] [--forge satc-forge] [--no-task]

It runs from the folder make_setup.py builds (AddOns\\, forge\\ and this file side by side), and:

  1. finds WoW Forever (a _forever_ folder holding Wow.exe), or asks where it is
  2. puts every add-on in Interface\\AddOns. A copy already there is moved to Interface\\AddOns-backup\\<time> first;
     one linked to a checkout (the owner's own PC) is left alone. Saved settings live in WTF and aren't touched
  3. copies the Forge link (gamepc.py and what it reads) to %LOCALAPPDATA%\\Marketwright\\gamepc
  4. checks Tailscale is signed in and can send files to the Forge
  5. puts in the starter brain, which turns on recording for the Forge
  6. registers "Marketwright to Forge" to run at every Windows sign-in, watching every WoW account, and starts it

Running it again is safe: it updates the add-ons and the link, and replaces the task with the same one.
"""
import argparse
import os
import shutil
import string
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
TASK = 'Marketwright to Forge'
LINK_FILES = ('gamepc.py', 'link.py', 'brain.py', 'analyze.py', 'export.py')


def say(msg=''):
    print(msg, flush=True)


# 1. the game -------------------------------------------------------------------------------------------------------

def candidates(drives=None):
    drives = drives if drives is not None else [d + ':\\' for d in string.ascii_uppercase if os.path.exists(d + ':\\')]
    out = []
    for d in drives:
        for base in ('Program Files (x86)', 'Program Files', 'Games', ''):
            out.append(os.path.join(d, base, 'World of Warcraft', '_forever_'))
    return out


def is_wow(folder):
    return bool(folder) and os.path.isfile(os.path.join(folder, 'Wow.exe'))


def find_wow(given=None, drives=None, ask=input):
    """The _forever_ folder. Given, found, or asked for; None when there's none."""
    if given:
        folder = given.strip().strip('"')
        if os.path.basename(folder.rstrip('\\/')).lower() == 'world of warcraft':
            folder = os.path.join(folder, '_forever_')
        return folder if is_wow(folder) else None
    found = [c for c in candidates(drives) if is_wow(c)]
    if found:
        return found[0]
    say("I couldn't find WoW Forever. Paste the path to its _forever_ folder (the one with Wow.exe in it):")
    return find_wow(ask('> ') or 'none', drives=[])


# 2. the add-ons ----------------------------------------------------------------------------------------------------

def is_link(path):
    """A junction or symlink: the owner's PC, where AddOns points at the checkout. Never replaced."""
    if os.path.islink(path):
        return True
    isjunction = getattr(os.path, 'isjunction', None)
    if isjunction:
        return isjunction(path)
    try:
        return bool(os.readlink(path))
    except (OSError, ValueError, AttributeError):
        return False


def install_addons(pkg, wow, now=None):
    """Every add-on in pkg\\AddOns into the game. Returns [(name, what happened)]."""
    src = os.path.join(pkg, 'AddOns')
    dest = os.path.join(wow, 'Interface', 'AddOns')
    os.makedirs(dest, exist_ok=True)
    backup = os.path.join(wow, 'Interface', 'AddOns-backup', time.strftime('%Y-%m-%d-%H%M%S', time.localtime(now)))
    done = []
    for name in sorted(os.listdir(src)):
        if not os.path.isfile(os.path.join(src, name, name + '.toc')):
            continue
        live = os.path.join(dest, name)
        if is_link(live):
            done.append((name, 'linked to a checkout, left alone'))
            continue
        what = 'installed'
        if os.path.exists(live):
            os.makedirs(backup, exist_ok=True)
            shutil.move(live, os.path.join(backup, name))
            what = 'updated (the old copy is in %s)' % backup
        shutil.copytree(os.path.join(src, name), live)
        done.append((name, what))
    return done


# 3. the Forge link -------------------------------------------------------------------------------------------------

def link_home():
    return os.path.join(os.environ.get('LOCALAPPDATA') or os.path.expanduser('~'), 'Marketwright', 'gamepc')


def install_link(pkg, home):
    os.makedirs(home, exist_ok=True)
    for f in LINK_FILES:
        shutil.copyfile(os.path.join(pkg, 'forge', f), os.path.join(home, f))
    return home


# 4. Tailscale ------------------------------------------------------------------------------------------------------

def check_tailscale(link, forge):
    """(this PC's Tailscale name or None, what's wrong or None, a note or None)."""
    st = link.status()
    if st is None:
        return None, "Tailscale isn't installed or isn't running. Install it from tailscale.com and sign in.", None
    me = link.me(st)
    if not me:
        return None, "Tailscale isn't signed in. Open Tailscale from the Start menu and sign in.", None
    if not link.peer(st, forge):
        return me, "this PC can't see %s on Tailscale. Sign in with the same account the Forge uses." % forge, None
    t = link.targets()
    if t is None:
        return me, "Tailscale wouldn't list the devices it can send files to.", None
    if forge not in t:
        return me, ("Tailscale can't send files to %s. Turn on Send Files in the Tailscale admin console "
                    "(login.tailscale.com, Settings)." % forge), None
    if t[forge]:
        return me, None, '%s is %s right now. Copies wait here and go when it is back on.' % (forge, t[forge])
    return me, None, None


# 6. the task -------------------------------------------------------------------------------------------------------

def ps_quote(s):
    return "'" + str(s).replace("'", "''") + "'"


def pythonw(python=None):
    python = python or sys.executable
    w = os.path.join(os.path.dirname(python), 'pythonw.exe')
    return w if os.path.exists(w) else python


def task_script(python, home, wow, forge, me):
    """The PowerShell that registers the task and starts it. Register-ScheduledTask, not schtasks /TR, whose command
    is cut off at 261 characters. The trigger names this Windows user: an any-user one needs an administrator."""
    args = '"%s" --wow "%s" --forge %s' % (os.path.join(home, 'gamepc.py'), wow, forge)
    if me:
        args += ' --me %s' % me
    return '\n'.join([
        "$ErrorActionPreference = 'Stop'",
        '$a = New-ScheduledTaskAction -Execute %s -Argument %s -WorkingDirectory %s'
        % (ps_quote(python), ps_quote(args), ps_quote(home)),
        '$t = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\\$env:USERNAME"',
        # on a laptop the defaults would not start it on battery, and every task is stopped after 3 days
        '$s = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries '
        '-ExecutionTimeLimit ([TimeSpan]::Zero)',
        "Stop-ScheduledTask -TaskName %s -ErrorAction SilentlyContinue" % ps_quote(TASK),
        'Register-ScheduledTask -TaskName %s -Action $a -Trigger $t -Settings $s -Force | Out-Null' % ps_quote(TASK),
        'Start-ScheduledTask -TaskName %s' % ps_quote(TASK),
        'Start-Sleep -Seconds 3',
        '(Get-ScheduledTask -TaskName %s).State' % ps_quote(TASK),
    ])


def register_task(script, run=subprocess.run):
    """The task's state once started ("Running"), or what went wrong."""
    r = run(['powershell', '-NoProfile', '-NonInteractive', '-Command', script], capture_output=True, text=True)
    lines = [ln.strip() for ln in (r.stdout or '').splitlines() if ln.strip()]
    if r.returncode != 0:
        return None, (r.stderr or '').strip() or 'exit %d' % r.returncode
    return (lines[-1] if lines else ''), None


# all of it ---------------------------------------------------------------------------------------------------------

def main(argv=None, link=None, run=subprocess.run, ask=input, drives=None, home=None, python=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--wow', help='the _forever_ folder, if it is somewhere unusual')
    ap.add_argument('--forge', default='satc-forge', help="the Forge's Tailscale name")
    ap.add_argument('--no-task', action='store_true', help='set up the add-ons and the link, but no scheduled task')
    a = ap.parse_args(argv)
    if link is None:
        sys.path.insert(0, os.path.join(HERE, 'forge'))
        import link
    problems = []

    say('1. Finding WoW Forever')
    wow = find_wow(a.wow, drives=drives, ask=ask)
    if not wow:
        say('   Not found. Run Setup again with the folder: Setup.bat --wow "<path to _forever_>"')
        return 1
    say('   ' + wow)

    say('2. Add-ons')
    try:
        for name, what in install_addons(HERE, wow):
            say('   %s: %s' % (name, what))
    except PermissionError as e:
        say("   Windows wouldn't let me write there (%s). Close WoW and run Setup again." % e.filename)
        return 1

    say('3. The Forge link')
    home = install_link(HERE, home or link_home())
    say('   ' + home)

    say('4. Tailscale')
    me, problem, note = check_tailscale(link, a.forge)
    if problem:
        problems.append(problem)
        say('   ' + problem)
    else:
        say('   this PC is %s, and it can send to %s' % (me, a.forge))
        if note:
            say('   ' + note)

    say('5. Recording for the Forge')
    sys.path.insert(0, home)
    from gamepc import GamePC
    if GamePC(wow, '', a.forge, log=lambda m: None).starter():
        say('   on (the starter brain is in)')
    else:
        say('   already on (a brain is in)')

    say('6. "%s", at every sign-in' % TASK)
    if a.no_task:
        say('   skipped (--no-task)')
    elif not me:
        say('   not yet: it needs Tailscale signed in. Run Setup again after.')
        problems.append('the task is not set up yet')
    else:
        state, err = register_task(task_script(pythonw(python), home, wow, a.forge, me), run=run)
        if err:
            problems.append('the task: ' + err)
            say('   failed: ' + err)
        else:
            say('   ' + (state or 'registered').lower())
            if state and state != 'Running':
                problems.append('the task is %s, not running' % state)

    say()
    if problems:
        say('Not finished:')
        for p in problems:
            say('  - ' + p)
        return 1
    say('Done. Start WoW, log in, and type /reload once. Then every /reload or logout sends to the Forge.')
    say('Its log: %s' % os.path.join(os.environ.get('TEMP', ''), 'marketwright-gamepc.log'))
    return 0


if __name__ == '__main__':
    sys.exit(main())
