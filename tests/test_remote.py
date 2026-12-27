import json
import urllib.request
from urllib.error import HTTPError

from cornerplay import remote


def _srv():
    got = {"keys": [], "text": [], "votes": {}}
    s = remote.Server({"key": got["keys"].append, "text": got["text"].append, "state": lambda: {"playing": "X"},
                       "night": lambda phone: {"open": True, "games": [], "mine": got["votes"].get(phone, "")},
                       "vote": lambda phone, key: got["votes"].__setitem__(phone, key) or True}, port=0)
    assert s.start() == ""
    return s, got, f"http://127.0.0.1:{s._httpd.server_address[1]}"


def _post(url, body, headers=None):
    req = urllib.request.Request(url, data=json.dumps(body).encode(), method="POST",
                                 headers={"Content-Type": "application/json", **(headers or {})})
    return json.loads(urllib.request.urlopen(req, timeout=5).read())


def test_needs_the_code_then_presses_keys():
    s, got, base = _srv()
    try:
        page = urllib.request.urlopen(base + "/", timeout=5).read().decode()
        assert "Type the code" in page  # the login page, not the remote
        try:
            _post(base + "/key", {"k": "a"})
            assert False, "a key without the code went through"
        except HTTPError as e:
            assert e.code == 403
        assert _post(base + f"/key?c={s.code}", {"k": "a"})["ok"]
        assert _post(base + f"/text?c={s.code}", {"t": "hol"})["ok"]
        assert got["keys"] == ["a"] and got["text"] == ["hol"]
        cookie = {"Cookie": f"cpt={remote.pair('phone')}"}
        assert _post(base + "/vote", {"key": "steam:1"}, cookie)["ok"]
        # A page on another site cannot drive it through the phone's browser.
        try:
            _post(base + "/key", {"k": "b"}, dict(cookie, Origin="http://evil.example"))
            assert False
        except HTTPError as e:
            assert e.code == 403
        assert got["keys"] == ["a"]
    finally:
        s.stop()


def test_locks_out_after_ten_wrong_codes():
    s, got, base = _srv()
    try:
        for _ in range(10):
            urllib.request.urlopen(base + "/?c=000000x", timeout=5).read()
        try:
            _post(base + f"/key?c={s.code}", {"k": "a"})
            assert False
        except HTTPError as e:
            assert e.code == 403
    finally:
        s.stop()


def test_keys_from_the_phone_reach_the_window():
    from PySide6.QtCore import Qt
    from PySide6.QtGui import QGuiApplication, QWindow
    from cornerplay.app import AioLaunch as App
    qapp = QGuiApplication.instance() or QGuiApplication([])
    got = []

    class W(QWindow):
        def keyPressEvent(self, e):
            got.append((e.key(), e.text(), bool(e.modifiers() & Qt.ShiftModifier)))
    w = W()
    w.show()
    w.requestActivate()
    fake = type("F", (), {"PAD_KEYS": App.PAD_KEYS, "_post_key": App._post_key})()
    App._inject_key(fake, "a")
    App._inject_key(fake, "rt")
    App._inject_text(fake, "hi\b")
    qapp.processEvents()
    assert got == [(Qt.Key_Return, "", False), (Qt.Key_Right, "", True), (Qt.Key_H, "h", False),
                   (Qt.Key_I, "i", False), (Qt.Key_Backspace, "", False)]


def test_web_library_lists_and_acts():
    from cornerplay import webui
    did = []
    r = webui.routes(lambda: {"games": [{"key": "gog:1", "title": "A"}], "downloads": []},
                     lambda what, key: did.append((what, key)) or "")
    status, ctype, body = r["/web/api/games"]("GET", {}, {})
    assert status == 200 and json.loads(body)["games"][0]["key"] == "gog:1"
    assert r["/web/api/act"]("POST", {}, {"action": "install", "key": "gog:1"})[0] == 200
    assert r["/web/api/act"]("POST", {}, {"action": "uninstall", "key": "gog:1"})[0] == 400  # not offered on the web
    assert r["/web/api/act"]("GET", {}, {})[0] == 405
    assert did == [("install", "gog:1")]


def test_a_phone_stays_paired_after_a_restart_until_forgotten():
    from cornerplay import webui
    s, got, base = _srv()
    s.handlers["routes"] = webui.routes(lambda: {"games": [], "downloads": [], "playing": [], "disk": {}}, lambda a, k: "")
    try:
        r = urllib.request.urlopen(urllib.request.Request(base + f"/web?c={s.code}", headers={"User-Agent": "Mozilla (iPhone) Safari"}), timeout=5)
        cookies = r.headers.get_all("Set-Cookie")
        token = next(c.split(";")[0].split("=", 1)[1] for c in cookies if c.startswith("cpt="))
        assert "HttpOnly" in next(c for c in cookies if c.startswith("cpt="))
        assert remote.phones()[-1]["name"] == "iPhone · Safari" and token not in json.dumps(remote.phones())  # only its hash
    finally:
        s.stop()
    s2, _, base2 = _srv()  # a new code
    try:
        req = lambda p: urllib.request.urlopen(urllib.request.Request(base2 + p, headers={"Cookie": f"cp={s2.code}; cpt={token}"}), timeout=5)
        assert "Type the code" not in req("/").read().decode()
        assert json.loads(req("/state").read()) == {"playing": "X"}
        remote.forget_phones()
        for _ in range(12):  # its page goes on asking; the code an older Cornerplay left on it does not count
            assert "Type the code" in req("/state").read().decode()
        old = s2.code
        s2.new_code()
        assert old != s2.code and "Type the code" in urllib.request.urlopen(base2 + f"/?c={old}", timeout=5).read().decode()
        assert "Type the code" not in urllib.request.urlopen(base2 + f"/?c={s2.code}", timeout=5).read().decode()  # not locked out
    finally:
        s2.stop()


def test_web_library_serves_its_manifest():
    from cornerplay import webui
    r = webui.routes(lambda: {}, lambda a, k: "")
    st, ctype, body = r["/web/manifest.json"]("GET", {}, {})
    assert ctype == "application/manifest+json" and json.loads(body)["start_url"] == "/web"
    assert r["/web/icon.svg"]("GET", {}, {})[2].startswith(b"<svg")
