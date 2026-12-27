"""Finding a game's art by its title: other stores sell games under longer names than Steam's (covers.py)."""
import pytest

from cornerplay import covers


class Answer:
    status_code = 200

    def __init__(self, data):
        self.data = data

    def json(self):
        return self.data


@pytest.fixture
def web(monkeypatch):
    """A store search that, like Steam's, only finds names that hold every word typed."""
    asked, shelf = [], {}

    def get(url, params=None, headers=None, timeout=None):
        if "/logos/game/" in url:
            return Answer({"data": shelf["logos"]})
        term = params["term"] if params and "term" in params else covers.requests.utils.unquote(url.rsplit("/", 1)[1])
        asked.append(term)
        hits = [dict(id=i, type="app", name=n) for i, n in enumerate(shelf["names"], 1)
                if all(w in n.lower() for w in term.lower().split())]
        return Answer({"items": hits, "data": hits})
    monkeypatch.setattr(covers.requests, "get", get)
    return asked, shelf


@pytest.mark.parametrize("title, name", [
    ("Dishonored - Definitive Edition", "Dishonored"), ("Deus Ex - Mankind Divided", "Deus Ex: Mankind Divided"),
    ("LEGO\u00ae Bricktales", "LEGO Bricktales"), ("Lure of the Temptress (1992)", "Lure of the Temptress"),
    ("Besiege + The Splintered Sea DLC", "Besiege"), ("Trackmania Starter Access", "Trackmania")])
def test_a_game_sold_under_a_longer_name_is_found_on_steam(web, title, name):
    web[1]["names"] = ["Another Game", name]
    assert covers._steam_id(title) == 2


def test_another_game_is_not_taken_for_it(web):
    web[1]["names"] = ["Dishonored 2", "Dishonored: Death of the Outsider"]
    assert covers._steam_id("Dishonored - Definitive Edition") == 0


def test_the_logo_is_the_publishers_own_and_in_english(web):
    web[1].update(names=["WRC Generations"], logos=[{"url": "fan", "style": "white", "language": "en"}, {"url": "ja", "style": "official", "language": "ja"},
                                                    {"url": "own", "style": "official", "language": "en"}])
    assert covers._sgdb_logo("WRC Generations", "k") == "own"


def test_a_longer_name_counts_for_a_logo_only_when_one_game_fits(web):
    web[1].update(names=["Fallout 2: A Post Nuclear Role Playing Game", "Fallout 2 Remake 3D"], logos=[{"url": "logo"}])
    assert covers._sgdb_logo("Fallout 2", "k") == "logo"
    web[1]["names"] = ["Fallout 2: One", "Fallout 2: Two"]
    assert covers._sgdb_logo("Fallout 2", "k") == ""


def test_a_miss_is_asked_again_later_but_a_find_is_kept(monkeypatch, tmp_path):
    monkeypatch.setattr(covers, "CACHE_FILE", tmp_path / "c.json")
    now, asked = [1e9], []
    monkeypatch.setattr(covers.time, "time", lambda: now[0])
    covers.write_json(covers.CACHE_FILE, {"sgdblogo:old": ""})   # a miss from before misses had a time

    def look(t):
        asked.append(t)
        return "" if t != "Hades" else "url"
    for _ in range(2):
        covers._cached_lookups("sgdblogo", ["Old", "Hades"], look)
    assert asked == ["Hades", "Old"]
    now[0] += covers.LOOKUP_TTL + 1
    covers._cached_lookups("sgdblogo", ["Old", "Hades"], look)
    assert asked == ["Hades", "Old", "Old"]
