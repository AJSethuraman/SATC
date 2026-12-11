"""Runs on the Forge. Takes each saved Marketwright file the gaming PC sends, keeps it, reads it into the archive,
works out what it says, and sends the brain back.

    python forge.py --inbox C:\\Users\\<you>\\Downloads --data D:\\marketwright --send-to desktop-8ea9hst [--once]

Every 30 seconds: each Marketwright-<account>-<time>.lua in the inbox is moved into <data>\\inbox-done, read into
<data>\\archive.sqlite (a copy kept gzipped in <data>\\raw), and then MarketwrightBrain.toc and
MarketwrightBrain-Brain.lua are written to <data>\\brain and sent to the gaming PC. Logs to <data>\\forge.log.

A copy named Marketwright-<account>~<pc>-<time>.lua says which gaming PC sent it, and its brain goes back to that
PC, so more than one PC can play (gamepc.py --me names them so). One that doesn't say goes to --send-to.

Nothing received is ever deleted: the files stay in <data>\\inbox-done and <data>\\raw. When a rule for reading them
changes, the archive is made again from them all:

    python forge.py --data D:\\marketwright --rebuild

(the old archive is kept as archive.sqlite.old). The owner, 6 Dec 2026: "so that our data stays in place and we can
change or re create sales data if we find more issues later".

With a key at <data>\\forge.key, it also takes signed messages from the gaming PC (signing.py; sent by remote.py):

  MarketwrightForge-<time>.zip   new code. Checked, the old code kept in <data>\\code-backup\\<time>, the new written
                                 over this folder, and from the next pass on the new code runs (no restart).
  Marketwright-request-<time>.txt  a job from a fixed list (signing.JOBS). Its output goes back to the gaming PC as
                                 Marketwright-reply-<time>-<job>.txt.

Anything unsigned, signed with another key, or no newer than the last one taken is refused, logged and moved to
<data>\\refused. The owner, 6 Dec 2026: "i need you to run things on the forge ... would prefer i dont have to do
anything there".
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
import signing  # noqa: E402
from store import Store  # noqa: E402

NAME = re.compile(r'^Marketwright-(?:(?P<acct>[^~]+?)(?:~(?P<pc>[A-Za-z0-9-]+))?-)?(?P<t>\d+)\.lua$')
UPDATE = re.compile(r'^MarketwrightForge-(?P<t>\d+)\.zip$')
REQUEST = re.compile(r'^Marketwright-request-(?P<t>\d+)\.txt$')
HERE = os.path.dirname(os.path.abspath(__file__))
# the order modules are reloaded in after an update: each one before anything that imports it
RELOAD = ('pack', 'luasv', 'link', 'signing', 'store', 'analyze', 'export', 'brain', 'backtest', 'forge')


def pending(inbox):
    out = []
    for path in glob.glob(os.path.join(inbox, 'Marketwright-*.lua')):
        m = NAME.match(os.path.basename(path))
        if m:
            out.append((int(m.group('t')), m.group('acct') or 'default', path, m.group('pc') or ''))
    return sorted(out)


def once(inbox, data, send_to, send=None, log=print, now=None):
    """One pass. Returns the accounts whose brain was sent. Each goes to the gaming PCs its copies came from, or to
    send_to for a copy that doesn't say."""
    send = send or link.send
    todo = pending(inbox)
    if not todo:
        return []
    os.makedirs(data, exist_ok=True)
    done_dir = os.path.join(data, 'inbox-done')
    os.makedirs(done_dir, exist_ok=True)
    st = Store(os.path.join(data, 'archive.sqlite'))
    accounts, to = [], {}
    try:
        for t, acct, path, pc in todo:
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
            # (the PC named in the file, the PC to send to): one without a name goes to send_to
            dest = (pc, pc) if pc else ('', send_to)
            if dest[1] and dest not in to.setdefault(acct, []):
                to[acct].append(dest)
        return send_brains(st, data, accounts, to, send, log, now)
    finally:
        st.close()


def send_brains(st, data, accounts, to, send, log, now=None):
    """Each account's brain written, and sent to each (named, pc) in to[account]. Returns the accounts sent."""
    sent = []
    for acct in accounts:
        if not to.get(acct):
            brain.write(os.path.join(data, 'brain', acct), st, acct, now)
            log('brain for %s kept, not sent: no gaming PC named (--send-to)' % acct)
        # each PC its own brain: the same prices, but the receipt for its own saved file's outbox
        for named, pc in to.get(acct, []):
            folder = os.path.join(data, 'brain', acct + ('~' + named if named else ''))
            brain.write(folder, st, acct, now, pc=named or None)
            toc = os.path.join(folder, 'MarketwrightBrain.toc')
            lua = os.path.join(folder, 'MarketwrightBrain-Brain.lua')
            shutil.copyfile(os.path.join(folder, 'Brain.lua'), lua)
            if send(toc, pc, log) and send(lua, pc, log):
                if acct not in sent:
                    sent.append(acct)
                log('brain for %s sent to %s (%s)' % (acct, pc, ', '.join('%s %d' % kv for kv in st.counts().items())))
    return sent


