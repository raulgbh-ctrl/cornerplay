"""The problem report (report.py): what goes in, and what must never."""
from cornerplay import logreader, report

GAME = {"title": "Hades", "key": "epic:abc", "store": "epic"}
SYSTEM = {"os": "CachyOS", "kernel": "7.3.7-2-cachyos", "session": "Hyprland / wayland", "gpu": "AMD Radeon RX 7800 XT",
          "vram": 16.0, "drivers": ["amdgpu"], "cpu": "AMD Ryzen 7 7800X3D", "ram": 31.2}
LOG = """\
0024:err:module:import_dll Library d3dx9_43.dll (which is needed by L"C:\\\\Games\\\\Hades\\\\Hades.exe") not found
wine: Unhandled page fault on read access to 0000000000000010 at address 000000014012ABCD
=> 0 0x000000014012abcd in hades (+0x12abcd) (0x000000000032f000)
"""


def test_report_has_the_pc_the_verdict_and_the_log_facts():
    text = report.build(GAME, logreader.read(LOG), {"proton": "GE-Proton9-20", "gamescope": "fsr"}, SYSTEM, "0.28.0")
    for want in ("Hades", "epic:abc", "0.28.0", "CachyOS", "7.3.7-2-cachyos", "AMD Radeon RX 7800 XT, 16.0 GB",
                 "amdgpu", "proton: GE-Proton9-20", "gamescope: fsr", "d3dx9_43.dll", "Crashed: page fault"):
        assert want in text, want


def test_environment_values_never_leave_only_their_names():
    text = report.build(GAME, {}, {"env": "DXVK_HUD=fps MY_TOKEN=s3cr3t-value"}, SYSTEM)
    assert "s3cr3t-value" not in text and "fps" not in text.split("Environment")[1]
    assert "DXVK_HUD" in text and "MY_TOKEN" in text


def test_home_folder_user_name_and_url_secrets_are_shortened():
    raw = ("/home/ana/.local/share/Steam/steamapps/common/Hades loaded; /run/media/ana/Games/x; "
           "https://example.com/api?api_key=SECRET123&x=1")
    out = report.redact(raw, home="/home/ana", user="ana")
    assert "/home/ana" not in out and "~/.local/share/Steam" in out
    assert "/run/media/<user>/Games" in out
    assert "SECRET123" not in out


def test_short_user_names_are_not_replaced_everywhere():
    assert report.redact("a path /usr/bin/ab", home="/home/ab", user="ab") == "a path /usr/bin/ab"


def test_no_log_says_so_and_still_has_the_pc():
    text = report.build(GAME, {}, {}, SYSTEM)
    assert "no Proton log" in text and "CachyOS" in text


def test_a_log_with_nothing_wrong_says_so():
    text = report.build(GAME, logreader.read("all quiet\n"), {}, SYSTEM)
    assert "Nothing recognisable" in text


def test_system_info_takes_what_it_is_given():
    info = report.system_info(cards=[{"driver": "nvidia"}, {"driver": "nvidia"}, {"driver": ""}],
                              hw={"gpu": "RTX 4070", "vram": 12, "cpu": "i7", "ram": 32})
    assert info["drivers"] == ["nvidia"] and info["gpu"] == "RTX 4070" and info["ram"] == 32
