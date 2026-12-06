import pytest

import luasv
import pack

SAVED = r'''
MarketwrightDB = {
["autoScan"] = true,
["log"] = {
"line \"one\"", -- [1]
"tab\there\nnew\\slash", -- [2]
},
["n"] = -12,
["f"] = 1.5,
["e"] = 1e+30,
["neg"] = -3.25e-2,
["hex"] = 0x1F,
[42] = "answer",
["deep"] = { { ["a"] = 1 }, { ["a"] = 2 }, nil, false },
["bytes"] = "caf\195\169",
["nl"] = "a\
b",
}
Other = { 1, 2, 3; 4 }
'''


def test_saved_file_shapes():
    sv = luasv.loads(SAVED)
    db = sv['MarketwrightDB']
    assert db['autoScan'] is True
    assert luasv.array(db['log']) == ['line "one"', 'tab\there\nnew\\slash']
    assert db['n'] == -12 and db['f'] == 1.5 and db['e'] == 1e30 and db['neg'] == -0.0325 and db['hex'] == 31
    assert db[42] == 'answer'
    deep = db['deep']
    assert deep[1]['a'] == 1 and deep[2]['a'] == 2 and deep[3] is None and deep[4] is False
    assert db['bytes'] == 'café'
    assert db['nl'] == 'a\nb'
    assert luasv.array(sv['Other']) == [1, 2, 3, 4]


def test_bad_file_refuses():
    with pytest.raises(luasv.ParseError):
        luasv.loads('X = { ["a"] = @ }')


def test_unpack_every_framing():
    text = 'key,count\n1,2\n'
    for w in (15, -15, 31):
        enc, data = pack.pack(text, w)
        assert pack.unpack(enc, data) == text
    assert pack.unpack('csv', 'a,b') == 'a,b'
    assert pack.unpack('deflate+base64', '!!notbase64') is None
    assert pack.unpack('other', 'x') is None
