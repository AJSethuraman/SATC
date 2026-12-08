"""Signed code updates and job requests from the gaming PC to the Forge (signing.py, forge.py, remote.py)."""
import io
import json
import os
import zipfile

import forge
import remote
import signing

KEY = bytes(range(32))
OTHER = bytes(range(1, 33))


def setup(tmp_path, key=KEY):
    inbox, data, code = tmp_path / 'in', tmp_path / 'data', tmp_path / 'code'
    for d in (inbox, data, code):
        d.mkdir()
    if key:
        (data / 'forge.key').write_text(key.hex() + '\n')
    (code / 'analyze.py').write_text('OLD = 1\n')
    return str(inbox), str(data), str(code)


def old(path):
    os.utime(path, (1, 1))   # settled: Taildrop finished long ago


def src(tmp_path, files):
    d = tmp_path / 'src'
    d.mkdir(exist_ok=True)
    for n, body in files.items():
        (d / n).write_text(body)
    return str(d)


def put_update(inbox, body, t):
    p = os.path.join(inbox, 'MarketwrightForge-%d.zip' % t)
    with open(p, 'wb') as f:
        f.write(body)
    old(p)
    return p


def refused(data):
    d = os.path.join(data, 'refused')
    return sorted(os.listdir(d)) if os.path.isdir(d) else []


# -- updates ------------------------------------------------------------------------------------------------------
def test_a_signed_update_is_put_in_place_and_the_old_code_kept(tmp_path):
    inbox, data, code = setup(tmp_path)
    s = src(tmp_path, {'analyze.py': 'NEW = 2\n', 'signing.py': 'X = 1\n'})
    put_update(inbox, signing.make_update(KEY, s, ['analyze.py', 'signing.py'], 100), 100)
    logs = []
    assert forge.apply_update(inbox, data, code, logs.append) == 100
    assert open(os.path.join(code, 'analyze.py')).read() == 'NEW = 2\n'
    assert open(os.path.join(code, 'signing.py')).read() == 'X = 1\n'
    assert open(os.path.join(data, 'code-backup', '100', 'analyze.py')).read() == 'OLD = 1\n'
    assert os.listdir(inbox) == []
    assert os.listdir(os.path.join(data, 'updates-done')) == ['MarketwrightForge-100.zip']
    assert refused(data) == []


def _refused_and_untouched(tmp_path, body, t=100, key=KEY):
    inbox, data, code = setup(tmp_path, key)
    put_update(inbox, body, t)
    assert forge.apply_update(inbox, data, code, lambda m: None) == 0
    assert open(os.path.join(code, 'analyze.py')).read() == 'OLD = 1\n'
    assert refused(data) == ['MarketwrightForge-%d.zip' % t]


def test_an_update_signed_with_another_key_is_refused(tmp_path):
    s = src(tmp_path, {'analyze.py': 'BAD\n'})
    _refused_and_untouched(tmp_path, signing.make_update(OTHER, s, ['analyze.py'], 100))


def test_without_a_key_on_the_forge_nothing_is_taken(tmp_path):
    s = src(tmp_path, {'analyze.py': 'BAD\n'})
    _refused_and_untouched(tmp_path, signing.make_update(KEY, s, ['analyze.py'], 100), key=None)


def _rezip(body, change):
    """The zip's entries, changed by change(dict), zipped again (the signature kept as it was)."""
    z = zipfile.ZipFile(io.BytesIO(body))
    files = {n: z.read(n) for n in z.namelist()}
    change(files)
    out = io.BytesIO()
    with zipfile.ZipFile(out, 'w') as w:
        for n, b in files.items():
            w.writestr(n, b)
    return out.getvalue()


def test_a_file_changed_after_signing_is_refused(tmp_path):
    s = src(tmp_path, {'analyze.py': 'NEW\n'})
    body = signing.make_update(KEY, s, ['analyze.py'], 100)
    _refused_and_untouched(tmp_path, _rezip(body, lambda f: f.__setitem__('forge/analyze.py', b'BAD\n')))


