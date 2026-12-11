"""A file with an update's or a request's name that is junk is refused and moved aside, whatever is wrong with it: it
must never stop the pass, or it is met again every 30 seconds and no saved file is read behind it."""
import io
import os
import zipfile

import fixtures as fx
import forge
import signing

KEY = bytes(range(32))


def setup(tmp_path):
    inbox, data, code = tmp_path / 'in', tmp_path / 'data', tmp_path / 'code'
    for d in (inbox, data, code):
        d.mkdir()
    (data / 'forge.key').write_text(KEY.hex() + '\n')
    return str(inbox), str(data), str(code)


def put(inbox, name, body):
    p = os.path.join(inbox, name)
    with open(p, 'wb') as f:
        f.write(body)
    os.utime(p, (1, 1))
    return p


def refused(data):
    d = os.path.join(data, 'refused')
    return sorted(os.listdir(d)) if os.path.isdir(d) else []


def zip_of(members):
    out = io.BytesIO()
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_STORED) as z:
        for k, v in members:
            z.writestr(k, v)
    return out.getvalue()


def test_an_update_whose_signature_is_not_ascii_is_refused(tmp_path):
    inbox, data, code = setup(tmp_path)
    put(inbox, 'MarketwrightForge-100.zip', zip_of([('manifest.json', b'{"t": 100, "files": {}}'),
                                                    ('manifest.sig', 'caf\u00e9'.encode('utf-8'))]))
    logs = []
    assert forge.apply_update(inbox, data, code_dir=code, log=logs.append) == 0
    assert refused(data) == ['MarketwrightForge-100.zip'] and os.listdir(inbox) == []
    assert 'signature' in logs[0]


def test_an_update_with_a_damaged_member_is_refused(tmp_path):
    inbox, data, code = setup(tmp_path)
    body = zip_of([('manifest.json', b'{"t": 100, "files": {"forge/a.py": "MARKER"}}'), ('manifest.sig', b'00')])
    assert body.count(b'MARKER') == 1
    put(inbox, 'MarketwrightForge-100.zip', body.replace(b'MARKER', b'BROKEN'))   # the member no longer matches its CRC
    assert forge.apply_update(inbox, data, code_dir=code, log=lambda m: None) == 0
    assert refused(data) == ['MarketwrightForge-100.zip'] and os.listdir(inbox) == []


def test_a_request_whose_signature_is_not_ascii_is_refused(tmp_path):
    inbox, data, _ = setup(tmp_path)
    put(inbox, 'Marketwright-request-100.txt', '{"t": 100, "job": "status", "args": {}}\ncaf\u00e9\n'.encode('utf-8'))
    assert forge.requests(inbox, data, None, send=lambda *a, **k: True, log=lambda m: None) == []
    assert refused(data) == ['Marketwright-request-100.txt'] and os.listdir(inbox) == []


def test_anything_else_wrong_with_one_is_a_refusal_too(tmp_path, monkeypatch):
    inbox, data, code = setup(tmp_path)

    def boom(*a):
        raise RuntimeError('not thought of')
    monkeypatch.setattr(signing, 'open_update', boom)
    monkeypatch.setattr(signing, 'open_request', boom)
    put(inbox, 'MarketwrightForge-100.zip', b'x')
    put(inbox, 'Marketwright-request-100.txt', b'x')
    assert forge.apply_update(inbox, data, code_dir=code, log=lambda m: None) == 0
    assert forge.requests(inbox, data, None, send=lambda *a, **k: True, log=lambda m: None) == []
    assert refused(data) == ['Marketwright-request-100.txt', 'MarketwrightForge-100.zip']


def test_a_saved_file_behind_junk_is_still_read_in_the_same_pass(tmp_path, monkeypatch):
    inbox, data, _ = setup(tmp_path)
    monkeypatch.setattr(forge, 'FRESH', False)
    put(inbox, 'MarketwrightForge-100.zip', zip_of([('manifest.json', b'{}'), ('manifest.sig', b'\xff\xfe')]))
    put(inbox, 'Marketwright-request-100.txt', b'{}\n\xc3\xa9\n')
    saved = fx.write(os.path.join(inbox, 'Marketwright-ACC-200.lua'),
                     fx.saved([fx.batch(1, 's', 170, fx.snapshot(170, [(2589, 50, 15, 60)]))]))
    os.utime(str(saved), (1, 1))
    logs = []
    assert forge.tick(inbox, data, None, log=logs.append) is False
    assert os.listdir(inbox) == []
    assert os.path.exists(os.path.join(data, 'inbox-done', 'Marketwright-ACC-200.lua'))
    assert any('1 new batches' in m for m in logs)


def test_signing_itself_says_refused_for_a_damaged_member(tmp_path):
    import pytest
    body = zip_of([('manifest.json', b'{"t": 100, "files": {"forge/a.py": "MARKER"}}'), ('manifest.sig', b'00')])
    p = tmp_path / 'u.zip'
    p.write_bytes(body.replace(b'MARKER', b'BROKEN'))
    with pytest.raises(signing.Refused):
        signing.open_update(KEY, str(p))
    with pytest.raises(signing.Refused):
        signing.open_request(KEY, '{"t": 1}\ncaf\u00e9')
