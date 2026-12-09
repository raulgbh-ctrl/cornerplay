"""The look: the theme and its colours, light and dark, the wallpaper, packs, styles, and a look
saved to a file.

A part of app.AioLaunch (see appparts/__init__.py)."""
import json
import os
import time

from PySide6.QtCore import (Qt, QUrl,
                            Property, Signal, Slot)
from PySide6.QtGui import QGuiApplication



from .. import theme as themes
from ..config import DEFAULTS, read_json, settings
from ..appcore import (PALETTE, _t)
from .signals import SharedSignals



class LookMixin:

    # --- theme -----------------------------------------------------------
    @staticmethod
    def _rewatch(watcher, path):
        """A file watch is dropped when an editor replaces the file: add it back if needed."""
        path = str(path)
        if os.path.exists(path) and path not in watcher.files():
            watcher.addPath(path)

    def _palette_changed(self):
        self._rewatch(self._watch, PALETTE)
        self._palette_tries = 0
        self._palette_timer.start()

    def _wall_changed(self):
        for f in self._wall_files:
            self._rewatch(self._wall_watch, f)
        self._wall_pending.start()

    def _compose_theme(self):
        """The chosen palette, then the evening's warmth, the season's hint and accessibility."""
        new = themes.current(self._dark_now())
        now = time.localtime()
        if settings.get("evening_warmth") is not False:
            new = themes.warmed(new, themes.evening_amount(now.tm_hour + now.tm_min / 60))
        if settings.get("seasonal"):
            new = themes.seasonal(new, themes.season(now.tm_mon, now.tm_mday, now.tm_hour))
        return themes.accessible(new, bool(settings.get("a11y_contrast")), settings.get("a11y_colours") or "")

    def _load_theme(self):
        # Caught Ryoku's palette half-written: try again shortly instead of flashing other colours.
        if (settings.get("theme_mode") == "ryoku" and PALETTE.exists() and not read_json(PALETTE)
                and self._palette_tries < 8):
            self._palette_tries += 1
            self._palette_timer.start()
            return
        new = self._compose_theme()
        if new != self._theme:
            self._theme = new
            self.themeChanged.emit()
        self._find_wallpaper()
        self._arm_wall_poll()

    # --- light and dark that follow the desktop or the clock (theme.auto_mode) -------------
    _scheme_dark = None

    def _dark_now(self):
        mode = settings.get("theme_auto")
        if mode == "sunset":
            now = time.localtime()
            return themes.sunset_dark(now.tm_hour)
        if mode == "system":
            if self._scheme_dark is None:
                self._scheme_dark = self._read_scheme()
            return self._scheme_dark
        return None

    @staticmethod
    def _read_scheme():
        """The desktop's light/dark choice: Qt's, else the portal's (org.freedesktop.appearance
        color-scheme: 1 dark, 2 light), else None (no preference: the chosen look stays)."""
        scheme = QGuiApplication.styleHints().colorScheme()
        if scheme == Qt.ColorScheme.Dark:
            return True
        if scheme == Qt.ColorScheme.Light:
            return False
        try:
            from PySide6.QtDBus import QDBusConnection, QDBusMessage
            msg = QDBusMessage.createMethodCall("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
                                                "org.freedesktop.portal.Settings", "ReadOne")
            msg.setArguments(["org.freedesktop.appearance", "color-scheme"])
            reply = QDBusConnection.sessionBus().call(msg, timeout=1500)
            args = reply.arguments() if reply.type() != QDBusMessage.ErrorMessage else []
            value = args[0] if args else None
            value = getattr(value, "variant", lambda: value)() if not isinstance(value, int) else value
            return {1: True, 2: False}.get(int(value)) if value is not None else None
        except Exception:
            return None

    def _check_scheme(self):
        mode = settings.get("theme_auto")
        if mode == "system":
            now = self._read_scheme()
            if now != self._scheme_dark:
                self._scheme_dark = now
                self._load_theme()
        elif mode == "sunset":
            self._load_theme()  # cheap when nothing changed (same theme: no signal)

    # The wallpaper image itself (Follow wallpaper): shown blurred behind the main window.
    wallpaperChanged = Signal()
    _wallpaper = ""

    _wallpaper_src = ""

    def _find_wallpaper(self):
        """The wallpaper behind the window: blurred once, in the background, into a small cached
        picture (wallpaper.backdrop), so showing it costs no GPU effect."""
        path = ""
        if settings.get("theme_mode") == "ryoku" and settings.get("wallpaper_backdrop") is not False:
            from .. import wallpaper
            path = self._theme.get("wallpaper") or wallpaper.find()[1]
        if path == self._wallpaper_src:
            return
        self._wallpaper_src = path
        if not path:
            self._set_backdrop("")
            return

        def work():
            from .. import wallpaper
            blurred = wallpaper.backdrop(path)
            return lambda: self._wallpaper_src == path and self._set_backdrop(blurred)
        self._bg(work)

    def _set_backdrop(self, path):
        if path != self._wallpaper:
            self._wallpaper = path
            self.wallpaperChanged.emit()

    wallpaperPath = Property(str, lambda s: s._wallpaper, notify=wallpaperChanged)  # the blurred copy

    POLLED_WALLPAPERS = ("swww", "awww", "swaybg")

    def _arm_wall_poll(self):
        poll = getattr(self, "_wall_poll", None)
        if poll is None:
            return
        if self._theme.get("wallpaperSource") in self.POLLED_WALLPAPERS:
            if not poll.isActive():
                poll.start()
        else:
            poll.stop()

    def _poll_wallpaper(self):
        if not themes.follows_wallpaper():
            return
        from .. import wallpaper
        _source, path = wallpaper.find()
        if path and path != self._theme.get("wallpaper"):
            self._load_theme()

    theme = Property("QVariantMap", lambda s: s._theme, notify=SharedSignals.themeChanged)
    TITLE_FONTS = {"": "Nunito", "condensed": "Barlow Condensed", "serif": "Lora", "pixel": "Silkscreen",
                   "geometric": "Outfit", "grotesk": "Space Grotesk"}
    titleFamily = Property(str, lambda s: s.TITLE_FONTS.get(settings.get("title_font") or "", "Nunito"), notify=SharedSignals.settingsChanged)
    themePresets = Property("QVariantList", lambda s: list(themes.PRESETS), constant=True)
    lightPresets = Property("QVariantList", lambda s: [n for n, (bg, _a) in themes.PRESETS.items() if themes.luminance(bg) >= 0.5], constant=True)
    darkPresets = Property("QVariantList", lambda s: [n for n, (bg, _a) in themes.PRESETS.items() if themes.luminance(bg) < 0.5], constant=True)
    accentChoices = Property("QVariantList", lambda s: themes.ACCENTS, constant=True)
    backgroundChoices = Property("QVariantList", lambda s: themes.BACKGROUNDS, constant=True)

    @Slot(str, str)
    def setCustomColor(self, which, colour):
        """Switch to a custom theme, starting from the colours on screen now."""
        colour = colour.strip().lower()
        if which not in ("theme_bg", "theme_accent") or not themes.valid(colour):
            return
        if settings.get("theme_mode") != "custom":
            settings.set("theme_bg", self._theme["background"])
            settings.set("theme_accent", self._theme["primary"])
            settings.set("theme_mode", "custom")
        settings.set(which, colour)
        self.settingsChanged.emit()
        self._load_theme()

    @Slot(str, str)
    def setShelfBackground(self, shelf, path):
        """A collection's own background picture ("" clears it)."""
        path = QUrl(path).toLocalFile() if path.startswith("file:") else path
        bgs = dict(settings.get("shelf_backgrounds") or {})
        if path and os.path.isfile(path):
            bgs[shelf] = path
        else:
            bgs.pop(shelf, None)
        settings.set("shelf_backgrounds", bgs)
        self.settingsChanged.emit()

    @Slot(str)
    def setBackgroundPicture(self, path):
        path = QUrl(path).toLocalFile() if path.startswith("file:") else path
        if path and os.path.isfile(path):
            settings.set("bg_picture", path)
            settings.set("bg_mode", "picture")
            self.settingsChanged.emit()

    themePacks = Property("QVariantList", lambda s: [
        {"name": n, "settings": p, "colours": s._pack_colours(p.get("theme_mode")),
         "font": s.TITLE_FONTS.get(p.get("title_font") or "", "Nunito"),
         "ink": "#1b1b1f" if themes.luminance(themes.PRESETS[p["theme_mode"]][0]) > 0.5 else "#f4efe8"}
        for n, p in themes.PACKS.items()], constant=True)

    @staticmethod
    def _pack_colours(mode):
        """A pack tile's [background, accent], as a list (QML reads a tuple as undefined); a preset that
        takes the wallpaper's accent previews that accent."""
        bg, accent = themes.PRESETS.get(mode, ("", ""))
        if mode in themes.WALL_ACCENT:
            accent = themes.wallpaper_accent()[0] or accent
        return [bg, accent]

    @Slot(str)
    def applyPack(self, name):
        """A theme pack (theme.PACKS): its colours, font, corners, spacing and touches at once."""
        pack = themes.PACKS.get(name)
        if not pack:
            return
        if not settings.get("pack_undo"):
            # remember how it looked before the first pick, so Undo pack can go all the way back
            snapshot = {k: settings.get(k) for k in [*pack, "theme_pack", "theme_dark", "theme_light"]}
            for p in themes.PACKS.values():
                snapshot.update({k: settings.get(k) for k in p})
            settings.set("pack_undo", snapshot)
        changes = dict(pack)
        changes.update(self._auto_pair(pack.get("theme_mode")))
        for key, value in changes.items():
            self.setSetting(key, value)
        self.setSetting("theme_pack", name)
        self.settingsChanged.emit()

    @staticmethod
    def _auto_pair(mode):
        """With light and dark following the desktop or the clock, theme_mode is not what shows: a
        picked preset becomes the dark (or light) choice too, or the pick would look like nothing."""
        if settings.get("theme_auto") not in ("system", "sunset") or mode not in themes.PRESETS:
            return {}
        out = {"theme_light" if themes.luminance(themes.PRESETS[mode][0]) > 0.5 else "theme_dark": mode}
        if mode in themes.LIGHT_TWIN:  # its own daytime version, not some other light theme
            out["theme_light"] = themes.LIGHT_TWIN[mode]
        return out

    @Slot(str)
    def pickTheme(self, mode):
        """A look's theme (Settings > Appearance > Desktop skin): shown at once, whatever light and dark do."""
        for key, value in {"theme_mode": mode, **self._auto_pair(mode)}.items():
            self.setSetting(key, value)

    @Slot()
    def undoPack(self):
        """Put back everything the theme pack picks changed (the snapshot applyPack took)."""
        snapshot = settings.get("pack_undo") or {}
        for key, value in snapshot.items():
            self.setSetting(key, value)  # through setSetting: a theme key reloads the colours at once
        settings.set("pack_undo", {})
        self.settingsChanged.emit()

    lookStyles = Property("QVariantList", lambda s: [{"name": n, "settings": st} for n, st in themes.STYLES.items()],
                          constant=True)

    @Slot(str)
    def applyStyle(self, name):
        """A Style (theme.STYLES): every look_* touch at once. The ones it replaced are kept for Undo style."""
        style = themes.STYLES.get(name)
        if not style:
            return
        before = {k: bool(settings.get(k)) for k in style}
        if before == style:
            return
        settings.set("style_undo", before)
        for key, value in style.items():
            self.setSetting(key, value)
        self.settingsChanged.emit()

    @Slot()
    def undoStyle(self):
        """The look_* touches as they were before the last Style pick."""
        for key, value in (settings.get("style_undo") or {}).items():
            self.setSetting(key, value)
        settings.set("style_undo", {})
        self.settingsChanged.emit()

    # A look file (Settings > Appearance > Theme pack > Save look / Load look): what makes up the look,
    # and nothing tied to this PC (a background picture's path, the interface size).
    LOOK_PREFIXES = ("look_", "theme_", "card_")
    LOOK_KEYS = ("title_font", "density", "home_layout", "desk_skin", "tv_skin", "seasonal", "bg_mode",
                 "sidebar_order", "sidebar_hidden", "slate_game_accent")

    @classmethod
    def _look_keys(cls):
        return sorted(k for k in DEFAULTS if k.startswith(cls.LOOK_PREFIXES) or k in cls.LOOK_KEYS)

    @Slot(str)
    def exportLook(self, file):
        file = QUrl(file).toLocalFile() if file.startswith("file:") else file
        look = {k: settings.get(k) for k in self._look_keys()}
        if look.get("bg_mode") == "picture":
            look["bg_mode"] = ""  # the picture is a file on this PC
        try:
            with open(file, "w", encoding="utf-8") as f:
                json.dump({"cornerplay_look": 1, "settings": look}, f, indent=2, sort_keys=True)
        except OSError as e:
            self.toast.emit(_t("Could not save the look: %1").replace("%1", str(e)))
            return
        self.toast.emit(_t("Look saved to %1").replace("%1", os.path.basename(file)))

    @Slot(str)
    def importLook(self, file):
        file = QUrl(file).toLocalFile() if file.startswith("file:") else file
        try:
            with open(file, encoding="utf-8") as f:
                data = json.load(f)
            look = data["settings"] if data.get("cornerplay_look") == 1 else None
            if not isinstance(look, dict):
                raise ValueError("not a Cornerplay look file")
        except (OSError, ValueError, KeyError, AttributeError, TypeError) as e:
            self.toast.emit(_t("Could not load the look: %1").replace("%1", str(e)))
            return
        keys = set(self._look_keys())
        look = {k: v for k, v in look.items() if k in keys and isinstance(v, type(DEFAULTS[k]))}
        snapshot = dict(settings.get("pack_undo") or {})  # Undo goes back to before the load
        for k in look:
            snapshot.setdefault(k, settings.get(k))
        settings.set("pack_undo", snapshot)
        for k, v in look.items():
            self.setSetting(k, v)
        self.settingsChanged.emit()
        self.toast.emit(_t("Look loaded"))
