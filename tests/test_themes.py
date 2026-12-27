"""What kind of game it is decides how its stage is dressed (themes.py)."""
import re
from pathlib import Path

import pytest

from cornerplay import themes


def _tags(*names):
    ids = {n: i for d in themes.TAGS.values() for i, (n, _w) in d.items()}
    return [[ids[n], 900 - 60 * k] for k, n in enumerate(names)]


@pytest.mark.parametrize("names, kind", [
    (("Zombies", "Survival Horror", "Horror", "Story Rich"), "dread"), (("Cyberpunk", "RPG", "Story Rich", "FPS", "Sci-fi", "Futuristic"), "glitch"),
    (("Souls-like", "Dark Fantasy", "RPG", "Fantasy"), "frame"), (("Racing", "Driving", "Sports"), "speed"), (("Western", "Shooter", "FPS"), "torn"),
    (("Grand Strategy", "Strategy", "Historical"), "map"), (("Space", "Sci-fi", "Spaceships"), "hud"), (("Detective", "Noir", "Mystery"), "noir")])
def test_the_tags_say_what_kind_of_game_it_is(names, kind):
    assert themes.of_tags(_tags(*names)) == kind


def test_a_game_that_is_nothing_in_particular_keeps_its_pictures_style():
    assert themes.of_tags([]) == "" and themes.of_tags([[21978, 500], [4182, 400]]) == ""
    assert themes.dress({"style": "slash", "cx": .4}, "") == {"style": "slash", "base": "slash", "sound": "evening", "cx": .4}
    assert themes.dress({"style": "slash"}, "map") == {"style": "map", "base": "poster", "sound": "heights"}


def test_without_tags_the_description_is_read():
    assert themes.of_words("A detective story of crime and investigation") == "noir"
    assert themes.of_words("Something else entirely") == ""


def test_every_kind_is_drawn():
    qml = Path(themes.__file__).parent / "qml"
    modes = dict(re.findall(r"^\s+(\w+): +\{ mode: (\d+)", (qml / "LiveArt.qml").read_text(), re.M))
    assert set(modes) == set(themes.STYLES) and len(set(modes.values())) == len(modes)
    shader = (qml / "shaders" / "stage.frag").read_text()
    for kind in {**themes.TAGS, **themes.WORLDS}:
        assert f"by({modes[kind]}.0)" in shader, kind      # the way it opens


def test_a_picture_that_is_open_stands_still():
    qml = Path(themes.__file__).parent / "qml"
    art, shader = (qml / "LiveArt.qml").read_text(), (qml / "shaders" / "stage.frag").read_text()
    assert "loops:" not in art and not re.search(r"\b(Frame|Timer)\w* \{[^}]*repeat: true", art)
    assert not re.search(r"\bfloat t;", shader), "the effect is given no time that runs on"
    assert "NumberAnimation on go { running: sp.alive && sp.mark !== \"\" && sp.near > 0" in (qml / "StagePlay.qml").read_text(), "nor does its button move"
    assert not any("lamp.move(" in f.read_text() or "lamp.over(" in f.read_text() for f in qml.glob("*.qml")), "and no light follows the pointer"


@pytest.mark.parametrize("title, text, where", [
    ("Frostpunk", "Survive the eternal cold in the last city on a frozen Earth.", "snow"),
    ("Beyond Blue", "Explore the ocean depths, an underwater world of coral and whales.", "sea"),
    ("Isonzo", "Fight on the battlefields of World War I, from the trenches to the mountains.", "war"),
    ("Machinarium", "A robot in a city of rusty machinery and steam-powered gears.", "steam"),
    ("Some Puzzle", "Match the colours.", "")])
def test_the_place_a_game_happens_in(title, text, where):
    assert themes.place([], title, text) == where


def test_the_place_comes_before_the_kind():
    shooter = [[1663, 900], [1774, 800]]   # FPS, Shooter
    assert themes.of_game(shooter, "Plain Shooter", [], "Shoot things.")[0] == "shards"
    assert themes.of_game([*shooter, [1647, 850]], "Plain Shooter", [], "Shoot things in the Wild West.")[0] == "torn"
    assert themes.of_game([], "The Long Dark", [], "A post-apocalyptic wasteland.")[0] == "snow", "known by its title"


def test_horror_is_a_mood_that_any_place_can_have():
    horror = [[1667, 900], [3978, 800]]
    assert themes.of_game(horror, "Night", [], "Something waits.")[:2] == ("dread", True)
    where, dark, blocky = themes.of_game([*horror, [9157, 850], [3964, 700]], "Deep", [], "Alone underwater in a sunken submarine.")
    assert (where, dark, blocky) == ("sea", True, True)
    facts = themes.dress({"style": "slash"}, where, dark, blocky)
    assert facts["style"] == "sea" and facts["grim"] and facts["blocky"] and facts["base"] == "hush"
    assert "blocky" not in themes.dress({"style": "slash"}, "map", False, True), "only a place has weather"


def test_nothing_in_the_shader_takes_a_root_of_less_than_nothing():
    """pow() of a negative number is black holes in the picture (the sea had them)."""
    shader = (Path(themes.__file__).parent / "qml" / "shaders" / "stage.frag").read_text()
    for m in re.finditer(r"pow\((?!max)([^;]*?noise\([^;]*?- *noise)", shader):
        raise AssertionError(m.group(0)[:80])


def test_every_sound_of_a_place_is_there():
    sounds = Path(themes.__file__).parent / "sounds"
    assert {*themes.WORLDS, *themes.TAGS} <= {*themes.SOUNDS, "cinema"}
    for name in {*themes.SOUNDS.values(), "evening"}:
        assert (sounds / f"{name}.ogg").stat().st_size < 400_000, name
    assert themes.dress({"style": "slash"}, "sea")["sound"] == "sea"
    assert themes.dress({"style": "slash"}, "")["sound"] == "evening", "no game is silent"
