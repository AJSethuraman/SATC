"""How many times a customer came before is read straight from the books, not by rebuilding the
whole team's book for every row of the list every second."""
from test_group import world

LOCK = {"player": ("Me", "WARLOCK", 60, "Thunder Bluff")}
T = "ServiceInviter_Test.Jobs"


def test_before_counts_every_book_without_rebuilding_them():
    g = world(LOCK, "summons = { price = 35 }")
    g.run('ServiceInviterDB.customers = { Kaldrok = { n = 3, worth = 100 } }')
    g.run('ServiceInviterDB.teambooks = { Bone = { rev = 1, customers = { kaldrok = { n = 2 }, Other = { n = 9 } } },'
          ' Yeet = { rev = 1, customers = { Kaldrok = { n = 4 } } } }')
    g.run(f'BOOKS = 0 local real = {T}.Book {T}.Book = function() BOOKS = BOOKS + 1 return real() end')
    before = g.eval(f'function(j) return {T}.Before(j) end')
    job = lambda body: g.eval("{ %s }" % body)
    assert before(job('name = "Kaldrok"')) == 9
    assert before(job('name = "KALDROK", recorded = true')) == 8
    assert before(job('name = "Nobody"')) == 0
    assert before(job('name = "Nobody", recorded = true')) == 0
    assert before(job('name = "Kaldrok", previewBefore = 5')) == 5
    assert g.eval("BOOKS") == 0
