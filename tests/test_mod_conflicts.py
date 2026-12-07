from cornerplay import mods


def _mod(gid, mid, files):
    d = mods._staging(gid, mid)
    for f in files:
        (d / f).parent.mkdir(parents=True, exist_ok=True)
        (d / f).write_text(mid)


def test_conflicts_follow_the_load_order_and_moving_swaps_the_winner():
    gid = "valheim"
    _mod(gid, "a", ["BepInEx/plugins/x.dll", "BepInEx/config/c.cfg"])
    _mod(gid, "b", ["BepInEx/plugins/X.dll", "BepInEx/plugins/y.dll"])  # x.dll under another case
    _mod(gid, "c", ["BepInEx/plugins/z.dll"])
    s = mods.load(gid)
    s["mods"] = {m: {"name": m.upper()} for m in "abc"}
    s["profiles"][s["profile"]] = ["a", "b", "c"]
    mods.save(gid, s)
    c = mods.conflicts(gid)
    assert c["b"]["wins"] == {"a": 1} and c["a"]["loses"] == {"b": 1} and c["c"] == {"wins": {}, "loses": {}, "files": 1}
    assert mods.move(gid, "b", -1) and mods.enabled(mods.load(gid)) == ["b", "a", "c"]
    assert mods.conflicts(gid)["a"]["wins"] == {"b": 1}
    assert not mods.move(gid, "b", -1)  # already first
