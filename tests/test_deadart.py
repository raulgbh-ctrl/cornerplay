"""Art links the server says are gone are remembered between runs (deadart.py); nothing else is."""
import http.server
import json
import threading
import time

import pytest
from PySide6.QtCore import QCoreApplication, QUrl

from cornerplay import deadart


@pytest.fixture(autouse=True)
def _fresh():
    deadart.forget()
    yield
    deadart.forget()


def test_only_the_servers_own_not_found_counts():
    assert deadart.note("https://cdn.example/a_2x.jpg", 404)
    assert deadart.note("https://cdn.example/b.jpg", 410)
    for status in (None, 0, 200, 403, 429, 500, 503):  # no status = no network; the rest say nothing about the file
        assert not deadart.note("https://cdn.example/c.jpg", status)
    assert not deadart.note("file:///x.jpg", 404) and not deadart.note("", 404)
    assert sorted(deadart.urls()) == ["https://cdn.example/a_2x.jpg", "https://cdn.example/b.jpg"]


def test_a_link_lapses_after_a_week():
    now = 1_000_000.0
    deadart.note("https://cdn.example/old.jpg", 404, now=now - deadart.TTL - 10)
    deadart.note("https://cdn.example/new.jpg", 404, now=now - 60)
    assert deadart.urls(now=now) == ["https://cdn.example/new.jpg"]


def test_it_survives_a_restart_and_stays_within_its_limit(monkeypatch):
    monkeypatch.setattr(deadart, "LIMIT", 3)
    for i in range(6):
        deadart.note(f"https://cdn.example/{i}.jpg", 404, now=1000.0 + i)
    deadart.flush()
    assert sorted(json.loads(deadart.PATH.read_text())) == [f"https://cdn.example/{i}.jpg" for i in (3, 4, 5)]
    deadart._dead = None  # a new run reads the file
    assert sorted(deadart.urls(now=1010.0)) == [f"https://cdn.example/{i}.jpg" for i in (3, 4, 5)]


def test_a_damaged_file_is_ignored():
    deadart.PATH.write_text("[not a dict")
    deadart._dead = None
    assert deadart.urls() == []
    deadart.PATH.write_text(json.dumps({"https://x/y.jpg": "yesterday", "https://x/z.jpg": 5.0}))
    deadart._dead = None
    assert deadart.urls(now=6.0) == ["https://x/z.jpg"]


