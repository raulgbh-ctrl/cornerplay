from cornerplay import steaminput, vdf

BASE = '"UserLocalConfigStore"\n{\n\t"apps"\n\t{\n\t\t"599140"\n\t\t{\n\t\t\t"UseSteamControllerConfig"\t\t"2"\n\t\t}\n\t}\n}\n'


def test_read_set_and_clear(tmp_path):
    p = tmp_path / "localconfig.vdf"
    p.write_text(BASE)
    assert steaminput.current(str(p), 599140) == "on"
    steaminput.set_mode(str(p), 599140, "off")
    assert vdf.load(p)["UserLocalConfigStore"]["apps"]["599140"]["UseSteamControllerConfig"] == "0"
    steaminput.set_mode(str(p), 42, "on")  # a game Steam has no entry for yet
    assert steaminput.current(str(p), 42) == "on"
    steaminput.set_mode(str(p), 42, "")
    assert "UseSteamControllerConfig" not in vdf.load(p)["UserLocalConfigStore"]["apps"]["42"]
    assert (tmp_path / "localconfig.vdf.cornerplay-backup").exists()


def test_default_on_missing_game(tmp_path):
    p = tmp_path / "localconfig.vdf"
    p.write_text(BASE)
    assert steaminput.current(str(p), 1) == ""
    steaminput.set_mode(str(p), 1, "")  # clearing a game with no entry writes nothing new
    assert "1" not in vdf.load(p)["UserLocalConfigStore"]["apps"]


def _usb(base, name, vendor, product, js=False):
    d = base / name
    d.mkdir()
    (d / "idVendor").write_text(vendor + "\n")
    (d / "product").write_text(product + "\n")
    if js:
        (d / f"{name}:1.0" / "input" / "input39" / "js0").mkdir(parents=True)


def test_sleeping_receivers(tmp_path):
    from cornerplay import health
    _usb(tmp_path, "6-6.3", "2dc8", "8BitDo IDLE")                          # 8BitDo dongle, pad asleep
    _usb(tmp_path, "6-6.4", "2dc8", "8BitDo Ultimate 2C Wireless", js=True)  # awake: has a joystick
    _usb(tmp_path, "6-6.5", "2dc8", "8BitDo Retro Keyboard Receiver")        # not a pad
    _usb(tmp_path, "6-6.6", "1d57", "2.4G Wireless Device")                  # not a pad maker
    assert health.sleeping_receivers(str(tmp_path)) == ["8BitDo IDLE"]


def test_styles_set_every_look_touch():
    from cornerplay import config, theme
    assert set(theme.STYLES) == {"Calm", "Rich", "Showcase"}
    for name, st in theme.STYLES.items():
        assert set(st) == set(theme.LOOK_KEYS), name  # all of them, so a style reads as picked only when they match
        assert all(k in config.DEFAULTS for k in st)
    on = {n: {k for k, v in st.items() if v} for n, st in theme.STYLES.items()}
    assert on["Calm"] < on["Rich"] < on["Showcase"]  # each one adds to the quieter one
