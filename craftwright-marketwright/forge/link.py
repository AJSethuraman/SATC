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


SEND_TIMEOUT = 180   # seconds a send may take: a 5 MB brain goes in seconds between PCs that are on


def run(args, timeout):
    """(exit code, output) of a Tailscale command, or None when it didn't finish in `timeout` seconds. Its output goes
    to a file, not a pipe, and on a timeout the command and everything it started are killed, so nothing it leaves
    behind can keep the caller waiting. 7 Dec 2026: the Forge sent a brain to a PC that was off, and its whole loop
    (updates, requests, other PCs' brains) stood still for over 25 minutes until it was restarted by hand."""
    import tempfile
    with tempfile.TemporaryFile() as out:
        try:
            p = subprocess.Popen(args, stdout=out, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                                 creationflags=NO_WINDOW)
        except OSError:
            return None
        try:
            code = p.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            kill(p)
            return None
        out.seek(0)
        return code, out.read().decode('utf-8', 'replace')


def kill(p):
    if os.name == 'nt':
        try:
            subprocess.call(['taskkill', '/F', '/T', '/PID', str(p.pid)], stdout=subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL, creationflags=NO_WINDOW, timeout=30)
        except (OSError, subprocess.TimeoutExpired):
            pass
    try:
        p.kill()
        p.wait(timeout=5)
    except (OSError, subprocess.TimeoutExpired):
        pass


def online(device, st=None):
    """False when Tailscale says `device` is off (or isn't on this tailnet); True when it's on; None when Tailscale
    can't be asked (then a send is tried anyway)."""
    st = status() if st is None else st
    if not st:
        return None
    if me(st) == device.lower():
        return True
    p = peer(st, device)
    return bool(p and p.get('Online'))


def send(path, device, log=None, run_=None, online_=None):
    """True when Tailscale took the file. The file keeps its name at the other end. Never sent to a PC that's off: it
    gets its brain when its own saved file comes in. Never longer than SEND_TIMEOUT."""
    if (online_ or online)(device) is False:
        if log:
            log('send %s to %s: it is off, not sent' % (os.path.basename(path), device))
        return False
    r = (run_ or run)([tailscale(), 'file', 'cp', path, device + ':'], SEND_TIMEOUT)
    if r is None:
        if log:
            log('send %s to %s: no answer in %d s, stopped' % (os.path.basename(path), device, SEND_TIMEOUT))
        return False
    code, out = r
    if code != 0 and log:
        log('send %s to %s: exit %d %s' % (os.path.basename(path), device, code, out.strip()))
    return code == 0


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
    r = (run or globals()['run'])([tailscale(), 'status', '--json'], 30)
    if r is None:
        return None
    try:
        return json.loads(r[1] or '')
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
