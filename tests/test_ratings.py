import types

from cornerplay import details


def test_steams_words_for_a_score():
    assert details.review_label(98, 300000) == "Overwhelmingly Positive"
    assert details.review_label(98, 300) == "Very Positive"
    assert details.review_label(85, 20) == "Positive"
    assert details.review_label(75, 1000) == "Mostly Positive"
    assert details.review_label(55, 1000) == "Mixed"
    assert details.review_label(30, 1000) == "Mostly Negative"
    assert details.review_label(10, 1000) == "Overwhelmingly Negative"
    assert details.review_label(10, 60) == "Very Negative"
    assert details.review_label(90, 5) == ""


def test_reviews_and_deck_from_steams_answers(monkeypatch):
    answers = {
        "appreviewhistogram": {"success": 1, "results": {"rollups": [{"recommendations_up": 900, "recommendations_down": 100},
                                                                     {"recommendations_up": 50, "recommendations_down": 0}]}},
        "ajaxgetdeckappcompatibilityreport": {"success": 1, "results": {"resolved_category": 2}},
    }

    def get(url, **k):
        body = next(v for name, v in answers.items() if name in url)
        return types.SimpleNamespace(json=lambda: body)
    monkeypatch.setattr(details.requests, "get", get)
    assert details._reviews(620) == {"label": "Very Positive", "total": 1050, "percent": 90}
    assert details._deck(620) == "playable"
    answers["appreviewhistogram"] = {"success": 1, "results": {"rollups": []}}
    answers["ajaxgetdeckappcompatibilityreport"] = {"success": 1, "results": {"resolved_category": 0}}
    assert details._reviews(620) == {} and details._deck(620) == ""
