"""Runs on the gaming PC. Sends the Forge signed code updates and job requests over Taildrop, and reads its replies.

    python remote.py key                      make the key, if there isn't one (%USERPROFILE%\\.marketwright-forge\\key)
    python remote.py update [--forge satc-forge]
                                              this folder's code, signed, sent to the Forge, which puts it in place
    python remote.py ask status|backtest|rebuild|market|gaps|archive [--names The,Alt] [--forge satc-forge]
                                              market: every item's sales a day, usual price and listed (export.py)
    python remote.py replies                  the Forge's replies that have come back, newest last

The key never goes in the repository and is never printed. The Forge needs the same key once, at
<data>\\forge.key (forge/README.md, "Sending the Forge code and jobs").
"""
import argparse
import glob
import os
import shutil
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import link  # noqa: E402
import signing  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
HOME = os.path.join(os.path.expanduser('~'), '.marketwright-forge')
KEY = os.path.join(HOME, 'key')
CODE = ('analyze.py', 'backtest.py', 'brain.py', 'export.py', 'forge.py', 'link.py', 'luasv.py', 'pack.py', 'signing.py',
        'store.py', 'README.md')


def _key():
    k = signing.read_key(KEY)
    if not k:
        sys.exit('no key yet: python remote.py key')
    return k


def build_update(key, out_dir, t=None):
    t = int(t or time.time())
    path = os.path.join(out_dir, 'MarketwrightForge-%d.zip' % t)
    with open(path, 'wb') as f:
        f.write(signing.make_update(key, HERE, CODE, t))
    return path


def build_request(key, job, out_dir, names='', t=None):
    t = int(t or time.time())
    path = os.path.join(out_dir, 'Marketwright-request-%d.txt' % t)
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(signing.make_request(key, job, t, {'names': names} if names else {}))
    signing.open_request(key, open(path, encoding='utf-8').read())   # refuses here, not on the Forge
    return path


def replies(downloads, keep=os.path.join(HOME, 'replies')):
    """The replies in Downloads, moved to keep. Returns their paths, oldest first."""
    os.makedirs(keep, exist_ok=True)
    out = []
    for p in sorted(glob.glob(os.path.join(downloads, 'Marketwright-reply-*.txt'))):
        dest = os.path.join(keep, os.path.basename(p))
        shutil.move(p, dest)
        out.append(dest)
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('what', choices=('key', 'update', 'ask', 'replies'))
    ap.add_argument('job', nargs='?', choices=signing.JOBS)
    ap.add_argument('--names', default='')
    ap.add_argument('--forge', default='satc-forge')
    a = ap.parse_args(argv)
    if a.what == 'key':
        print('made %s' % KEY if signing.new_key(KEY) else 'there is already a key at %s' % KEY)
        return 0
    if a.what == 'replies':
        got = replies(link.downloads())
        for p in got:
            print('=== %s' % os.path.basename(p))
            with open(p, encoding='utf-8', errors='replace') as f:
                print(f.read())
        if not got:
            print('no replies in Downloads yet (the Forge looks every 30 seconds)')
        return 0
    out = os.path.join(HOME, 'sent')
    os.makedirs(out, exist_ok=True)
    if a.what == 'update':
        path = build_update(_key(), out)
    else:
        if not a.job:
            ap.error('ask which job: %s' % ', '.join(signing.JOBS))
        path = build_request(_key(), a.job, out, a.names)
    ok = link.send(path, a.forge, print)
    print('%s %s' % ('sent' if ok else 'NOT sent', os.path.basename(path)))
    return 0 if ok else 1


if __name__ == '__main__':
    sys.exit(main())
