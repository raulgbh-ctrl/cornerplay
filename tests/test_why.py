"""What went wrong, in plain words (net.why): no exception name reaches a toast."""
import errno
import re
import socket
import urllib.error
from pathlib import Path

import pytest
import requests

from cornerplay import net, toastsi18n
from cornerplay.stores.base import StoreError


def _http(status):
    r = requests.Response()
    r.status_code = status
    return requests.HTTPError("x", response=r)


@pytest.mark.parametrize("error, word", [
    (requests.ConnectionError("https://a.b/?key=SECRET"), "offline"), (requests.Timeout(), "offline"), (socket.gaierror(-2, "x"), "offline"),
    (urllib.error.URLError("x"), "offline"), (_http(429), "busy"), (_http(503), "down"), (_http(403), "refused"),
    (PermissionError(13, "x"), "denied"), (FileNotFoundError(2, "x"), "missing"), (OSError(errno.ENOSPC, "x"), "full"),
    (requests.exceptions.JSONDecodeError("x", "", 0), "other"), (KeyError("x"), "other")])
def test_an_error_is_said_in_plain_words(error, word, capsys):
    assert net.why(error) == net.WHY[word]
    log = capsys.readouterr().err
    assert type(error).__name__ in log and "SECRET" not in log


def test_our_own_errors_say_what_they_say():
    assert net.why(StoreError("Sign in to GOG again")) == "Sign in to GOG again"


def test_no_message_carries_the_name_of_an_exception():
    here = Path(net.__file__).parent
    for f in [*here.glob("*.py"), *here.glob("appparts/*.py"), *here.glob("stores/*.py")]:
        for line in f.read_text(encoding="utf-8").splitlines():
            if "type(e).__name__" in line and re.search(r"msg|toast|StoreError\(|rows, err|errors\.append", line):
                raise AssertionError(f"{f.name}: {line.strip()}")


def test_the_reasons_can_be_translated():
    assert set(net.WHY.values()) <= set(toastsi18n.TEMPLATES)