def test_a_file_not_in_the_manifest_is_refused(tmp_path):
    s = src(tmp_path, {'analyze.py': 'NEW\n'})
    body = signing.make_update(KEY, s, ['analyze.py'], 100)
    _refused_and_untouched(tmp_path, _rezip(body, lambda f: f.__setitem__('forge/evil.py', b'BAD\n')))


def test_a_signed_name_outside_the_code_folder_is_refused(tmp_path):
    # even signed with the right key: nothing is written anywhere but forge/<name>.py
    body = b'BAD\n'
    for name in ('forge/../evil.py', '../evil.py', 'forge/sub/x.py', 'forge/x.exe'):
        manifest = json.dumps({'t': 100, 'files': {name: signing._sha(body)}}, sort_keys=True).encode()
        out = io.BytesIO()
        with zipfile.ZipFile(out, 'w') as w:
            w.writestr(name, body)
            w.writestr('manifest.json', manifest)
            w.writestr('manifest.sig', signing.sign(KEY, manifest))
        sub = tmp_path / name.replace('/', '_').replace('.', '_')
        sub.mkdir()
        _refused_and_untouched(sub, out.getvalue())
        assert not (tmp_path / 'evil.py').exists()


def test_the_same_update_sent_again_does_nothing(tmp_path):
    inbox, data, code = setup(tmp_path)
    s = src(tmp_path, {'analyze.py': 'NEW = 2\n'})
    body = signing.make_update(KEY, s, ['analyze.py'], 100)
    put_update(inbox, body, 100)
    assert forge.apply_update(inbox, data, code, lambda m: None) == 100
    (tmp_path / 'code' / 'analyze.py').write_text('LATER\n')
    put_update(inbox, body, 101)    # renamed, but signed as 100
    assert forge.apply_update(inbox, data, code, lambda m: None) == 0
    assert open(os.path.join(code, 'analyze.py')).read() == 'LATER\n'
    assert refused(data) == ['MarketwrightForge-101.zip']


def test_a_zip_still_arriving_is_left_alone(tmp_path):
    inbox, data, code = setup(tmp_path)
    s = src(tmp_path, {'analyze.py': 'NEW\n'})
    p = os.path.join(inbox, 'MarketwrightForge-100.zip')
    with open(p, 'wb') as f:
        f.write(signing.make_update(KEY, s, ['analyze.py'], 100))
    assert forge.apply_update(inbox, data, code, lambda m: None) == 0
    assert os.path.exists(p)


def test_the_update_remote_builds_is_one_the_forge_takes(tmp_path):
    out = tmp_path / 'out'
    out.mkdir()
    path = remote.build_update(KEY, str(out), t=200)
    t, files = signing.open_update(KEY, path)
    assert t == 200 and set(files) == set(remote.CODE)
    here = os.path.dirname(os.path.abspath(forge.__file__))
    for n in remote.CODE:
        assert files[n] == open(os.path.join(here, n), 'rb').read()


def test_every_module_the_forge_runs_is_sent_and_reloaded():
    here = os.path.dirname(os.path.abspath(forge.__file__))
    on_forge = {'analyze', 'backtest', 'brain', 'export', 'forge', 'link', 'luasv', 'pack', 'signing', 'store'}
    assert {n[:-3] for n in remote.CODE if n.endswith('.py')} == on_forge
    assert set(forge.RELOAD) == on_forge
    assert forge.RELOAD[-1] == 'forge'
    for n in on_forge:
        assert os.path.exists(os.path.join(here, n + '.py'))


# -- requests -----------------------------------------------------------------------------------------------------
def put_request(inbox, text, t):
    p = os.path.join(inbox, 'Marketwright-request-%d.txt' % t)
    with open(p, 'w', encoding='utf-8', newline='\n') as f:
        f.write(text)
    old(p)
    return p