class _Server(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        code = 200 if self.path.startswith("/ok") else 404 if self.path.startswith("/missing") else 500
        self.send_response(code)
        self.send_header("Content-Length", "2")
        self.end_headers()
        self.wfile.write(b"..")

    def log_message(self, *a):
        pass


def test_checking_a_link_against_a_real_server():
    """check() asks the server (HEAD, or GET where HEAD is not served, as here) and keeps only a 404/410."""
    srv = http.server.HTTPServer(("127.0.0.1", 0), _Server)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{srv.server_port}"
    got = [deadart.check(f"{base}{p}") for p in ("/ok.jpg", "/missing_2x.jpg", "/broken.jpg")]
    srv.shutdown()
    assert got == [False, True, False]
    assert deadart.urls() == [f"{base}/missing_2x.jpg"]

    # no server at all (offline, refused): the link is not blamed
    srv.server_close()
    assert deadart.check(f"http://127.0.0.1:{srv.server_port}/offline.jpg") is False
    assert not deadart.check("file:///x.jpg") and not deadart.check("")
    assert deadart.urls() == [f"{base}/missing_2x.jpg"]


def test_no_python_on_the_image_thread():
    """QML loads images on its own thread: a Python slot on that thread's network replies could
    deadlock the window with the UI thread (seen as a window that never answered again)."""
    from pathlib import Path
    src = (Path(deadart.__file__).parent / "__main__.py").read_text()
    factory = src[src.index("class CachingFactory"):src.index("return nam", src.index("class CachingFactory"))]
    assert ".connect(" not in factory and "deadart" not in factory.split('"""', 2)[-1].split("#")[0]
    assert not hasattr(deadart, "watch")


def _art_image(dead_urls):
    """An ArtImage (from the real qml folder) with two sources, built in an engine that has
    deadArtUrls set (or not at all when dead_urls is None). Returns (engine, item)."""
    from pathlib import Path

    from PySide6.QtCore import QByteArray
    from PySide6.QtQml import QQmlComponent, QQmlEngine
    qml_dir = Path(deadart.__file__).parent / "qml"
    engine = QQmlEngine()
    if dead_urls is not None:
        engine.rootContext().setContextProperty("deadArtUrls", dead_urls)
    comp = QQmlComponent(engine)
    comp.setData(QByteArray(b'import QtQuick\nArtImage { sources: ["http://art.invalid/hero_2x.jpg", "http://art.invalid/hero.jpg"] }'),
                 __import__("PySide6.QtCore", fromlist=["QUrl"]).QUrl.fromLocalFile(str(qml_dir / "t.qml")))
    item = comp.create()
    assert item is not None, comp.errorString()
    item._keep = (engine, comp)  # the item lives only as long as its engine and component
    return engine, item


def test_artimage_skips_links_remembered_from_earlier_runs():
    engine, item = _art_image(["http://art.invalid/hero_2x.jpg"])
    assert item.property("at") == 1 and "hero.jpg" in item.property("source").toString()


def test_artimage_starts_with_the_best_source_when_nothing_is_dead():
    engine, item = _art_image([])
    assert item.property("at") == 0 and "hero_2x.jpg" in item.property("source").toString()


def test_artimage_works_in_an_engine_without_the_list():
    engine, item = _art_image(None)
    assert item.property("at") == 0


def test_a_dead_link_is_asked_for_once_across_two_runs():
    """The whole path: ArtImage fetches the missing _2x file (404), the network layer notes it, a
    new run seeds ArtImage from the file, and the server is never asked for that file again."""
    from pathlib import Path

    from PySide6.QtCore import QByteArray
    from PySide6.QtQml import QQmlComponent, QQmlEngine

    asked = []
    from PySide6.QtCore import QBuffer, QIODevice
    from PySide6.QtGui import QColor, QImage
    img = QImage(4, 4, QImage.Format.Format_RGB32)
    img.fill(QColor("red"))
    buf = QBuffer()
    buf.open(QIODevice.OpenModeFlag.WriteOnly)
    img.save(buf, "PNG")
    png = bytes(buf.data())

    class Art(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            asked.append(self.path)
            ok = self.path == "/hero.png"
            self.send_response(200 if ok else 404)
            body = png if ok else b"no"
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_HEAD(self):  # the dead-link check asks with HEAD: not counted as a fetch of the art
            self.send_response(200 if self.path == "/hero.png" else 404)
            self.send_header("Content-Length", "0")
            self.end_headers()

        def log_message(self, *a):
            pass

    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Art)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{srv.server_port}"
    qml = (f'import QtQuick\nArtImage {{ property int st: status; sources: ["{base}/hero_2x.png", "{base}/hero.png"] }}').encode()
    qml_dir = Path(deadart.__file__).parent / "qml"

    from PySide6.QtCore import QObject, Slot

    class App(QObject):  # stands in for app.artFailed, checked at once instead of on a worker
        @Slot(str)
        def artFailed(self, url):
            deadart.check(url)

    def one_run():
        factory = None
        engine = QQmlEngine()
        app = App()
        engine.rootContext().setContextProperty("app", app)
        engine.rootContext().setContextProperty("deadArtUrls", deadart.urls())
        comp = QQmlComponent(engine)
        comp.setData(QByteArray(qml), QUrl.fromLocalFile(str(qml_dir / "t.qml")))
        item = comp.create()
        assert item is not None, comp.errorString()
        end = time.monotonic() + 5
        while item.property("st") != 1 and time.monotonic() < end:  # Image.Ready
            QCoreApplication.processEvents()
            time.sleep(0.005)
        assert item.property("st") == 1, "the art that exists never loaded"
        return engine, factory, comp, item, app

    try:
        keep = one_run()  # run 1: the _2x file is tried, is not there, and the plain one is used
        assert asked.count("/hero_2x.png") == 1
        deadart.flush()
        del keep
        deadart._dead = None  # run 2: a new process would read the file
        keep = one_run()  # noqa: F841
        assert asked.count("/hero_2x.png") == 1, "the dead link was asked for again"
    finally:
        srv.shutdown()
        srv.server_close()
