"""Sending files between the owner's own machines with Taildrop (`tailscale file cp`). On Windows a received file
lands in the receiver's Downloads folder (tailscale.com/kb/1106/taildrop, Tailscale 1.34 and later).

`send` is a plain function so tests can swap it.
"""
import os
import shutil
import subprocess

WINDOWS = r'C:\Program Files\Tailscale\tailscale.exe'
# tailscale.exe is a console program: started from pythonw it flashes a window, which can take focus from the game.
# The owner, 6 Dec 2026: "i just saw a command prompt screen come up momentarily".
NO_WINDOW = getattr(subprocess, 'CREATE_NO_WINDOW', 0)


def tailscale():
    if os.path.exists(WINDOWS):
        return WINDOWS
    return shutil.which('tailscale') or 'tailscale'


def send(path, device, log=None):
    """True when Tailscale took the file. The file keeps its name at the other end."""
    try:
        r = subprocess.run([tailscale(), 'file', 'cp', path, device + ':'], capture_output=True, text=True,
                           timeout=600, creationflags=NO_WINDOW)
    except (OSError, subprocess.TimeoutExpired) as e:
        if log:
            log('send %s to %s: %s' % (os.path.basename(path), device, e))
        return False
    if r.returncode != 0 and log:
        log('send %s to %s: exit %d %s' % (os.path.basename(path), device, r.returncode, (r.stderr or '').strip()))
    return r.returncode == 0


def downloads():
    return os.path.join(os.environ.get('USERPROFILE') or os.path.expanduser('~'), 'Downloads')


def logger(path):
    def log(msg):
        import time
        line = time.strftime('%Y-%m-%d %H:%M:%S ') + msg
        print(line, flush=True)
        try:
            with open(path, 'a', encoding='utf-8') as f:
                f.write(line + '\n')
        except OSError:
            pass
    return log


def status(run=None):
    """`tailscale status --json` as a dict, or None when Tailscale isn't installed or isn't running."""
    import json
    run = run or subprocess.run
    try:
        r = run([tailscale(), 'status', '--json'], capture_output=True, text=True, timeout=30, creationflags=NO_WINDOW)
    except (OSError, subprocess.TimeoutExpired):
        return None
    try:
        return json.loads(r.stdout or '')
    except ValueError:
        return None


def short(peer):
    """A device's Tailscale name as `tailscale file cp` takes it: the first part of its MagicDNS name."""
    name = (peer or {}).get('DNSName') or (peer or {}).get('HostName') or ''
    return name.split('.')[0].lower()


def me(st):
    """This PC's Tailscale name, or None when it isn't signed in."""
    if not st or st.get('BackendState') != 'Running':
        return None
    return short(st.get('Self')) or None


def peer(st, name):
    """The device called `name` on this tailnet, or None."""
    for p in ((st or {}).get('Peer') or {}).values():
        if short(p) == name.lower():
            return p
    return None


def targets(run=None):
    """The devices Taildrop can send to, {name: '' when online, else why not}. None when it can't be asked. A device
    missing here can't be sent files: "Send Files" is off for it, or it isn't this account's."""
    run = run or subprocess.run
    try:
        r = run([tailscale(), 'file', 'cp', '--targets'], capture_output=True, text=True, timeout=30,
                creationflags=NO_WINDOW)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if r.returncode != 0:
        return None
    out = {}
    for line in (r.stdout or '').splitlines():
        parts = line.split('\t')
        if len(parts) >= 2 and parts[1].strip():
            out[parts[1].strip().lower()] = parts[2].strip() if len(parts) > 2 else ''
    return out