def test_a_signed_status_request_runs_and_the_reply_is_sent_back(tmp_path):
    inbox, data, _ = setup(tmp_path)
    with open(os.path.join(data, 'forge.log'), 'w') as f:
        f.write('a line of the log\n')
    put_request(inbox, signing.make_request(KEY, 'status', 300), 300)
    sent = []
    assert forge.requests(inbox, data, 'gamepc', send=lambda p, d, log: sent.append((p, d)) or True,
                          log=lambda m: None) == ['status']
    assert [(os.path.basename(p), d) for p, d in sent] == [('Marketwright-reply-300-status.txt', 'gamepc')]
    text = open(sent[0][0], encoding='utf-8').read()
    assert 'a line of the log' in text and 'forge.py' in text
    assert os.listdir(inbox) == []


def _request_refused(tmp_path, text, t=300, key=KEY):
    inbox, data, _ = setup(tmp_path, key)
    put_request(inbox, text, t)
    sent = []
    assert forge.requests(inbox, data, 'gamepc', send=lambda p, d, log: sent.append(p) or True,
                          log=lambda m: None) == []
    assert sent == []
    assert refused(data) == ['Marketwright-request-%d.txt' % t]
    return inbox, data


def test_a_request_signed_with_another_key_is_refused(tmp_path):
    _request_refused(tmp_path, signing.make_request(OTHER, 'status', 300))


def test_a_request_changed_after_signing_is_refused(tmp_path):
    text = signing.make_request(KEY, 'status', 300).replace('status', 'rebuild')
    _request_refused(tmp_path, text)


def test_a_job_not_on_the_list_is_refused_even_signed(tmp_path):
    line = json.dumps({'t': 300, 'job': 'shell', 'args': {}}, sort_keys=True)
    _request_refused(tmp_path, line + '\n' + signing.sign(KEY, line.encode()) + '\n')


def test_names_with_other_characters_are_refused_even_signed(tmp_path):
    line = json.dumps({'t': 300, 'job': 'backtest', 'args': {'names': 'The" & del'}}, sort_keys=True)
    _request_refused(tmp_path, line + '\n' + signing.sign(KEY, line.encode()) + '\n')


def test_the_same_request_sent_again_does_nothing(tmp_path):
    inbox, data, _ = setup(tmp_path)
    text = signing.make_request(KEY, 'status', 300)
    put_request(inbox, text, 300)
    assert forge.requests(inbox, data, None, log=lambda m: None) == ['status']
    put_request(inbox, text, 301)    # renamed, but signed as 300
    assert forge.requests(inbox, data, None, log=lambda m: None) == []
    assert refused(data) == ['Marketwright-request-301.txt']


def test_a_backtest_request_passes_the_names_on(tmp_path, monkeypatch):
    import backtest
    inbox, data, _ = setup(tmp_path)
    got = []
    monkeypatch.setattr(backtest, 'main', lambda argv: got.append(argv) or print('BACKTEST RAN'))
    put_request(inbox, signing.make_request(KEY, 'backtest', 300, {'names': 'The,Alt'}), 300)
    assert forge.requests(inbox, data, None, log=lambda m: None) == ['backtest']
    assert got == [['--data', data, '--names', 'The,Alt']]
    reply = os.path.join(data, 'replies', 'Marketwright-reply-300-backtest.txt')
    assert 'BACKTEST RAN' in open(reply, encoding='utf-8').read()


def test_a_request_remote_builds_is_one_the_forge_takes(tmp_path):
    path = remote.build_request(KEY, 'backtest', str(tmp_path), names='The', t=400)
    r = signing.open_request(KEY, open(path, encoding='utf-8').read())
    assert r == {'t': 400, 'job': 'backtest', 'args': {'names': 'The'}}


def test_saved_files_and_messages_do_not_mix(tmp_path):
    # a request or an update is never read as a saved Marketwright file, and a saved file is never a request
    inbox, data, _ = setup(tmp_path)
    put_request(inbox, signing.make_request(KEY, 'status', 300), 300)
    put_update(inbox, b'x', 100)
    assert forge.pending(inbox) == []


