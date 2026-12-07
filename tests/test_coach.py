from cornerplay import coach

PROTONS = [{"value": "GE-Proton"}, {"value": ""}, {"value": "/s/compatibilitytools.d/proton-cachyos-11"}]


def run(fps, low, stutters=0, minutes=30, proton="GE-Proton", gpu=70, cpu=70, load=0):
    return {"avgFps": fps, "low1": low, "stutters": stutters, "minutes": minutes, "proton": proton,
            "gpuTemp": gpu, "cpuTemp": cpu, "load": load}


def ids(tips):
    return [t["id"] for t in tips]


def test_quiet_with_too_little_or_nothing_wrong():
    assert coach.advise([run(90, 70)]) == []
    assert coach.advise([run(90, 70), run(92, 72)], {}, PROTONS, "GE-Proton") == []


def test_hot_suggests_a_cap_below_the_average():
    tips = coach.advise([run(100, 80, gpu=88), run(100, 80, gpu=89)], {}, PROTONS, "GE-Proton")
    hot = tips[0]
    assert hot["id"] == "hot" and "GPU 89°C" in hot["title"]
    assert hot["action"] == {"kind": "option", "name": "fps_cap", "value": 90, "label": "Cap at 90 fps"}
    # already capped low enough: the tip stays, the button goes
    assert coach.advise([run(100, 80, gpu=88)] * 2, {"fps_cap": 60}, PROTONS, "GE-Proton")[0]["action"] is None


def test_uneven_frames_get_a_steady_cap_and_a_proton_test():
    tips = coach.advise([run(110, 40), run(100, 38)], {}, PROTONS, "GE-Proton")
    assert ids(tips) == ["uneven", "abtest"]
    assert tips[0]["action"]["value"] == 72       # between the low and the average
    assert tips[1]["action"] == {"kind": "abtest", "value": "/s/compatibilitytools.d/proton-cachyos-11",
                                 "label": "Test proton-cachyos-11"}


def test_a_clearly_faster_proton_comes_first():
    runs = [run(60, 50, proton="GE-Proton"), run(62, 50, proton="GE-Proton"),
            run(75, 60, proton="proton-cachyos-11"), run(77, 62, proton="proton-cachyos-11")]
    tips = coach.advise(runs, {"proton": "GE-Proton"}, PROTONS, "GE-Proton")
    assert tips[0]["id"] == "proton" and tips[0]["title"].startswith("25% faster")
    assert tips[0]["action"]["value"] == "/s/compatibilitytools.d/proton-cachyos-11"


def test_slow_loading_points_at_storage():
    tips = coach.advise([run(90, 70, load=80), run(90, 70, load=90)], {}, PROTONS, "GE-Proton")
    assert ids(tips) == ["load"] and tips[0]["action"]["kind"] == "storage"


def test_hot_and_uneven_offer_one_cap():
    tips = coach.advise([run(104, 41, stutters=120, minutes=40, gpu=87), run(98, 38, stutters=150, minutes=45, gpu=88)],
                        {}, PROTONS, "GE-Proton")
    caps = [t["action"]["value"] for t in tips if t["action"] and t["action"].get("name") == "fps_cap"]
    assert caps == [60]
