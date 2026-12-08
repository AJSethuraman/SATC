"""End to end: the game's own recorder (Marketwright/Record.lua, run in Lua as the game tests are) writes a saved
file; the Forge reads it, works out sales, takedowns and re-ups, and writes a brain; the game loads that brain and
drops what the Forge has. The scenario is tests/e2e_forge.lua."""
import os

import pytest

import forge

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))          # craftwright-marketwright
TESTS = os.path.join(ROOT, 'tests')


def runtimes():
    out = []
    for name in ('lupa.lua51', 'lupa'):
        try:
            out.append(__import__(name, fromlist=['LuaRuntime']))
        except ImportError:
            pass
    if not out:
        pytest.skip('needs lupa, as run_tests.py does')
    return out


def game():
    lua = runtimes()[0].LuaRuntime()
    lua.execute('TEST_ROOT = %r ADDON_ROOT = %r MW_ROOT = %r' % (
        TESTS, os.path.join(ROOT, 'Craftwright'), os.path.join(ROOT, 'Marketwright')))
    lua.globals().print = lambda *a: None
    lua.execute('dofile(%r)' % os.path.join(TESTS, 'e2e_forge.lua'))
    return lua


def test_game_to_forge_and_back(tmp_path):
    lua = game()
    g = lua.globals()
    n, oid = int(g.OUTBOX_N), int(g.OUTBOX_ID)
    assert n >= 7   # two sweeps, a batch of searches, two scans' prices and listings
    inbox, data = tmp_path / 'inbox', tmp_path / 'data'
    inbox.mkdir()
    saved = inbox / 'Marketwright-ACC-1796500000.lua'
    saved.write_text(g.DUMP, encoding='utf-8')
    os.utime(saved, (1, 1))   # not still arriving
    sent = []
    got = forge.once(str(inbox), str(data), 'desktop', send=lambda p, d, log=None: sent.append(p) or True,
                     log=lambda m: None)
    assert got == ['ACC']
    brain_lua = [p for p in sent if p.endswith('.lua')][0]
    with open(brain_lua, encoding='utf-8') as f:
        text = f.read()

    left, b = lua.globals().BrainBack(text)
    assert int(left) == 0, 'the Forge had every batch: the outbox is empty'
    assert b.outbox == oid and int(b.acked) == n
    items = b['markets'][lua.globals().Marketwright.MarketKey()]
    linen, wool = items[2589], items[2592]
    assert linen is not None and float(linen.sold) > 0, 'linen: a listing with days left gone in 15 minutes, sold'
    assert wool is not None and int(wool.takedowns) >= 1 and int(wool.reups) >= 1, 'wool: taken down, then re-posted'
    assert int(wool.sellers) == 2
    # linen's sales each hour, as the item page reads them: the 60 its two searches a minute apart saw bought (the
    # searches' to count for that minute, analyze.search_looks), then the 20 gone in the 15 minutes between the scans,
    # less linen's takedown share (none seen, drawn a little toward wool's: analyze.item_share)
    t0, counts = lua.eval('function(id) local t0, c = Marketwright.ForgeHours(id) return t0, c end')(2589)
    counts = [counts[k] for k in range(1, 169)]
    assert t0 is not None and t0 % 3600 == 0 and len(counts) == 168 and None not in counts
    assert 78 <= sum(counts) <= 80 and abs(counts[-1] + counts[-2] - sum(counts)) <= 0.1
    # how the market's hours were watched, the same hours: the last ones close together, as the game reads it
    c0, marks = lua.eval('function() local t0, m = Marketwright.ForgeCover() return t0, m end')()
    marks = [marks[k] for k in range(1, 169)]
    assert c0 == t0 and set(marks) <= {0, 1, 2} and 2 in marks[-2:] and marks[0] == 0

    # the same saved file again changes nothing, and a newer one with nothing new keeps the acknowledgement
    again = inbox / 'Marketwright-ACC-1796500001.lua'
    again.write_text(g.DUMP, encoding='utf-8')
    os.utime(again, (1, 1))
    sent.clear()
    forge.once(str(inbox), str(data), 'desktop', send=lambda p, d, log=None: sent.append(p) or True, log=lambda m: None)
    with open([p for p in sent if p.endswith('.lua')][0], encoding='utf-8') as f:
        assert 'acked = %d' % n in f.read()