def resend(data, send_to, send=None, log=print, now=None):
    """After an update: each account's brain made again by the new code and sent to the PC its newest saved file came
    from, so the change reaches the game at its next /reload. Until 7 Dec 2026 a brain was made only when a saved file
    came in: the update with the market window's day-by-day figures sat unused while the owner played, and the window
    said "The Forge hasn't sent its day-by-day figures yet". Only that PC: the first try also sent to every PC heard
    from that week, one of them was off, and each send to it waited out its 10 minutes first. Another PC gets its brain
    as ever, when its own saved file comes in. Returns the accounts sent."""
    send = send or link.send
    newest = {}
    for t, acct, _, pc in pending(os.path.join(data, 'inbox-done')):
        newest[acct] = pc   # sorted oldest first: the last one stays
    if not newest:
        return []
    accounts = sorted(newest)
    to = {acct: [(pc, pc) if pc else ('', send_to)] for acct, pc in newest.items()}
    to = {acct: [d for d in ds if d[1]] for acct, ds in to.items()}
    st = Store(os.path.join(data, 'archive.sqlite'))
    try:
        log('brains made again by the new code, sent to the PCs they go to')
        return send_brains(st, data, accounts, to, send, log, now)
    finally:
        st.close()


def _settled(path):
    """False while Taildrop may still be writing it."""
    try:
        return time.time() - os.path.getmtime(path) >= 3
    except OSError:
        return False


def _last(data, kind):
    try:
        with open(os.path.join(data, 'last-%s.txt' % kind), encoding='ascii') as f:
            return int(f.read().strip() or 0)
    except (OSError, ValueError):
        return 0


def _set_last(data, kind, t):
    with open(os.path.join(data, 'last-%s.txt' % kind), 'w', encoding='ascii') as f:
        f.write('%d\n' % t)


def _refuse(data, path, why, log):
    log('refused %s: %s' % (os.path.basename(path), why))
    d = os.path.join(data, 'refused')
    os.makedirs(d, exist_ok=True)
    try:
        shutil.move(path, os.path.join(d, os.path.basename(path)))
    except OSError:
        pass


def apply_update(inbox, data, code_dir=HERE, log=print):
    """Each signed code update in the inbox, oldest first. Returns the time of the last one applied (0: none)."""
    key = signing.read_key(os.path.join(data, 'forge.key'))
    todo = sorted((int(m.group('t')), p) for p in glob.glob(os.path.join(inbox, 'MarketwrightForge-*.zip'))
                  for m in [UPDATE.match(os.path.basename(p))] if m)
    applied = 0
    for _, path in todo:
        if not _settled(path):
            continue
        if not key:
            _refuse(data, path, 'no key at %s' % os.path.join(data, 'forge.key'), log)
            continue
        try:
            t, files = signing.open_update(key, path)
            if t <= _last(data, 'update'):
                raise signing.Refused('not newer than the code already taken (%d)' % _last(data, 'update'))
        except signing.Refused as e:
            _refuse(data, path, e, log)
            continue
        except Exception as e:   # junk of a kind not thought of: moved aside too, or it stops every pass from here on
            _refuse(data, path, 'could not be opened: %r' % e, log)
            continue
        backup = os.path.join(data, 'code-backup', str(t))
        os.makedirs(backup, exist_ok=True)
        for name in sorted(os.listdir(code_dir)):
            if name.endswith(('.py', '.md')) and os.path.isfile(os.path.join(code_dir, name)):
                shutil.copyfile(os.path.join(code_dir, name), os.path.join(backup, name))
        for name, body in sorted(files.items()):
            tmp = os.path.join(code_dir, name + '.new')
            with open(tmp, 'wb') as f:
                f.write(body)
            os.replace(tmp, os.path.join(code_dir, name))
        _set_last(data, 'update', t)
        done = os.path.join(data, 'updates-done')
        os.makedirs(done, exist_ok=True)
        shutil.move(path, os.path.join(done, os.path.basename(path)))
        log('code updated (%d): %s; the old code is in %s' % (t, ', '.join(sorted(files)), backup))
        applied = t
    return applied


