"""One small effect for each world, made from stage.frag (tools/stage_worlds.py)."""
import re
import sys
from pathlib import Path

from cornerplay import identity, themes

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import stage_worlds  # noqa: E402

QML = Path(themes.__file__).parent / "qml"
STAGE = QML / "shaders" / "stage"
SOURCE = (QML / "shaders" / "stage.frag").read_text(encoding="utf-8")


def test_every_world_has_its_effect():
    modes = {int(n) for n in re.findall(r"\bmode: (\d+)", (QML / "LiveArt.qml").read_text(encoding="utf-8"))}
    assert len(modes) > 60 and {int(f.stem) for f in STAGE.glob("*.qsb")} == modes


def test_the_effects_are_made_from_the_source_as_it_is():
    now = stage_worlds.stamp()
    assert (STAGE / "made-from").read_text().strip() == now, "run tools/shaders.sh"


def test_every_uniform_of_the_effect_is_given():
    fx = (QML / "LiveArt.qml").read_text(encoding="utf-8")
    block = re.search(r"uniform buf \{(.*?)\}", SOURCE, re.S)[1]
    names = [n.strip() for line in re.findall(r"(?:float|vec2|vec4|mat4) ([^;]+);", block) for n in line.split(",")]
    assert len(names) > 15
    for n in [*names, *re.findall(r"uniform sampler2D (\w+);", SOURCE)]:
        assert n in ("qt_Matrix", "qt_Opacity") or re.search(rf"property \w+ {n}\b", fx), n


def test_games_of_one_world_do_not_open_alike():
    numbers = {int(n) for n in re.findall(r"\bown\((\d+)\.0\)", SOURCE)}
    assert {1, 15} <= numbers, "side, where the light comes from"
    assert len({identity.make(t, "siege")["seed"] for t, v in identity._table().items() if v[0] == "siege"}) > 25


def test_the_worlds_with_many_games_have_more_than_one_way_in():
    ways = stage_worlds.doors()
    qml = (QML / "LiveArt.qml").read_text(encoding="utf-8")
    number = {name: int(n) for name, n in re.findall(r"\b(\w+):\s+\{ mode: (\d+)", qml)}
    many = {}
    for world, _e, _m in identity._table().values():
        many[world] = many.get(world, 0) + 1
    for world, games in many.items():
        if games > 3:
            assert len(ways[number[world]]) > 1, world
    assert set(ways) >= {number[w] for w in identity._spare()} - {number["pals"], number["slats"]} and all(w[0] == n and len(set(w)) == len(w) for n, w in ways.items()), "its own comes first"
    for n, w in ways.items():
        made = stage_worlds.world(SOURCE, n, w)
        assert len(w) == 1 or all(f"by({k}.0)" in made for k in w), n


def test_every_opening_starts_from_the_picture():
    main = SOURCE[SOURCE.index("void main"):]
    assert "c = mix(unlit, c, a)" in main, "the picture waits where a piece has not come yet"
    burst = re.search(r"if \(reveal > 0\.18 && reveal < 1\.0 && \((.*?)\)\) \{", main)[1]
    assert {int(n) for n in re.findall(r"is\((\d+)\.0\)", burst)} == {19, 20, 22, 27, 28, 35}, "only these worlds are full of something that flies"


def test_the_name_comes_before_play():
    words = (QML / "StageWords.qml").read_text(encoding="utf-8")
    assert "after: Math.max(0, Math.min(1, (sw.came - .6) / .4))" in words and "opacity: after" in words


def test_iconic_games_open_the_way_their_world_does():
    assert identity.make("Minecraft", "blocks")["way"] == 0 and identity.make("Castle Crashers", "siege")["way"] > 0
    assert identity._iconic() <= set(identity._table())
