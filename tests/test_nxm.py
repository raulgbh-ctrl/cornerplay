"""The Nexus Mods link handler (Mods page): xdg-mime is asked on a worker, never on the UI thread
(it used to run when the page was built, and the button's three calls could hold the window for 30 s)."""
import threading
import time
from pathlib import Path
from types import SimpleNamespace

from PySide6.QtCore import QCoreApplication

from cornerplay import app as app_module


def _spin(until, seconds=5):
    end = time.monotonic() + seconds
    while not until() and time.monotonic() < end:
        QCoreApplication.processEvents()
        time.sleep(0.005)
    assert until(), "no answer from the worker in time"


def _fake_run(calls, default="cornerplay-nxm.desktop\n"):
    def run(cmd, *a, **k):
        calls.append((cmd[0], threading.current_thread() is threading.main_thread()))
        return SimpleNamespace(stdout=default if cmd[:2] == ["xdg-mime", "query"] else "", returncode=0)
    return run


def test_check_answers_through_the_signal_and_not_on_the_ui_thread(monkeypatch):
    calls = []
    monkeypatch.setattr(app_module.subprocess, "run", _fake_run(calls))
    cp = app_module.AioLaunch(demo=True)
    got = []
    cp.nxmState.connect(got.append)
    cp.checkNxm()
    assert calls == [] or not calls[0][1]  # returned at once: nothing ran on this thread
    _spin(lambda: got)
    assert got == [True]
    assert calls and all(not on_ui for _, on_ui in calls)


def test_check_says_no_when_another_program_has_the_links(monkeypatch):
    monkeypatch.setattr(app_module.subprocess, "run", _fake_run([], default="vortex.desktop\n"))
    cp = app_module.AioLaunch(demo=True)
    got = []
    cp.nxmState.connect(got.append)
    cp.checkNxm()
    _spin(lambda: got)
    assert got == [False]


def test_check_says_no_when_xdg_mime_is_missing(monkeypatch):
    def gone(*a, **k):
        raise FileNotFoundError("xdg-mime")
    monkeypatch.setattr(app_module.subprocess, "run", gone)
    cp = app_module.AioLaunch(demo=True)
    got = []
    cp.nxmState.connect(got.append)
    cp.checkNxm()
    _spin(lambda: got)
    assert got == [False]


def test_handing_the_links_over_writes_the_entry_and_reports_back(monkeypatch):
    calls = []
    monkeypatch.setattr(app_module.subprocess, "run", _fake_run(calls))
    cp = app_module.AioLaunch(demo=True)
    states, toasts = [], []
    cp.nxmState.connect(states.append)
    cp.toast.connect(toasts.append)
    cp.handleNxmLinks()
    _spin(lambda: states and toasts)
    entry = (Path.home() / ".local/share/applications/cornerplay-nxm.desktop").read_text()
    assert "x-scheme-handler/nxm" in entry and "--nxm %u" in entry
    assert states == [True]
    assert [c for c, _ in calls] == ["update-desktop-database", "xdg-mime", "xdg-mime"]
    assert all(not on_ui for _, on_ui in calls)
