"""The couch: streaming to another screen, Play on TV, TV mode's quick controls and power menu, TV
mode on the TV, the in-game panel.

A part of app.AioLaunch (see appparts/__init__.py)."""
import json
import os
import re
import subprocess
import time
from pathlib import Path

from PySide6.QtCore import (QObject,
                            QProcess, Qt, QTimer, QUrl,
                            Property, Signal, Slot)
from PySide6.QtGui import QDesktopServices, QGuiApplication


import sys

from ..net import why
from .. import pkgs, syscontrol, host, shelves
from ..config import CONFIG_DIR as CONFIG_DIR_STREAM, DATA_DIR as DATA_DIR_STREAM, LOG_DIR, read_json, settings
from ..appcore import (_covers, _battery)


class TvMixin:

    # --- play on another screen (stream.py) ----------------------------------------------
    def _sun_login(self):
        d = read_json(CONFIG_DIR_STREAM / "sunshine-login.json") or {}
        return d if d.get("username") else None

    def _sun_save_login(self, username, password):
        from ..config import write_private
        write_private(CONFIG_DIR_STREAM / "sunshine-login.json", json.dumps({"username": username, "password": password}))

    sunshineChanged = Signal()
    sunshine = Property("QVariantMap", lambda s: s._sunshine, notify=sunshineChanged)
    _sunshine = {}

    @Slot()
    def tvKeepFullscreen(self):
        """TV mode's window lost full screen without Qt hearing of it (Hyprland, after a game's
        window opened over it): ask Hyprland to put it back. Off the UI thread."""
        from .. import hypr
        if hypr.running():
            self.pool.submit(lambda: hypr.fullscreen_pid(os.getpid()))

    @Slot()
    def refreshSunshine(self):
        """This PC hosts: is Sunshine installed and running, can Cornerplay sign in to it, which
        devices are paired; and this PC plays: is Moonlight there."""
        def work():
            from .. import stream
            st = {"kind": stream.sunshine_kind(), "running": False, "login": False, "needLogin": False,
                  "devices": [], "username": "", "installCmd": "", "installNote": "",
                  "moonlight": bool(stream.moonlight()), "moonlightCmd": pkgs.install_command("moonlight"),
                  "backend": stream.display_backend()}
            if not st["kind"]:
                st["installCmd"] = pkgs.install_command("sunshine")
                st["installNote"] = pkgs.note("sunshine")
            else:
                st["running"] = stream.sunshine_running()
                fixed = False
                try:  # address_family = both with no IPv6 here: Sunshine crashes as each stream starts
                    fixed = stream.fix_conf()
                except (OSError, subprocess.SubprocessError):
                    pass
                if fixed:
                    if st["running"]:
                        stream.restart_sunshine(self._sun_login())
                    st["fixedConf"] = True
            login = self._sun_login()
            if st["running"] and not login and not stream.has_login():
                # Sunshine's first run: give its web page a login Cornerplay keeps (shown in Settings).
                import secrets
                user, pw = "cornerplay", secrets.token_urlsafe(12)
                try:
                    stream.create_login(user, pw)
                    self._sun_save_login(user, pw)
                    login = {"username": user, "password": pw}
                except RuntimeError:
                    pass
            if st["running"] and login:
                try:
                    st["devices"] = stream.paired_devices(login)
                    st["login"], st["username"] = True, login["username"]
                except RuntimeError:
                    st["needLogin"] = True
            elif st["running"]:
                st["needLogin"] = True

            def done():
                self._sunshine = st
                self.sunshineChanged.emit()
                if st.get("fixedConf"):
                    self.toast.emit("Sunshine was set to use IPv6, which this network does not have, "
                                    "so streams would crash. Cornerplay switched it to IPv4.")
            return done
        self._bg(work)

    @Slot()
    def startSunshine(self):
        def work():
            from .. import stream
            try:
                unit = stream.start_sunshine()
            except RuntimeError as e:
                return lambda msg=str(e): (self.toast.emit(f"Sunshine: {msg}"), self.refreshSunshine())
            msg = "Sunshine is running" + (" and starts with the desktop" if unit else "")
            return lambda: (self.toast.emit(msg), self.refreshSunshine())
        self._bg(work)

    @Slot(str, str)
    def setSunshineLogin(self, username, password):
        """The login of Sunshine's web page, when it had one before Cornerplay (checked first)."""
        def work():
            from .. import stream
            login = {"username": username.strip(), "password": password}
            try:
                stream.paired_devices(login)
            except RuntimeError as e:
                return lambda msg=str(e): self.toast.emit(msg)
            self._sun_save_login(login["username"], password)
            return lambda: (self.toast.emit("Signed in to Sunshine"), self.refreshSunshine())
        self._bg(work)

    @Slot(result=str)
    def sunshinePassword(self):
        return (self._sun_login() or {}).get("password", "")

    @Slot(str, str)
    def pairDevice(self, pin, name):
        """Accept the Moonlight that shows this PIN (this PC hosts)."""
        def work():
            from .. import stream
            try:
                stream.pair_device(pin, name, self._sun_login() or {})
            except RuntimeError as e:
                return lambda msg=str(e): self.toast.emit(f"Not paired: {msg}")
            return lambda: (self.toast.emit(f"Paired with {name.strip() or 'Moonlight'}"), self.refreshSunshine())
        self._bg(work)

    @Slot(str, str)
    def unpairDevice(self, uuid, name):
        def work():
            from .. import stream
            stream.unpair_device(uuid, self._sun_login() or {})
            return lambda: (self.toast.emit(f"{name} can no longer stream from this PC"), self.refreshSunshine())
        self._bg(work)

    @Slot()
    def openSunshinePage(self):
        from .. import stream
        QDesktopServices.openUrl(QUrl(f"https://localhost:{stream.API_PORT}"))

    def _sunshine_art(self, key, urls):
        """A PNG of the game's cover for Sunshine (Moonlight shows it), or ""."""
        from PySide6.QtGui import QImage
        out = DATA_DIR_STREAM / "sunshine-art" / (re.sub(r"[^A-Za-z0-9_.-]", "_", key) + ".png")
        if out.exists():
            return str(out)
        for url in urls or []:
            try:
                if url.startswith(("http://", "https://")):
                    import urllib.request
                    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "Cornerplay"}), timeout=15) as r:
                        data = r.read(8 << 20)
                else:
                    data = Path(url.removeprefix("file://")).read_bytes()
            except (OSError, ValueError):
                continue
            img = QImage.fromData(data)
            if img.isNull():
                continue
            out.parent.mkdir(parents=True, exist_ok=True)
            if img.width() > 600:
                img = img.scaledToWidth(600, Qt.SmoothTransformation)
            if img.save(str(out), "PNG"):
                return str(out)
        return ""

    @Slot()
    def addToSunshine(self):
        """This PC hosts: TV mode, your favourites and your recently played installed games (with
        their covers) in Sunshine's app list, for Moonlight on the TV, the laptop or the Deck."""
        m = self.model
        groups = [g for g in m.groups if not m.is_hidden(g) and any(x.installed for x in g)]
        favs = [g for g in groups if shelves.in_group(g, shelves.FAV)]
        recent = sorted((g for g in groups if g not in favs and m.group_value(g, "lastPlayed")),
                        key=lambda g: -m.group_value(g, "lastPlayed"))
        pick = (favs + recent)[:30]
        games = [{"key": self.launchTarget(m.rep(g).key) or m.rep(g).key, "title": m.rep(g).title,
                  "covers": _covers(m.rep(g))} for g in pick]
        icon = str(Path(__file__).parent.parent / "icons" / "app" / "cornerplay-256.png")
        fit = settings.get("stream_fit", True) is not False

        def work():
            from .. import stream
            for g in games:
                g["image"] = self._sunshine_art(g["key"], g.pop("covers"))
            try:
                n = stream.add_to_sunshine(games, icon if os.path.exists(icon) else "", fit)
            except Exception as e:  # unreadable JSON, no permission, the host's shell failing
                return lambda msg=str(e): self.toast.emit(f"Not added to Sunshine: {msg}")
            what = "Cornerplay's TV mode" + (f" and {n - 1} game{'s' if n > 2 else ''}" if n > 1 else "")
            if stream.sunshine_running():
                stream.restart_sunshine(self._sun_login())
                return lambda: self.toast.emit(f"Added {what} to Sunshine")
            return lambda: self.toast.emit(f"Added {what} to Sunshine. Start Sunshine to see them in Moonlight.")
        self._bg(work)

    # --- Play on TV: one game, ready for Moonlight on the TV, phone or tablet ----------------------
    tvPlayChanged = Signal()
    tvPlay = Property("QVariantMap", lambda s: dict(s._tv_play), notify=tvPlayChanged)
    _tv_play = {}
    MOONLIGHT_URL = "https://moonlight-stream.org"

    def _set_tv_play(self, **st):
        self._tv_play = st
        self.tvPlayChanged.emit()

    @Slot(str)
    def playOnTv(self, key):
        """Start Sunshine if needed, put this game in Moonlight's list, and say how to connect:
        this PC's name and address, a QR code to get Moonlight, and the PIN step the first time."""
        target = self.launchTarget(key) or key
        g = self.model.find(target)
        if not g or not g.installed:
            self.toast.emit("Install the game first, then it can play on the TV")
            return
        if self.demo:
            self._set_tv_play(key=key, title=g.title, phase="ready", host="demo-pc", addresses=["192.168.1.20"],
                              devices=[], qr="", moonlight=self.MOONLIGHT_URL)
            return
        self._set_tv_play(key=key, title=g.title, phase="working", message="")
        game = {"key": g.key, "title": g.title, "covers": _covers(g)}

        def work():
            from .. import remote, stream
            base = {"key": key, "title": g.title, "moonlight": self.MOONLIGHT_URL}
            if not stream.sunshine_kind():
                st = dict(base, phase="install", installCmd=pkgs.install_command("sunshine"), installNote=pkgs.note("sunshine"))
                return lambda: self._set_tv_play(**st)
            try:
                if not stream.sunshine_running():
                    stream.start_sunshine()
                login = self._sun_login()
                if not login and not stream.has_login():  # Sunshine's first run: a login Cornerplay keeps
                    import secrets
                    user, pw = "cornerplay", secrets.token_urlsafe(12)
                    stream.create_login(user, pw)
                    self._sun_save_login(user, pw)
                    login = {"username": user, "password": pw}
                game["image"] = self._sunshine_art(game["key"], game.pop("covers"))
                stream.ensure_game(game, login)
                devices = stream.paired_devices(login) if login else []
            except Exception as e:  # Sunshine missing pieces, a refused login, a broken apps.json
                st = dict(base, phase="error", message=str(e))
                return lambda: self._set_tv_play(**st)
            import socket
            svg = remote.qr_svg(self.MOONLIGHT_URL)
            qr = ("data:image/svg+xml;utf8," + QUrl.toPercentEncoding(svg).data().decode()) if svg else ""
            st = dict(base, phase="ready", host=socket.gethostname(), addresses=stream.lan_addresses(),
                      devices=devices, qr=qr)
            return lambda: self._set_tv_play(**st)
        self._bg(work)

    @Slot(str, str)
    def tvPair(self, pin, name):
        """The PIN Moonlight shows the first time it connects: pairs it, then Play on TV again."""
        key = self._tv_play.get("key", "")

        def work():
            from .. import stream
            try:
                stream.pair_device(pin, name or "TV", self._sun_login() or {})
            except RuntimeError as e:
                return lambda msg=str(e): self.toast.emit(f"Not paired: {msg}")
            return lambda: (self.toast.emit(f"Paired with {name.strip() or 'Moonlight'}"), key and self.playOnTv(key))
        self._bg(work)

    @Slot()
    def closeTvPlay(self):
        self._set_tv_play()

    @Slot()
    def wakePc(self):
        from .. import stream
        mac = str(settings.get("stream_mac") or "").strip()
        try:
            stream.wake(mac)
            self.toast.emit(f"Woke {settings.get('stream_pc') or 'the gaming PC'} (it can take a few seconds to start)")
        except (ValueError, OSError) as e:
            self.toast.emit(f"Could not wake it: {e}")

    def _stream_size(self):
        """The stream's size for this PC's screen (Settings > Stream at), or () for Moonlight's own."""
        from .. import stream
        want = str(settings.get("stream_size", "screen") or "")
        if not want:
            return ()
        real = stream.screen_mode()   # the compositor's real pixels; Qt rounds fractional scales
        if real:
            w, h, fps = real
        else:
            scr = QGuiApplication.primaryScreen()
            if scr is None:
                return ()
            dpr = scr.devicePixelRatio()
            w, h = round(scr.size().width() * dpr), round(scr.size().height() * dpr)
            fps = scr.refreshRate() or 60
        if want in ("1080", "1440", "2160"):
            target = int(want)
            if h > target:
                w, h = round(w * target / h), target
        return stream.stream_size(w, h, fps)

    pairPinChanged = Signal()
    pairPin = Property(str, lambda s: s._pair_pin, notify=pairPinChanged)
    _pair_pin = ""

    @Slot()
    def pairWithPc(self):
        """This PC plays: Moonlight pairs with the gaming PC using a PIN shown here, to type on the
        gaming PC (Cornerplay > Settings > Pair a device, or Sunshine's page)."""
        from .. import stream
        pc = str(settings.get("stream_pc") or "").strip()
        pin = stream.new_pin()
        try:
            cmd = stream.pair_argv(pc, pin)
        except RuntimeError as e:
            self.toast.emit(str(e))
            return
        self._pair_pin = pin
        self.pairPinChanged.emit()

        def work():
            mac = str(settings.get("stream_mac") or "").strip()
            if mac:
                try:
                    stream.wake(mac)
                except (ValueError, OSError):
                    pass
            try:
                r = subprocess.run(cmd, capture_output=True, text=True, timeout=180)
                ok = r.returncode == 0
                err = (r.stderr or r.stdout).strip().splitlines()
            except subprocess.TimeoutExpired:
                ok, err = False, ["the PIN was not typed in time"]

            def done():
                self._pair_pin = ""
                self.pairPinChanged.emit()
                self.toast.emit(f"Paired with {pc}" if ok else f"Not paired: {err[-1] if err else 'Moonlight gave up'}")
                if ok:
                    self.loadHostApps()
            return done
        self._bg(work)

    hostAppsChanged = Signal()
    hostApps = Property("QVariantMap", lambda s: s._host_apps, notify=hostAppsChanged)
    _host_apps = {}

    @Slot()
    def loadHostApps(self):
        """This PC plays: what the gaming PC offers through Sunshine (TV mode, games)."""
        pc = str(settings.get("stream_pc") or "").strip()
        self._host_apps = {"pc": pc, "busy": True, "apps": [], "error": ""}
        self.hostAppsChanged.emit()

        def work():
            from .. import stream
            try:
                apps, err = stream.list_apps(pc), ""
            except (RuntimeError, OSError, subprocess.TimeoutExpired) as e:
                apps, err = [], str(e) or "the gaming PC did not answer"

            def done():
                self._host_apps = {"pc": pc, "busy": False, "apps": apps, "error": err}
                self.hostAppsChanged.emit()
            return done
        self._bg(work)

    @Slot()
    def streamFromPc(self):
        """Wake the gaming PC (when its MAC address is set) and stream its Cornerplay TV mode."""
        self.streamApp("")

    @Slot(str)
    def streamApp(self, app_name):
        """Stream one of the gaming PC's apps ("" = Cornerplay's TV mode) at this screen's size."""
        pc = str(settings.get("stream_pc") or "").strip()
        mac = str(settings.get("stream_mac") or "").strip()
        size = self._stream_size()

        def work():
            from .. import stream
            if mac:
                try:
                    stream.wake(mac)
                except (ValueError, OSError):
                    pass
            try:
                cmd = stream.stream_argv(pc, app_name or stream.TV_APP, size)
            except RuntimeError as e:
                return lambda msg=str(e): self.toast.emit(msg)

            def start():
                # Detached, so the stream outlives Cornerplay; its log is watched for a while because
                # Moonlight exits 0 (or sits on its own error dialog) when the stream never starts.
                LOG_DIR.mkdir(parents=True, exist_ok=True)
                log = LOG_DIR / "moonlight.log"
                p = QProcess()
                p.setProgram(cmd[0])
                p.setArguments(cmd[1:])
                p.setStandardOutputFile(QProcess.nullDevice())
                p.setStandardErrorFile(str(log))
                ok = p.startDetached()
                ok = ok[0] if isinstance(ok, tuple) else ok   # PySide6 versions differ
                if not ok:
                    self.toast.emit("Moonlight did not start")
                    return
                what = f"{app_name} from {pc}" if app_name else f"from {pc}"
                self.toast.emit(f"Streaming {what}…")
                self._stream_started()
                self._watch_stream(log, pc, app_name or stream.TV_APP)
            return start
        self._bg(work)

    def _watch_stream(self, log, pc, name, polls=120):
        """Read Moonlight's log for a minute (every half second): its first "Critical" line is a
        stream that did not start, and says why; a stream that got going ends the watch."""
        def poll(left=polls):
            try:
                text = log.read_text(errors="replace")
            except OSError:
                text = ""
            for line in text.splitlines():
                if "Critical" in line:
                    problem = line.split("Critical:", 1)[-1].strip()
                    if "Failed to find application" in problem:
                        self.toast.emit(f"{pc} does not offer {name} yet: on it, open Cornerplay > Settings > Advanced > Add Cornerplay to Sunshine")
                    else:
                        self.toast.emit(f"Stream did not start: {problem}")
                    return
            if "Received first video packet" in text or left <= 0:
                return
            QTimer.singleShot(500, lambda: poll(left - 1))
        QTimer.singleShot(500, poll)


    # --- TV mode's system controls (syscontrol.py), like SteamOS's quick access ---------
    systemChanged = Signal()
    system = Property("QVariantMap", lambda s: dict(s._system, busy=sorted(s._sys_busy)), notify=systemChanged)

    def _sys(self, fn, busy="", refresh=True, scan=False):
        """Run fn on the system worker, then read the state again. busy names what is working
        (a row shows a spinner-like "…" meanwhile). fn may return a message for a toast.
        Demo mode reads the PC but never changes it."""
        if self.demo:
            fn = None
        if busy:
            self._sys_busy.add(busy)
            self.systemChanged.emit()

        def work():
            try:
                msg = fn() if fn else None
            except Exception as e:
                msg = f"That did not work: {why(e)}"
            fresh = syscontrol.state(scan) if refresh else None

            def done():
                self._sys_busy.discard(busy)
                if fresh is not None:
                    nearby = self._system.get("nearby", [])
                    self._system = dict(fresh, nearby=[d for d in nearby
                                                       if d["mac"] not in {x["mac"] for x in fresh.get("bluetooth", {}).get("devices", [])}])
                if isinstance(msg, str) and msg:
                    self.toast.emit(msg)
                self.systemChanged.emit()
            self._after.emit(done)
        self._sys_pool.submit(work)

    @Slot()
    def refreshSystem(self):
        self._sys(None)

    @Slot()
    def scanNetworks(self):
        self._sys(None, busy="wifi-scan", scan=True)

    @Slot(str, "QVariant")
    def setSystem(self, what, value):
        """One control: volume, muted, mic, output, brightness, wifi, bluetooth, power, or a
        gamescope setting (gs_*). The menus show the new value at once; the PC follows."""
        s = self._system
        if what == "volume":
            value = max(0, min(100, int(value)))
            s.setdefault("audio", {}).update(volume=value, muted=False if value > 0 else s.get("audio", {}).get("muted", False))
            self.systemChanged.emit()
            self._sys(lambda: None if syscontrol.set_volume(value) else "Could not change the volume", refresh=False)
        elif what == "muted":
            s.setdefault("audio", {})["muted"] = bool(value)
            self.systemChanged.emit()
            self._sys(lambda: syscontrol.set_muted(bool(value)) and None, refresh=False)
        elif what == "mic":
            s.setdefault("audio", {})["micMuted"] = bool(value)
            self.systemChanged.emit()
            self._sys(lambda: syscontrol.set_mic_muted(bool(value)) and None, refresh=False)
        elif what == "output":
            s.setdefault("audio", {})["output"] = str(value)
            self.systemChanged.emit()
            self._sys(lambda: None if syscontrol.set_output(str(value)) else "Could not switch the sound output")
        elif what == "brightness":
            s["brightness"] = max(5, min(100, int(value)))
            self.systemChanged.emit()
            self._sys(lambda: syscontrol.set_brightness(int(value)) and None, refresh=False)
        elif what == "wifi":
            s.setdefault("network", {})["wifi"] = bool(value)
            self.systemChanged.emit()
            self._sys(lambda: None if syscontrol.set_wifi(bool(value)) else "Could not switch Wi-Fi", busy="wifi")
        elif what == "bluetooth":
            s.setdefault("bluetooth", {})["on"] = bool(value)
            self.systemChanged.emit()
            self._sys(lambda: None if syscontrol.set_bluetooth(bool(value)) else "Could not switch Bluetooth", busy="bluetooth")
        elif what == "power":
            s.setdefault("power", {})["profile"] = str(value)
            self.systemChanged.emit()
            self._sys(lambda: None if syscontrol.set_power_profile(str(value)) else "Could not change the power mode")
        elif what.startswith("gs_"):
            if what != "gs_refresh":
                self.setSetting(what, value)  # remembered, and set again in the next session
            gs = s.get("gamescope", {})
            field = {"gs_fps_limit": "fpsLimit", "gs_filter": "filter", "gs_scaler": "scaler", "gs_sharpness": "sharpness",
                     "gs_tearing": "tearing", "gs_hdr": "hdr", "gs_refresh": "refreshTarget"}.get(what)
            if field and gs:
                gs[field] = value
                self.systemChanged.emit()
            atom = gs.get("refreshAtom", "") if what == "gs_refresh" else ""
            self._sys(lambda: None if syscontrol.gs_apply(what, value, atom) else "gamescope did not take the change",
                      refresh=what in ("gs_hdr", "gs_refresh"))

    @Slot(str, str, bool)
    def wifiConnect(self, ssid, password, saved):
        def work():
            why = syscontrol.connect_wifi(ssid, password, saved)
            return f"Connected to {ssid}" if not why else f"Could not connect to {ssid}: {why}"
        self._sys(work, busy="wifi:" + ssid)

    @Slot(str)
    def wifiDisconnect(self, ssid):
        self._sys(lambda: None if syscontrol.disconnect_wifi(ssid) else f"Could not disconnect from {ssid}", busy="wifi:" + ssid)

    @Slot(str)
    def wifiForget(self, ssid):
        self._sys(lambda: f"Forgot {ssid}" if syscontrol.forget_wifi(ssid) else f"Could not forget {ssid}", busy="wifi:" + ssid)

    @Slot(str, bool)
    def btConnect(self, mac, connect):
        name = next((d["name"] for d in self._system.get("bluetooth", {}).get("devices", []) if d["mac"] == mac), mac)
        def work():
            ok = syscontrol.bt_connect(mac, connect)
            if connect:
                return f"{name} connected" if ok else f"{name} did not connect (is it on, and near?)"
            return None
        self._sys(work, busy="bt:" + mac)

    @Slot()
    def btScan(self):
        """Look for devices to pair for ten seconds (a controller in pairing mode, headphones)."""
        def work():
            near = syscontrol.bt_scan(10)
            def keep():
                self._system["nearby"] = near
            self._after.emit(keep)
            return None if near else "Nothing new found. Put the device in pairing mode and search again."
        self._sys(work, busy="bt-scan")

    @Slot(str)
    def btPair(self, mac):
        name = next((d["name"] for d in self._system.get("nearby", []) if d["mac"] == mac), mac)
        self._sys(lambda: f"{name} paired" if syscontrol.bt_pair(mac) else f"Could not pair {name}", busy="bt:" + mac)

    @Slot(str)
    def btForget(self, mac):
        self._sys(lambda: None if syscontrol.bt_forget(mac) else "Could not forget the device", busy="bt:" + mac)

    # --- TV mode's power menu ---------------------------------------------------------
    @Slot(str)
    def power(self, what):
        """Suspend, restart or shut down the PC (TV mode's Guide menu): systemd on the host."""
        verb = {"suspend": "suspend", "restart": "reboot", "shutdown": "poweroff"}.get(what)
        if not verb or self.demo:
            return
        cmd = host.argv(["systemctl", verb])
        if not QProcess.startDetached(cmd[0], cmd[1:])[0]:
            self.toast.emit("Could not ask the PC to " + {"suspend": "sleep", "reboot": "restart", "poweroff": "shut down"}[verb])

    _syncing = False

    # --- TV mode on the TV (tvscreen.py) -------------------------------------------------------
    _tv_screen_undo = {}

    @Slot("QVariantList", str, result=str)
    def tvScreenFor(self, names, current):
        """The screen TV mode should open on ("" = stay), from Settings > TV mode > Screen."""
        from .. import tvscreen
        return "" if self.demo else tvscreen.pick([str(n) for n in names or []], current, str(settings.get("tv_screen") or ""))

    @Slot(str)
    def tvScreenBest(self, name):
        """Hyprland: that screen at its best resolution and refresh rate while TV mode is on."""
        if self.demo or not name:
            return
        from .. import tvscreen

        def work():
            undo = tvscreen.best(name)
            return lambda: setattr(self, "_tv_screen_undo", undo)
        self._bg(work)

    @Slot()
    def tvScreenRestore(self):
        undo, self._tv_screen_undo = self._tv_screen_undo, {}
        if undo:
            from .. import tvscreen
            self._sys_pool.submit(lambda: tvscreen.restore(undo))

    # --- the in-game panel (Guide + Y on a controller, or `cornerplay --overlay`) ------------
    overlayRequested = Signal()
    quickAccessRequested = Signal()  # Guide + A (or Share) while a game is in front, or `cornerplay --quick`
    launcherRequested = Signal()     # `cornerplay --launcher`: the small search-and-play window (QuickLauncher.qml)

    @Slot(QObject)
    def markOverlay(self, window):
        """In gamescope only one app is shown at a time; a window marked as its external overlay
        is drawn over the game instead (how MangoHud's mangoapp and Steam's overlay do it)."""
        if not syscontrol.in_gamescope() or not window or self.demo:
            return
        try:
            wid = int(window.winId())
        except (AttributeError, TypeError, ValueError):
            return
        if getattr(window, "_cp_overlay", None) == wid:
            return
        cmd = host.argv(["xprop", "-id", str(wid), "-f", "GAMESCOPE_EXTERNAL_OVERLAY", "32c",
                         "-set", "GAMESCOPE_EXTERNAL_OVERLAY", "1"])
        # Before the window is shown: gamescope decides what a window is when it is mapped.
        try:
            r = subprocess.run(cmd, capture_output=True, timeout=3)
            ok = r.returncode == 0
        except (OSError, subprocess.TimeoutExpired):
            ok = False
        window._cp_overlay = wid
        if os.environ.get("CORNERPLAY_DEBUG"):
            print(f"markOverlay window={wid:#x} platform={QGuiApplication.platformName()} ok={ok}", file=sys.stderr)

    @Slot(result="QVariantMap")
    def overlayInfo(self):
        """What the in-game panel shows: the game being played, how long, its note, the
        screenshots taken this session and the PC's battery. Empty game when nothing runs."""
        playing = self._now_playing()
        if self.demo and not playing:
            playing = [{"key": "steam:1245620", "title": "Elden Ring", "since": time.time() - 47 * 60}]
        out = {"battery": _battery()}
        if not playing:
            return out
        p = max(playing, key=lambda v: v.get("since") or 0)
        g = self.game(p["key"]) or {}
        since = float(p.get("since") or time.time())
        shots = 0
        if not self.demo:
            from .. import screenshots
            for folder in screenshots.folders():
                shots += sum(1 for _path, t in screenshots._images(folder) if t >= since)
        else:
            shots = 3
        out.update(key=p["key"], title=g.get("title") or p.get("title") or "", since=since,
                   minutes=int((time.time() - since) // 60), total=float(g.get("playtime") or 0) / 3600,
                   note=g.get("note") or "", covers=g.get("covers") or [], heroes=g.get("heroes") or [],
                   shots=shots, steam=bool(p.get("steam")))
        return out

    diskWarning = Signal(str, "QVariantMap")   # key, {"title", "need", "free", "after", "suggest": [...]}
