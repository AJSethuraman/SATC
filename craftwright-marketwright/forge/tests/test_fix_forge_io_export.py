"""A brain's recent figures are asked of the archive for those days only: nothing is ever deleted from it, so reading
all of it for the last 2 and 8 days grows without end."""
import fixtures as fx
import export
from store import Store

DAY = 86400
T0 = 100 * DAY + 3600


class Counting:
    """The database, counting the rows handed back."""

    def __init__(self, db):
        self.db, self.rows = db, 0

    def execute(self, sql, args=()):
        for r in self.db.execute(sql, args):
            self.rows += 1
            yield r


def _store(tmp_path, days=30):
    st = Store(str(tmp_path / 'a.sqlite'))
    batches = []
    for d in range(days):
        t = T0 + d * DAY
        batches.append(fx.batch(d + 1, 's', t, fx.snapshot(t, [(2589, 50 + d, 15 + d, 60 + d), (4306, 9, 3, 10 + d)])))
    # one item last seen long ago: its newest listed count is still its newest
    batches.append(fx.batch(days + 1, 's', T0 - 50 * DAY, fx.snapshot(T0 - 50 * DAY, [(7972, 5, 77, 6)])))
    st.ingest(str(fx.write(tmp_path / 'Marketwright-ACC-1.lua', fx.saved(batches))), 'ACC')
    return st


def test_the_last_two_days_scans_are_all_that_is_read(tmp_path):
    st = _store(tmp_path)
    want = export.scans(st, fx.MARKET)
    assert sorted(want) == [2589, 4306]
    assert [t for t, _ in want[2589]] == [T0 + 28 * DAY, T0 + 29 * DAY]
    assert export.scan_listed(st, fx.MARKET)[2589] == [(T0 + 28 * DAY, 43), (T0 + 29 * DAY, 44)]
    real, st.db = st.db, Counting(st.db)
    try:
        assert export.scans(st, fx.MARKET) == want
        assert st.db.rows <= 6          # 4 rows of the two days, and the question of which day is the last
        st.db.rows = 0
        assert export.scans(st) == want  # every market together: the same
        assert st.db.rows <= 6
    finally:
        st.db = real
        st.close()


def test_now_day_still_names_the_day(tmp_path):
    st = _store(tmp_path)
    try:
        day = (T0 + 10 * DAY) // DAY
        got = export.scans(st, fx.MARKET, now_day=day)
        assert [t for t, _ in got[2589]] == [T0 + 9 * DAY, T0 + 10 * DAY]
        assert export.scans(st, fx.MARKET, now_day=5) == {}
    finally:
        st.close()


def test_supply_since_gives_the_same_days_and_the_same_newest_listed(tmp_path):
    st = _store(tmp_path)
    full = export.supply(st, fx.MARKET)
    since = T0 + 22 * DAY
    real, st.db = st.db, Counting(st.db)
    try:
        got = export.supply(st, fx.MARKET, since=since)
        rows = st.db.rows
    finally:
        st.db = real
        st.close()
    assert sorted(got) == sorted(full)
    for i, (listed, t, daily) in full.items():
        assert got[i][:2] == (listed, t)
        assert got[i][2] == [d for d in daily if d[0] >= since // DAY]
    assert got[7972] == (77, T0 - 50 * DAY, [])
    assert len(got[2589][2]) == 8
    assert rows <= 16 + 3     # 8 days of 2 items, and each item's newest: not the 61 rows there are