# -- the key ------------------------------------------------------------------------------------------------------
def test_a_key_is_made_once_and_never_replaced(tmp_path):
    p = str(tmp_path / 'k' / 'key')
    assert signing.new_key(p) is True
    k = signing.read_key(p)
    assert k and len(k) == 32
    assert signing.new_key(p) is False
    assert signing.read_key(p) == k


def test_a_short_or_broken_key_is_no_key(tmp_path):
    p = tmp_path / 'key'
    p.write_text('abcd\n')
    assert signing.read_key(str(p)) is None
    p.write_text('not hex at all ' * 5)
    assert signing.read_key(str(p)) is None
    assert signing.read_key(str(tmp_path / 'none')) is None


def test_the_running_forge_switches_to_the_new_code_without_a_restart(tmp_path):
    """A copy of the Forge, run as the scheduled task runs it: an update arrives, and the same process runs the
    new code on its next pass."""
    import shutil
    import subprocess
    import sys
    here = os.path.dirname(os.path.abspath(forge.__file__))
    run = tmp_path / 'run'
    run.mkdir()
    for n in remote.CODE:
        shutil.copyfile(os.path.join(here, n), run / n)
    inbox, data, _ = setup(tmp_path)
    new = tmp_path / 'new'
    new.mkdir()
    for n in remote.CODE:
        shutil.copyfile(os.path.join(here, n), new / n)
    body = (new / 'forge.py').read_text(encoding='utf-8')
    marker = "    log('NEW CODE RUNNING with %s' % getattr(signing, 'MARK', 'the old signing.py'))\n"
    with open(new / 'signing.py', 'a', encoding='utf-8') as f:
        f.write("MARK = 'the new signing.py'\n")
    body = body.replace('def tick(inbox, data, send_to, log=print):\n',
                        'def tick(inbox, data, send_to, log=print):\n' + marker, 1)
    assert marker in body
    (new / 'forge.py').write_text(body, encoding='utf-8')
    put_update(inbox, signing.make_update(KEY, str(new), list(remote.CODE), 500), 500)
    r = subprocess.run([sys.executable, str(run / 'forge.py'), '--inbox', inbox, '--data', data,
                        '--send-to', 'nowhere', '--once'], capture_output=True, text=True, timeout=120)
    assert r.returncode == 0, r.stderr
    log = open(os.path.join(data, 'forge.log'), encoding='utf-8').read()
    assert 'code updated (500)' in log
    assert 'running the new code' in log
    assert 'NEW CODE RUNNING with the new signing.py' in log   # what it imports was reloaded too
    assert marker in (run / 'forge.py').read_text(encoding='utf-8')


def test_sending_opens_no_window(monkeypatch):
    # tailscale.exe is a console program; started from pythonw it flashed a window over the game
    import subprocess
    import link
    seen = []

    class P:
        def __init__(self, cmd, **kw):
            seen.append(kw.get('creationflags'))
            self.pid = 1

        def wait(self, timeout=None):
            return 0
    monkeypatch.setattr(subprocess, 'Popen', P)
    assert link.send('x.lua', 'satc-forge', online_=lambda d: True) is True
    assert link.status() is None   # no JSON from the stand-in: can't tell
    assert seen == [link.NO_WINDOW, link.NO_WINDOW]
    if os.name == 'nt':
        assert link.NO_WINDOW == 0x08000000


# -- a PC that's off, a send that doesn't finish ----------------------------------------------------------------------
# 7 Dec 2026: the Forge's new brain went first to the second PC, off for two hours. The send waited, and the Forge's
# loop with it, for over 25 minutes: no updates, no replies, no brain for the PC that was on, until a restart by hand.

