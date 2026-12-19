"""Controller input through SDL2, turned into key presses for the focused Cornerplay window.

Laid out like SteamOS Game Mode: D-pad / left stick = arrows, A = Return (select),
B = Escape (back), Start / Menu = F2 (the game's options), X = F2 as well, Y = F3 (installed
only), View / Select = F4 (search), LB / RB = PageUp / PageDown (previous / next store),
LT / RT = Shift+Left / Right (jump). Guide (the Xbox, PS or Home button) = F10 (the main
menu, opened when it is let go), Guide + A or Share = F9 (quick access, Steam's "..." menu).
Nothing is sent while Cornerplay is not the focused window, so the pad never steers the
library while a game is running. The one exception is Guide + Y: it opens the in-game panel
(the overlay signal) over whatever has the focus.
"""
import ctypes
import ctypes.util
import time

from PySide6.QtCore import QEvent, QObject, QSocketNotifier, Qt, QTimer, Property, Signal, Slot
from PySide6.QtGui import QGuiApplication, QKeyEvent
from pathlib import Path

INIT_GAMECONTROLLER = 0x00002000
DEVICE_ADDED, DEVICE_REMOVED = 0x653, 0x654
AXIS_MOTION, BUTTON_DOWN, BUTTON_UP = 0x650, 0x651, 0x652

BUTTONS = {
    0: Qt.Key_Return, 1: Qt.Key_Escape, 2: Qt.Key_F2, 3: Qt.Key_F3, 4: Qt.Key_F4,  # 4: View / Select: search
    6: Qt.Key_F2, 9: Qt.Key_PageUp, 10: Qt.Key_PageDown,                          # 6: Start / Menu: options
    11: Qt.Key_Up, 12: Qt.Key_Down, 13: Qt.Key_Left, 14: Qt.Key_Right,
    15: Qt.Key_F9,                                                                # 15: Share / Capture: quick access
}
GUIDE, BUTTON_A, BUTTON_X, BUTTON_Y, SHARE = 5, 0, 2, 3, 15
MAIN_MENU, QUICK_ACCESS = Qt.Key_F10, Qt.Key_F9
REPEATING = {Qt.Key_Up, Qt.Key_Down, Qt.Key_Left, Qt.Key_Right}
# SDL_GameControllerType -> which button prompts to show (qml/glyphs.js draws them).
STYLES = {1: "xbox360", 2: "xbox", 3: "ps3", 4: "ps4", 5: "switch", 7: "ps5", 8: "luna", 9: "stadia",
          10: "shield", 11: "switch", 12: "switch", 13: "switch"}
GLYPHS = {"xbox", "xbox360", "ps5", "ps4", "ps3", "switch", "deck", "steam", "stadia", "luna", "shield", "generic"}
OLD_GLYPHS = {"playstation": "ps5", "nintendo": "switch"}
VALVE = 0x28DE
STEAM_CONTROLLERS = {0x1102, 0x1142}   # wired and wireless
DECK_PRODUCT = 0x1205
STEAM_VIRTUAL = 0x11FF
# The drawings Test your controller has (qml/TvPadTest.qml layouts), for the pad_shape setting.
SHAPES = ("xbox", "ps", "sym", "switch", "joycons", "gamecube", "snes", "sn30", "arcade", "steam", "handheld", "deck")
EIGHTBITDO = 0x2DC8
# 8BitDo product ids -> drawing (the SN30 Pro / SF30 Pro, SN30 Pro+, Pro 2, Pro 3, Lite 2; Zero 2, SN30, M30; Ultimate).
EIGHTBITDO_SHAPES = {0x6000: "sn30", 0x6001: "sn30", 0x6002: "sn30", 0x6003: "sn30", 0x6006: "sn30", 0x6009: "sn30",
                     0x5112: "sn30", 0x9018: "snes", 0x9015: "snes", 0x2101: "snes", 0x5006: "snes", 0x0651: "snes",
                     0x3106: "xbox", 0x3109: "xbox", 0x3010: "xbox", 0x3011: "xbox", 0x3012: "xbox", 0x3013: "xbox"}
