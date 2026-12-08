"""A stand-in controller, the way Steam Input keeps a virtual pad: while a game Cornerplay
started is running, a virtual Xbox 360 pad (Linux uinput) is plugged in for it from the start,
so a game sees a controller even when yours was asleep at Play. When your pad wakes, Cornerplay
takes it (padgrab.py) and passes its buttons and sticks on to the stand-in; the game's rumble
comes back the other way, to your pad.

Games are also told (SDL_GAMECONTROLLER_IGNORE_DEVICES) to look past the real pads Cornerplay
has seen before, so a game that notices your pad waking does not count it twice.

/dev/uinput must be writable, as for kbdmouse.py.
"""
try:
    import fcntl
except ImportError:  # Windows: no uinput there; the caller checks available()
    fcntl = None
import glob
import os
import struct
import time

EV_SYN, EV_KEY, EV_ABS, EV_FF, EV_UINPUT = 0x00, 0x01, 0x03, 0x15, 0x0101
UI_FF_UPLOAD, UI_FF_ERASE = 1, 2
FF_RUMBLE, FF_PERIODIC, FF_SQUARE, FF_TRIANGLE, FF_SINE, FF_GAIN = 0x50, 0x51, 0x58, 0x59, 0x5A, 0x60
ABS_X, ABS_Y, ABS_Z, ABS_RX, ABS_RY, ABS_RZ, ABS_HAT0X, ABS_HAT0Y = 0, 1, 2, 3, 4, 5, 0x10, 0x11

UI_SET_EVBIT, UI_SET_KEYBIT, UI_SET_ABSBIT, UI_SET_FFBIT = 0x40045564, 0x40045565, 0x40045567, 0x4004556B
UI_DEV_CREATE, UI_DEV_DESTROY = 0x5501, 0x5502
UI_GET_SYSNAME = 0x8040552C  # _IOC(_IOC_READ, 'U', 44, 64)
# struct uinput_ff_upload is 104 bytes on 64-bit Linux (two struct ff_effect of 48), erase 12.
UI_BEGIN_FF_UPLOAD, UI_END_FF_UPLOAD = 0xC06855C8, 0x406855C9
UI_BEGIN_FF_ERASE, UI_END_FF_ERASE = 0xC00C55CA, 0x400C55CB
UPLOAD_SIZE, ERASE_SIZE = 104, 12

# Xbox 360 pad, as the xpad driver presents one: what games know best.
NAME = "Microsoft X-Box 360 pad"
VENDOR, PRODUCT, VERSION = 0x045E, 0x028E, 0x0114
BTN_A, BTN_B, BTN_X, BTN_Y = 0x130, 0x131, 0x133, 0x134
BTN_TL, BTN_TR, BTN_SELECT, BTN_START, BTN_MODE, BTN_THUMBL, BTN_THUMBR = 0x136, 0x137, 0x13A, 0x13B, 0x13C, 0x13D, 0x13E
# SDL_GameControllerButton -> evdev key (the D-pad is the hat, below).
BUTTONS = {0: BTN_A, 1: BTN_B, 2: BTN_X, 3: BTN_Y, 4: BTN_SELECT, 5: BTN_MODE, 6: BTN_START,
           7: BTN_THUMBL, 8: BTN_THUMBR, 9: BTN_TL, 10: BTN_TR}
DPAD = {11: (ABS_HAT0Y, -1), 12: (ABS_HAT0Y, 1), 13: (ABS_HAT0X, -1), 14: (ABS_HAT0X, 1)}
# SDL_GameControllerAxis -> evdev axis; 4 and 5 are the triggers (0..255 on an Xbox 360 pad).
AXES = {0: ABS_X, 1: ABS_Y, 2: ABS_RX, 3: ABS_RY, 4: ABS_Z, 5: ABS_RZ}
_EVENT = struct.Struct("llHHi")
MAX_RUMBLE_MS = 0xFFFF

# The real pads seen before ("0x2dc8/0x310a"), set by gamepad.py while a stand-in is plugged
# in: games launched then are told to look past them (env()).
hidden = []


def available() -> bool:
    return fcntl is not None and os.access("/dev/uinput", os.R_OK | os.W_OK)


def env() -> dict:
    """For a game started while the stand-in is in: skip the real pads, use the stand-in."""
    ids = [i for i in hidden if i.lower() != f"0x{VENDOR:04x}/0x{PRODUCT:04x}"]
    return {"SDL_GAMECONTROLLER_IGNORE_DEVICES": ",".join(ids)} if ids else {}


