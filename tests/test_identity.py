"""Every game looks like no other: its emblem, how that moves, its pace (identity.py)."""
import json
import re
import zipfile
from pathlib import Path

import pytest

from cornerplay import identity, themes


@pytest.fixture(autouse=True)
def _kept(tmp_path, monkeypatch):
    monkeypatch.setattr(identity, "KEPT", tmp_path / "identities.json")
    monkeypatch.setattr(identity, "_kept", None)


def test_the_table_names_worlds_emblems_and_moves_that_exist():
    names, _lead = identity._shapes()
    for title, (world, emblem, moves) in identity._table().items():
        assert world in themes.STYLES and world in themes.LABELS and emblem in names and moves in identity.MOVES, title
        assert identity.plain(title) == title, "written the way titles are compared"
    for world, spare in identity._spare().items():
        assert world in themes.STYLES and not set(spare) - names, world


def test_no_two_games_of_the_table_share_an_emblem():
    seen = {}
    for title, (_w, emblem, _m) in identity._table().items():
        seen.setdefault(emblem, []).append(title)
    # the same game under two names is all that may
    assert not [t for t in seen.values() if len(t) > 1 and not all(a.startswith(min(t, key=len)[:10]) for a in t)]


def test_a_library_of_unknown_games_gets_different_emblems():
    got = [identity.of(f"Nothing Known {n}", "sea")["emblem"] for n in range(60)]
    assert len(set(got)) == 60


def test_a_game_says_itself_what_it_is_about():
    assert identity.of("The Last Samurai Tale", "blossom")["emblem"] == "samurai-helmet"
    assert identity.of("Someone", "farm", text="Be a squirrel who hides nuts.")["emblem"] == "squirrel"


def test_it_looks_the_same_on_every_visit_and_after_a_restart(monkeypatch):
    first = identity.of("Someone New", "sea", text="A lighthouse by the shore.")
    monkeypatch.setattr(identity, "_kept", None)
    assert identity.of("Someone New", "sea", text="Now it reads quite differently: dragons.") == first


def test_without_its_description_nothing_is_kept_yet():
    identity.of("Someone New", "sea", sure=False)
    assert not identity.KEPT.exists()
    identity.of("Someone New", "sea")
    assert identity.KEPT.exists()


def test_another_emblem_stays_until_it_is_reset():
    first = identity.of("Minecraft", "blocks")
    new = identity.another("Minecraft", "blocks")
    assert new["emblem"] != first["emblem"] and identity.of("Minecraft", "blocks") == new
    assert identity.another("Minecraft", "blocks")["emblem"] not in (first["emblem"], new["emblem"])
    identity.reset("Minecraft")
    assert identity.of("Minecraft", "blocks") == first


def test_a_calm_game_moves_slower_than_a_race():
    assert identity.make("A", "wash", tags=[[1654, 900], [97376, 800]])["pace"] < .9 < 1.1 < identity.make("A", "speed", tags=[[699, 900], [1774, 800]])["pace"]


def test_the_stage_gets_a_picture_it_can_load():
    facts = identity.wear({"style": "blocks"}, identity.make("Minecraft", "blocks"))
    assert facts["emblem"].startswith("data:image/svg+xml") and "%23fff" in facts["emblem"], "the button colours it"
    assert identity.wear({"style": "blocks"}, None) == {"style": "blocks"} and identity.picture("no-such-thing") == ""


def test_a_broken_file_is_begun_again(monkeypatch):
    identity.KEPT.write_text("{", encoding="utf-8")
    assert identity.of("Someone", "sea")["emblem"]


def test_the_shapes_come_with_their_licence_and_stay_small():
    here = Path(identity.__file__).parent
    assert "CC BY 3.0" in (here / "emblems-license.txt").read_text() and (here / "emblems.zip").stat().st_size < 3_500_000
    with zipfile.ZipFile(here / "emblems.zip") as z:
        assert all(re.match(r"[Mm]", z.read(n).decode().lstrip()) for n in z.namelist()[::200])


