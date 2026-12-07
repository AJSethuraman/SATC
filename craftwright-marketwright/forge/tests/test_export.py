import export
import fixtures as fx
from store import Store

DAY = 86400


def test_market_carries_sales_usual_and_listed(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    t0 = 10 * DAY
    b = (fx.our_scan(1, t0, [(2589, 5, 305, 4)] * 6) + fx.our_scan(3, t0 + 900, [(2589, 5, 305, 4)] * 4)
         + [fx.all_sold(5, t0 - 100, item=99)])
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    got = export.read(export.text(st, now=t0 + DAY))
    e = got['items']['2589']
    assert e['sold'] > 0                       # the Forge's own count, from two full scans
    assert e['listed'] == 20 and e['listed_t'] == t0 + 900   # the newest scan's, not the first
    assert e['daily'] == [[10, 61, 25]]        # the day's middle typical (61 each) and listed
    assert got['counts']['scans'] >= 2              # the archive's counts come along


def test_the_job_is_one_the_forge_takes():
    import signing
    assert 'market' in signing.JOBS
