"""Runs on the Forge. Takes each saved Marketwright file the gaming PC sends, keeps it, reads it into the archive,
works out what it says, and sends the brain back.

    python forge.py --inbox C:\\Users\\<you>\\Downloads --data D:\\marketwright --send-to desktop-8ea9hst [--once]

Every 30 seconds: each Marketwright-<account>-<time>.lua in the inbox is moved into <data>\\inbox-done, read into
<data>\\archive.sqlite (a copy kept gzipped in <data>\\raw), and then MarketwrightBrain.toc and
MarketwrightBrain-Brain.lua are written to <data>\\brain and sent to the gaming PC. Logs to <data>\\forge.log.
"""
import argparse
import glob
import os
import re
import shutil
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import brain  # noqa: E402
import link  # noqa: E402
from store import Store  # noqa: E402

NAME = re.compile(r'^Marketwright-(?:(?P<acct>.+)-)?(?P<t>\d+)\.lua$')


def pending(inbox):
    out = []
    for path in glob.glob(os.path.join(inbox, 'Marketwright-*.lua')):
        m = NAME.match(os.path.basename(path))
        if m:
            out.append((int(m.group('t')), m.group('acct') or 'default', path))
    return sorted(out)


def once(inbox, data, send_to, send=None, log=print, now=None):
    """One pass. Returns the accounts whose brain was sent."""
    send = send or link.send
    todo = pending(inbox)
    if not todo:
        return []
    os.makedirs(data, exist_ok=True)
    done_dir = os.path.join(data, 'inbox-done')
    os.makedirs(done_dir, exist_ok=True)
    st = Store(os.path.join(data, 'archive.sqlite'))
    accounts = []
    try:
        for t, acct, path in todo:
            # a file still being written by Taildrop isn't touched yet
            try:
                if time.time() - os.path.getmtime(path) < 3:
                    continue
            except OSError:
                continue
            kept = os.path.join(done_dir, os.path.basename(path))
            shutil.move(path, kept)
            try:
                got = st.ingest(kept, acct, mtime=t)
            except Exception as e:   # one bad file mustn't stop the rest
                log('could not read %s: %s' % (os.path.basename(kept), e))
                continue
            log('%s: %d new batches, %d new scans' % (os.path.basename(kept), got['batches'], got['scans']))
            if acct not in accounts:
                accounts.append(acct)
        sent = []
        for acct in accounts:
            folder = os.path.join(data, 'brain', acct)
            brain.write(folder, st, acct, now)
            toc = os.path.join(folder, 'MarketwrightBrain.toc')
            lua = os.path.join(folder, 'MarketwrightBrain-Brain.lua')
            shutil.copyfile(os.path.join(folder, 'Brain.lua'), lua)
            if send(toc, send_to, log) and send(lua, send_to, log):
                sent.append(acct)
                log('brain for %s sent to %s (%s)' % (acct, send_to, ', '.join('%s %d' % kv for kv in st.counts().items())))
        return sent
    finally:
        st.close()


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--inbox', default=link.downloads())
    ap.add_argument('--data', required=True)
    ap.add_argument('--send-to', required=True, help='the gaming PC as Tailscale names it')
    ap.add_argument('--once', action='store_true')
    a = ap.parse_args(argv)
    os.makedirs(a.data, exist_ok=True)
    log = link.logger(os.path.join(a.data, 'forge.log'))
    log('watching %s' % a.inbox)
    while True:
        try:
            once(a.inbox, a.data, a.send_to, log=log)
        except Exception as e:
            log('error: %s' % e)
        if a.once:
            return 0
        time.sleep(30)


if __name__ == '__main__':
    sys.exit(main())