def test_every_move_is_drawn():
    """An emblem moves on the Play button, while that is pointed at."""
    button = (Path(identity.__file__).parent / "qml/StagePlay.qml").read_text()
    assert len(identity.MOVES) == 8 and all(f"sp.moves === {n}" in button for n in range(8))


def test_the_windows_build_takes_the_emblems_along():
    spec = (Path(identity.__file__).parents[1] / "packaging/windows/cornerplay.spec").read_text()
    assert all(f'"{n}"' in spec for n in ("identities.txt", "emblems.zip", "emblems-license.txt"))


def test_every_game_has_three_more_things_that_belong_to_it():
    names, _lead = identity._shapes()
    for world in themes.STYLES:
        for title in ("Someone", "Another One"):
            it = identity.make(title, world)
            assert len(set(it["props"])) == 3 and it["emblem"] not in it["props"] and set(it["props"]) <= names - identity.BLAND, world
    facts = identity.wear({"style": "blocks"}, identity.make("Minecraft", "blocks"))
    assert len(facts["propList"]) == 3 and all(p.startswith("data:image/svg+xml") for p in [facts["props"], *facts["propList"]])


def test_games_of_one_world_differ_in_what_they_show():
    sets = [(i["emblem"], *i["props"]) for i in (identity.of(f"Nothing Known {n}", "fallen") for n in range(40))]
    assert len(set(sets)) == 40


def test_an_older_file_keeps_what_was_chosen_and_gets_the_new_parts(monkeypatch):
    chosen = identity.another("Someone New", "sea")
    kept = json.loads(identity.KEPT.read_text())
    for v in kept["games"].values():
        del v["props"]
    identity.KEPT.write_text(json.dumps(kept))
    monkeypatch.setattr(identity, "_kept", None)
    now = identity.of("Someone New", "sea")
    assert now["emblem"] == chosen["emblem"] and len(now["props"]) == 3 and "props" in identity.KEPT.read_text()
    monkeypatch.setattr(identity, "_kept", None)
    assert identity.another("Someone New", "sea")["props"]


def test_a_new_game_does_not_take_the_emblem_of_one_in_the_library():
    theirs = identity.by_hand("Minecraft")[1]
    assert theirs not in {identity.of(f"Nothing Known {n}", "blocks", library=("Minecraft",))["emblem"] for n in range(80)}


def test_a_game_put_in_another_world_gets_the_things_of_that_world():
    first = dict(identity.of("Nothing Known At All", "sea"))
    then = identity.of("Nothing Known At All", "kitchen")
    assert then["emblem"] == first["emblem"]      # its own stays with it
    assert then["props"] == identity._props("Nothing Known At All", "kitchen", (), "", first["emblem"]) != first["props"]
    assert identity.of("Nothing Known At All", "sea")["props"] == first["props"]


def test_the_library_is_only_gone_through_for_a_game_seen_for_the_first_time():
    identity.of("Nothing Known Either", "sea", library=["A"])

    def titles():
        raise AssertionError("asked for")
        yield
    identity.of("Nothing Known Either", "sea", library=titles())


def test_a_game_of_card_packs_does_not_open_like_palworld():
    """Steam's players call it a creature collector, a world with one way in: it opened with Palworld's sphere."""
    tags = [[1084988, 595], [916648, 566], [9, 563], [3964, 514], [1646, 406]]
    text = "Rip open booster packs and pull your next foil hero in Booster Pack Heroes."
    world = themes.of_game(tags, "Booster Pack Heroes", [], text)[0]
    assert world == "cards"
    identity._all()["booster pack heroes"] = {"emblem": "nest-eggs", "moves": "tumble", "pace": 1, "seed": 710, "hand": False, "world": "pals", "way": 494, "props": []}
    got = identity.of("Booster Pack Heroes", world, tags, text=text)      # what was kept from before gives way
    assert (got["world"], got["way"], got["emblem"]) == ("cards", 0, "box-unpacking")