def test_a_pc_thats_off_is_never_sent_to():
    import link
    st = {'BackendState': 'Running', 'Self': {'DNSName': 'satc-forge.t.ts.net.'},
          'Peer': {'a': {'DNSName': 'desktop-22umnl6.t.ts.net.', 'Online': False},
                   'b': {'DNSName': 'desktop-8ea9hst.t.ts.net.', 'Online': True}}}
    assert link.online('desktop-22umnl6', st) is False
    assert link.online('desktop-8ea9hst', st) is True
    assert link.online('nobody', st) is False
    assert link.online('satc-forge', st) is True
    ran, said = [], []
    ok = link.send('b.lua', 'desktop-22umnl6', said.append, run_=lambda a, t: ran.append(a) or (0, ''),
                   online_=lambda d: link.online(d, st))
    assert ok is False and ran == [] and said == ['send b.lua to desktop-22umnl6: it is off, not sent']
    assert link.send('b.lua', 'desktop-8ea9hst', said.append, run_=lambda a, t: ran.append(a) or (0, ''),
                     online_=lambda d: link.online(d, st)) is True and len(ran) == 1
    # Tailscale can't be asked: tried anyway
    assert link.send('b.lua', 'x', None, run_=lambda a, t: (0, ''), online_=lambda d: None) is True


def test_a_send_that_doesnt_finish_is_stopped():
    import link
    said = []
    assert link.send('b.lua', 'pc', said.append, run_=lambda a, t: None, online_=lambda d: True) is False
    assert said == ['send b.lua to pc: no answer in %d s, stopped' % link.SEND_TIMEOUT]
    assert link.SEND_TIMEOUT <= 300
    given = []
    link.send('b.lua', 'pc', None, run_=lambda a, t: given.append(t) or (0, ''), online_=lambda d: True)
    assert given == [link.SEND_TIMEOUT], 'every send has its time limit'


def test_the_command_is_killed_at_its_time(tmp_path):
    # a real program that would run 60 s, given 1: back in seconds, and nothing left running
    import sys
    import time
    import link
    t = time.time()
    assert link.run([sys.executable, '-c', 'import time; time.sleep(60)'], 1) is None
    assert time.time() - t < 15
    # and it was stopped, not left behind: this one would leave a mark after 3 s
    mark = tmp_path / 'mark'
    code = 'import time, pathlib; time.sleep(3); pathlib.Path(%r).write_text("x")' % str(mark)
    assert link.run([sys.executable, '-c', code], 1) is None
    time.sleep(4)
    assert not mark.exists(), 'still running after its time'
    r = link.run([sys.executable, '-c', 'print("hi")'], 30)
    assert r[0] == 0 and r[1].strip() == 'hi'


# -- after an update --------------------------------------------------------------------------------------------------

def test_after_an_update_the_new_codes_brain_goes_to_the_pc_last_heard_from(tmp_path):
    # 7 Dec 2026: the Forge took the update with the day-by-day figures at 19:14, the last saved file had come at 19:13,
    # and the market window kept saying "The Forge hasn't sent its day-by-day figures yet" until another came in
    import fixtures as fx
    data = tmp_path / 'data'
    done = data / 'inbox-done'
    done.mkdir(parents=True)
    day = 86400
    b = [fx.all_sold(1, 1796600000)]
    for name in ('Marketwright-ACC~desktop-22umnl6-1796600000.lua', 'Marketwright-ACC-1796680000.lua',
                 'Marketwright-ACC~oldpc-%d.lua' % (1796680000 - 8 * day)):
        fx.write(done / name, fx.saved(b))
    from store import Store
    st = Store(str(data / 'archive.sqlite'))
    st.ingest(str(done / 'Marketwright-ACC-1796680000.lua'), 'ACC')
    st.close()
    sent = []
    got = forge.resend(str(data), 'desktop-main', send=lambda p, pc, log=None: sent.append((os.path.basename(p), pc)) or True,
                       log=lambda m: None)
    assert got == ['ACC']
    # only the PC the newest file came from: 7 Dec 2026 the other was off, and each send to it waited 10 minutes
    assert sent == [('MarketwrightBrain.toc', 'desktop-main'), ('MarketwrightBrain-Brain.lua', 'desktop-main')], sent
    # the newest from a named PC goes to that PC
    fx.write(done / 'Marketwright-ACC~desktop-22umnl6-1796690000.lua', fx.saved(b))
    sent.clear()
    forge.resend(str(data), 'desktop-main', send=lambda p, pc, log=None: sent.append((os.path.basename(p), pc)) or True,
                 log=lambda m: None)
    assert {pc for _, pc in sent} == {'desktop-22umnl6'}, sent
    # nothing heard from yet: nothing sent
    assert forge.resend(str(tmp_path / 'empty'), 'desktop-main', send=lambda *a, **k: True, log=lambda m: None) == []


