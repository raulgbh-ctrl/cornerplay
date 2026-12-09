"""Play anywhere: a linked PC lists every installed game and offers one to Moonlight on request
(lancopy.py /games?all=1 and /stream), and this PC recognises which linked PC is the gaming PC."""
import socket

import pytest

from cornerplay import lancopy


def _free_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


@pytest.fixture
def server():
    asked = []

    def offer(key):
        asked.append(key)
        if key == "steam:1":
            return "Hades II"
        raise RuntimeError("it is not installed on this PC")
    srv = lancopy.Server("desk", "ABCDEFGH23", lambda: [], port=_free_port(),
                         playable=lambda: [{"key": "steam:1", "store": "steam", "title": "Hades II"}], stream=offer)
    srv.start()
    yield srv, asked
    srv.stop()


def peer(srv, code="ABCDEFGH23"):
    return {"host": "127.0.0.1", "port": srv.port, "code": code}


def test_lists_every_installed_game(server):
    srv, _ = server
    got = lancopy.playable_on(peer(srv))
    assert got == {"games": [{"key": "steam:1", "store": "steam", "title": "Hades II"}], "streams": True}
    assert lancopy.games_on(peer(srv)) == []  # copying still only Epic, GOG and Amazon


def test_offers_a_game_to_moonlight(server):
    srv, asked = server
    assert lancopy.stream_ready(peer(srv), "steam:1") == "Hades II" and asked == ["steam:1"]
    with pytest.raises(RuntimeError, match="not installed"):
        lancopy.stream_ready(peer(srv), "gog:2")


def test_wrong_code(server):
    srv, asked = server
    with pytest.raises(PermissionError):
        lancopy.stream_ready(peer(srv, "WRONGCODE2"), "steam:1")
    with pytest.raises(PermissionError):
        lancopy.playable_on(peer(srv, "WRONGCODE2"))
    assert asked == []


def test_asleep_is_not_an_error():
    gone = {"host": "127.0.0.1", "port": _free_port(), "code": "ABCDEFGH23"}
    assert lancopy.playable_on(gone) is None
    with pytest.raises(ConnectionError):
        lancopy.stream_ready(gone, "steam:1", timeout=2)


def test_without_streaming_offered():
    srv = lancopy.Server("old", "ABCDEFGH23", lambda: [], port=_free_port())
    srv.start()
    try:
        assert lancopy.playable_on(peer(srv)) == {"games": [], "streams": False}
        with pytest.raises(RuntimeError):
            lancopy.stream_ready(peer(srv), "steam:1")
    finally:
        srv.stop()


def test_which_linked_pc_is_the_gaming_pc(monkeypatch):
    from cornerplay.appparts.installs import InstallsMixin as M
    from cornerplay.config import settings
    monkeypatch.setattr(settings, "get", lambda k, d=None: {"stream_pc": "Desk.local"}.get(k, d))
    assert M._is_stream_pc("desk", {"host": "192.168.1.20"})
    assert M._is_stream_pc("other", {"host": "desk"})
    assert not M._is_stream_pc("laptop", {"host": "192.168.1.30"})
    monkeypatch.setattr(settings, "get", lambda k, d=None: {"stream_pc": "192.168.1.20"}.get(k, d))
    assert M._is_stream_pc("whatever", {"host": "192.168.1.20"})
    assert not M._is_stream_pc("whatever", {"host": "192.168.1.2"})
