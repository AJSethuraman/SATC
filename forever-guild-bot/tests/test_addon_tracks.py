"""The add-ons' two tracks (the owner, 6 Dec 2026: make sure changes work in game before a full release).

Release (`addons-release`) is what everyone gets. Test (`addons-test`) is pushed to first; a guildie who opted in
gets an add-on from there while it carries a newer copy, and the released copy otherwise. Players see the .toc's
version. Release-track players are messaged about full releases only (a new <Name>-x.y.0 tag on the release
branch); testers about any change on their track. All offline: every repository here is a folder in tmp_path.
"""
import asyncio
import io
import sqlite3
import subprocess
import zipfile
from datetime import datetime, timedelta, timezone

import pytest

from guildbot import addons as A
from guildbot.db import Database
from test_all import GIZMO_ENTRY, _DmUser, _addon_bot, _addon_repo, _cmd_ix, _gizmo, _guild_list, _pick, _view, make_db


def _git(root, *args):
    return subprocess.run(["git", "-C", str(root), "-c", "user.name=t", "-c", "user.email=t@t",
                           "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false", *args],
                          check=True, capture_output=True).stdout.decode().strip()


def _on(repo, branch, new=False):
    _git(repo, "checkout", "-q", *(["-b"] if new else []), branch)


def _tag(repo, name, message=None, at="HEAD"):
    """An annotated tag, as the owner makes for a full release (or a plain one with message=None)."""
    _git(repo, "tag", "-f", *(["-a", "-m", message] if message else []), name, at)


class _Clock:
    """The bot's idea of now, moved forward by hand to get past the once-a-day limit."""

    def __init__(self, monkeypatch):
        import guildbot.bot as botmod
        self.now = datetime.now(timezone.utc)
        monkeypatch.setattr(botmod, "utcnow", lambda: self.now.isoformat(timespec="seconds"))

    def later(self, hours=21):
        self.now += timedelta(hours=hours)


def _overview(bot, uid):
    ix, sent = _cmd_ix(uid)
    asyncio.run(bot.tree.get_command("addons").callback(ix))
    return sent[-1]


def _toggle_testing(bot, uid):
    """Press the test-track button under /addons. Returns what the bot sent."""
    from guildbot.bot import AddonsView
    ix, sent = _cmd_ix(uid)
    button = [c for c in _view(AddonsView, bot, uid).children if not hasattr(c, "options")][0]
    asyncio.run(button.callback(ix))
    return sent[-1]


def _follow(bot, uid):
    """Take Gizmo and press the button for update messages."""
    got = _pick(bot, uid, "gizmo")
    ix, sent = _cmd_ix(uid)
    asyncio.run(got["view"].children[0].callback(ix))
    return got


def _lua(got):
    return zipfile.ZipFile(io.BytesIO(got["file"].fp.read())).read("Gizmo/Gizmo.lua")


# ---- versions ---------------------------------------------------------------------------------------------------

def test_the_version_from_the_toc_shows_in_addons_and_in_the_download(tmp_path, monkeypatch):
    _addon_repo(tmp_path / "repo", version="1.0.0")
    db, bot = _addon_bot(tmp_path, monkeypatch)
    f = _overview(bot, 9)["embed"].fields[0]
    assert f.name == "Gizmo 1.0.0" and "Version 1.0.0." in f.value
    got = _pick(bot, 9, "gizmo")
    assert got["content"].startswith("**Gizmo**, version 1.0.0\nThis is the **released version**.")
    row = db.addon_mine(9)["gizmo"]
    assert (row["version"], row["track"]) == ("1.0.0", "release")
    _addon_repo(tmp_path / "repo", lua="print(2)", note="Gizmo: faster bolts", version="1.0.1")
    f = _overview(bot, 9)["embed"].fields[0]
    assert f.name == "Gizmo 1.0.1" and "A newer version is out** (you have version 1.0.0)" in f.value


def test_an_addon_with_no_version_line_still_shows_its_build(tmp_path, monkeypatch):
    _addon_repo(tmp_path / "repo")
    db, bot = _addon_bot(tmp_path, monkeypatch)
    build = A.build_of(_gizmo(), tmp_path / "repo", "main")
    f = _overview(bot, 9)["embed"].fields[0]
    assert f.name == "Gizmo" and f"Build `{build}`" in f.value
    assert f"build `{build}`" in _pick(bot, 9, "gizmo")["content"]