# Words in a handheld's DMI strings or its pad's name (lower case).
HANDHELD_WORDS = ("legion go", "rog ally", "claw", "ayaneo", "onexplayer", "gpd win", "zotac zone")                # Steam Input's virtual pad (Game Mode presents every pad this way)
# SDL_JoystickPowerLevel -> a battery percentage to show (wired and unknown: None).
POWER = {0: 5, 1: 20, 2: 60, 3: 100, 5: 100}
STICK_ON, STICK_OFF = 18000, 12000
ACTIVE_MS, IDLE_MS = 16, 1000  # 60 checks a second while in use, one a second otherwise
BACKGROUND_MS = 100           # a pad is plugged in but a game has the focus: Guide + Y stays quick
FIRST_REPEAT = 0.38
# Holding a direction speeds up: (held for at least, seconds between moves).
REPEAT_STEPS = ((0.0, 0.11), (1.0, 0.06), (2.0, 0.035))
# The triggers (axes 4 and 5: LT / RT, L2 / R2) page through a row: Shift+Left / Shift+Right.
TRIGGERS = {4: Qt.Key_Left, 5: Qt.Key_Right}
TRIGGER_ON, TRIGGER_OFF = 16000, 8000
PAGE = Qt.ShiftModifier


def _repeat_gap(held_for):
    gap = REPEAT_STEPS[0][1]
    for after, step in REPEAT_STEPS:
        if held_for >= after:
            gap = step
    return gap


GUIDE_LONG_S = 1.0  # Guide held this long is not a press: the pad is being switched off
DESKTOP_HOLD_CHECK_S = 2.0  # how often _desktop_hold looks for Steam and its games again
START_DELAY_MS = 300  # SDL_Init scans every input device (~150 ms); do it after the window is up