class Pad:
    """One virtual Xbox 360 pad. Raises OSError when /dev/uinput cannot be used.
    button() / axis() take SDL's numbers; service() answers the game's rumble requests."""

    def __init__(self):
        if fcntl is None:
            raise OSError(0, "a stand-in controller needs Linux (/dev/uinput)")
        self.fd = os.open("/dev/uinput", os.O_RDWR | os.O_NONBLOCK)
        try:
            for ev in (EV_KEY, EV_ABS, EV_FF):
                fcntl.ioctl(self.fd, UI_SET_EVBIT, ev)
            for code in BUTTONS.values():
                fcntl.ioctl(self.fd, UI_SET_KEYBIT, code)
            absmax, absmin, absfuzz, absflat = [0] * 64, [0] * 64, [0] * 64, [0] * 64
            for code in (ABS_X, ABS_Y, ABS_RX, ABS_RY):
                absmin[code], absmax[code], absfuzz[code], absflat[code] = -32768, 32767, 16, 128
            for code in (ABS_Z, ABS_RZ):
                absmax[code] = 255
            for code in (ABS_HAT0X, ABS_HAT0Y):
                absmin[code], absmax[code] = -1, 1
            for code in (ABS_X, ABS_Y, ABS_Z, ABS_RX, ABS_RY, ABS_RZ, ABS_HAT0X, ABS_HAT0Y):
                fcntl.ioctl(self.fd, UI_SET_ABSBIT, code)
            for ff in (FF_RUMBLE, FF_PERIODIC, FF_SQUARE, FF_TRIANGLE, FF_SINE, FF_GAIN):
                fcntl.ioctl(self.fd, UI_SET_FFBIT, ff)
            # struct uinput_user_dev: name[80], input_id (bustype, vendor, product, version),
            # ff_effects_max, then absmax / absmin / absfuzz / absflat [64] each.
            dev = struct.pack("80sHHHHi", NAME.encode(), 0x03, VENDOR, PRODUCT, VERSION, 16)
            dev += struct.pack("64i", *absmax) + struct.pack("64i", *absmin)
            dev += struct.pack("64i", *absfuzz) + struct.pack("64i", *absflat)
            os.write(self.fd, dev)
            fcntl.ioctl(self.fd, UI_DEV_CREATE)
        except OSError:
            os.close(self.fd)
            raise
        self.node = self._node()
        # udev gives you the new node a moment later (tens of ms): the game must find it usable.
        t0 = time.monotonic()
        while self.node and not os.access(self.node, os.R_OK | os.W_OK) and time.monotonic() - t0 < 0.5:
            time.sleep(0.01)
        self.effects = {}   # effect id -> (strong, weak, length ms): what the game uploaded
        self.playing = {}   # effect id -> when it stops (monotonic; None: until told to stop)
        self.gain = 0xFFFF
        self.state = {}     # (type, code) -> value now, so nothing is sent twice

    def _node(self):
        """The /dev/input/event* the kernel made for this pad (so Cornerplay skips it)."""
        buf = bytearray(64)
        try:
            fcntl.ioctl(self.fd, UI_GET_SYSNAME, buf)
        except OSError:
            return ""
        sysname = bytes(buf).split(b"\0")[0].decode()
        for _ in range(20):  # sysfs has it at once; the event node a moment later at most
            nodes = glob.glob(f"/sys/devices/virtual/input/{sysname}/event*")
            if nodes:
                return "/dev/input/" + os.path.basename(nodes[0])
            time.sleep(0.01)
        return ""

    # --- input to the game -------------------------------------------------------------
    def _emit(self, kind, code, value):
        now = time.time()
        os.write(self.fd, _EVENT.pack(int(now), int((now % 1) * 1e6), kind, code, value))

    def _set(self, kind, code, value):
        if self.state.get((kind, code), 0) == value:
            return False
        self.state[(kind, code)] = value
        self._emit(kind, code, value)
        return True

    def _sync(self):
        self._emit(EV_SYN, 0, 0)

    def button(self, button, down):
        try:
            if button in BUTTONS:
                changed = self._set(EV_KEY, BUTTONS[button], 1 if down else 0)
            elif button in DPAD:
                code, way = DPAD[button]
                now = self.state.get((EV_ABS, code), 0)
                value = way if down else (0 if now == way else now)
                changed = self._set(EV_ABS, code, value)
            else:
                return
            if changed:
                self._sync()
        except OSError:
            pass

    def axis(self, axis, value):
        code = AXES.get(axis)
        if code is None:
            return
        if axis in (4, 5):  # SDL's triggers run 0..32767
            value = max(0, min(255, value * 255 // 32767))
        else:
            value = max(-32768, min(32767, value))
        try:
            if self._set(EV_ABS, code, value):
                self._sync()
        except OSError:
            pass

    def neutral(self):
        """Let go of everything (Cornerplay took the focus, or the pad went to sleep)."""
        try:
            changed = False
            for (kind, code), value in list(self.state.items()):
                if value:
                    self.state[(kind, code)] = 0
                    self._emit(kind, code, 0)
                    changed = True
            if changed:
                self._sync()
        except OSError:
            pass

    # --- rumble from the game ----------------------------------------------------------
    def service(self):
        """Answer what the game asked of the pad. Returns the rumble to put on the real pad
        now, (strong, weak, ms) with 0..0xFFFF strengths and ms 0 for "until stopped", or None
        when nothing changed."""
        changed = False
        while True:
            try:
                data = os.read(self.fd, _EVENT.size * 32)
            except (BlockingIOError, InterruptedError):
                break
            except OSError:
                break
            if not data:
                break
            for i in range(0, len(data) - _EVENT.size + 1, _EVENT.size):
                _s, _u, kind, code, value = _EVENT.unpack_from(data, i)
                if kind == EV_UINPUT and code == UI_FF_UPLOAD:
                    changed |= self._upload(value)
                elif kind == EV_UINPUT and code == UI_FF_ERASE:
                    changed |= self._erase(value)
                elif kind == EV_FF and code == FF_GAIN:
                    self.gain = max(0, min(0xFFFF, value))
                    changed = True
                elif kind == EV_FF:
                    changed |= self._play(code, value)
        return self.now() if changed else None

    def _upload(self, request):
        buf = bytearray(UPLOAD_SIZE)
        struct.pack_into("I", buf, 0, request)
        try:
            fcntl.ioctl(self.fd, UI_BEGIN_FF_UPLOAD, buf)
        except OSError:
            return False
        etype, eid = struct.unpack_from("Hh", buf, 8)
        length = struct.unpack_from("H", buf, 18)[0]
        if etype == FF_RUMBLE:
            strong, weak = struct.unpack_from("HH", buf, 24)
        elif etype == FF_PERIODIC:  # a wave: felt on both motors at its strength
            magnitude = abs(struct.unpack_from("h", buf, 28)[0]) * 2
            strong = weak = min(0xFFFF, magnitude)
        else:
            strong = weak = 0
        self.effects[eid] = (strong, weak, length)
        struct.pack_into("i", buf, 4, 0)  # retval: done
        try:
            fcntl.ioctl(self.fd, UI_END_FF_UPLOAD, buf)
        except OSError:
            pass
        return eid in self.playing  # a playing effect changed strength

    def _erase(self, request):
        buf = bytearray(ERASE_SIZE)
        struct.pack_into("I", buf, 0, request)
        try:
            fcntl.ioctl(self.fd, UI_BEGIN_FF_ERASE, buf)
        except OSError:
            return False
        eid = struct.unpack_from("I", buf, 8)[0]
        self.effects.pop(eid, None)
        was = self.playing.pop(eid, "") != ""
        struct.pack_into("i", buf, 4, 0)
        try:
            fcntl.ioctl(self.fd, UI_END_FF_ERASE, buf)
        except OSError:
            pass
        return was

    def _play(self, eid, count):
        if count <= 0:
            return self.playing.pop(eid, "") != ""
        length = self.effects.get(eid, (0, 0, 0))[2]
        self.playing[eid] = time.monotonic() + length * count / 1000 if length else None
        return True

    def expired(self):
        """A timed effect ran out (the strongest still playing may be weaker now)."""
        t = time.monotonic()
        return any(until is not None and until <= t for until in self.playing.values())

    def now(self):
        """Every playing effect together: the strongest of each motor, as long as the longest."""
        t = time.monotonic()
        for eid, until in list(self.playing.items()):
            if until is not None and until <= t:
                self.playing.pop(eid)
        strong = weak = 0
        left = 0
        forever = False
        for eid, until in self.playing.items():
            s, w, _length = self.effects.get(eid, (0, 0, 0))
            strong, weak = max(strong, s), max(weak, w)
            if until is None:
                forever = True
            else:
                left = max(left, int((until - t) * 1000))
        strong, weak = strong * self.gain // 0xFFFF, weak * self.gain // 0xFFFF
        if not strong and not weak:
            return (0, 0, 0)
        return (strong, weak, 0 if forever else max(1, min(MAX_RUMBLE_MS, left)))

    def close(self):
        try:
            self.neutral()
            fcntl.ioctl(self.fd, UI_DEV_DESTROY)
        except OSError:
            pass
        try:
            os.close(self.fd)
        except OSError:
            pass