def test_version_key_and_has_release():
    assert A.version_key("1.10.2") == (1, 10, 2) and A.version_key("1.1") is None and A.version_key(None) is None
    full = A.FullRelease("Gizmo-1.1.0", "1.1.0", [], ("abc1234def", "fff0000aaa"))
    assert A.has_release(full, "abc1234", None)                          # the tagged copy
    assert A.has_release(full, "fff0000", "1.0.9")                       # a later release-branch copy
    assert not A.has_release(full, "0123456", "1.0.9")                   # an older one
    assert not A.has_release(full, "0123456", None)                      # taken before versions were recorded
    assert A.has_release(full, "0123456", "1.1.0") and A.has_release(full, "0123456", "1.2.0")   # e.g. a test copy


def test_the_newest_full_release_is_the_highest_x_y_0_tag_on_the_release_branch(tmp_path):
    repo = tmp_path / "repo"
    g = _gizmo()
    _addon_repo(repo, version="1.0.0")
    assert A.full_release(g, repo, "main") is None                       # never had one
    _tag(repo, "Gizmo-1.0.0", "Launch")
    _addon_repo(repo, lua="print(2)", note="Gizmo: faster bolts", version="1.0.1")
    _tag(repo, "Gizmo-1.0.1", "a patch is not a full release")
    _tag(repo, "Gizmo-1.0.0-beta", "not a version")
    _tag(repo, "GizmoPlus-9.0.0", "another add-on")
    _addon_repo(repo, lua="print(3)", note="Gizmo: a boss", version="1.1.0")
    _tag(repo, "Gizmo-1.1.0", "- A boss at the end\n- Faster bolts\n\n")
    _tag(repo, "Gizmo-1.9.0")                                            # a plain tag: no notes, still a release
    _addon_repo(repo, lua="print(4)", note="Gizmo: typo", version="1.9.1")
    full = A.full_release(g, repo, "main")
    assert (full.tag, full.version, full.notes) == ("Gizmo-1.9.0", "1.9.0", [])
    _git(repo, "tag", "-d", "Gizmo-1.9.0")
    full = A.full_release(g, repo, "main")
    assert (full.tag, full.version, full.notes) == ("Gizmo-1.1.0", "1.1.0", ["A boss at the end", "Faster bolts"])
    tagged, patched = A.build_of(g, repo, "Gizmo-1.1.0"), A.build_of(g, repo, "main")
    assert A.has_release(full, tagged, None) and A.has_release(full, patched, None)
    assert not A.has_release(full, A.build_of(g, repo, "Gizmo-1.0.1"), None)
    _on(repo, "next", new=True)
    _addon_repo(repo, lua="print(5)", note="Gizmo: new zone", version="1.2.0")
    _tag(repo, "Gizmo-1.2.0", "New zone")
    assert A.full_release(g, repo, "main").tag == "Gizmo-1.1.0"          # tagged on the test track: not out yet
    assert A.full_release(g, repo, "next").tag == "Gizmo-1.2.0"


def test_a_side_branch_merged_after_the_release_does_not_count_as_having_it(tmp_path):
    """Codex on PR #500: a branch forked before the full-release tag and merged after it brings commits into
    tag..release that never had the release. Someone holding one of those copies has not got the release; the
    merge that combines them has it."""
    repo = tmp_path / "repo"
    g = _gizmo()
    _addon_repo(repo, version="1.0.0")
    fork = _git(repo, "rev-parse", "HEAD")
    _addon_repo(repo, lua="print(2)", note="Gizmo: a boss", version="1.1.0")
    _tag(repo, "Gizmo-1.1.0", "A boss")
    _git(repo, "checkout", "-q", "-b", "side", fork)
    (repo / "addons-src" / "Gizmo" / "Extra.lua").write_text("print('x')", encoding="utf-8")
    _git(repo, "add", "-A")
    _git(repo, "commit", "-q", "-m", "Gizmo: an extra file, started before 1.1.0")
    side = A.build_of(g, repo, "side")
    _on(repo, "main")
    _git(repo, "merge", "-q", "--no-ff", "--no-edit", "side")
    full = A.full_release(g, repo, "main")
    assert not A.has_release(full, side, None) and not A.has_release(full, side, "1.0.0")
    assert A.has_release(full, A.build_of(g, repo, "main"), None)       # the merge: 1.1.0 plus the extra file
    assert A.has_release(full, A.build_of(g, repo, "Gizmo-1.1.0"), None)


