"""Trailers, pictures and Metacritic scores for games of other stores than Steam (details.py, covers.py)."""
import json
import time
from types import SimpleNamespace

import pytest

from cornerplay import covers, details


class Answer:
    def __init__(self, data, code=200):
        self.data, self.status_code, self.ok, self.text = data, code, code == 200, ""

    def json(self):
        return self.data


STEAM = {"success": True, "data": {"short_description": "A game.", "screenshots": [{"path_thumbnail": "t", "path_full": "f"}],
                                   "movies": [{"hls_h264": "film.m3u8", "highlight": True}], "metacritic": {"score": 91, "url": "mc"}}}


def game(store="epic", title="Dishonored - Definitive Edition", **extra):
    return SimpleNamespace(key=store + ":1", store=store, id="1", title=title, extra=dict({"description": "Short."}, **extra))


@pytest.fixture
def web(tmp_path, monkeypatch):
    """Answers by a part of the address; everything else is a 404."""
    pages, asked = {}, []

    def get(url, params=None, timeout=None, **_):
        asked.append(url)
        hit = next((v for k, v in pages.items() if k in url), None)
        if isinstance(hit, Exception):
            raise hit
        return Answer(None, 404) if hit is None else hit if isinstance(hit, Answer) else Answer(hit)
    for m in (details, covers):
        monkeypatch.setattr(m.requests, "get", get)
    monkeypatch.setattr(details, "FILE", tmp_path / "details.json")
    monkeypatch.setattr(details, "_mem", None)
    monkeypatch.setattr(details.timetobeat, "fetch", lambda *a: None)
    monkeypatch.setattr(details.timetobeat, "configured", lambda: False)
    pages["_asked"] = asked
    return pages


def test_a_game_found_on_steam_later_gets_its_trailer_and_pictures(web):
    g = game()
    # kept from when Steam's id was not known
    details._cache()[g.key] = {"description": "Short.", "t": time.time() - 5 * 86400, "v": details.VERSION}
    assert details.due(g, "205100")
    web["appdetails"] = {"205100": STEAM}
    d = details.fetch(g, "205100")
    assert d["trailer"] == "film.m3u8" and d["screenshots"] and d["metacritic"]["score"] == 91
    assert not details.due(g, "205100")


def test_a_game_with_nothing_to_find_is_not_asked_about_again_and_again(web):
    g = game("gog")
    web["appdetails"], web["api.gog.com"] = {"5": {"success": False}}, {"description": "Old game."}
    details.fetch(g, "5")
    details._cache()[g.key]["t"] -= 7200
    assert not details.due(g, "5")
    assert details.due(g, "6")   # another id: worth asking


@pytest.mark.parametrize("answer", [Answer(None, 429), details.requests.ConnectionError()])
def test_steam_not_answering_is_not_kept_for_a_month(web, answer):
    g = game()
    web["appdetails"] = answer
    details.fetch(g, "205100")
    assert not details.due(g, "205100")   # not at once
    details._cache()[g.key]["t"] -= 7200
    assert details.due(g, "205100")


def test_a_failed_second_try_keeps_what_was_known(web):
    g = game("gog")
    details._cache()[g.key] = {"description": "Long.", "screenshots": [{"full": "a"}], "t": time.time() - 7200, "v": details.VERSION}
    web["api.gog.com"] = web["appdetails"] = details.requests.ConnectionError()
    d = details.fetch(g, "5")
    assert d["screenshots"] == [{"full": "a"}] and d["description"] == "Long."


EPIC = {"namespace": "ns1", "pages": [{"type": "productHome", "namespace": "ns1", "data": {
    "carousel": {"items": [{"image": {}, "video": {"recipes": json.dumps({"en-US": [{"outputs": [{"url": "https://e/x.mpd"}, {"url": "https://e/x.m3u8"}]}]})}},
                           {"image": {"src": "https://e/1.jpg"}, "video": {"recipes": ""}}]},
    "gallery": {"galleryImages": [{"src": "https://e/2.jpg"}, {"src": "https://e/1.jpg"}]}}}]}


def test_a_game_only_epic_sells_has_epics_trailer_and_pictures(web):
    web["products/horizon-chase-2"] = EPIC
    g = game(title="Horizon Chase 2", epic_ns="ns1")
    d = details.fetch(g, "")
    assert d["trailer"] == "https://e/x.m3u8" and d["description"] == "Short."
    assert [s["full"] for s in d["screenshots"]] == ["https://e/1.jpg", "https://e/2.jpg"]
    assert not details.due(g, "")


def test_another_game_at_that_address_is_not_taken_for_it(web):
    web["products/horizon-chase-2"] = EPIC
    d = details.fetch(game(title="Horizon Chase 2", epic_ns="other"), "")
    assert not d.get("trailer") and not d.get("screenshots")


def test_epics_page_is_found_without_the_subtitle():
    assert details.epic_slugs('3 out of 10, EP 1: "Welcome To Shovelworks"') == ["3-out-of-10-ep-1-welcome-to-shovelworks", "3-out-of-10-ep-1"]


def test_games_steam_no_longer_sells_are_known_by_name(web):
    assert covers._steam_id("Rocket League®") == 252950
    assert covers._steam_id("Death Stranding") == 1190460
    assert web["_asked"] == []


def test_the_community_search_finds_what_the_shop_search_does_not(web):
    web["storesearch"], web["SearchApps/Undying"] = {"items": []}, [{"appid": "5", "name": "Undying Flower"}, {"appid": "638990", "name": "UNDYING"}]
    assert covers._steam_id("Undying") == 638990


def test_misses_from_before_the_community_search_are_asked_again(tmp_path, monkeypatch):
    monkeypatch.setattr(covers, "CACHE_FILE", tmp_path / "lookup.json")
    covers.write_json(covers.CACHE_FILE, {"appid:undying": 0, "appid:undying#t": time.time(), "appid:hades": 7, "appid:hades#t": time.time()})
    asked = []

    def look():
        return covers._cached_lookups("appid", ["Undying", "Hades"], lambda t: asked.append(t) or 0)
    assert look()["Hades"] == 7
    look()
    assert asked == ["Undying"]
