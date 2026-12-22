"""Every kind of game has a world of its own: its scene, its way in, its name's way in and its button."""
import re
from pathlib import Path

import pytest

from cornerplay import lettering, themes

QML = Path(themes.__file__).parent / "qml"
NEW = ("nuclear fiesta pirate north hell jungle clues cards farm kitchen toys school music abyss "
       "magic siege fallen lantern stars planet saber airlock heist hero blueprint horde mech arena tape ink loot storm blocks garden tomb dream vampire skies pals").split()


@pytest.mark.parametrize("title, text, kind", [
    ("Fallout 4", "", "nuclear"), ("Guacamelee! 2", "", "fiesta"), ("DOOM Eternal", "", "hell"), ("Valheim", "", "north"),
    ("LEGO City", "", "toys"), ("Overcooked! 3", "", "kitchen"), ("Bully", "", "school"), ("Sea of Thieves", "", "pirate"),
    ("Someone", "Survive the radiation after a nuclear war in your bunker.", "nuclear"),
    ("Someone", "A luchador fights through Mexico on the Day of the Dead.", "fiesta"),
    ("Someone", "Viking warriors on their way to Valhalla after Ragnarok.", "north"),
    ("Someone", "Build your farm, harvest crops and raise livestock.", "farm"),
    ("Someone", "Run a restaurant, cook with your chefs in a busy kitchen.", "kitchen"),
    ("Someone", "Cthulhu wakes: a tale of eldritch, cosmic horror.", "abyss"),
    ("Palworld", "", "pals"), ("Someone", "Explore the wilds, catch wild creatures and battle.", "pals"),
    ("Minecraft", "", "blocks"), ("Hogwarts Legacy", "", "magic"), ("Borderlands 3", "", "loot"), ("Grand Theft Auto V", "", "heist"),
    ("Someone", "Fly your starship between galaxies and command fleets in deep space.", "stars"),
    ("Someone", "Zombies everywhere: survive the hordes of the infected.", "horde"),
    ("Someone", "A battle royale: be the last one standing after the parachute drop.", "storm"),
    ("Someone", "A superhero fights supervillains.", "hero"),
    ("Someone", "Pirates of the Caribbean seas, set sail with your galleon.", "pirate"),
])
def test_the_world_comes_from_the_title_or_the_description(title, text, kind):
    assert themes.of_game([], title, [], text)[0] == kind


def test_one_faint_word_is_better_than_a_general_look():
    assert themes.of_game([], "Someone", [], "") [0] == ""
    assert themes.of_game([], "Someone", [], "A short tale set on an island.")[0] == "jungle"


def test_each_new_world_has_all_of_its_parts():
    art, play, words = ((QML / f).read_text() for f in ("LiveArt.qml", "StagePlay.qml", "StageWords.qml"))
    shader = (QML / "shaders/stage.frag").read_text()
    for kind in NEW:
        mode = re.search(rf"\b{kind}:\s*\{{ mode: (\d+)", art).group(1)
        assert f"by({mode}.0)" in shader, kind      # its way in
        assert re.search(rf"\b{kind}: \"\w+\"", play), kind
        assert re.search(rf"\b{kind}: \d+", words), kind
        assert kind in lettering.KINDS and kind in themes.SOUNDS


def test_every_button_shape_is_drawn():
    play = (QML / "StagePlay.qml").read_text()
    shapes = set(re.findall(r'\w+: "(\w+)"', play[play.index("shapes: ({"):play.index("// what it is made of")]))
    plain = {"block", "neon", "film", "plate", "card", "crate", "bars", "sight", "bill", "plan", "score", "tape", "ring"}      # a rounded or a square block, with marks
    for s in shapes - plain:
        assert f'if (shape === "{s}")' in play, s


def test_every_way_the_name_comes_in_is_drawn():
    words, shader = (QML / "StageWords.qml").read_text(), (QML / "shaders/logoin.frag").read_text()
    ways = words[words.index("ways: ({"):words.index("readonly property bool acts")]
    used = set(map(int, re.findall(r": (\d+)", ways)))
    assert all(f"is({n}.0)" in shader for n in used - {16})   # 16 is the last else
    assert not themes.STYLES.keys() - set(re.findall(r"(\w+): \d+", ways)) if isinstance(themes.STYLES, dict) else True
