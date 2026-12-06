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