class Gamepad(QObject):
    connectedChanged = Signal()
    availableChanged = Signal()
    _sdlFetched = Signal()  # from the download thread; queued to the main thread
    styleChanged = Signal()
    overlay = Signal()   # Guide + Y: open or close the in-game panel
    quickAccess = Signal()  # Guide + A or Share while a game is in front: quick access over it
    screenshot = Signal()   # Guide + X: a screenshot of the game (app.takeScreenshot)
    activity = Signal()  # any button or stick, while Cornerplay has the focus
    # The controller tester (TV mode's Settings): every button and stick as it is, and while
    # capture is on, nothing is turned into keys (so B can be tested without leaving).
    rawButton = Signal(int, bool)
    rawAxis = Signal(int, int)
    captureChanged = Signal()

    def __init__(self, parent=None):
        super().__init__(parent)
        self._sdl = None
        self._pads = {}    # instance id -> controller handle
        self._held = {}    # Qt key -> time of next repeat
        self._stick = {}   # (pad, axis) -> key currently held by that stick axis
        self._guide = None  # None, "held" (Guide down) or "chord" (Guide + A used: no menu on release)
        self._guide_at = 0.0  # when Guide went down (a long hold switches the pad off: no menu)
        self._swallow = set()  # buttons whose release must not send anything (the A of Guide + A)
        self._event = ctypes.create_string_buffer(128)
        self._timer = None
        self._style = "xbox"
        self._pad_style = "xbox"  # what the controller is; _style may be the user's choice instead
        self._pad_shape = "xbox"  # how it looks (Test your controller draws it): see _shape_of
        self._info = {}            # instance id -> {"name", "style", "mapping"}
        self._capture = False
        self._target = None  # a window the pad steers even without the focus (quick access over a game)
        self._mapper = None  # padkeys.Mapper while a keyboard-only game with a layout is in front
        self._slots = []     # standin.Pad: the stand-in controllers while a game runs (standin.py)
        self._slot_of = {}   # real pad's instance id -> index in _slots
        self._notes = {}     # fd -> QSocketNotifier (grabbed pads, stand-ins): read at once
        self._grab_failed = set()
        self._from_steam = False  # the pads are held away from Steam on the desktop (_desktop_hold)
        self._from_steam_at = 0.0
        self._buttons = dict(BUTTONS)
        self._deck = self._is_deck()
        self._handheld = self._is_handheld()
        self.reload()
        from . import padlayout
        padlayout.current_mappings = lambda: [i["mapping"] for i in list(self._info.values())]
        self._sdlFetched.connect(self._start)
        QTimer.singleShot(START_DELAY_MS, self._start)

    def _start(self):
        try:
            self._load()
        except (OSError, AttributeError):
            self._sdl = None
            self._fetch_sdl()
            return
        self.availableChanged.emit()
        self._timer = QTimer(self)
        self._timer.timeout.connect(self._poll)
        self._timer.start(IDLE_MS)
        QGuiApplication.instance().focusWindowChanged.connect(self._focus_moved)
        self._poll()  # pick up controllers that were plugged in before we started

    def _focus_moved(self, window):
        self._pace()
        if window is not None:  # Cornerplay in front: the game's stand-ins let go of everything
            for pad in self._slots:
                pad.neutral()

    def _pace(self):
        """Fast polling only while a controller is plugged in and this app has focus."""
        interval = IDLE_MS if not self._pads else ACTIVE_MS if (QGuiApplication.focusWindow() is not None or self._mapper or self._slots) else BACKGROUND_MS
        if self._timer.interval() != interval:
            self._timer.setInterval(interval)

    _fetching = False

    def _fetch_sdl(self):
        """No SDL2 anywhere: get the private copy in the background (sdl.py), then start."""
        from . import sdl as sdl_lib
        if Gamepad._fetching or not sdl_lib.can_fetch() or sdl_lib.PRIVATE.is_file():
            return
        Gamepad._fetching = True
        import threading

        def work():
            try:
                sdl_lib.fetch()
            except Exception:
                return
            finally:
                Gamepad._fetching = False
            self._sdlFetched.emit()  # Qt queues it to the main thread, where _start runs
        threading.Thread(target=work, daemon=True, name="fetch-sdl").start()

    def _load(self):
        from . import sdl as sdl_lib
        sdl = None
        for path in sdl_lib.candidates():
            try:
                sdl = ctypes.CDLL(path)
                break
            except OSError:
                continue
        if sdl is None:
            raise OSError("SDL2 not found")
        sdl.SDL_SetHint.argtypes = [ctypes.c_char_p, ctypes.c_char_p]
        sdl.SDL_Init.argtypes = [ctypes.c_uint32]
        sdl.SDL_PollEvent.argtypes = [ctypes.c_void_p]
        sdl.SDL_GameControllerOpen.argtypes = [ctypes.c_int]
        sdl.SDL_GameControllerOpen.restype = ctypes.c_void_p
        sdl.SDL_GameControllerGetJoystick.argtypes = [ctypes.c_void_p]
        sdl.SDL_GameControllerGetJoystick.restype = ctypes.c_void_p
        sdl.SDL_JoystickInstanceID.argtypes = [ctypes.c_void_p]
        sdl.SDL_JoystickInstanceID.restype = ctypes.c_int32
        sdl.SDL_GameControllerClose.argtypes = [ctypes.c_void_p]
        for fn in ("SDL_GameControllerGetVendor", "SDL_GameControllerGetProduct"):  # SDL 2.0.6+
            try:
                getattr(sdl, fn).argtypes = [ctypes.c_void_p]
                getattr(sdl, fn).restype = ctypes.c_uint16
            except AttributeError:
                pass
        try:  # SDL 2.24+: the device file, for grabbing a pad away from the game (padgrab.py)
            sdl.SDL_GameControllerPath.argtypes = [ctypes.c_void_p]
            sdl.SDL_GameControllerPath.restype = ctypes.c_char_p
            self._path = sdl.SDL_GameControllerPath
        except AttributeError:
            self._path = None
        sdl.SDL_GameControllerName.argtypes = [ctypes.c_void_p]
        sdl.SDL_GameControllerName.restype = ctypes.c_char_p
        sdl.SDL_GameControllerMapping.argtypes = [ctypes.c_void_p]
        sdl.SDL_GameControllerMapping.restype = ctypes.c_void_p  # freed with SDL_free
        sdl.SDL_free.argtypes = [ctypes.c_void_p]
        sdl.SDL_JoystickCurrentPowerLevel.argtypes = [ctypes.c_void_p]
        sdl.SDL_JoystickCurrentPowerLevel.restype = ctypes.c_int
        try:  # SDL 2.0.12 and newer
            sdl.SDL_GameControllerGetType.argtypes = [ctypes.c_void_p]
            sdl.SDL_GameControllerGetType.restype = ctypes.c_int
            self._get_type = sdl.SDL_GameControllerGetType
        except AttributeError:
            self._get_type = None
        try:  # SDL 2.0.9 and newer
            sdl.SDL_GameControllerRumble.argtypes = [ctypes.c_void_p, ctypes.c_uint16, ctypes.c_uint16, ctypes.c_uint32]
            sdl.SDL_GameControllerRumble.restype = ctypes.c_int
            self._rumble = sdl.SDL_GameControllerRumble
        except AttributeError:
            self._rumble = None
        sdl.SDL_SetHint(b"SDL_NO_SIGNAL_HANDLERS", b"1")
        sdl.SDL_SetHint(b"SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS", b"1")
        if sdl.SDL_Init(INIT_GAMECONTROLLER) != 0:
            raise OSError("SDL_Init failed")
        self._sdl = sdl

    @staticmethod
    def _is_deck():
        """Steam Deck hardware. In Desktop Mode Steam turns its controller into a keyboard
        (A = Enter, B = Esc, Y = Space, D-pad = arrows), so SDL never sees a pad there."""
        try:
            vendor = Path("/sys/class/dmi/id/board_vendor").read_text().strip()
            product = Path("/sys/class/dmi/id/product_name").read_text().strip()
        except OSError:
            return False
        return vendor == "Valve" and product in ("Jupiter", "Galileo")

    @staticmethod
    def _is_handheld():
        """A gaming handheld with its controls built in (Legion Go, ROG Ally, MSI Claw...): its own
        pad, or Steam's virtual one in Game Mode, is drawn as the handheld."""
        try:
            text = " ".join(Path(f"/sys/class/dmi/id/{f}").read_text().strip()
                            for f in ("sys_vendor", "product_name", "product_version", "board_name"))
        except OSError:
            return False
        return any(k in text.lower() for k in HANDHELD_WORDS)

    def _shape_of(self, style, name, vendor=0, product=0):
        """Which drawing fits this pad: "xbox", "ps", "switch", "steam", "deck" or "handheld"."""
        low = (name or "").lower()
        if vendor == EIGHTBITDO and product in EIGHTBITDO_SHAPES:
            return EIGHTBITDO_SHAPES[product]  # SDL renames some (the SN30 Pro is "8Bitdo SN30 Controller")
        if vendor == EIGHTBITDO or "8bitdo" in low:
            if "ultimate" in low:
                return "xbox"
            if "arcade" in low:
                return "arcade"
            if any(k in low for k in ("pro 2", "pro 3", "sn30 pro", "sf30 pro", "lite 2", "lite se", "64")):
                return "sn30"
            if any(k in low for k in ("zero", "micro", "sn30", "sf30", "n30", "m30", "lite", "snes")):
                return "snes"
            return "sn30"
        if any(k in low for k in ("fight stick", "fightstick", "fighting stick", "arcade", "qanba", "victrix", "fighting commander")):
            return "arcade"
        if "gamecube" in low or "gc controller" in low:
            return "gamecube"
        if "joy-con" in low or "joycon" in low:
            return "joycons"
        if "snes" in low or "super famicom" in low or "retro-bit" in low:
            return "snes"
        if style == "deck":
            return "deck"
        if style == "steam":
            return "steam"
        if any(k in low for k in HANDHELD_WORDS + ("go s",)):
            return "handheld"
        if self._handheld and (vendor == VALVE or not low or "virtual" in low or "xbox 360" in low):
            return "handheld"  # the built-in controls, as the system or Steam present them
        if style in ("ps3", "ps4", "ps5"):
            return "ps"
        if style == "switch":
            return "switch"
        if style in ("stadia", "luna", "shield"):
            return "sym"
        return "xbox"

    available = Property(bool, lambda s: s._sdl is not None, notify=availableChanged)
    deck = Property(bool, lambda s: s._deck, constant=True)
    connected = Property(bool, lambda s: bool(s._pads), notify=connectedChanged)
    style = Property(str, lambda s: s._style, notify=styleChanged)  # a key of qml/glyphs.js
    # What the controller in your hands really is, whatever Button prompts says (the Test screen
    # draws that pad, not the prompts you picked).
    padStyle = Property(str, lambda s: getattr(s, "_own_style", None) or s._style, notify=styleChanged)
    padShape = Property(str, lambda s: getattr(s, "_own_shape", None) or "xbox", notify=styleChanged)

    @Slot()
    def reload(self):
        """Settings > Controllers changed: the button prompts and which button chooses."""
        from .config import settings
        glyphs = settings.get("pad_glyphs") or ""
        glyphs = OLD_GLYPHS.get(glyphs, glyphs)
        # No pad seen yet on a Steam Deck: its own controls (Steam turns them into keys on the desktop).
        own = self._pad_style if self._pads or not self._deck else "deck"
        shape = self._pad_shape if self._pads else "deck" if self._deck else "handheld" if self._handheld else "xbox"
        picked = settings.get("pad_shape") or ""
        if picked in SHAPES:  # Settings > Controllers > Drawing: when the pad says it is something else
            shape = picked
        style = glyphs if glyphs in GLYPHS else own
        if style != self._style or own != getattr(self, "_own_style", None) or shape != getattr(self, "_own_shape", None):
            self._style = style
            self._own_style = own
            self._own_shape = shape
            self.styleChanged.emit()
        self._buttons = dict(BUTTONS)
        if settings.get("pad_swap_confirm"):
            self._buttons[0], self._buttons[1] = Qt.Key_Escape, Qt.Key_Return

    def _pads_info(self):
        out = []
        for iid, handle in list(self._pads.items()):
            info = self._info.get(iid, {})
            level = -1
            try:
                level = self._sdl.SDL_JoystickCurrentPowerLevel(self._sdl.SDL_GameControllerGetJoystick(handle))
            except (OSError, AttributeError):
                pass
            out.append({"id": iid, "name": info.get("name") or "Controller", "style": info.get("style", "xbox"),
                        "battery": POWER.get(level, -1), "wired": level == 4})
        return out

    pads = Property("QVariantList", _pads_info, notify=connectedChanged)

    def _set_capture(self, on):
        if bool(on) != self._capture:
            self._capture = bool(on)
            self._held.clear()
            self.captureChanged.emit()

    capture = Property(bool, lambda s: s._capture, _set_capture, notify=captureChanged)

    def set_mapper(self, mapper):
        """Controller as keyboard and mouse (padkeys.py) for the game in front; None stops it."""
        old, self._mapper = self._mapper, mapper
        if old is not None and old is not mapper:
            old.close()
        if self._timer:
            self._pace()

    def _mapping(self):
        """Map only while the game has the focus: not over Cornerplay, quick access or the tester,
        and not while Guide is held (Guide + A / Y stay Cornerplay's)."""
        m = self._mapper
        if m is None:
            return None
        if QGuiApplication.focusWindow() is not None or self._target is not None or self._capture or self._guide:
            if m.dev.down:
                m.dev.release_all()
                m.held.clear()
            return None
        return m

    @Slot(QObject)
    def steer(self, window):
        """Send the pad's keys to this window even when the game has the focus; None stops it."""
        self._target = window
        self._held.clear()

    @Slot(int)
    def buzz(self, strength):
        """Settings > Controllers > Test rumble: a firm half-second buzz."""
        self.rumble(strength / 100, strength / 100, 500)

    def _used(self, iid):
        """A button on this pad: the prompts follow the controller in your hands, like Steam's."""
        info = self._info.get(iid)
        if info and (info["style"] != self._pad_style or info.get("shape", "xbox") != self._pad_shape):
            self._pad_style = info["style"]
            self._pad_shape = info.get("shape", "xbox")
            self.reload()

    def _style_of(self, handle, name):
        """Which prompts this controller has: Valve's own pads by their ids, the rest by SDL's type."""
        sdl = self._sdl
        try:
            vendor, product = sdl.SDL_GameControllerGetVendor(handle), sdl.SDL_GameControllerGetProduct(handle)
        except AttributeError:
            vendor = product = 0
        if vendor == VALVE:
            if product == DECK_PRODUCT or (product == STEAM_VIRTUAL and self._deck):
                return "deck"
            if product in STEAM_CONTROLLERS:
                return "steam"
        kind = self._get_type(handle) if self._get_type else 0
        if kind in STYLES:
            return STYLES[kind]
        low = name.lower()
        if "steam deck" in low:
            return "deck"
        if "8bitdo" in low or "xinput" in low or "x-box" in low or "xbox" in low:
            return "xbox"
        return "generic" if kind in (0, 6) and name else "xbox"

    def _is_standin(self, handle):
        if not self._slots or self._path is None:
            return False
        try:
            path = (self._path(handle) or b"").decode()
        except (OSError, UnicodeDecodeError):
            return False
        return any(path and path == pad.node for pad in self._slots)

    def _remember(self, iid, handle):
        sdl = self._sdl
        name = sdl.SDL_GameControllerName(handle) or b""
        ptr = sdl.SDL_GameControllerMapping(handle)
        mapping = ""
        if ptr:
            mapping = ctypes.string_at(ptr).decode("utf-8", "replace")
            sdl.SDL_free(ptr)
        text = name.decode("utf-8", "replace")
        style = self._style_of(handle, text)
        try:
            vendor, product = sdl.SDL_GameControllerGetVendor(handle), sdl.SDL_GameControllerGetProduct(handle)
        except AttributeError:
            vendor = product = 0
        self._saw(vendor, product)  # so games started with a stand-in look past it (standin.env)
        self._info[iid] = {"name": text, "style": style, "mapping": mapping,
                           "shape": self._shape_of(style, text, vendor, product)}

    # --- SDL events ------------------------------------------------------
    def _to_standin(self, which):
        """The stand-in this pad steers right now, or None: only while the game is in front,
        not over Cornerplay, quick access, the tester or a keyboard layout."""
        if not self._slots or which not in self._slot_of:
            return None
        if QGuiApplication.focusWindow() is not None or self._target is not None or self._capture or self._mapper is not None:
            return None
        return self._slots[self._slot_of[which]]

    def _on_button(self, which, button, down):
        if down:
            self._used(which)
        self.rawButton.emit(button, down)
        if self._capture:
            self.activity.emit()
            return
        pad = self._to_standin(which)
        # Guide and the buttons pressed with it (Guide + A / X / Y) stay Cornerplay's.
        if pad is not None and button != GUIDE and not (down and self._guide) and not (not down and button in self._swallow):
            pad.button(button, down)
        m = self._mapping()
        if m is not None and button != GUIDE:
            m.button(button, down)
        self._button(button, down)

    def _on_axis(self, which, axis, value):
        self.rawAxis.emit(axis, value)
        if self._capture:
            return
        pad = self._to_standin(which)
        if pad is not None:
            pad.axis(axis, value)
        if self._mapper is not None:
            self._mapper.axis(axis, value)  # kept current; tick() only acts while mapping
        if axis in (0, 1):
            self._axis(which, axis, value)
        elif axis in TRIGGERS:
            self._trigger(which, axis, value)

    _grabs = {}

    def _exclusive(self, on):
        """Keep the game away from the pads (quick access over it, a keyboard layout steering
        it): grab their evdev devices and read them here; let go after."""
        if on and self._pads and self._path:
            from . import padgrab
            for iid, handle in list(self._pads.items()):
                if iid in self._grabs or iid in self._grab_failed:
                    continue
                try:
                    path = (self._path(handle) or b"").decode()
                except (OSError, UnicodeDecodeError):
                    path = ""
                node, translate = padgrab.evdev_for(path)
                if not node:
                    self._grab_failed.add(iid)
                    continue
                try:
                    grab = padgrab.Grab(node, self._info.get(iid, {}).get("mapping", ""), translate)
                except OSError:
                    self._grab_failed.add(iid)
                    continue
                self._grabs = {**self._grabs, iid: grab}  # a new dict: _grabs starts as the class's
                self._notify(grab.fd, self._drain_grabs)
        elif not on and (self._grabs or self._grab_failed):
            for g in self._grabs.values():
                self._unnotify(g.fd)
                g.close()
            self._grabs = {}
            self._grab_failed = set()

    def _desktop_hold(self):
        """Settings > Controllers > "Keep Steam off the Guide button": while Steam runs on the
        desktop and no Steam game does, the pads are grabbed, so Steam never hears Guide (with a
        controller it manages, Steam opens Big Picture on it whatever its own settings say).
        Cornerplay still reads them. Let go as soon as a Steam game starts, so Steam Input and
        the game get the pad. Looked at every couple of seconds: it scans /proc."""
        now = time.monotonic()
        if now - self._from_steam_at < DESKTOP_HOLD_CHECK_S:
            return self._from_steam
        self._from_steam_at = now
        from .config import settings
        hold = False
        if self._pads and settings.get("pad_from_steam"):
            from . import steamrun
            from .steamshortcut import in_game_mode
            hold = not in_game_mode() and _steam_client_running() and not steamrun.running()
        self._from_steam = hold
        return hold

    def _notify(self, fd, slot):
        note = QSocketNotifier(fd, QSocketNotifier.Read, self)
        note.activated.connect(lambda *_a: slot())
        self._notes[fd] = note

    def _unnotify(self, fd):
        note = self._notes.pop(fd, None)
        if note is not None:
            note.setEnabled(False)
            note.deleteLater()

    def _drain_grabs(self):
        """Grabbed pads (padgrab.py): SDL no longer hears them, so their events come from here."""
        for iid, grab in list(self._grabs.items()):
            for what, n, value in grab.read():
                if what == "button":
                    self._on_button(iid, n, value)
                else:
                    self._on_axis(iid, n, value)

    # --- the stand-in controller (standin.py) ----------------------------------------------
    def standin_start(self):
        """Plug a stand-in controller in for the game about to start. False when it cannot be
        (no /dev/uinput access, an SDL too old to name its devices): Play then waits instead."""
        if self._slots:
            return True
        from . import standin
        if self._sdl is None or self._path is None or not standin.available():
            return False
        try:
            self._add_slot()
        except OSError:
            return False
        standin.hidden = self._seen_ids()
        self._assign()
        self._pace()
        return True

    def standin_stop(self):
        for pad in self._slots:
            self._unnotify(pad.fd)
            pad.close()
        self._slots, self._slot_of = [], {}
        for iid in list(self._grabs):
            self._rumble_pad(iid, 0, 0, 0)
        if self._timer:
            self._pace()

    standin_on = property(lambda s: bool(s._slots))

    def _add_slot(self):
        from . import standin
        pad = standin.Pad()
        self._slots.append(pad)
        index = len(self._slots) - 1
        self._notify(pad.fd, lambda i=index: self._service(i))
        return index

    def _assign(self):
        """Every real pad gets a stand-in of its own: the first one waits for the first pad to
        wake, more are plugged in when more pads join (a game that looks for them sees them)."""
        if not self._slots:
            return
        for iid in list(self._pads):
            if iid in self._slot_of:
                continue
            free = [i for i in range(len(self._slots)) if i not in self._slot_of.values()]
            try:
                index = free[0] if free else self._add_slot()
            except OSError:
                return
            self._slot_of[iid] = index

    def _service(self, index):
        """The game asked the stand-in for rumble: put it on the real pad behind it."""
        if index >= len(self._slots):
            return
        rumble = self._slots[index].service()
        if rumble is not None:
            self._send_rumble(index, rumble)

    def _send_rumble(self, index, rumble):
        for iid, i in list(self._slot_of.items()):
            if i == index:
                self._rumble_pad(iid, *rumble)

    SEEN_FILE = "pads_seen.json"

    def _seen_ids(self):
        """The real pads seen on this PC ("0x2dc8/0x310a"), this run's and earlier ones."""
        from .config import CONFIG_DIR, read_json
        seen = read_json(CONFIG_DIR / self.SEEN_FILE) or []
        return [s for s in seen if isinstance(s, str)]

    def _saw(self, vendor, product):
        if not vendor or not product:
            return
        from .config import CONFIG_DIR, write_json
        ident = f"0x{vendor:04x}/0x{product:04x}"
        seen = self._seen_ids()
        if ident not in seen:
            try:
                write_json(CONFIG_DIR / self.SEEN_FILE, seen + [ident])
            except OSError:
                pass

    def _poll(self):
        sdl, ev = self._sdl, self._event
        while sdl.SDL_PollEvent(ev):
            kind = ctypes.c_uint32.from_buffer(ev, 0).value
            which = ctypes.c_int32.from_buffer(ev, 8).value
            if kind == DEVICE_ADDED:
                handle = sdl.SDL_GameControllerOpen(which)
                if handle and self._is_standin(handle):  # our own stand-in: the game's, not ours
                    sdl.SDL_GameControllerClose(handle)
                    handle = None
                if handle:
                    iid = sdl.SDL_JoystickInstanceID(sdl.SDL_GameControllerGetJoystick(handle))
                    self._pads[iid] = handle
                    self._remember(iid, handle)
                    self._pad_style = self._info[iid]["style"]  # the pad plugged in last decides the glyphs
                    self._pad_shape = self._info[iid]["shape"]
                    self.reload()
                    self.connectedChanged.emit()
                    self._pace()
                    self._assign()
            elif kind == DEVICE_REMOVED:
                grab = self._grabs.pop(which, None) if self._grabs else None
                if grab:
                    self._unnotify(grab.fd)
                    grab.close()
                self._grab_failed.discard(which)
                slot = self._slot_of.pop(which, None)
                if slot is not None:  # the pad went to sleep: its stand-in waits for it, let go
                    self._slots[slot].neutral()
                handle = self._pads.pop(which, None)
                self._info.pop(which, None)
                if self._info:  # the prompts follow the pad that is still there
                    self._pad_style = list(self._info.values())[-1]["style"]
                    self._pad_shape = list(self._info.values())[-1].get("shape", "xbox")
                self.reload()
                if handle:
                    sdl.SDL_GameControllerClose(handle)
                    self.connectedChanged.emit()
                    self._pace()
                self._held.clear()
                self._stick.clear()
                self._guide = None
                self._swallow.clear()
            elif kind in (BUTTON_DOWN, BUTTON_UP):
                self._on_button(which, ev.raw[12], kind == BUTTON_DOWN)
            elif kind == AXIS_MOTION:
                self._on_axis(which, ev.raw[12], ctypes.c_int16.from_buffer(ev, 16).value)
        # Grabbed pads (padgrab.py): SDL no longer hears them, so their events come from here.
        # While stand-ins are in, every pad is held: the game hears it through its stand-in.
        self._exclusive(bool(self._slots) or self._target is not None or self._desktop_hold()
                        or (self._mapper is not None and not self._capture and QGuiApplication.focusWindow() is None))
        self._drain_grabs()
        for i, pad in enumerate(self._slots):  # timed rumble that ran out
            if pad.playing and pad.expired():
                self._send_rumble(i, pad.now())
        m = self._mapping()
        if m is not None:
            m.tick()
        now = time.monotonic()
        for held, (due, since) in list(self._held.items()):
            if now >= due:
                self._held[held] = (now + _repeat_gap(now - since), since)
                self._send(*held, repeat=True)

    _rumble = None
    _path = None

    def rumble(self, low: float, high: float, ms: int):
        """A short buzz on every connected pad (strengths 0..1). Pads without motors ignore it."""
        if not self._rumble or not getattr(self, "_pads", None):
            return
        lo, hi = int(max(0.0, min(1.0, low)) * 0xFFFF), int(max(0.0, min(1.0, high)) * 0xFFFF)
        for iid in list(self._pads):
            self._rumble_pad(iid, lo, hi, int(ms))

    def _rumble_pad(self, iid, strong, weak, ms):
        """One real pad (0..0xFFFF, ms 0: until stopped). A grabbed pad rumbles through the
        grab: the kernel drops force feedback from any other handle while it is held."""
        grab = self._grabs.get(iid)
        if grab is not None and grab.rumble(strong, weak, ms):
            return
        handle = self._pads.get(iid)
        if handle is None or not self._rumble:
            return
        try:
            self._rumble(handle, strong, weak, ms if ms else 0xFFFF)
        except (OSError, ctypes.ArgumentError):
            pass

    def _button(self, button, down):
        # Guide opens the main menu when let go, unless it was held for Guide + A (quick access),
        # the way Steam treats its own button.
        # A long hold is the controller switching off (most pads: hold the button a few seconds):
        # nothing opens on its release.
        if button == GUIDE:
            if down:
                self._guide = "held"
                self._guide_at = time.monotonic()
            else:
                if self._guide == "held" and time.monotonic() - self._guide_at < GUIDE_LONG_S:
                    self._send(MAIN_MENU)
                self._guide = None
            return
        if button == BUTTON_Y and down and self._guide:  # the in-game panel, even while a game has the focus
            self._guide = "chord"
            self._swallow.add(button)
            self.overlay.emit()
            return
        if button == BUTTON_X and down and self._guide:
            self._guide = "chord"
            self._swallow.add(button)
            self.screenshot.emit()
            return
        if button == BUTTON_A and down and self._guide:
            self._guide = "chord"
            self._swallow.add(button)
            self._quick()
            return
        if button == SHARE:
            if down:
                self._quick()
            return
        if not down and button in self._swallow:
            self._swallow.discard(button)
            return
        key = self._buttons.get(button)
        if key is not None:
            self._set(key, down)

    def _quick(self):
        """Quick access: TV mode's own menu when Cornerplay is in front, else over the game."""
        if QGuiApplication.focusWindow() is not None and self._target is None:
            self._send(QUICK_ACCESS)
        else:
            self.quickAccess.emit()

    def _axis(self, pad, axis, value):
        low, high = (Qt.Key_Left, Qt.Key_Right) if axis == 0 else (Qt.Key_Up, Qt.Key_Down)
        current = self._stick.get((pad, axis))
        wanted = current
        if abs(value) < STICK_OFF:
            wanted = None
        elif value <= -STICK_ON:
            wanted = low
        elif value >= STICK_ON:
            wanted = high
        if wanted != current:
            if current is not None:
                self._set(current, False)
            if wanted is not None:
                self._set(wanted, True)
            self._stick[(pad, axis)] = wanted

    def _trigger(self, pad, axis, value):
        on = self._stick.get((pad, axis))
        if not on and value >= TRIGGER_ON:
            self._stick[(pad, axis)] = True
            self._set(TRIGGERS[axis], True, PAGE)
        elif on and value <= TRIGGER_OFF:
            self._stick[(pad, axis)] = False
            self._set(TRIGGERS[axis], False, PAGE)

    def _set(self, key, down, mods=Qt.NoModifier):
        held = (key, mods)
        if not down:
            self._held.pop(held, None)
            return
        if key in REPEATING:
            now = time.monotonic()
            self._held[held] = (now + FIRST_REPEAT, now)
        self._send(key, mods)

    def _send(self, key, mods=Qt.NoModifier, repeat=False):
        target = self._target
        window = target if target is not None and target.isVisible() else QGuiApplication.focusWindow()
        if window is None:  # a game (or anything else) has focus: stay out of the way
            self._held.clear()
            return
        self.activity.emit()  # TV mode's screensaver waits for a quiet controller
        for kind in (QEvent.KeyPress, QEvent.KeyRelease):
            QGuiApplication.postEvent(window, QKeyEvent(kind, key, mods, "", repeat))


def _steam_client_running():
    """Steam's client runs (a process named steam), found in /proc without starting pgrep."""
    import os
    try:
        pids = [p for p in os.listdir("/proc") if p.isdigit()]
    except OSError:
        return False
    for pid in pids:
        try:
            with open(f"/proc/{pid}/comm", "rb") as f:
                if f.read().strip() == b"steam":
                    return True
        except OSError:
            continue
    return False
