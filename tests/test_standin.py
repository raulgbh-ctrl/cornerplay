import time

from cornerplay import standin


def _pad():
    pad = standin.Pad.__new__(standin.Pad)  # no /dev/uinput: only the bookkeeping
    pad.effects, pad.playing, pad.gain, pad.state = {}, {}, 0xFFFF, {}
    return pad


def test_strongest_motor_of_each_and_longest_time():
    pad = _pad()
    pad.effects = {0: (40000, 1000, 200), 1: (10000, 30000, 1000)}
    pad._play(0, 1)
    pad._play(1, 1)
    strong, weak, ms = pad.now()
    assert (strong, weak) == (40000, 30000)
    assert 900 < ms <= 1000


def test_stopped_and_untimed_effects():
    pad = _pad()
    pad.effects = {0: (20000, 20000, 0)}
    assert pad._play(0, 1)
    assert pad.now() == (20000, 20000, 0)  # 0: until the game stops it
    assert pad._play(0, 0)
    assert pad.now() == (0, 0, 0)


def test_gain_scales_and_expiry_is_seen():
    pad = _pad()
    pad.effects = {0: (0xFFFF, 0, 10)}
    pad.gain = 0x7FFF
    pad._play(0, 1)
    assert abs(pad.now()[0] - 0x7FFF) <= 1
    time.sleep(0.02)
    assert pad.expired()
    assert pad.now() == (0, 0, 0)


def test_env_hides_real_pads_but_never_the_stand_in(monkeypatch):
    monkeypatch.setattr(standin, "hidden", ["0x2dc8/0x310a", "0x045e/0x028e"])
    assert standin.env() == {"SDL_GAMECONTROLLER_IGNORE_DEVICES": "0x2dc8/0x310a"}
    monkeypatch.setattr(standin, "hidden", [])
    assert standin.env() == {}
