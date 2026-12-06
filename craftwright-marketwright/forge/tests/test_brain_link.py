import os
import time

import pytest

import brain
import fixtures as fx
import forge
from gamepc import GamePC
from store import Store


def lua_runtime():
    for name in ('lupa.lua51', 'lupa'):
        try:
            mod = __import__(name, fromlist=['LuaRuntime'])
            return mod.LuaRuntime()
        except ImportError:
            continue
    pytest.skip('needs lupa (as run_tests.py does) to load the brain in Lua')


def archive(tmp_path, outbox_id=1796400000):
    st = Store(str(tmp_path / 'a.sqlite'))
    # our scans a minute apart, 5 gone; every search a sale; a guildmate's scan (a name to escape) before them
    b = (fx.our_scan(1, 1000, [(2589, 5, 305, 4)] * 4) + fx.our_scan(3, 1060, [(2589, 5, 305, 4)] * 3)
         + [fx.all_sold(5, 400), fx.batch(6, 's', 500, fx.snapshot(500, [(2589, 61, 20, 61)], by='Friend "Q"-Realm'))])
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b, outbox_id=outbox_id))), 'ACC')
    return st


def test_brain_loads_in_lua(tmp_path):
    st = archive(tmp_path)
    path = brain.write(str(tmp_path / 'MarketwrightBrain'), st, 'ACC', now=1796500000)
    with open(path, encoding='utf-8') as f:
        text = f.read()
    lua = lua_runtime()
    lua.execute(text)
    b = lua.globals().MarketwrightBrain
    assert b.v == 1 and b.collector is True and b.at == 1796500000
    assert b.outbox == 1796400000 and b.acked == 6
    assert b.scans == 5   # ours twice, prices and listings, and the guildmate's
    e = b['markets'][fx.MARKET][2589]
    assert e.sold == round(5 * 86400 / 60, 1) and e.typ == 61 and e.low == 61
    with open(tmp_path / 'MarketwrightBrain' / 'MarketwrightBrain.toc') as f:
        toc = f.read()
    assert '## Interface: 16001' in toc and 'Brain.lua' in toc


def test_no_outbox_no_ack(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(None, items=[(5, 1, 1, 1)], scan_at=9))), 'ACC')
    text = brain.text(st, 'ACC', now=1)
    assert 'acked' not in text and 'outbox' not in text
    lua = lua_runtime()
    lua.execute(text)
    assert lua.globals().MarketwrightBrain.collector is True
    # a scan's prices alone the game has already: not sent back
    m = lua.globals().MarketwrightBrain['markets']
    assert m is None or m[fx.MARKET] is None or m[fx.MARKET][5] is None


def test_forge_once(tmp_path):
    inbox, data = tmp_path / 'inbox', tmp_path / 'data'
    inbox.mkdir()
    f = fx.write(inbox / 'Marketwright-ACC-1796500000.lua',
                 fx.saved([fx.batch(1, 'w', 1000, fx.sweep(1000, [(2589, 50, 20)], full=True))]))
    old = time.time() - 60
    os.utime(f, (old, old))
    fx.write(inbox / 'notes.txt', 'not ours')
    sent = []
    got = forge.once(str(inbox), str(data), 'gamingpc', send=lambda p, d, log=None: sent.append((os.path.basename(p), d)) or True,
                     log=lambda m: None, now=5)
    assert got == ['ACC']
    assert sent == [('MarketwrightBrain.toc', 'gamingpc'), ('MarketwrightBrain-Brain.lua', 'gamingpc')]
    assert not os.path.exists(f) and os.path.exists(data / 'inbox-done' / 'Marketwright-ACC-1796500000.lua')
    assert os.path.exists(inbox / 'notes.txt')
    # nothing new: nothing sent
    sent.clear()
    assert forge.once(str(inbox), str(data), 'gamingpc', send=lambda *a, **k: sent.append(a) or True, log=lambda m: None) == []
    assert sent == []


def test_forge_leaves_a_file_still_arriving(tmp_path):
    inbox = tmp_path / 'inbox'
    inbox.mkdir()
    fx.write(inbox / 'Marketwright-ACC-1.lua', fx.saved([]))
    assert forge.once(str(inbox), str(tmp_path / 'data'), 'pc', send=lambda *a, **k: True, log=lambda m: None) == []
    assert os.path.exists(inbox / 'Marketwright-ACC-1.lua')


def make_wow(tmp_path):
    wow = tmp_path / 'wow'
    sv = wow / 'WTF' / 'Account' / 'ACC' / 'SavedVariables'
    sv.mkdir(parents=True)
    (wow / 'Interface' / 'AddOns').mkdir(parents=True)
    return wow, sv / 'Marketwright.lua'