def _status(data):
    lines = ['code: %s' % HERE]
    for name in sorted(os.listdir(HERE)):
        if name.endswith('.py'):
            with open(os.path.join(HERE, name), 'rb') as f:
                lines.append('  %s %s' % (name, signing._sha(f.read())[:12]))
    lines.append('last update taken: %d, last request: %d' % (_last(data, 'update'), _last(data, 'request')))
    db = os.path.join(data, 'archive.sqlite')
    if os.path.exists(db):
        st = Store(db)
        try:
            lines.append('archive: ' + ', '.join('%s %d' % kv for kv in st.counts().items()))
        finally:
            st.close()
    for sub in ('inbox-done', 'raw', 'refused'):
        d = os.path.join(data, sub)
        lines.append('%s: %d files' % (sub, len(os.listdir(d)) if os.path.isdir(d) else 0))
    try:
        with open(os.path.join(data, 'forge.log'), encoding='utf-8', errors='replace') as f:
            tail = f.read().splitlines()[-40:]
    except OSError:
        tail = []
    return '\n'.join(lines + ['', 'forge.log, last %d lines:' % len(tail)] + tail)


ARCHIVE_SEND = 3600   # seconds the archive's copy may take to go: hundreds of MB, where a brain is 5


def archive_copy(data, t):
    """A copy of the archive as it stands, safe to read while the Forge goes on writing: Marketwright-archive-<t>.sqlite
    in the data folder's replies. For looking through every scan on the gaming PC: the owner, 8 Dec 2026, "use the
    forge, don't pretend you can't access the data in there"."""
    import sqlite3
    out = os.path.join(data, 'replies', 'Marketwright-archive-%d.sqlite' % t)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    if os.path.exists(out):
        os.remove(out)
    src = sqlite3.connect(os.path.join(data, 'archive.sqlite'))
    try:
        dst = sqlite3.connect(out)
        try:
            src.backup(dst)
        finally:
            dst.close()
    finally:
        src.close()
    return out


def run_job(job, args, data):
    """The output of one job from signing.JOBS, as text."""
    import contextlib
    import io
    if job == 'archive':
        st = Store(os.path.join(data, 'archive.sqlite'))
        try:
            return 'the archive follows as Marketwright-archive-<t>.sqlite: %d MB, %s' % (
                os.path.getsize(os.path.join(data, 'archive.sqlite')) // (1 << 20),
                ', '.join('%s %d' % kv for kv in st.counts().items()))
        finally:
            st.close()
    if job == 'status':
        return _status(data)
    if job == 'market':
        import export
        st = Store(os.path.join(data, 'archive.sqlite'))
        try:
            return export.text(st)
        finally:
            st.close()
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        if job == 'backtest':
            import backtest
            argv = ['--data', data]
            if args.get('names'):
                argv += ['--names', args['names']]
            backtest.main(argv)
        elif job == 'rebuild':
            rebuild(data, log=print)
        elif job == 'gaps':
            import backtest
            st = Store(os.path.join(data, 'archive.sqlite'))
            try:
                print(backtest.gaps_text(st, args.get('market') or '-Horde'), end='')
            finally:
                st.close()
    return out.getvalue()


def requests(inbox, data, send_to, send=None, log=print):
    """Each signed job request in the inbox, oldest first: run, and its output sent back. Returns the jobs run."""
    send = send or link.send
    key = signing.read_key(os.path.join(data, 'forge.key'))
    todo = sorted((int(m.group('t')), p) for p in glob.glob(os.path.join(inbox, 'Marketwright-request-*.txt'))
                  for m in [REQUEST.match(os.path.basename(p))] if m)
    ran = []
    for _, path in todo:
        if not _settled(path):
            continue
        if not key:
            _refuse(data, path, 'no key at %s' % os.path.join(data, 'forge.key'), log)
            continue
        try:
            with open(path, encoding='utf-8', errors='replace') as f:
                r = signing.open_request(key, f.read())
            if r['t'] <= _last(data, 'request'):
                raise signing.Refused('not newer than the last request taken (%d)' % _last(data, 'request'))
        except signing.Refused as e:
            _refuse(data, path, e, log)
            continue
        except Exception as e:   # as for an update: one bad file is never met twice
            _refuse(data, path, 'could not be opened: %r' % e, log)
            continue
        _set_last(data, 'request', r['t'])
        done = os.path.join(data, 'requests-done')
        os.makedirs(done, exist_ok=True)
        shutil.move(path, os.path.join(done, os.path.basename(path)))
        log('request %d: %s' % (r['t'], r['job']))
        try:
            text = run_job(r['job'], r['args'], data)
        except Exception as e:   # the reply says so rather than nothing coming back
            text = 'the job stopped: %r' % e
        replies = os.path.join(data, 'replies')
        os.makedirs(replies, exist_ok=True)
        out = os.path.join(replies, 'Marketwright-reply-%d-%s.txt' % (r['t'], r['job']))
        with open(out, 'w', encoding='utf-8') as f:
            f.write(text)
        if send_to:
            send(out, send_to, log)
        if r['job'] == 'archive' and send_to:
            try:
                copy = archive_copy(data, r['t'])
                # the default send gives up after SEND_TIMEOUT, a brain's worth: this one gets ARCHIVE_SEND
                if send is link.send:
                    send(copy, send_to, log, run_=lambda args, _t: link.run(args, ARCHIVE_SEND))
                else:
                    send(copy, send_to, log)
                os.remove(copy)
            except Exception as e:
                log('archive: could not send a copy: %r' % e)
        ran.append(r['job'])
    return ran


