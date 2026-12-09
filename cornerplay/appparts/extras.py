"""Small extras: room lights in the game's colour, plugins, "Because you played", price watch, the
space planner, pre-launch checks, pad batteries and the sleep timer.

A part of app.AioLaunch (see appparts/__init__.py)."""
import os
import shutil
import time
from pathlib import Path

from PySide6.QtCore import (QTimer, QUrl,
                            Property, Signal, Slot)
from PySide6.QtGui import QDesktopServices



from .. import family
from .. import personal, storage, covers, details
from ..config import settings
from ..appcore import (_t, _short_date, _PLUGINS, _FAMILY, _BECAUSE, _can_notify, _desktop_notify, _battery)
from .signals import SharedSignals


class ExtrasMixin:

    # --- "Because you played", price watch, space planner, pre-launch checks, pad batteries,
    # --- sleep timer --------------------------------------------------------------------------
    # --- room lights in the game's colour (lights.py) ------------------------------------------
    @Slot(str)
    def lightsFor(self, colour):
        """TV mode's focused game (or the game started) gives the lights its colour, after the
        focus rests a moment."""
        if not settings.get("lights") or self.demo or not colour:
            return
        self._lights_want = colour
        if not hasattr(self, "_lights_timer"):
            self._lights_timer = QTimer(self, singleShot=True, interval=700)
            self._lights_timer.timeout.connect(self._lights_go)
        self._lights_timer.start()

    def _lights_go(self):
        from .. import lights
        colour = getattr(self, "_lights_want", "")
        if not colour or colour == getattr(self, "_lights_now", ""):
            return
        self._lights_now = colour

        def work():
            err = lights.apply(colour, settings.get)
            return (lambda: self._lights_error(err)) if err else None
        self._bg(work)

    def _lights_error(self, err):
        if not getattr(self, "_lights_told", False):  # once a session is enough
            self._lights_told = True
            self.toast.emit(_t("Lights did not answer: ") + err[:120])

    @Slot(str)
    def pairHue(self, bridge):
        from .. import lights
        bridge = bridge.strip()

        def work():
            try:
                user = lights.hue_pair(bridge)
            except Exception as e:
                return lambda m=str(e): self.toast.emit(_t("No Hue bridge there: ") + m[:100])

            def done():
                if not user:
                    self.toast.emit(_t("Press the round button on the Hue bridge, then Pair again"))
                    return
                settings.set("hue_bridge", bridge)
                settings.set("hue_user", user)
                self.settingsChanged.emit()
                self.toast.emit(_t("Paired with the Hue bridge"))
            return done
        self._bg(work)

    # --- plugins (plugins.py) ---------------------------------------------------------------
    pluginsChanged = Signal()

    def _plugin_game(self, group):
        m = self.model
        g = m.rep(group)
        return {"key": g.key, "title": g.title, "store": g.store, "installed": any(x.installed for x in group),
                "playtime": m.group_value(group, "playtime"), "lastPlayed": m.group_value(group, "lastPlayed"),
                "genres": list((details.cached(g.key) or {}).get("genres") or [])}

    def _plugins_load(self):
        from .. import plugins
        if self.demo:
            return
        _PLUGINS["host"] = plugins.load(lambda text: self._after.emit(lambda: self.toast.emit(text)))
        _PLUGINS["game"] = self._plugin_game
        self._plugins_playing_now = {p["key"] for p in self._now_playing()}
        self.pluginsChanged.emit()
        self.collectionsChanged.emit()  # rows may have come or gone

    def _plugins_playing(self):
        from .. import plugins
        host = _PLUGINS["host"]
        if not host:
            return
        now = {p["key"] for p in self._now_playing()}
        before = getattr(self, "_plugins_playing_now", set())
        for key, kind in [(k, "start") for k in now - before] + [(k, "stop") for k in before - now]:
            grp = self.model.group_of(key)
            if grp:
                plugins.call(host, kind, self._plugin_game(grp))
        self._plugins_playing_now = now

    def _plugin_list(self):
        from .. import plugins
        errors = _PLUGINS["host"].get("errors") or {}
        return [dict(p, error=errors.get(p["name"], "")) for p in plugins.available()]

    pluginList = Property("QVariantList", _plugin_list, notify=pluginsChanged)
    pluginActions = Property("QVariantList", lambda s: [{"id": a["id"], "label": a["label"]} for a in _PLUGINS["host"].get("actions") or []],
                             notify=pluginsChanged)

    @Slot(str, bool)
    def setPluginOn(self, name, on):
        from .. import plugins
        plugins.set_on(name, on)
        self._plugins_load()

    @Slot(str)
    def runPluginAction(self, aid):
        for a in _PLUGINS["host"].get("actions") or []:
            if a["id"] == aid:
                try:
                    a["fn"]()
                except Exception as e:
                    self.toast.emit(f"{a['plugin']}: {e}")

    # The plugin store (pluginstore.py): other people's plugins, from an index on GitHub
    pluginStoreChanged = Signal()
    _plugin_index = None    # the index as fetched, or None
    _plugin_store_error = ""

    pluginStore = Property("QVariantMap", lambda s: {
        "loaded": s._plugin_index is not None, "error": s._plugin_store_error,
        "plugins": __import__("cornerplay.pluginstore", fromlist=["entries"]).entries(s._plugin_index or {})},
        notify=pluginStoreChanged)

    @Slot()
    def loadPluginStore(self):
        from .. import pluginstore

        def work():
            try:
                index, err = pluginstore.fetch_index(), ""
            except Exception as e:  # noqa: BLE001 - offline, GitHub down: say so in Settings
                index, err = None, f"Could not load the plugin list ({type(e).__name__})"

            def done():
                self._plugin_index, self._plugin_store_error = index, err
                self.pluginStoreChanged.emit()
            return done
        self._bg(work)

    @Slot(str)
    def installPlugin(self, name):
        from .. import pluginstore
        entry = next((e for e in pluginstore.entries(self._plugin_index or {}) if e["name"] == name), None)
        if not entry or self.demo:
            return
        self.toast.emit(f"Installing {entry['title']}…")

        def work():
            try:
                title, err = pluginstore.install(entry), ""
            except Exception as e:  # noqa: BLE001 - a bad download or zip: nothing was installed
                title, err = entry["title"], str(e) if isinstance(e, pluginstore.StoreError) else f"{type(e).__name__}: {e}"

            def done():
                self.pluginsChanged.emit()
                self.pluginStoreChanged.emit()
                if err:
                    self.toast.emit(f"{title}: {err}")
                elif name in {p["name"] for p in self._plugin_list() if p["on"]}:
                    self._plugins_load()  # an update of one in use: the new version from now on
                    self.toast.emit(f"Updated {title}")
                else:
                    self.toast.emit(f"Installed {title}. It is off: switch it on above when you trust it")
            return done
        self._bg(work)

    @Slot(str)
    def removePlugin(self, name):
        from .. import pluginstore
        pluginstore.remove(name)
        self._plugins_load()
        self.pluginStoreChanged.emit()

    @Slot()
    def openPluginsFolder(self):
        from .. import plugins
        QDesktopServices.openUrl(QUrl.fromLocalFile(plugins.make_example()))
        self.pluginsChanged.emit()

    def _extras_start(self):
        self.nowPlayingChanged.connect(self._plugins_playing)
        QTimer.singleShot(1000, self._plugins_load)
        QTimer.singleShot(1500, self._remote_apply)
        QTimer.singleShot(2500, self._lan_apply)
        QTimer.singleShot(8000, self._lan_refresh)
        _FAMILY["only"] = family.rules(personal.current())["only"]
        self._pad_low = set()      # controllers already warned about (until they charge again)
        self._sleep_at = 0.0       # sleep timer: when the PC sleeps (0: off)
        self._sleep_warned = False
        t = QTimer(self)
        t.setInterval(30000)
        t.timeout.connect(self._extras_tick)
        t.start()
        self._extras_timer = t

    def _extras_tick(self):
        self._check_pad_batteries()
        self._check_sleep_timer()
        self._check_family()

    def _because(self):
        """The game the "Because you played" row is about: the most played of the last three
        played, with its genres; None without one (or without genres yet)."""
        m = self.model
        gen = (m.generation, len(self._playing))
        cached = getattr(self, "_because_cache", None)
        if cached and cached[0] == gen:
            return cached[1]
        played = [g for g in m.groups if not m.is_hidden(g) and m.group_value(g, "lastPlayed") > 0]
        played.sort(key=lambda g: -m.group_value(g, "lastPlayed"))
        best = None
        for grp in sorted(played[:3], key=lambda g: -m.group_value(g, "playtime")):
            genres = {x for g in grp for x in ((details.cached(g.key) or {}).get("genres") or [])}
            genres.discard("Free to Play")
            genres.discard("Early Access")
            if genres:
                best = {"key": m.rep(grp).key, "title": m.rep(grp).title, "genres": genres,
                        "group": {g.key for g in grp}}
                break
        self._because_cache = (gen, best)
        _BECAUSE["test"] = (lambda group, b=best: self._because_has(group, b)) if best else (lambda group: False)
        return best

    def _because_has(self, group, b):
        """Owned, barely played (under an hour), not the game itself, and sharing two genres
        with it (one when the game has only one)."""
        if not b or any(g.key in b["group"] for g in group):
            return False
        if self.model.group_value(group, "playtime") >= 60:
            return False
        genres = {x for g in group for x in ((details.cached(g.key) or {}).get("genres") or [])}
        return len(genres & b["genres"]) >= min(2, len(b["genres"]))

    # Price watch: per wishlist game, the discount to wait for (1: any sale; 25, 50, 75 % off).
    def _wishlist_all(self):
        owned = {covers.norm(g.title) for g in self.model.games}
        watch = settings.get("price_watch") or {}
        out = []
        for w in self._wishlist:
            if covers.norm(w["title"]) in owned or w.get("soon"):
                continue
            cut = max(int(w.get("discount") or 0), int((w.get("best") or {}).get("cut") or 0))
            out.append(dict(w, watch=int(watch.get(f"{w['store']}:{w['id']}") or 0), cut=cut))
        out.sort(key=lambda w: (-w["watch"], w["title"].lower()))
        return out

    wishlistAll = Property("QVariantList", _wishlist_all, notify=SharedSignals.wishlistChanged)

    @Slot(str, str, int)
    def setPriceWatch(self, store, gid, pct):
        watch = dict(settings.get("price_watch") or {})
        if pct in (1, 25, 50, 75, 90):
            watch[f"{store}:{gid}"] = pct
        else:
            watch.pop(f"{store}:{gid}", None)
        settings.set("price_watch", watch)
        self.wishlistChanged.emit()
        self._check_price_watch()

    def _check_price_watch(self):
        """A watched wishlist game reached its discount: say so once per discount."""
        watch = settings.get("price_watch") or {}
        if not watch:
            return
        seen = set(settings.get("price_watch_told") or [])
        hits = []
        for w in self._wishlist_all():
            want = w["watch"]
            if want and w["cut"] and w["cut"] >= want and f"{w['store']}:{w['id']}:{w['cut']}" not in seen:
                hits.append(w)
        if not hits:
            return
        settings.set("price_watch_told", sorted(seen | {f"{w['store']}:{w['id']}:{w['cut']}" for w in hits})[-500:])
        for w in hits[:3]:
            price = (w.get("best") or {}).get("price") if (w.get("best") or {}).get("cut", 0) >= int(w.get("discount") or 0) else w.get("price")
            msg = _t("%1 is %2% off (%3): the price you were waiting for").replace("%1", w["title"]) \
                .replace("%2", str(w["cut"])).replace("%3", price or "")
            self.toast.emit(msg)
            if _can_notify():
                _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", _t("Price watch"), msg])

    @Slot(str, float, result="QVariantList")
    def spaceToFree(self, folder, need):
        """Room for an install that does not fit: installed games on the same drive, not played
        for two months (then the least played), biggest first, until enough is freed."""
        probe = folder
        while probe and not os.path.isdir(probe):
            probe = os.path.dirname(probe)
        d = storage.drive(probe or str(Path.home())) or {}
        if not d:
            return []
        short = need - float(d.get("free") or 0) + 2e9  # and 2 GB to spare
        if short <= 0:
            return []
        now, m = time.time(), self.model
        cands = []
        for g in m.games:
            if not g.installed or not g.install_path or g.key in self.procs or g.key in self._playing:
                continue
            size = float(g.extra.get("size", 0) or 0)
            if size < 1e9 or storage.mount_of(g.install_path) != d.get("mount"):
                continue
            last = m.group_value(m.group_of(g.key) or [g], "lastPlayed")
            idle = now - last if last else 1e10
            cands.append((idle < 60 * 86400, -size, g, last))
        cands.sort(key=lambda c: (c[0], c[1]))
        out, freed = [], 0.0
        for _recent, neg, g, last in cands:
            out.append({"key": g.key, "title": g.title, "size": -neg, "sizeText": storage.nice(-neg),
                        "last": _short_date(last) if last else _t("never played")})
            freed += -neg
            if freed >= short:
                break
        return out

    def _prelaunch(self, g):
        """Before a game: what is worth knowing (Settings > Games: pre-launch checks). Never stops it."""
        if self.demo or not settings.get("prelaunch_checks"):
            return
        notes = []
        b = _battery()
        if b and not b.get("charging") and b.get("level", 100) < 30:
            notes.append(_t("Battery at %1%: plug in for a long session").replace("%1", str(b["level"])))
        if any((self.model.jobs.get(k) or {}).get("kind") in self.DOWNLOADS for k in self.procs):
            notes.append(_t("Downloads pause while you play") if settings.get("focus_downloads")
                         else _t("A download is running: the game may stutter"))
        pads = getattr(self, "gamepad", None)
        if pads is not None and not getattr(pads, "_pads", None) and (details.cached(g.key) or {}).get("controller") == "full" \
                and getattr(self, "_tv_active", False):
            notes.append(_t("No controller connected: this game is made for one"))
        try:
            home = shutil.disk_usage(str(Path.home()))
            if home.free < 2e9:
                notes.append(_t("Your home drive is almost full: the game may not save"))
        except OSError:
            pass
        for p in self._pad_list():
            if not p.get("wired") and 0 <= p.get("battery", -1) <= 20:
                notes.append(_t("%1 battery is low").replace("%1", p.get("name") or _t("Controller")))
        if notes:
            self.toast.emit("  ·  ".join(notes))

    @Slot(bool)
    def setTvActive(self, on):
        """TV mode is on screen (Main.qml): a missing controller matters there."""
        self._tv_active = bool(on)

    def _pad_list(self):
        pads = getattr(self, "gamepad", None)
        try:
            return pads._pads_info() if pads is not None else []
        except Exception:
            return []

    def _check_pad_batteries(self):
        """A wireless controller at 20 % or less: say so once (a toast, and a notification over a game)."""
        if not settings.get("pad_battery_alerts"):
            return
        for p in self._pad_list():
            pid, level = p.get("id"), p.get("battery", -1)
            if p.get("wired") or level < 0:
                continue
            if level > 20:
                self._pad_low.discard(pid)
                continue
            if pid in self._pad_low:
                continue
            self._pad_low.add(pid)
            msg = _t("%1 battery is low (%2%)").replace("%1", p.get("name") or _t("Controller")).replace("%2", str(level))
            self.toast.emit(msg)
            if self._playing and _can_notify():  # over a full-screen game the toast is not seen
                _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", "-u", "critical", _t("Controller battery"), msg])

    # Sleep timer (TV mode's quick access): at the end, games close and the PC sleeps.
    sleepTimerChanged = Signal()

    @Slot(int)
    def setSleepTimer(self, minutes):
        self._sleep_at = time.time() + minutes * 60 if minutes > 0 else 0.0
        self._sleep_warned = False
        self.sleepTimerChanged.emit()
        if minutes > 0:
            self.toast.emit(_t("The PC sleeps in %1 min").replace("%1", str(minutes)))
            self._extras_timer.setInterval(15000)
        else:
            self._extras_timer.setInterval(30000)

    sleepTimerLeft = Property(int, lambda s: max(0, round((s._sleep_at - time.time()) / 60)) if s._sleep_at else 0,
                              notify=sleepTimerChanged)

    def _check_sleep_timer(self):
        if not self._sleep_at:
            return
        left = self._sleep_at - time.time()
        self.sleepTimerChanged.emit()
        if left <= 0:
            self._sleep_at = 0.0
            self.sleepTimerChanged.emit()
            self._extras_timer.setInterval(30000)
            for p in list(self._now_playing()):
                self.quitGame(p["key"], False)
            # Give the games a moment to save and close, then sleep.
            QTimer.singleShot(20000, lambda: self.power("suspend"))
            self.toast.emit(_t("Sleep timer: closing games, then the PC sleeps"))
        elif left <= 75 and not self._sleep_warned:
            self._sleep_warned = True
            msg = _t("Sleep timer: the PC sleeps in a minute. Save your game.")
            self.toast.emit(msg)
            if _can_notify():
                _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", "-u", "critical", _t("Sleep timer"), msg])

    # --- phone remote and game night (remote.py) ---------------------------------------------