def test_the_forge_sends_the_new_brains_on_the_new_codes_first_pass(tmp_path, monkeypatch):
    # the loop already running keeps its own main(): the new code is reached through tick, so tick does it
    calls = []
    monkeypatch.setattr(forge, 'apply_update', lambda *a, **k: False)
    monkeypatch.setattr(forge, 'requests', lambda *a, **k: [])
    monkeypatch.setattr(forge, 'once', lambda *a, **k: [])
    monkeypatch.setattr(forge, 'resend', lambda data, send_to, log=None: calls.append((data, send_to)))
    monkeypatch.setattr(forge, 'FRESH', True)
    forge.tick(str(tmp_path), 'D', 'pc', log=lambda m: None)
    forge.tick(str(tmp_path), 'D', 'pc', log=lambda m: None)
    assert calls == [('D', 'pc')], 'once, on the first pass'
    # an update's pass sends nothing yet: the reloaded code's first pass does
    calls.clear()
    monkeypatch.setattr(forge, 'FRESH', True)
    monkeypatch.setattr(forge, 'apply_update', lambda *a, **k: True)
    assert forge.tick(str(tmp_path), 'D', 'pc', log=lambda m: None) is True and calls == []


def test_reloaded_code_starts_fresh():
    import importlib
    forge.FRESH = False
    importlib.reload(forge)
    assert forge.FRESH is True


def test_an_archive_request_sends_a_copy_of_the_archive(tmp_path):
    import sqlite3
    from store import Store
    inbox, data, _ = setup(tmp_path)
    st = Store(os.path.join(data, 'archive.sqlite'))
    st.db.execute("INSERT INTO scans VALUES ('p', 'me', 5, '-Horde', NULL, 1, NULL, NULL)")
    st.db.commit()
    st.close()
    put_request(inbox, signing.make_request(KEY, 'archive', 300), 300)
    sent, seen = [], {}

    def send(p, d, log):
        sent.append(os.path.basename(p))
        if p.endswith('.sqlite'):      # read while it's there: the copy is removed once sent
            db = sqlite3.connect(p)
            seen['scans'] = db.execute('SELECT COUNT(*) FROM scans').fetchone()[0]
            db.close()
        return True
    assert forge.requests(inbox, data, 'gamepc', send=send, log=lambda m: None) == ['archive']
    assert sent == ['Marketwright-reply-300-archive.txt', 'Marketwright-archive-300.sqlite']
    assert seen == {'scans': 1}
    assert not os.path.exists(os.path.join(data, 'replies', 'Marketwright-archive-300.sqlite'))
    assert os.path.exists(os.path.join(data, 'archive.sqlite'))
    text = open(os.path.join(data, 'replies', 'Marketwright-reply-300-archive.txt'), encoding='utf-8').read()
    assert 'scans 1' in text


def test_with_nowhere_to_send_no_copy_is_made(tmp_path):
    from store import Store
    inbox, data, _ = setup(tmp_path)
    Store(os.path.join(data, 'archive.sqlite')).close()
    put_request(inbox, signing.make_request(KEY, 'archive', 300), 300)
    assert forge.requests(inbox, data, None, log=lambda m: None) == ['archive']
    assert [n for n in os.listdir(os.path.join(data, 'replies')) if n.endswith('.sqlite')] == []
