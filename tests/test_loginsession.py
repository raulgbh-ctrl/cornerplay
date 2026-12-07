import os
import subprocess

from cornerplay import loginsession


def _run(tmp_path, codes):
    """Run the session script's inner loop with a fake Cornerplay that exits with these codes."""
    seq = tmp_path / "codes"
    seq.write_text("\n".join(map(str, codes)) + "\n")
    fake = tmp_path / "fake.sh"
    fake.write_text(f'#!/bin/sh\necho run >> {tmp_path}/runs\nc=$(head -1 {seq}); sed -i 1d {seq}; exit ${{c:-0}}\n')
    fake.chmod(0o755)
    script = tmp_path / "session"
    script.write_text(loginsession._script().replace(loginsession.launcher(), str(fake)).replace("sleep 1", "true"))
    script.chmod(0o755)
    r = subprocess.run([str(script), "--inside"], capture_output=True, text=True, timeout=20)
    runs = (tmp_path / "runs").read_text().count("run") if (tmp_path / "runs").exists() else 0
    return r.returncode, runs, r.stdout


def test_a_crash_starts_cornerplay_again(tmp_path):
    code, runs, out = _run(tmp_path, [139, 0])
    assert (code, runs) == (0, 2) and "exit 139" in out


def test_leaving_ends_the_session_and_repeated_crashes_give_up(tmp_path):
    assert _run(tmp_path, [0])[:2] == (0, 1)
    (tmp_path / "again").mkdir()
    assert _run(tmp_path / "again", [1, 1, 1, 1])[:2] == (1, 3)  # three tries, then the login screen


def test_outdated_and_restart_count(tmp_path, monkeypatch):
    script = tmp_path / "cornerplay-session"
    desk = tmp_path / "cornerplay.desktop"
    monkeypatch.setattr(loginsession, "SCRIPT", str(script))
    monkeypatch.setattr(loginsession, "DESKTOP", str(desk))
    desk.write_text("x")
    script.write_text("#!/bin/sh\nexec gamescope -- cornerplay --tv --session\n")
    assert loginsession.outdated()
    script.write_text(loginsession._script())
    assert not loginsession.outdated()
    monkeypatch.setenv("XDG_STATE_HOME", str(tmp_path))
    os.makedirs(tmp_path / "cornerplay")
    (tmp_path / "cornerplay" / "session.log").write_text(
        "--- a session starts\nx starting it again (1)\n--- b session starts\ny starting it again (1)\nz starting it again (2)\n")
    assert loginsession.restarted() == 2


def test_packaged_session_script_restarts_after_a_crash(tmp_path):
    import pathlib
    src = pathlib.Path(loginsession.__file__).parent / "session" / "cornerplay-session"
    seq = tmp_path / "codes"
    seq.write_text("139\n0\n")
    bin_ = tmp_path / "bin"
    bin_.mkdir()
    (bin_ / "cornerplay").write_text(f'#!/bin/sh\necho run >> {tmp_path}/runs\nc=$(head -1 {seq}); sed -i 1d {seq}; exit ${{c:-0}}\n')
    (bin_ / "cornerplay").chmod(0o755)
    script = tmp_path / "s"
    script.write_text(src.read_text().replace("sleep 1", "true"))
    script.chmod(0o755)
    env = dict(os.environ, PATH=f"{bin_}:/usr/bin:/bin")
    r = subprocess.run([str(script), "--inside"], capture_output=True, text=True, timeout=20, env=env)
    assert r.returncode == 0 and (tmp_path / "runs").read_text().count("run") == 2


def test_autologin_writes_its_own_file_and_refuses_unknown_login_screens(monkeypatch):
    calls = []
    monkeypatch.setattr(loginsession, "packaged", lambda: True)
    monkeypatch.setattr(loginsession.subprocess, "run",
                        lambda cmd, **k: calls.append(cmd) or subprocess.CompletedProcess(cmd, 0, "", ""))
    monkeypatch.setattr(loginsession, "display_manager", lambda: "gdm")
    assert "not supported" in loginsession.set_autologin(True) and not calls
    monkeypatch.setattr(loginsession, "display_manager", lambda: "sddm")
    assert loginsession.set_autologin(True) == ""
    assert "zz-cornerplay-autologin.conf" in calls[-1][-1] and "Session=cornerplay-tv.desktop" in calls[-1][-1]
    assert "Relogin=false" in calls[-1][-1]
    assert loginsession.set_autologin(False) == "" and calls[-1][-3:] == ["rm", "-f", loginsession.AUTOLOGIN["sddm"]]
    lightdm = loginsession._autologin_text("lightdm", "me", "cornerplay")
    assert "autologin-user=me" in lightdm and "autologin-session=cornerplay" in lightdm
