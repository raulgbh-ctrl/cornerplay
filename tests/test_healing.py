import types

from cornerplay import healing
from cornerplay.config import game_options

PROTONS = [{"value": "GE-Proton"}, {"value": ""}, {"value": "/s/Proton - Experimental"},
           {"value": "/s/compatibilitytools.d/proton-cachyos-11"}, {"value": "/s/Proton 8.0"}]
CRASH = {"cause": "The game crashed inside Proton", "fix": "proton"}


def test_ladder_for_a_crash():
    steps = healing.ladder(CRASH, {"proton": "GE-Proton"}, PROTONS, "epic")
    ids = [s["id"] for s in steps]
    assert ids[0] == "tweak:nosync"
    assert [s["value"] for s in steps if s["kind"] == "proton"] == [
        "/s/compatibilitytools.d/proton-cachyos-11", "/s/Proton - Experimental", "/s/Proton 8.0"]  # not the one it already uses
    # no Proton of its own: it runs Settings' one, so that one is not offered either
    steps = healing.ladder(CRASH, {}, PROTONS, "epic", default_proton="GE-Proton")
    assert "GE-Proton" not in [s["value"] for s in steps]
    assert ids[-1] == "repair"


def test_missing_library_is_installed_first_and_no_repair_off_store():
    steps = healing.ladder({"cause": "Missing Visual C++ runtime", "fix": "vcrun"}, {}, PROTONS, "custom")
    assert steps[0] == {"id": "winetricks:vcrun2022", "kind": "winetricks", "value": "vcrun2022", "label": "Install Visual C++"}
    assert "repair" not in [s["id"] for s in steps]


def test_nothing_to_try_for_problems_a_setting_cannot_fix():
    for fix in ("storage", "userns", "vulkan", "native", "steam"):
        assert healing.ladder({"cause": "x", "fix": fix}, {}, PROTONS, "epic") == []


def test_learned_fix_goes_first(tmp_path):
    p = tmp_path / "learned.json"
    healing.record(CRASH, "proton:Proton Experimental", True, p)
    healing.record(CRASH, "tweak:nosync", False, p)
    learned = healing.read_json(p, {})
    steps = healing.ladder(CRASH, {"proton": "GE-Proton"}, PROTONS, "epic", learned)
    assert steps[0]["id"] == "proton:Proton Experimental"
    assert steps[-1]["id"] == "tweak:nosync"  # tried and failed: last


def test_applied_tries_each_step_alone():
    orig = {"proton": "GE-Proton", "env": "DXVK_HUD=1"}
    assert healing.applied(orig, {"kind": "proton", "value": ""}) == {"proton": "", "env": "DXVK_HUD=1"}
    on = healing.applied(orig, {"kind": "tweak", "value": "nosync"})
    assert on["proton"] == "GE-Proton" and "PROTON_NO_FSYNC=1" in on["env"] and "DXVK_HUD=1" in on["env"]


def _stub(monkeypatch, tmp_path):
    """The HealMixin on a small stand-in for the app: starts are recorded, timers run at once."""
    from cornerplay.appparts import heal as H
    monkeypatch.setattr(healing, "LEARNED", tmp_path / "learned.json")
    monkeypatch.setattr(H.runner, "proton_versions", lambda: PROTONS)
    monkeypatch.setattr(H.QTimer, "singleShot", staticmethod(lambda ms, fn: None if ms >= healing.OK_AFTER_S * 1000 else fn()))
    g = types.SimpleNamespace(key="epic:x", title="X", store="epic", installed=True, extra={})

    class App(H.HealMixin):
        demo = False
        _heal, _found, _playing, procs, _queue = {}, {}, {}, {}, []
        model = types.SimpleNamespace(find=lambda k: g)
        healChanged = launchProblem = types.SimpleNamespace(emit=lambda *a: None)

        def __init__(self):
            self.toasts, self.plays, self.problems = [], [], []
            self.toast = types.SimpleNamespace(emit=self.toasts.append)
            self.launchProblem = types.SimpleNamespace(emit=lambda k, p: self.problems.append(p))

        def _touch(self, key): pass
        def _play(self, key, mode): self.plays.append(dict(game_options.get(key)))
        def verifyGame(self, key): self.procs[key] = True
    a = App()
    a._found[g.key] = CRASH
    return a, g


def test_flow_moves_on_then_keeps_what_worked(monkeypatch, tmp_path):
    a, g = _stub(monkeypatch, tmp_path)
    game_options.set(g.key, "proton", "GE-Proton")
    assert a.canHeal(g.key)
    a.healStart(g.key)
    assert "PROTON_NO_FSYNC=1" in a.plays[-1]["env"]           # step 1: the tweak
    assert a._heal_after(g.key, 3)                              # closed again at once
    assert a.plays[-1]["proton"].endswith("proton-cachyos-11") and "FSYNC" not in a.plays[-1].get("env", "")
    a._playing[g.key] = {}
    a._heal_check(g.key, a._heal[g.key]["started"])             # still running 40 s later: fixed
    assert g.key not in a._heal
    assert game_options.get(g.key)["proton"].endswith("proton-cachyos-11")  # kept
    assert healing.load_learned()[CRASH["cause"]] == {"tweak:nosync": {"ok": 0, "fail": 1},
                                                      "proton:Proton-CachyOS": {"ok": 1, "fail": 0}}


def test_flow_gives_up_and_puts_settings_back(monkeypatch, tmp_path):
    a, g = _stub(monkeypatch, tmp_path)
    game_options.set(g.key, "proton", "GE-Proton")
    game_options.set(g.key, "env", "")
    a.healStart(g.key)
    while g.key in a._heal:
        h = a._heal[g.key]
        if h["steps"][h["at"]]["kind"] == "repair":
            a._heal_job(g, "verify", 1)                         # the repair failed too
        else:
            a._heal_after(g.key, 2)
    assert game_options.get(g.key)["proton"] == "GE-Proton" and not game_options.get(g.key).get("env")
    assert a.problems and a.problems[-1]["gaveUp"] and "Tried:" in a.problems[-1]["detail"]


def test_stopping_puts_settings_back_and_tries_nothing_more(monkeypatch, tmp_path):
    a, g = _stub(monkeypatch, tmp_path)
    game_options.set(g.key, "proton", "GE-Proton")
    game_options.set(g.key, "env", "DXVK_HUD=1")
    a.healStart(g.key)
    started = a._heal[g.key]["started"]
    assert a.healState(g.key)["at"] == 1 and "PROTON_NO_FSYNC=1" in game_options.get(g.key)["env"]
    a.healStop(g.key)
    assert a.healState(g.key) == {}
    assert game_options.get(g.key)["proton"] == "GE-Proton" and game_options.get(g.key)["env"] == "DXVK_HUD=1"
    a._heal_check(g.key, started)                               # the timer of the step it was on
    assert not a._heal_after(g.key, 3) and len(a.plays) == 1    # the game closing starts nothing