# ---- which track a player gets ----------------------------------------------------------------------------------

def test_a_tester_gets_the_test_copy_while_it_is_ahead_and_everyone_else_the_release(tmp_path, monkeypatch):
    repo = tmp_path / "repo"
    _addon_repo(repo, version="1.0.0")
    db, bot = _addon_bot(tmp_path, monkeypatch)
    _on(repo, "next", new=True)                                          # the owner pushes to the test track first
    _addon_repo(repo, lua="print(2)", note="Gizmo: faster bolts", version="1.0.1")
    _on(repo, "main")
    assert A.newer_on_test(_gizmo(), repo)

    got = _pick(bot, 9, "gizmo")                                         # not a tester: the released copy
    assert _lua(got) == b"print(1)" and "version 1.0.0" in got["content"] and "test version" not in got["content"]
    f = _overview(bot, 9)["embed"]
    assert "Press **Test new versions** below" in f.description and "Test version" not in f.fields[0].value

    sent = _toggle_testing(bot, 7)                                       # opts in with the button under /addons
    assert db.addon_tester(7) and "You're on the test track" in sent["content"]
    assert [c.label for c in sent["view"].children if not hasattr(c, "options")] == ["Back to released versions"]
    test_build = A.build_of(_gizmo(), repo, "next")
    f = sent["embed"].fields[0]
    assert f.name == "Gizmo 1.0.1" and f"Test version 1.0.1 (build `{test_build}`), newer than the released one" in f.value
    got = _pick(bot, 7, "gizmo")
    assert _lua(got) == b"print(2)"
    assert got["content"].startswith(f"**Gizmo**, test version 1.0.1 (build `{test_build}`)\n"
                                     "This is the **test version**: newer than the released version 1.0.0, "
                                     "and it may have bugs.")
    assert "Faster bolts" in got["content"]                              # what's new on the test track
    row = db.addon_mine(7)["gizmo"]
    assert (row["build"], row["version"], row["track"]) == (test_build, "1.0.1", "test")
    assert "You have the latest." in _overview(bot, 7)["embed"].fields[0].value

    _git(repo, "merge", "-q", "--ff-only", "next")                       # it worked in game: released
    assert not A.newer_on_test(_gizmo(), repo)
    got = _pick(bot, 7, "gizmo")
    assert _lua(got) == b"print(2)" and "the one you already have" in got["content"]
    assert "This is the **released version**: there's no newer test version of it right now." in got["content"]
    assert db.addon_mine(7)["gizmo"]["track"] == "release"

    _addon_repo(repo, lua="print(3)", note="Gizmo: hotfix", version="1.0.2")   # fixed straight on release
    assert not A.newer_on_test(_gizmo(), repo)                           # the test branch is behind: never older
    assert _lua(_pick(bot, 7, "gizmo")) == b"print(3)"

    _on(repo, "next")                                                    # test work that never took the hotfix
    _addon_repo(repo, lua="print(4)", note="Gizmo: new zone", version="1.1.0")
    _on(repo, "main")
    assert not A.newer_on_test(_gizmo(), repo)                           # diverged: release, until merged in
    _on(repo, "next")
    _git(repo, "merge", "-q", "--no-edit", "-X", "ours", "main")
    _on(repo, "main")
    assert A.newer_on_test(_gizmo(), repo)
    assert _lua(_pick(bot, 7, "gizmo")) == b"print(4)"

    sent = _toggle_testing(bot, 7)                                       # and back
    assert not db.addon_tester(7) and "back on released versions" in sent["content"]
    got = _pick(bot, 7, "gizmo")
    assert _lua(got) == b"print(3)" and "version 1.0.2" in got["content"]


def test_a_test_copy_kept_after_leaving_the_test_track_is_not_called_out_of_date(tmp_path, monkeypatch):
    repo = tmp_path / "repo"
    _addon_repo(repo, version="1.0.0")
    db, bot = _addon_bot(tmp_path, monkeypatch)
    _on(repo, "next", new=True)
    _addon_repo(repo, lua="print(2)", note="Gizmo: faster bolts", version="1.1.0")
    _on(repo, "main")
    _toggle_testing(bot, 7)
    _pick(bot, 7, "gizmo")
    _toggle_testing(bot, 7)
    v = _overview(bot, 7)["embed"].fields[0].value
    assert "You have test version 1.1.0, newer than the released one." in v and "A newer version" not in v


