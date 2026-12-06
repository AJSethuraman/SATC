"""Every look at the house used together: sweeps, our full scans and guildmates', one timeline per item; long gaps
read listing by listing where our own scans allow; the hours of the day weighed. The owner, 6 Dec 2026: "It should all
be used together not disparately" and "long gaps have to have some analysis done"."""
import analyze
import fixtures as fx
from store import Store

DAY = 86400
H = 3600
T = 10 * DAY + 20 * H      # 8 pm


def _ingest(tmp_path, batches):
    st = Store(str(tmp_path / 'a.sqlite'))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(batches))), 'ACC')
    return st


def test_a_guildmates_scans_carry_on_where_the_sweeps_stopped(tmp_path):
    b = [fx.batch(1, 'w', T, fx.sweep(T, [(2589, 50, 100)], full=True)),
         fx.batch(2, 'w', T + 60, fx.sweep_header_only(T + 60)),
         fx.batch(3, 'w', T + 120, fx.sweep_header_only(T + 120)),
         # a guildmate's scans: the first a moment after a sweep, reading the same
         fx.batch(4, 's', T + 30, fx.snapshot(T + 30, [(2589, 50, 100, 55)])),
         fx.batch(5, 's', T + 900, fx.snapshot(T + 900, [(2589, 50, 80, 55)])),
         fx.batch(6, 's', T + 1800, fx.snapshot(T + 1800, [(2589, 50, 70, 55)]))]
    e = analyze.items(_ingest(tmp_path, b))[2589]
    assert e['sold'] == round(30 * DAY / 1800, 1)    # 20 then 10, over half an hour of looks
    assert e['hrs'] == 0.5 and e['hrs_close'] == 0.5 and e['est'] == 0


def test_gear_that_sweeps_and_scans_count_differently_is_read_from_sweeps(tmp_path):
    # a sweep says 1 listed, a scan a moment later 33 (versions "of the Bear" counted apart): not the same item
    b = [fx.batch(1, 'w', T, fx.sweep(T, [(10123, 142868, 1)], full=True)),
         fx.batch(2, 'w', T + 60, fx.sweep_header_only(T + 60)),
         fx.batch(3, 's', T + 30, fx.snapshot(T + 30, [(10123, 17599, 33, 20000)])),
         fx.batch(4, 's', T + 900, fx.snapshot(T + 900, [(10123, 17599, 20, 20000)]))]
    e = analyze.items(_ingest(tmp_path, b))[10123]
    assert e['sold'] == 0 and e['hrs'] == round(60 / H, 1)


def _searches_40_sold_10_down(t):
    # Ann's 40 at the cheapest sold; Cal's 10 above Bob's that stayed were taken down
    return fx.batch(9, 'q', t, fx.searches(t - 200, t, [
        (t - 200, 2589, 'c', [(40, 40, 'Ann', 40000), (50, 5, 'Bob', 40000), (70, 10, 'Cal', 40000)]),
        (t - 100, 2589, 'c', [(50, 5, 'Bob', 40000)])]))


def _our_scans(a, b):
    # 8 pm: five listings of 20, three with 12 hours or more left (band 4 here), two under 12 (band 3)
    rows_a = ['2589,20,1000,0,4,'] * 3 + ['2589,20,1000,0,3,'] * 2
    rows_b = ['2589,20,1000,0,4,']
    return [fx.batch(10, 's', a, fx.snapshot(a, [(2589, 50, 100, 50)], by='Me-Realm')),
            fx.raw_scan(11, a, rows_a),
            fx.batch(12, 's', b, fx.snapshot(b, [(2589, 50, 20, 50)], by='Me-Realm')),
            fx.raw_scan(13, b, rows_b)]


def test_overnight_between_our_scans_read_listing_by_listing(tmp_path):
    # 10 hours: of the four listings gone, the two that had 12 hours or more couldn't have run out (40 units); the
    # two that had less might have. Of what's gone, a fifth is taken down (the searches): 32 sold.
    b = _our_scans(T, T + 10 * H) + [_searches_40_sold_10_down(T - H)]
    e = analyze.items(_ingest(tmp_path, b))[2589]
    assert e['sold'] == round(32 * DAY / (10 * H), 1)
    assert e['hrs'] == 10 and e['hrs_close'] == 0 and e['est'] == 1


def test_a_guildmates_long_gap_counts_at_the_share_learned_from_ours(tmp_path):
    # ours, 10 hours apart: 32 sold of 80 gone in all (40%). A guildmate's two scans 3 hours apart after: 20 gone, 8.
    b = _our_scans(T, T + 10 * H) + [_searches_40_sold_10_down(T - H),
         fx.batch(20, 's', T + 12 * H, fx.snapshot(T + 12 * H, [(2589, 50, 50, 50)])),
         fx.batch(21, 's', T + 15 * H, fx.snapshot(T + 15 * H, [(2589, 50, 30, 50)]))]
    e = analyze.items(_ingest(tmp_path, b))[2589]
    assert e['sold'] == round((32 + 8) * DAY / (15 * H), 1)
    assert e['hrs'] == 15


def test_with_no_searches_to_learn_from_a_long_gap_isnt_counted(tmp_path):
    got = analyze.items(_ingest(tmp_path, _our_scans(T, T + 10 * H)))
    assert 'sold' not in got.get(2589, {})


def test_hours_of_the_day_weighed(tmp_path):
    # sweeps every 10 minutes, 8 to 9 pm on two days and 3 to 4 am once; 100 sold, all in the evenings
    b, n, listed = [], 1, 400
    for start in (T, T + DAY, T + DAY - 17 * H):
        for k in range(7):
            t = start + k * 600
            rows = []
            if start != T + DAY - 17 * H and k:
                listed -= 50 if k == 1 else 0
                rows = [(2589, 50, listed)] if k == 1 else []
            if k == 0 and n == 1:
                b.append(fx.batch(n, 'w', t, fx.sweep(t, [(2589, 50, listed)], full=True)))
            else:
                b.append(fx.batch(n, 'w', t, fx.sweep(t, rows)))
            n += 1
    e = analyze.items(_ingest(tmp_path, b))[2589]
    # evenings sell 50 an hour, the night hour none (weighed at the floor, 0.2): 2 evening hours weigh 2 each
    assert e['sold'] == round(100 * DAY / (2 * H * 2 + H * 0.2), 1)
    assert e['hrs'] == 3
