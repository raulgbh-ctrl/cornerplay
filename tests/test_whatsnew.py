"""What's new after an update: the notes since the version last seen, once; nothing on a fresh install."""
from cornerplay import whatsnew
from cornerplay.config import settings

TEXT = """# Changelog

## Unreleased

- not out yet

## 0.31.0 (2026-12-10)

**New**
- three

## 0.30.0 (2026-12-03)

- two

## 0.29.0 (2026-12-03)

- one
"""


def test_the_notes_since_the_last_seen_version_newest_first():
    got = whatsnew.since("0.29.0", "0.31.0", TEXT)
    assert [s["version"] for s in got] == ["0.31.0", "0.30.0"]
    assert got[0]["notes"] == "**New**\n- three" and got[0]["date"] == "2026-12-10"
    assert all("not out yet" not in s["notes"] for s in whatsnew.sections(TEXT))


def test_once_after_an_update_and_never_on_a_fresh_install(monkeypatch, tmp_path):
    f = tmp_path / "CHANGELOG.md"
    f.write_text(TEXT)
    monkeypatch.setattr(whatsnew, "FILE", f)
    settings.set("seen_version", "")
    assert whatsnew.pending("0.30.0") == []           # fresh install: only remembered
    assert settings.get("seen_version") == "0.30.0"
    assert [s["version"] for s in whatsnew.pending("0.31.0")] == ["0.31.0"]
    whatsnew.mark_seen("0.31.0")
    assert whatsnew.pending("0.31.0") == []


def test_the_shipped_changelog_has_this_version():
    from cornerplay import __version__
    text = whatsnew.FILE.read_text(encoding="utf-8")
    assert __version__ in [s["version"] for s in whatsnew.sections(text)], "CHANGELOG.md is inside the app"