def test_an_addon_listed_only_on_the_test_track_is_offered_to_testers_only(tmp_path, monkeypatch):
    repo = tmp_path / "repo"
    repo.mkdir()
    _git(repo, "init", "-q", "-b", "main")
    _guild_list(repo, [])                                                # released: nothing listed
    db, bot = _addon_bot(tmp_path, monkeypatch)
    monkeypatch.setattr(A, "CATALOG", ())
    _on(repo, "next", new=True)
    _addon_repo(repo, version="0.9.0")
    _guild_list(repo, [GIZMO_ENTRY])
    _on(repo, "main")
    asyncio.run(bot._watch_addons())
    assert A.catalog() == () and [a.key for a in A.catalog(testing=True)] == ["gizmo"]
    from guildbot.bot import AddonsView
    assert not [c for c in _view(AddonsView, bot, 9).children if hasattr(c, "options")]   # not offered to everyone
    ix, sent = _cmd_ix(9)
    ix.data = {"values": ["gizmo"]}                                      # nor handed over from a stale menu
    from guildbot.bot import send_addon
    asyncio.run(send_addon(bot, ix, "gizmo"))
    assert "isn't available" in sent[-1]["content"] and "file" not in sent[-1]
    _toggle_testing(bot, 7)
    got = _pick(bot, 7, "gizmo")
    assert got["file"].filename == "Gizmo.zip" and "test version 0.9.0" in got["content"]
    assert "newer than the released one" in got["content"]               # there is no released one to name
    _addon_repo(repo, version="0.8.0", note="Gizmo: its files reach release before its listing does")
    _toggle_testing(bot, 7)                                              # Codex on PR #500: leaves the test track,
    for uid in (7, 9):                                                   # picks from the menu they still have open
        ix, sent = _cmd_ix(uid)
        asyncio.run(send_addon(bot, ix, "gizmo"))
        assert "isn't available" in sent[-1]["content"] and "file" not in sent[-1]


# ---- the owner hears about every push ---------------------------------------------------------------------------

def test_the_owner_is_messaged_each_time_a_push_reaches_addons(tmp_path, monkeypatch):
    """The owner, 10 Dec 2026: "i want it to always ping me when a push has been made so i can tell people".
    What is already out when the bot first looks is not news; after that every new copy on either track is one DM,
    sent once, and a DM that fails is tried again at the next check."""
    from types import SimpleNamespace
    repo = tmp_path / "repo"
    _addon_repo(repo, version="1.0.0")
    db, bot = _addon_bot(tmp_path, monkeypatch)
    log = []
    owner = _DmUser(99, log)
    monkeypatch.setattr(type(bot), "get_user", lambda self, uid: owner if uid == 99 else None)
    monkeypatch.setattr(type(bot), "_server", lambda self: SimpleNamespace(owner_id=99))
    asyncio.run(bot._watch_addons())
    assert log == []                                                     # already out: not news
    asyncio.run(bot._watch_addons())
    assert log == []

    _addon_repo(repo, lua="print(2)", note="Gizmo: faster bolts", version="1.0.1")   # pushed to release
    asyncio.run(bot._watch_addons())
    assert len(log) == 1 and log[0][0] == 99
    assert "Live in `/addons` now" in log[0][1] and "**Gizmo** version 1.0.1: everyone gets it" in log[0][1]
    assert "Faster bolts" in log[0][1]
    asyncio.run(bot._watch_addons())
    assert len(log) == 1                                                 # once per push

    _on(repo, "next", new=True)                                          # pushed to the test track
    _addon_repo(repo, lua="print(3)", note="Gizmo: a boss", version="1.1.0")
    _on(repo, "main")
    asyncio.run(bot._watch_addons())
    assert len(log) == 2 and "test version 1.1.0" in log[1][1] and "test track only" in log[1][1]

    async def closed(text, view=None):                                   # the owner's DMs fail once
        import discord
        raise discord.HTTPException(SimpleNamespace(status=403, reason="x"), "closed")
    monkeypatch.setattr(owner, "send", closed)
    _git(repo, "merge", "-q", "--ff-only", "next")                       # released
    asyncio.run(bot._watch_addons())
    assert len(log) == 2
    monkeypatch.setattr(owner, "send", _DmUser.send.__get__(owner))
    asyncio.run(bot._watch_addons())
    assert len(log) == 3 and "**Gizmo** version 1.1.0: everyone gets it" in log[2][1]   # retried, then told
    asyncio.run(bot._watch_addons())
    assert len(log) == 3


