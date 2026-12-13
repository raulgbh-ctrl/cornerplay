"""Frame caps that suit the screen (framecaps.py), the EDID's refresh range (hypr.py), the coach
using them, and HDR while playing reaching the game through Proton (runner.hdr_env)."""
from cornerplay import coach, framecaps, hypr, runner


def _edid(low, high, flags=0):
    """A base EDID block whose second descriptor is Display Range Limits."""
    edid = bytearray(128)
    edid[0:8] = b"\x00\xff\xff\xff\xff\xff\xff\x00"
    edid[72:90] = bytes([0, 0, 0, 0xFD, flags, low, high, 30, 160, 148]) + b"\x01\n      "
    return bytes(edid)


def test_refresh_range_from_the_edid():
    assert hypr.parse_refresh_range(_edid(48, 144)) == (48, 144)
    # above 255 Hz the highest rate carries an offset of 255 (bit 1 of the flags byte)
    assert hypr.parse_refresh_range(_edid(48, 320 - 255, flags=0x0E)) == (48, 320)
    assert hypr.parse_refresh_range(bytes(128)) is None


def test_vrr_capable_reads_the_driver():
    assert hypr.vrr_capable({"hardwareDetails": {"vrrCapable": False}}) is False
    assert hypr.vrr_capable({"hardwareDetails": {"vrrCapable": True}}) is True
    assert hypr.vrr_capable({}) is None


def test_with_vrr_the_top_cap_sits_under_the_range():
    assert framecaps.caps_for(320, (48, 320))[-1] == 291
    assert framecaps.caps_for(144, (48, 144)) == [30, 40, 45, 60, 72, 90, 120, 138]
    # a narrow range has no frame doubling below it: nothing under its bottom
    assert framecaps.caps_for(144, (90, 144)) == [90, 120, 138]


def test_without_vrr_caps_divide_the_refresh_rate():
    assert framecaps.caps_for(320) == [40, 64, 80, 160, 320]
    assert framecaps.caps_for(60) == [30, 60]
    assert framecaps.caps_for(0) == framecaps.DEFAULT


def test_the_chosen_cap_stays_in_the_list(monkeypatch):
    monkeypatch.setattr(framecaps, "screen", lambda: {"refresh": 320.0, "vrr": None})
    assert framecaps.caps(75) == [40, 64, 75, 80, 160, 320]
    assert framecaps.caps("x") == [40, 64, 80, 160, 320]


def test_the_coach_picks_from_the_screens_caps():
    runs = [{"avgFps": 200, "low1": 60, "stutters": 0, "minutes": 10, "gpuTemp": 60, "cpuTemp": 60}] * 3
    tips = coach.advise(runs, {}, [], "", caps=[40, 64, 80, 160, 320])
    uneven = next(t for t in tips if t["id"] == "uneven")
    assert uneven["action"]["value"] == 80  # (200 + 60) / 2 = 130: the even cap under it


def test_hdr_reaches_the_game_only_when_asked(monkeypatch):
    monkeypatch.setattr(runner, "_hdr_screen", lambda: True)
    monkeypatch.setattr(runner, "WINDOWS", False)
    with runner.using({"hdr_desktop": True}):
        assert runner.hdr_env() == {"PROTON_ENABLE_WAYLAND": "1", "PROTON_ENABLE_HDR": "1", "DXVK_HDR": "1"}
    for opts in ({}, {"hdr_desktop": True, "gamescope": True}, {"hdr_desktop": True, "wayland": "off"}):
        with runner.using(opts):
            assert runner.hdr_env() == {}
    monkeypatch.setattr(runner, "_hdr_screen", lambda: False)
    with runner.using({"hdr_desktop": True}):
        assert runner.hdr_env() == {}


def test_switching_colour_mode_keeps_the_sdr_look(monkeypatch):
    sent = []
    monkeypatch.setattr(hypr, "lua", lambda: True)
    monkeypatch.setattr(hypr, "ctl", lambda *a, **k: sent.append(a) or "ok")
    m = {"name": "DP-3", "width": 2560, "height": 1440, "refreshRate": 320.0, "x": 0, "y": 0, "scale": 1,
         "sdrBrightness": 1, "sdrSaturation": 1.5, "sdrMinLuminance": 0, "sdrMaxLuminance": 300}
    assert hypr.set_color(m, "hdr", 10)
    rule = sent[-1][1]
    for part in ("sdrsaturation = 1.5", "sdr_max_luminance = 300", "sdr_min_luminance = 0", "sdrbrightness = 1"):
        assert part in rule, rule
