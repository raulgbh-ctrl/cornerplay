"""Games from your other PCs: copying them over the home network (lancopy.py), Play anywhere
from both sides, and streaming now while the copy comes in.

A part of app.AioLaunch (see appparts/__init__.py)."""
import os
import re
import shutil
import socket
import time
from pathlib import Path

from PySide6.QtCore import QTimer, Property, Signal, Slot



from .. import storage
from ..config import CACHE_DIR, read_json, settings, write_json
from ..runner import StoreError
from ..osinfo import python_argv
from ..appcore import _t, _covers




class LanMixin:
    # --- copy games from your other PCs (lancopy.py) ---------------------------------------
    lanChanged = Signal()
    _lan = None
    _lan_have = {}      # game key -> [{"peer", "size"}] from the linked PCs
    _lan_found = []     # PCs that answered the last search
    _lan_copies = {}    # game key -> folder, for copies under way
    _lan_stream = {}    # game key -> the linked PC that can stream it (Play anywhere)

    def _lan_games(self):
        return [{"key": g.key, "store": g.store, "id": g.id, "title": g.title, "path": g.install_path,
                 "size": int(g.extra.get("size", 0) or 0)}
                for g in list(self.model.games)
                if g.installed and g.install_path and g.store in ("epic", "gog", "amazon") and os.path.isdir(g.install_path)]

    def _lan_apply(self):
        from .. import lancopy
        want = bool(settings.get("lan_share")) and not self.demo
        if want and not self._lan:
            if not settings.get("lan_code"):
                settings.set("lan_code", lancopy.new_code())
            srv = lancopy.Server(socket.gethostname(), settings.get("lan_code"), self._lan_games,
                                 playable=self._lan_playable, stream=self._lan_offer_stream)
            try:
                srv.start()
                self._lan = srv
            except OSError as e:
                self.toast.emit(_t("Could not share games with your other PCs:") + " " + (e.strerror or str(e)))
        elif not want and self._lan:
            self._lan.stop()
            self._lan = None
        self.lanChanged.emit()

    def _lan_refresh(self):
        """What the linked PCs have, for "Copy from <PC>" on games not installed here, and, from the
        PC set as the gaming PC (Settings > Advanced > This PC is the screen), "Stream from <PC>"
        on any game installed there (Play anywhere). What a sleeping PC had is remembered."""
        peers = dict(settings.get("lan_peers") or {})
        if not peers or self.demo:
            return
        from .. import lancopy
        from ..config import DATA_DIR
        cache = DATA_DIR / "lan_play.json"

        def work():
            have = {}
            playable = dict(read_json(cache, {}) or {})   # peer -> [keys], from the last answer
            playable = {n: v for n, v in playable.items() if n in peers}
            for name, p in peers.items():
                try:
                    for g in lancopy.games_on(p):
                        have.setdefault(g.get("key"), []).append({"peer": name, "size": g.get("size") or 0,
                                                                  "folder": g.get("folder") or ""})
                    found = lancopy.playable_on(p)
                except PermissionError:
                    playable.pop(name, None)
                    continue
                if found is not None:
                    if found["streams"]:
                        playable[name] = [g.get("key") for g in found["games"] if g.get("key")]
                    else:
                        playable.pop(name, None)
            write_json(cache, playable)
            streams = {}
            for name, keys in playable.items():
                if self._is_stream_pc(name, peers.get(name) or {}):
                    for k in keys:
                        streams.setdefault(k, name)

            def done():
                self._lan_have = self.model.lan_have = have
                self._lan_stream = self.model.lan_stream = streams
                self.model.touch()
                self.lanChanged.emit()
            return done
        self._bg(work)

    @staticmethod
    def _is_stream_pc(name, peer):
        """Is this linked PC the one Moonlight streams from (Settings: the gaming PC)? Matched by
        name or address, so "desktop", "desktop.local" and its IP address are the same PC."""
        pc = str(settings.get("stream_pc") or "").strip().lower()
        if not pc:
            return False
        def short(s):
            s = str(s or "").strip().lower()
            return s if s.replace(".", "").isdigit() or ":" in s else s.split(".")[0]
        return short(pc) in {short(name), short(peer.get("host"))}

    # --- Play anywhere, the gaming PC's side: another PC asks to stream a game from here ----
    def _lan_playable(self):
        return [{"key": g.key, "store": g.store, "title": g.title} for g in list(self.model.games) if g.installed]

    def _lan_offer_stream(self, key):
        """(The sharing server's thread.) Put this game in Sunshine's list for Moonlight, as Play on
        TV does, and return the app's name. RuntimeError says why not."""
        from .. import stream
        g = self.model.find(key)
        if not g or not g.installed:
            raise RuntimeError("it is not installed on this PC")
        if not stream.sunshine_kind():
            raise RuntimeError("Sunshine is not installed on this PC")
        try:
            if not stream.sunshine_running():
                stream.start_sunshine()
            game = {"key": g.key, "title": g.title}
            game["image"] = self._sunshine_art(g.key, _covers(g))
            stream.ensure_game(game, self._sun_login())
        except RuntimeError:
            raise
        except Exception as e:
            raise RuntimeError(str(e))
        return stream.game_app({"key": g.key, "title": g.title}, stream.sunshine_kind())["name"]

    # --- Play anywhere, this PC's side ---------------------------------------------------------
    @Slot(str)
    def streamGame(self, key):
        """Play a game installed on the gaming PC, from here: wake it, have it offer the game to
        Moonlight (its Cornerplay answers once it is up), then stream it at this screen's size."""
        from .. import lancopy
        name = self._lan_stream.get(key)
        peer = (settings.get("lan_peers") or {}).get(name or "")
        g = self.model.find(key)
        if not g or not peer or self.demo:
            return
        mac = str(settings.get("stream_mac") or "").strip()
        self.toast.emit(f"Getting {g.title} ready on {name}…")

        def work():
            from .. import stream
            if mac:
                try:
                    stream.wake(mac)
                except (ValueError, OSError):
                    pass
            deadline = time.time() + (120 if mac else 20)  # a PC waking up: give it time to boot
            while True:
                try:
                    app = lancopy.stream_ready(peer, key)
                    return lambda: (self.streamApp(app), self._copy_while_streaming(key, name))
                except PermissionError:
                    return lambda: self.toast.emit(f"{name} no longer takes this PC's code: link it again in Settings > People & sync")
                except RuntimeError as e:
                    return lambda m=str(e): self.toast.emit(f"{name} cannot stream {g.title}: {m}")
                except ConnectionError:
                    if time.time() > deadline:
                        return lambda: self.toast.emit(f"{name} did not answer: is it on, with Cornerplay running and sharing?")
                    time.sleep(3)
        self._bg(work)

    def _lan_info(self):
        return {"sharing": bool(self._lan), "code": settings.get("lan_code") if self._lan else "",
                "name": socket.gethostname(), "found": list(self._lan_found),
                "peers": sorted((settings.get("lan_peers") or {}).keys())}
    lanInfo = Property("QVariantMap", _lan_info, notify=lanChanged)

    @Slot()
    def lanFind(self):
        from .. import lancopy

        def work():
            mine = socket.gethostname()
            found = [p for p in lancopy.discover() if p["name"] != mine]

            def done():
                self._lan_found = found
                self.lanChanged.emit()
                if not found:
                    self.toast.emit("No PCs found: turn on sharing in Cornerplay on the other PC, on the same network")
            return done
        self._bg(work)

    @Slot(str, str, int, str)
    def lanLink(self, name, host, port, code):
        from .. import lancopy
        peer = {"host": host, "port": int(port or lancopy.PORT), "code": lancopy.tidy_code(code)}

        def work():
            try:
                games = lancopy.games_on(peer)
            except PermissionError:
                return lambda: self.toast.emit(f"Wrong code for {name}: it is under Settings > People & sync on that PC")
            def done():
                peers = dict(settings.get("lan_peers") or {})
                peers[name] = peer
                settings.set("lan_peers", peers)
                self.lanChanged.emit()
                self.toast.emit(f"Linked {name}: {len(games)} games to copy from")
                self._lan_refresh()
            return done
        self._bg(work)

    @Slot(str)
    def lanUnlink(self, name):
        peers = dict(settings.get("lan_peers") or {})
        peers.pop(name, None)
        settings.set("lan_peers", peers)
        self._lan_have = self.model.lan_have = {k: [x for x in v if x["peer"] != name] for k, v in self._lan_have.items()}
        self.model.touch()
        self.lanChanged.emit()

    # --- stream now, copy meanwhile (lancopy.py) ------------------------------------------------
    LAN_LIMIT_FILE = CACHE_DIR / "lan_limit"
    _stream_watch = False

    def _copy_while_streaming(self, key, streaming_from):
        """A game streamed from another PC that a linked PC can also share: copy it here too, so the
        next Play runs it on this PC. Prefers the PC that streams it (it is awake already)."""
        if not settings.get("stream_copy", True) or key in self.procs or key in self.model.jobs:
            return
        g = self.model.find(key)
        sources = self._lan_have.get(key) or []
        if not g or g.installed or not sources:
            return
        peer = next((x["peer"] for x in sources if x["peer"] == streaming_from), sources[0]["peer"])
        self.copyFromPc(key, peer)
        if key in self.model.jobs or key in self.procs:
            self.toast.emit(_t("Copying %1 here while you play: next time it runs on this PC").replace("%1", g.title))

    def _lan_limit(self, mb):
        try:
            self.LAN_LIMIT_FILE.parent.mkdir(parents=True, exist_ok=True)
            self.LAN_LIMIT_FILE.write_text(str(int(mb)) if mb else "", encoding="utf-8")
        except OSError:
            pass

    def _streaming(self) -> bool:
        from .. import stream
        return stream.moonlight_running()

    STREAM_GRACE_S = 30  # Moonlight from Flatpak takes a moment to show up as running

    def _stream_started(self):
        """Moonlight is streaming: copies from other PCs keep to a speed limit until it closes."""
        mb = int(settings.get("lan_stream_limit") or 0)
        if not mb:
            return
        self._lan_limit(mb)
        if self._stream_watch:
            return
        self._stream_watch = True
        began = time.monotonic()

        def watch():
            if self._streaming() or time.monotonic() - began < self.STREAM_GRACE_S:
                QTimer.singleShot(5000, watch)
                return
            self._stream_watch = False
            self._lan_limit(0)
            if self._lan_copies and any(k in self.model.jobs for k in self._lan_copies):
                self.toast.emit(_t("Stream ended: copying at full speed"))
        QTimer.singleShot(5000, watch)

    @Slot(str, str)
    def copyFromPc(self, key, peer_name):
        from .. import lancopy
        g, store = self._guard(key)
        p = (settings.get("lan_peers") or {}).get(peer_name)
        src = next((x for x in self._lan_have.get(key, []) if x["peer"] == peer_name), None)
        if not g or not p or not src or key in self.procs or self.demo:
            return
        dest = os.path.join(str(settings.games_dir), src["folder"] or re.sub(r"[^A-Za-z0-9_.-]", "_", g.title))
        try:
            free = shutil.disk_usage(os.path.dirname(dest) if os.path.isdir(os.path.dirname(dest)) else str(Path.home())).free
        except OSError:
            free = 0
        if src["size"] and free and free < src["size"] * 1.02:
            self.toast.emit(f"Not enough space for {g.title}: it needs {storage.nice(src['size'])}")
            return
        imp = []
        try:
            if g.store == "epic":
                imp = [store.tool(), "import", g.id, dest, "--disable-check"]
            elif g.store == "amazon":
                imp = [store.tool(), "import", g.id, "--path", dest]
        except StoreError as e:
            self.toast.emit(str(e))
            return
        pkg_root = str(Path(__file__).resolve().parent.parent.parent)
        if not self._streaming():
            self._lan_limit(0)  # left over from a stream Cornerplay no longer watches
        env = {"PYTHONPATH": pkg_root, "CORNERPLAY_LAN_CODE": p.get("code", ""),
               "CORNERPLAY_LAN_LIMIT_FILE": str(self.LAN_LIMIT_FILE)}
        from ..stores.base import Command
        cmd = Command([*python_argv("cornerplay.lancopy"), "fetch", p["host"], str(p.get("port") or lancopy.PORT),
                       key, dest, *imp], env)
        self._lan_copies[key] = dest
        self.toast.emit(f"Copying {g.title} from {peer_name}")
        self._start_job(g, "install", cmd)