def test_addons_are_checked_every_minute():
    from guildbot.bot import GuildBot
    assert GuildBot.ADDON_FETCH_MINUTES == 1


# ---- update messages --------------------------------------------------------------------------------------------

def test_release_players_hear_about_full_releases_only_and_testers_about_every_change(tmp_path, monkeypatch):
    repo = tmp_path / "repo"
    _addon_repo(repo, version="1.0.0")
    _tag(repo, "Gizmo-1.0.0", "Launch")
    db, bot = _addon_bot(tmp_path, monkeypatch)
    clock = _Clock(monkeypatch)
    log = []
    users = {u: _DmUser(u, log) for u in (1, 2, 3, 4)}
    monkeypatch.setattr(type(bot), "get_user", lambda self, uid: users.get(uid))
    old_build = A.build_of(_gizmo(), repo, "main")
    _follow(bot, 1)                                                      # release track, wants messages
    _toggle_testing(bot, 2)
    _follow(bot, 2)                                                      # a tester, wants messages
    db.record_addon_download(4, "gizmo", old_build, clock.now.isoformat(timespec="seconds"), notify=True,
                             version=None, track=None)                   # took it before versions were recorded
    asyncio.run(bot._watch_addons())
    assert log == []

    clock.later()
    _addon_repo(repo, lua="print(2)", note="Gizmo: faster bolts", version="1.0.1")   # a patch, released
    asyncio.run(bot._watch_addons())
    assert [u for u, _ in log] == [2]                                    # the tester only
    assert log[0][1].startswith("**Gizmo** has a new version 1.0.1 (you have version 1.0.0).")   # no test branch yet
    assert "Faster bolts" in log[0][1]

    clock.later()
    _on(repo, "next", new=True)                                          # a feature, on the test track first
    _addon_repo(repo, lua="print(3)", note="Gizmo: a boss at the end", version="1.1.0")
    _tag(repo, "Gizmo-1.1.0", "- A boss at the end\n- Faster bolts")     # tagged with the test push: not out yet
    _on(repo, "main")
    test_build = A.build_of(_gizmo(), repo, "next")
    asyncio.run(bot._watch_addons())
    assert [u for u, _ in log] == [2, 2]
    assert log[1][1].startswith(f"**Gizmo** has a new test version 1.1.0 (build `{test_build}`) "
                                "(you have version 1.0.0)") and "A boss at the end" in log[1][1]
    _pick(bot, 2, "gizmo")                                               # the tester takes it

    clock.later()
    _git(repo, "merge", "-q", "--ff-only", "next")                       # it works in game: released
    asyncio.run(bot._watch_addons())
    assert sorted(u for u, _ in log[2:]) == [1, 4]                       # the full release reaches release players
    for _, text in log[2:]:
        assert text.startswith("**Gizmo 1.1.0** is out (you have ")
        assert "- A boss at the end\n- Faster bolts" in text and "`/addons` and pick Gizmo" in text
    assert "(you have version 1.0.0)" in dict(log[2:])[1] and f"(you have build `{old_build}`)" in dict(log[2:])[4]
    clock.later()
    asyncio.run(bot._watch_addons())
    assert len(log) == 4                                                 # once per release; the tester has it already

    _follow(bot, 3)                                                      # takes 1.1.0 from release
    clock.later()
    _addon_repo(repo, lua="print(4)", note="Gizmo: typo", version="1.1.1")   # a patch on release
    asyncio.run(bot._watch_addons())
    assert [u for u, _ in log[4:]] == [2]                                # patches reach testers only
    clock.later()
    asyncio.run(bot._watch_addons())
    assert len(log) == 5


def test_a_tester_hears_once_a_day_however_often_the_test_track_moves(tmp_path, monkeypatch):
    repo = tmp_path / "repo"
    _addon_repo(repo, version="1.0.0")
    db, bot = _addon_bot(tmp_path, monkeypatch)
    clock = _Clock(monkeypatch)
    log = []
    monkeypatch.setattr(type(bot), "get_user", lambda self, uid: _DmUser(uid, log))
    _toggle_testing(bot, 2)
    _follow(bot, 2)
    _on(repo, "next", new=True)
    for n in range(3):                                                   # three test pushes in one evening
        _addon_repo(repo, lua=f"print({n + 2})", note=f"Gizmo: try {n}", version=f"1.0.{n + 1}")
        clock.later(hours=1)
        asyncio.run(bot._watch_addons())
    assert len(log) == 1
    clock.later()
    asyncio.run(bot._watch_addons())
    assert len(log) == 2 and "test version 1.0.3" in log[1][1]


