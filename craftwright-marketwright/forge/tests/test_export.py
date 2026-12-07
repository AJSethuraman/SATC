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


def test_the_brain_carries_supply_for_the_market_window(tmp_path):
    # the market window's figures come from the Forge: how many are listed now, and each day's middle price and
    # listed count, so the game can say a price rose with supply falling (a confirmed rally) or not
    import brain
    st = Store(str(tmp_path / 'a.sqlite'))
    t0 = 10 * DAY
    b = (fx.our_scan(1, t0, [(2589, 5, 305, 4)] * 6) + fx.our_scan(3, t0 + 900, [(2589, 5, 305, 4)] * 4)
         + [fx.all_sold(5, t0 - 100, item=99)])
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    text = brain.text(st, 'ACC', now=t0 + DAY)
    line = next(l for l in text.splitlines() if l.strip().startswith('[2589]'))
    assert 'listed = 20,' in line
    assert 'd = "10:61:25"' in line


def test_days_text():
    import brain
    assert brain.days_text([[1, 5, 7], [2, None, 3], [3, 9, None]]) == '1:5:7,2::3,3:9:'
    assert brain.days_text([[d, d, d] for d in range(20)]).split(',')[0] == '12:12:12'   # the last 8 days only


def test_each_scans_price_of_the_last_two_days(tmp_path):
    # the day's path, not only its middle: each full scan's price, today's and yesterday's, oldest first
    import brain
    st = Store(str(tmp_path / 'a.sqlite'))
    t0 = 10 * DAY
    b = (fx.our_scan(1, t0 - DAY, [(2589, 5, 300, 4)] * 2)            # two days back: left out
         + fx.our_scan(3, t0 + 100, [(2589, 5, 305, 4)] * 2)           # yesterday
         + fx.our_scan(5, t0 + DAY + 600, [(2589, 5, 350, 4)] * 2)     # today, three scans
         + fx.our_scan(7, t0 + DAY + 1800, [(2589, 5, 350, 4)] * 2)
         + fx.our_scan(9, t0 + DAY + 4200, [(2589, 5, 220, 4)] * 2)
         + [fx.all_sold(11, t0 - 100, item=99)])
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    mk = export.busiest(st)
    pts = export.scans(st, mk)[2589]
    assert pts == [(t0 + 100, 61), (t0 + DAY + 600, 70), (t0 + DAY + 1800, 70), (t0 + DAY + 4200, 44)]
    got = export.read(export.text(st, now=t0 + DAY + 5000))
    assert got['items']['2589']['scans'] == [list(p) for p in pts]
    line = next(l for l in brain.text(st, 'ACC', now=t0 + DAY + 5000).splitlines() if l.strip().startswith('[2589]'))
    assert ('s = "%d:61,1448:70,1468:,1508:44"' % (t0 + 100)) in line


def test_scans_text():
    import brain
    assert brain.scans_text([]) == ''
    # minutes after the first scan, and a price left out when it's the same as the scan before
    assert brain.scans_text([(6000, 50), (6600, 50), (7200, 55), (7290, 50)]) == '6000:50,10:,20:55,21:50'


def test_a_day_of_reloads_cant_swell_the_brain(tmp_path):
    st = Store(str(tmp_path / 'a.sqlite'))
    t0 = 10 * DAY
    b = []
    for k in range(export.SCAN_CAP + 10):
        b += fx.our_scan(1 + 2 * k, t0 + 60 * k, [(2589, 5, 305 + k, 4)])
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(b))), 'ACC')
    pts = export.scans(st, export.busiest(st))[2589]
    assert len(pts) == export.SCAN_CAP and pts[-1][0] == t0 + 60 * (export.SCAN_CAP + 9)   # the newest kept
