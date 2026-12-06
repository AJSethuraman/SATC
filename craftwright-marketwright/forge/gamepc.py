"""Runs on the gaming PC. Sends the saved Marketwright file to the Forge whenever the game saves it, and puts the
brain the Forge sends back where the game loads it.

    python gamepc.py --wow "C:\\Program Files (x86)\\World of Warcraft\\_forever_" --account CARBONAE --forge satc-forge

Every 15 seconds:
  * WTF\\Account\\<account>\\SavedVariables\\Marketwright.lua: when it has changed (and not for 5 seconds, so the
    game has finished writing it), a copy is made in a temp folder as Marketwright-<account>-<time>.lua and sent.
    The saved file itself is only ever read.
  * Downloads\\MarketwrightBrain.toc and MarketwrightBrain-Brain.lua, when newer than what's installed: moved into
    Interface\\AddOns\\MarketwrightBrain\\ as MarketwrightBrain.toc and Brain.lua. A /reload loads it.
"""
import argparse
import glob
import os
import shutil
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import link  # noqa: E402
from brain import TOC  # noqa: E402

STABLE = 5


class GamePC:
    def __init__(self, wow, account, forge, downloads=None, send=None, log=print, state=None):
        self.saved = os.path.join(wow, 'WTF', 'Account', account, 'SavedVariables', 'Marketwright.lua')
        self.addon = os.path.join(wow, 'Interface', 'AddOns', 'MarketwrightBrain')
        self.account, self.forge = account, forge
        self.downloads = downloads or link.downloads()
        self.send = send or link.send
        self.log = log
        self.state = state or os.path.join(tempfile.gettempdir(), 'marketwright-gamepc-%s.txt' % account)
        self.sent = self._read_state()

    def _read_state(self):
        try:
            with open(self.state) as f:
                return int(f.read().strip() or 0)
        except (OSError, ValueError):
            return 0

    def _write_state(self, t):
        self.sent = t
        try:
            with open(self.state, 'w') as f:
                f.write(str(t))
        except OSError:
            pass

    def push(self, now=None):
        """Sends the saved file if the game saved it since the last one sent. True when one went."""
        now = now or time.time()
        try:
            mtime = int(os.path.getmtime(self.saved))
        except OSError:
            return False
        if mtime <= self.sent or now - mtime < STABLE:
            return False
        tmp = tempfile.mkdtemp(prefix='mw-forge-')
        try:
            copy = os.path.join(tmp, 'Marketwright-%s-%d.lua' % (self.account, mtime))
            shutil.copyfile(self.saved, copy)          # read only: the game's file is never written
            if int(os.path.getmtime(self.saved)) != mtime:
                return False                           # saved again while copying: next time
            if self.send(copy, self.forge, self.log):
                self._write_state(mtime)
                self.log('sent %s (%d KB)' % (os.path.basename(copy), os.path.getsize(copy) // 1024))
                return True
            return False
        finally:
            shutil.rmtree(tmp, ignore_errors=True)

    def pull(self):
        """Installs a brain the Forge sent. True when one was put in place."""
        # the newest of each, should Downloads hold more than one ("MarketwrightBrain-Brain (1).lua"); older go
        def newest(pattern):
            found = sorted(glob.glob(os.path.join(self.downloads, pattern)), key=os.path.getmtime)
            for old in found[:-1]:
                try:
                    os.remove(old)
                except OSError:
                    pass
            return found[-1] if found else os.path.join(self.downloads, pattern.replace('*', ''))
        toc = newest('MarketwrightBrain*.toc')
        lua = newest('MarketwrightBrain-Brain*.lua')
        if not os.path.exists(lua):
            return False
        dest = os.path.join(self.addon, 'Brain.lua')
        if os.path.exists(dest) and os.path.getmtime(dest) >= os.path.getmtime(lua):
            return False
        os.makedirs(self.addon, exist_ok=True)
        if os.path.exists(toc):
            shutil.move(toc, os.path.join(self.addon, 'MarketwrightBrain.toc'))
        elif not os.path.exists(os.path.join(self.addon, 'MarketwrightBrain.toc')):
            return False                               # the toc comes first; wait for it
        tmp = dest + '.tmp'
        shutil.move(lua, tmp)
        os.replace(tmp, dest)
        self.log('brain installed: %s' % dest)
        return True

    def starter(self, now=None):
        """The game records only once a brain says it's a collector: until the Forge's first answer, a starter one
        says so (nothing acknowledged, no items). A real one is never replaced. True when it was put in."""
        dest = os.path.join(self.addon, 'Brain.lua')
        if os.path.exists(dest):
            return False
        os.makedirs(self.addon, exist_ok=True)
        toc = os.path.join(self.addon, 'MarketwrightBrain.toc')
        if not os.path.exists(toc):
            with open(toc, 'w', newline='\n') as f:
                f.write(TOC)
        with open(dest, 'w', newline='\n') as f:
            f.write('MarketwrightBrain = { v = 1, at = %d, collector = true }\n' % int(now or time.time()))
        self.log('starter brain installed: %s (a /reload loads it)' % dest)
        return True

    def tick(self):
        a = self.push()
        b = self.pull()
        return a, b


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--wow', required=True, help='the _forever_ folder')
    ap.add_argument('--account', required=True)
    ap.add_argument('--forge', default='satc-forge')
    ap.add_argument('--once', action='store_true')
    a = ap.parse_args(argv)
    log = link.logger(os.path.join(tempfile.gettempdir(), 'marketwright-gamepc.log'))
    g = GamePC(a.wow, a.account, a.forge, log=log)
    g.starter()
    log('watching %s' % g.saved)
    while True:
        try:
            g.tick()
        except Exception as e:
            log('error: %s' % e)
        if a.once:
            return 0
        time.sleep(15)


if __name__ == '__main__':
    sys.exit(main())