def test_followers_button_says_which_messages_you_get(tmp_path, monkeypatch):
    _addon_repo(tmp_path / "repo", version="1.0.0")
    db, bot = _addon_bot(tmp_path, monkeypatch)
    got = _pick(bot, 1, "gizmo")
    assert "Want a message when there's a full release?" in got["content"]
    ix, sent = _cmd_ix(1)
    asyncio.run(got["view"].children[0].callback(ix))
    assert "new full release of Gizmo" in sent[-1]["content"]
    _toggle_testing(bot, 2)
    got = _pick(bot, 2, "gizmo")
    assert "Want a message when there's a new version?" in got["content"]
    ix, sent = _cmd_ix(2)
    asyncio.run(got["view"].children[0].callback(ix))
    assert "new version of Gizmo" in sent[-1]["content"]


# ---- fetching -----------------------------------------------------------------------------------------------------

def test_fetch_brings_both_tracks_and_the_tags_and_forgets_a_deleted_test_branch(tmp_path, monkeypatch):
    """The bot's checkout follows GitHub: a plain branch fetch brings no tags, a moved tag must move here too, and
    a test branch deleted on GitHub must stop being served to testers. Only the release fetch failing is an error."""
    up, down = tmp_path / "up", tmp_path / "down"
    _addon_repo(up, version="1.0.0")
    _git(up, "branch", "addons-release")
    _git(up, "branch", "addons-test")
    _tag(up, "Gizmo-1.0.0", "Launch")
    down.mkdir()
    _git(down, "init", "-q", "-b", "work")
    _git(down, "remote", "add", "origin", str(up))
    monkeypatch.setattr(A, "REF", "origin/addons-release")
    monkeypatch.setattr(A, "TEST_REF", "origin/addons-test")
    A.fetch(down)
    assert A.exists(down, "released") and A.exists(down, "testing")
    assert _git(down, "rev-parse", "Gizmo-1.0.0^{commit}") == _git(up, "rev-parse", "HEAD")
    _addon_repo(up, lua="print(2)", note="Gizmo: moved launch", version="1.0.0")
    _tag(up, "Gizmo-1.0.0", "Launch, moved")                             # the owner has moved a launch tag before
    A.fetch(down)
    assert _git(down, "rev-parse", "Gizmo-1.0.0^{commit}") == _git(up, "rev-parse", "HEAD")
    _git(up, "branch", "-D", "addons-test")
    A.fetch(down)
    assert A.exists(down, "released") and not A.exists(down, "testing")
    assert A.heads(down)[1] == ""
    _git(down, "remote", "set-url", "origin", str(tmp_path / "nowhere"))
    with pytest.raises(subprocess.CalledProcessError):
        A.fetch(down)


# ---- the database -------------------------------------------------------------------------------------------------

def test_an_old_download_table_gains_version_and_track(tmp_path):
    path = tmp_path / "old.sqlite3"
    conn = sqlite3.connect(path)
    conn.execute("""CREATE TABLE addon_downloads (discord_id INTEGER NOT NULL, addon TEXT NOT NULL, build TEXT NOT NULL,
                    at TEXT NOT NULL, notify INTEGER NOT NULL DEFAULT 0, told_build TEXT, told_at TEXT,
                    PRIMARY KEY (discord_id, addon))""")
    conn.execute("INSERT INTO addon_downloads VALUES (1, 'gizmo', 'abc1234', '2026-12-01T00:00:00+00:00', 1, NULL, NULL)")
    conn.commit()
    conn.close()
    db = Database(path)
    row = db.addon_mine(1)["gizmo"]
    assert (row["build"], row["version"], row["track"]) == ("abc1234", None, None)
    assert [r["discord_id"] for r in db.addon_followers("gizmo", "2026-12-02T00:00:00+00:00")] == [1]
    db.set_addon_tester(1, True, "2026-12-06T00:00:00+00:00")
    db.set_addon_tester(1, True, "2026-12-07T00:00:00+00:00")           # twice is still once
    assert db.addon_testers() == {1} and db.addon_tester(1)
    db.set_addon_tester(1, False, "x")
    assert db.addon_testers() == set()
