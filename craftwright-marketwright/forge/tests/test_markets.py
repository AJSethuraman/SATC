"""Horde, Alliance and a neutral house are separate markets: the brain keeps each item's figures under its own
market's key, so one faction's sales never show on the other's tooltip."""
import brain
import fixtures as fx
from store import Store


def _in(market, text):
    return text.replace(fx.MARKET, market)


def test_markets_kept_apart(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    h, a = fx.MARKET, 'Realm-Alliance'
    b = [fx.batch(1, 'w', 1000, fx.sweep(1000, [(2589, 50, 20)], full=True)),
         fx.batch(2, 'w', 1060, fx.sweep(1060, [(2589, 50, 15)])),
         fx.batch(3, 'w', 1000, _in(a, fx.sweep(1000, [(2589, 70, 90)], full=True))),
         fx.batch(4, 'w', 1060, _in(a, fx.sweep(1060, [(2589, 70, 50)]))),
         fx.batch(5, 's', 1000, fx.snapshot(1000, [(2589, 50, 20, 61)], by='Me-Realm')),
         fx.batch(6, 's', 1001, _in(a, fx.snapshot(1001, [(2589, 70, 90, 75)], by='Me-Realm')))]
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    text = brain.text(st, 'ACC', now=1)
    from test_brain_link import lua_runtime
    lua = lua_runtime()
    lua.execute(text)
    m = lua.globals().MarketwrightBrain.markets
    horde, alliance = m[h][2589], m[a][2589]
    assert horde.sold == round(5 * 86400 / 60, 1) and horde.typ == 61
    assert alliance.sold == round(40 * 86400 / 60, 1) and alliance.typ == 75
