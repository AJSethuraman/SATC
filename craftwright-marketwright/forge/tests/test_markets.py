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
    # our scans a minute apart in each house: 5 gone in the Horde's, 40 in the Alliance's; every search a sale
    b = (fx.our_scan(1, 1000, [(2589, 5, 305, 4)] * 4) + fx.our_scan(3, 1060, [(2589, 5, 305, 4)] * 3)
         + fx.our_scan(5, 1001, [(2589, 10, 750, 4)] * 9, market=a) + fx.our_scan(7, 1061, [(2589, 10, 750, 4)] * 5, market=a)
         + [fx.all_sold(9, 500, item=99), fx.all_sold(10, 501, item=99, market=a)])
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    text = brain.text(st, 'ACC', now=1)
    from test_brain_link import lua_runtime
    lua = lua_runtime()
    lua.execute(text)
    m = lua.globals().MarketwrightBrain.markets
    horde, alliance = m[h][2589], m[a][2589]
    assert horde.sold == round(5 * 86400 / 60, 1) and horde.typ == 61
    assert alliance.sold == round(40 * 86400 / 60, 1) and alliance.typ == 75