def test_gamepc_sends_once_per_save_and_never_writes_the_saved_file(tmp_path):
    wow, saved = make_wow(tmp_path)
    fx.write(saved, fx.saved([]))
    old = time.time() - 60
    os.utime(saved, (old, old))
    before = (saved.read_bytes(), os.path.getmtime(saved))
    sent = []
    g = GamePC(str(wow), 'ACC', 'satc-forge', downloads=str(tmp_path / 'dl'), state=str(tmp_path / 'state.txt'),
               send=lambda p, d, log=None: sent.append((os.path.basename(p), d, open(p, 'rb').read())) or True,
               log=lambda m: None)
    assert g.push() is True
    assert sent[0][0] == 'Marketwright-ACC-%d.lua' % int(old) and sent[0][1] == 'satc-forge' and sent[0][2] == before[0]
    assert g.push() is False                                   # not saved again: not sent again
    assert (saved.read_bytes(), os.path.getmtime(saved)) == before
    # a fresh run remembers what went
    g2 = GamePC(str(wow), 'ACC', 'satc-forge', downloads=str(tmp_path / 'dl'), state=str(tmp_path / 'state.txt'),
                send=lambda *a, **k: sent.append(a) or True, log=lambda m: None)
    assert g2.push() is False
    # saved again, but only just: waits until it's been still a few seconds
    os.utime(saved, None)
    assert g2.push() is False
    assert g2.push(now=time.time() + 10) is True


def test_gamepc_send_failure_tries_again(tmp_path):
    wow, saved = make_wow(tmp_path)
    fx.write(saved, fx.saved([]))
    old = time.time() - 60
    os.utime(saved, (old, old))
    ok = [False]
    g = GamePC(str(wow), 'ACC', 'f', downloads=str(tmp_path / 'dl'), state=str(tmp_path / 's.txt'),
               send=lambda *a, **k: ok[0], log=lambda m: None)
    assert g.push() is False
    ok[0] = True
    assert g.push() is True


def test_gamepc_installs_the_brain(tmp_path):
    wow, _ = make_wow(tmp_path)
    dl = tmp_path / 'dl'
    dl.mkdir()
    g = GamePC(str(wow), 'ACC', 'f', downloads=str(dl), state=str(tmp_path / 's.txt'), send=lambda *a, **k: True,
               log=lambda m: None)
    assert g.pull() is False                                   # nothing there
    fx.write(dl / 'MarketwrightBrain-Brain.lua', 'MarketwrightBrain = { v = 1 }\n')
    assert g.pull() is False                                   # no toc yet, and none installed: wait for it
    fx.write(dl / 'MarketwrightBrain.toc', brain.TOC)
    assert g.pull() is True
    addon = wow / 'Interface' / 'AddOns' / 'MarketwrightBrain'
    assert (addon / 'Brain.lua').read_text() == 'MarketwrightBrain = { v = 1 }\n'
    assert (addon / 'MarketwrightBrain.toc').exists()
    assert not (dl / 'MarketwrightBrain-Brain.lua').exists()
    # a newer one, under the name Downloads gave it, beside an older copy: the newest goes in, the older is cleared
    fx.write(dl / 'MarketwrightBrain-Brain.lua', 'MarketwrightBrain = { v = 1, at = 1 }\n')
    newer = dl / 'MarketwrightBrain-Brain (1).lua'
    fx.write(newer, 'MarketwrightBrain = { v = 1, at = 2 }\n')
    t = time.time() + 5
    os.utime(newer, (t, t))
    assert g.pull() is True
    assert (addon / 'Brain.lua').read_text() == 'MarketwrightBrain = { v = 1, at = 2 }\n'
    assert not list(dl.glob('MarketwrightBrain-Brain*.lua'))


def test_gamepc_keeps_a_newer_installed_brain(tmp_path):
    wow, _ = make_wow(tmp_path)
    dl = tmp_path / 'dl'
    dl.mkdir()
    addon = wow / 'Interface' / 'AddOns' / 'MarketwrightBrain'
    addon.mkdir()
    fx.write(addon / 'MarketwrightBrain.toc', brain.TOC)
    fx.write(addon / 'Brain.lua', 'MarketwrightBrain = { at = 2 }\n')
    old = dl / 'MarketwrightBrain-Brain.lua'
    fx.write(old, 'MarketwrightBrain = { at = 1 }\n')
    t = time.time() - 600
    os.utime(old, (t, t))
    g = GamePC(str(wow), 'ACC', 'f', downloads=str(dl), state=str(tmp_path / 's.txt'), send=lambda *a, **k: True,
               log=lambda m: None)
    assert g.pull() is False
    assert (addon / 'Brain.lua').read_text() == 'MarketwrightBrain = { at = 2 }\n'


def test_gamepc_starter_brain_makes_a_collector_and_never_replaces_a_real_one(tmp_path):
    wow, _ = make_wow(tmp_path)
    g = GamePC(str(wow), 'ACC', 'f', downloads=str(tmp_path / 'dl'), state=str(tmp_path / 's.txt'),
               send=lambda *a, **k: True, log=lambda m: None)
    assert g.starter(now=1796500000) is True
    addon = wow / 'Interface' / 'AddOns' / 'MarketwrightBrain'
    lua = lua_runtime()
    lua.execute((addon / 'Brain.lua').read_text())
    b = lua.globals().MarketwrightBrain
    assert b.collector is True and b.v == 1 and b.at == 1796500000 and b.acked is None and b['markets'] is None
    assert (addon / 'MarketwrightBrain.toc').read_text() == brain.TOC
    # a real one in place: left alone
    fx.write(addon / 'Brain.lua', 'MarketwrightBrain = { v = 1, acked = 9 }\n')
    assert g.starter() is False
    assert (addon / 'Brain.lua').read_text() == 'MarketwrightBrain = { v = 1, acked = 9 }\n'