def reload_code():
    """After an update: the new code loaded in place, leaf modules first. Returns the new forge module."""
    import importlib
    for name in RELOAD:
        mod = sys.modules.get(name)
        if mod is not None:
            importlib.reload(mod)
        else:
            importlib.import_module(name)
    return sys.modules['forge']


# True until this code's first pass: a Forge just started, or just updated, sends its brains then (resend). Set when
# the module loads, so code reloaded after an update starts it again; the loop already running calls the new tick.
FRESH = True


def tick(inbox, data, send_to, log=print):
    """One pass of everything. Returns True when the code was updated (the caller then reloads)."""
    global FRESH
    updated = apply_update(inbox, data, log=log)
    if updated:
        return True
    if FRESH:
        FRESH = False
        try:
            resend(data, send_to, log=log)
        except Exception as e:   # the brains can wait for the next saved file; the rest of the pass can't
            log('error sending the new brains: %s' % e)
    requests(inbox, data, send_to, log=log)
    once(inbox, data, send_to, log=log)
    return False


def rebuild(data, log=print):
    """The archive made again from every file kept in <data>\\raw, and any in <data>\\inbox-done that never got
    there, oldest first. Returns how many were read; with none read the archive there is stays."""
    import gzip
    import tempfile
    raw = os.path.join(data, 'raw')
    files = []
    for gz in glob.glob(os.path.join(raw, 'Marketwright-*.lua.gz')):
        m = NAME.match(os.path.basename(gz)[:-3])
        if m:
            files.append((int(m.group('t')), m.group('acct') or 'default', gz))
    # and each file received that never reached raw: one the rules of its day could not read is in inbox-done only,
    # and it is the one a changed rule is for. Read here, it is kept in raw as the rest are.
    for path in glob.glob(os.path.join(data, 'inbox-done', 'Marketwright-*.lua')):
        m = NAME.match(os.path.basename(path))
        if m and not os.path.exists(os.path.join(raw, os.path.basename(path) + '.gz')):
            files.append((int(m.group('t')), m.group('acct') or 'default', path))
    new = os.path.join(data, 'archive.rebuild.sqlite')
    if os.path.exists(new):
        os.remove(new)
    st = Store(new)
    n = 0
    try:
        with tempfile.TemporaryDirectory() as tmp:
            for t, acct, gz in sorted(files):
                packed = gz.endswith('.gz')
                path = os.path.join(tmp, os.path.basename(gz)[:-3]) if packed else gz
                try:
                    if packed:
                        with gzip.open(gz, 'rb') as f, open(path, 'wb') as out:
                            out.write(f.read())
                    got = st.ingest(path, acct, mtime=t)
                    n += 1
                    log('rebuild: %s: %d batches, %d scans' % (os.path.basename(path), got['batches'], got['scans']))
                except Exception as e:
                    log('rebuild: could not read %s: %s' % (os.path.basename(path), e))
                if packed and os.path.exists(path):
                    os.remove(path)
    finally:
        st.close()
    cur = os.path.join(data, 'archive.sqlite')
    if not n:
        # nothing read (the wrong --data, a drive not there, a rule that reads no file): an empty archive is never
        # put in the place of the one there is, and a second try can't then write over the only .old
        os.remove(new)
        log('rebuild: no file could be read from %s: the archive is left as it was' % raw)
        return 0
    if os.path.exists(cur):
        os.replace(cur, cur + '.old')
    os.replace(new, cur)
    log('rebuild: %d files read into a new archive' % n)
    return n


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--inbox', default=link.downloads())
    ap.add_argument('--data', required=True)
    ap.add_argument('--send-to', help="the gaming PC as Tailscale names it, for copies that don't say which sent them")
    ap.add_argument('--once', action='store_true')
    ap.add_argument('--rebuild', action='store_true', help='make the archive again from every file kept, then stop')
    a = ap.parse_args(argv)
    os.makedirs(a.data, exist_ok=True)
    log = link.logger(os.path.join(a.data, 'forge.log'))
    if a.rebuild:
        rebuild(a.data, log)
        return 0
    log('watching %s' % a.inbox)
    mod = sys.modules[__name__]
    while True:
        try:
            if mod.tick(a.inbox, a.data, a.send_to, log=log):
                mod = reload_code()
                log('running the new code')
                continue
        except Exception as e:
            log('error: %s' % e)
        if a.once:
            return 0
        time.sleep(30)


if __name__ == '__main__':
    sys.exit(main())
