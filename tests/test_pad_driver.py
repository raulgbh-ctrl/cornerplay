"""A controller no driver took (health.py): after a kernel update without a restart, xpad cannot
load, and games outside Steam Input do not see the pad (an 8BitDo Ultimate 2C in Brotato)."""
from cornerplay import app as app_mod, health


def _iface(root, dev, iface, shape, product="8BitDo Ultimate 2C", driver=False):
    d = root / "devices" / dev
    (d / iface).mkdir(parents=True)
    (d / "product").write_text(product + "\n")
    for f, v in zip(("bInterfaceClass", "bInterfaceSubClass", "bInterfaceProtocol"), shape):
        (d / iface / f).write_text(v + "\n")
    if driver:
        (d / iface / "driver").mkdir()
    bus = root / "bus"
    bus.mkdir(exist_ok=True)
    (bus / iface).symlink_to(d / iface)  # /sys/bus/usb/devices holds links, like the real one
    return bus


def test_xinput_pad_without_driver_is_found(tmp_path):
    bus = _iface(tmp_path, "6-6.3", "6-6.3:1.0", ("ff", "5d", "01"))
    assert health.driverless_pads(str(bus)) == ["8BitDo Ultimate 2C"]


def test_pad_with_its_driver_and_other_devices_are_left_alone(tmp_path):
    bus = _iface(tmp_path, "1-1", "1-1:1.0", ("ff", "47", "d0"), driver=True)
    _iface(tmp_path, "2-1", "2-1:1.0", ("03", "01", "01"), product="Keyboard")  # HID: not a pad interface
    assert health.driverless_pads(str(bus)) == []
    assert health.driverless_pads(str(tmp_path / "missing")) == []


def test_running_kernel_modules_missing(tmp_path, monkeypatch):
    monkeypatch.setattr(health.sys, "platform", "linux")
    monkeypatch.setattr(health.host, "IN_FLATPAK", False)
    mods = tmp_path / "modules"
    (mods / "7.3.8-1-cachyos").mkdir(parents=True)
    assert health.running_kernel_modules_missing("7.3.7-2-cachyos", (str(mods),))
    assert not health.running_kernel_modules_missing("7.3.8-1-cachyos", (str(mods),))
    assert not health.running_kernel_modules_missing("7.3.7-2-cachyos", (str(tmp_path / "none"),))


def test_health_row_says_restart(monkeypatch):
    monkeypatch.setattr(health, "driverless_pads", lambda *a: ["8BitDo Ultimate 2C"])
    monkeypatch.setattr(health, "running_kernel_modules_missing", lambda *a: True)
    rows = [r for r in health.checks({}, True, []) if r["id"] == "paddriver"]
    assert rows and rows[0]["ok"] is False and "restart" in rows[0]["detail"]
    assert rows[0]["fix"]["command"] == "systemctl reboot"


def test_play_warns_once_a_run(monkeypatch):
    shown = []

    class Fake:
        demo = False
        toast = type("S", (), {"emit": staticmethod(shown.append)})()
    monkeypatch.setattr(health, "driverless_pads", lambda *a: ["8BitDo Ultimate 2C"])
    monkeypatch.setattr(health, "running_kernel_modules_missing", lambda *a: True)
    f = Fake()
    app_mod.AioLaunch._pad_driver_warning(f)
    app_mod.AioLaunch._pad_driver_warning(f)
    assert shown == ["8BitDo Ultimate 2C will not work in this game: Linux was updated, restart the PC to fix it"]
