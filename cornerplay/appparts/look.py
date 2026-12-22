"""The look: Cornerplay's one dark room, and the accent in it (a colour, or the wallpaper's).

A part of app.AioLaunch (see appparts/__init__.py)."""
import os
import time

from PySide6.QtCore import (QUrl,
                            Property, Slot)



from .. import theme as themes
from ..config import read_json, settings
from ..appcore import (PALETTE)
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
        """The chosen palette, in Cornerplay's room, then the evening's warmth and accessibility."""
        new = themes.dark_room(themes.current())
        now = time.localtime()
        if settings.get("evening_warmth") is not False:
            new = themes.warmed(new, themes.evening_amount(now.tm_hour + now.tm_min / 60))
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
        self._arm_wall_poll()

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
    titleFamily = Property(str, lambda s: "Barlow Condensed", constant=True)
    accentChoices = Property("QVariantList", lambda s: themes.ACCENTS, constant=True)

    @Slot(str, str)
    def setCustomColor(self, which, colour):
        """An accent of your own."""
        colour = colour.strip().lower()
        if which != "theme_accent" or not themes.valid(colour):
            return
        settings.set("theme_bg", themes.ROOM["background"])
        settings.set("theme_accent", colour)
        settings.set("theme_mode", "custom")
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
