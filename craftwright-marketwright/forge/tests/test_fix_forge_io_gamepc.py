"""A brain already waiting in Downloads goes in before any starter is thought of."""
import fixtures as fx  # noqa: F401  (the path)
import gamepc


def test_a_brain_waiting_in_downloads_is_installed_not_a_starter(tmp_path, monkeypatch):
    wow, dl = tmp_path / 'wow', tmp_path / 'dl'
    (wow / 'Interface' / 'AddOns').mkdir(parents=True)
    dl.mkdir()
    (dl / 'MarketwrightBrain.toc').write_text('## Interface: 16001\nBrain.lua\n')
    (dl / 'MarketwrightBrain-Brain.lua').write_text('MarketwrightBrain = { v = 1, at = 9 }\n')
    monkeypatch.setattr(gamepc.tempfile, 'gettempdir', lambda: str(tmp_path))
    logs = []
    assert gamepc.main(['--wow', str(wow), '--forge', 'satc-forge', '--once'], send=lambda *a, **k: True,
                       downloads=str(dl), log=logs.append) == 0
    brain = wow / 'Interface' / 'AddOns' / 'MarketwrightBrain' / 'Brain.lua'
    assert 'at = 9' in brain.read_text()
    assert not (dl / 'MarketwrightBrain-Brain.lua').exists()
    assert not any('starter' in m for m in logs)


def test_with_nothing_waiting_the_starter_still_goes_in(tmp_path, monkeypatch):
    wow = tmp_path / 'wow'
    (wow / 'Interface' / 'AddOns').mkdir(parents=True)
    monkeypatch.setattr(gamepc.tempfile, 'gettempdir', lambda: str(tmp_path))
    assert gamepc.main(['--wow', str(wow), '--forge', 'satc-forge', '--once'], send=lambda *a, **k: True,
                       downloads=str(tmp_path / 'dl'), log=lambda m: None) == 0
    assert 'collector = true' in (wow / 'Interface' / 'AddOns' / 'MarketwrightBrain' / 'Brain.lua').read_text()
