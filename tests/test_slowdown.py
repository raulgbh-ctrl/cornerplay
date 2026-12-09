"""slowdown.py: a game that runs worse than it did, since when, and why."""
from cornerplay import slowdown

DAY = 86400


def run(day, fps, low=None, proton="GE-Proton-10", setup=None):
    r = {"t": 1_760_000_000 + day * DAY, "avgFps": fps, "low1": low if low is not None else fps * 0.7, "proton": proton}
    if setup is not None:
        r["setup"] = setup
    return r


def test_steady_is_quiet():
    assert slowdown.find([run(d, 60 + d % 3) for d in range(6)]) == {}


def test_too_few_sessions():
    assert slowdown.find([run(0, 90), run(1, 60)]) == {}
    assert slowdown.find([run(0, 90), run(1, 90), run(2, 60)]) == {}  # one slow evening is not enough


def test_slower_after_a_system_update():
    seen = []

    def between(t0, t1):
        seen.append((t0, t1))
        return [{"name": "mesa", "old": "25.2", "new": "25.3", "when": t0 + 1}]
    f = slowdown.find([run(0, 90), run(1, 92), run(2, 88), run(3, 70), run(4, 72)], between)
    assert f["cause"] == "system" and f["pct"] >= 15 and f["sessions"] == 2
    assert f["since"] == run(3, 0)["t"] and seen == [(run(2, 0)["t"], run(3, 0)["t"])]  # updates between the last good and first bad


def test_slower_on_another_proton():
    f = slowdown.find([run(0, 90), run(1, 90), run(2, 70, proton="proton-cachyos"), run(3, 68, proton="proton-cachyos")],
                      lambda a, b: [{"name": "mesa"}])
    assert f["cause"] == "proton" and f["fromProton"] == "GE-Proton-10" and f["toProton"] == "proton-cachyos"


def test_nothing_changed_means_the_game():
    f = slowdown.find([run(0, 90), run(1, 90), run(2, 70), run(3, 70)], lambda a, b: [])
    assert f["cause"] == ""


def test_choppier_counts_too():
    f = slowdown.find([run(0, 90, 70), run(1, 90, 70), run(2, 88, 40), run(3, 89, 42)])
    assert f and f["pct"] < 10 and f["lowPct"] >= 25


def test_a_lower_cap_is_not_a_slowdown():
    cap60, cap30 = "cap=60;perf=;scope=", "cap=30;perf=;scope="
    assert slowdown.find([run(0, 60, setup=cap60), run(1, 60, setup=cap60), run(2, 30, setup=cap30), run(3, 30, setup=cap30)]) == {}


def test_since_is_when_it_started():
    f = slowdown.find([run(0, 90), run(1, 90), run(2, 90), run(3, 70), run(4, 70), run(5, 71)])
    assert f["since"] == run(3, 0)["t"] and f["sessions"] == 3


def test_recovered_is_quiet():
    assert slowdown.find([run(0, 90), run(1, 90), run(2, 70), run(3, 70), run(4, 90)]) == {}


def test_setup_of():
    assert slowdown.setup_of({"fps_cap": 60, "perf": "balanced"}) == "cap=60;perf=balanced;scope="
    assert slowdown.setup_of(None) == "cap=0;perf=;scope="
