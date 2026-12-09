import json
import io
import zipfile

from cornerplay import humbledl
from cornerplay.stores import humble

def test_pick_file():
    files = {"linux": [{"name": "celeste.deb", "url": "https://dl.humble.com/celeste.deb?t=1", "size": 10, "md5": ""},
                       {"name": "celeste-linux64.tar.gz", "url": "https://dl.humble.com/celeste-linux64.tar.gz?t=1", "size": 9, "md5": ""},
                       {"name": "celeste-linux32.tar.gz", "url": "https://dl.humble.com/celeste-linux32.tar.gz?t=1", "size": 8, "md5": ""}],
             "windows": [{"name": "celeste-setup.exe", "url": "https://dl.humble.com/celeste-setup.exe?t=1", "size": 9, "md5": ""},
                         {"name": "celeste.zip", "url": "https://dl.humble.com/celeste.zip?t=1", "size": 9, "md5": ""}]}
    assert humbledl.pick(files["linux"], "linux")["name"] == "celeste-linux64.tar.gz"   # not the .deb, not 32-bit
    assert humbledl.pick(files["windows"], "windows")["name"] == "celeste.zip"          # an archive before an installer


LIBRARY = [
    {"title": "Celeste", "productEntitlementId": "PE1", "type": "download_drm_free",
     "entitlements": {"keys": [], "downloads": [{"id": "E1", "title": "Celeste", "type": "download_drm_free"}]}},
    {"title": "Some Bundle", "productEntitlementId": "PE2", "type": "steam",
     "entitlements": {"keys": [{"id": "K1", "type": "steam"}],
                      "downloads": [{"id": "E2", "title": "FTL", "type": "download_drm_free"},
                                    {"id": "E1", "title": "Celeste", "type": "download_drm_free"}]}},  # again: listed once
    {"title": "Free game info", "productEntitlementId": "PE3", "type": "download_drm_free",
     "entitlements": {"downloads": [{"id": "E3", "title": "Free game info", "type": "download_drm_free"}]}},
]
SIGNED = {"E1": {"celeste": {"celeste_linux": {"celeste-linux64.tar.gz": "https://dl/c.tgz?s=1", "celeste-linux64.tar.gz.torrent": "https://dl/t"},
                              "celeste_windows": {"celeste.zip": "https://dl/c.zip?s=1"}, "celeste_mac": {"c.dmg": "https://dl/c.dmg"}}},
          "E2": {"ftl": {"ftl_windows": {"ftl.zip": "https://dl/f.zip?s=1"}}},
          "E3": {"free_info": {}}}


def _fake_calls(monkeypatch, tmp_path):
    monkeypatch.setattr(humble, "FILES_FILE", tmp_path / "files.json")
    monkeypatch.setattr(humble, "AUTH_FILE", tmp_path / "auth.json")
    monkeypatch.setattr(humble.settings, "get", lambda k, *d: str(tmp_path / "games") if k == "games_dir" else (d[0] if d else None))
    humble.write_private(humble.AUTH_FILE, json.dumps({"cookies": {"ory_session_x": "v"}}))
    asked = []

    def call(name, fields, page="", value=None):
        asked.append(name)
        if name == "filterUserLibrary":
            form = {k[3:]: v for k, v in fields if k.startswith("_1_")}
            assert fields[-1][0] == "0" and json.loads(fields[-1][1])[1] == "$K1"  # the argument list comes last
            assert form["page"] == "1" and form["sort"] == "mostRecent"
            return {"results": LIBRARY, "pagination": {"page": 1, "totalPages": 1, "totalDocs": 3}, "success": True}
        ent = json.loads(fields[0][1])[0][0]
        return {"ok": True, "data": {"signedUrls": SIGNED[ent]}}
    monkeypatch.setattr(humble, "call", call)
    return asked


def test_library_lists_downloads_with_files(monkeypatch, tmp_path):
    asked = _fake_calls(monkeypatch, tmp_path)
    games = {g.id: g for g in humble.Humble().fetch()}
    assert set(games) == {"celeste", "ftl"}          # no keys, no info page without files, Celeste once
    c = games["celeste"]
    assert c.extra["linux"] and c.extra["windows"] and c.extra["gamekey"] == "E1" and c.extra["page"] == "PE1"
    assert not games["ftl"].extra["linux"] and games["ftl"].extra["windows"]
    assert asked.count("getSignedUrlsForEntitlements") == 3
    humble.Humble().fetch()                          # the platforms are kept: no new calls for them
    assert asked.count("getSignedUrlsForEntitlements") == 3


def test_files_for_skips_torrents_and_mac(monkeypatch, tmp_path):
    _fake_calls(monkeypatch, tmp_path)
    machine, files = humble.files_for("E1", "PE1")
    assert machine == "celeste" and set(files) == {"linux", "windows"}
    assert [f["name"] for f in files["linux"]] == ["celeste-linux64.tar.gz"]


def test_call_finds_new_action_ids_and_spots_sign_out(monkeypatch, tmp_path):
    monkeypatch.setattr(humble, "ACTIONS_FILE", tmp_path / "actions.json")
    humble.write_json(humble.ACTIONS_FILE, {"filterUserLibrary": "old"})
    monkeypatch.setattr(humble, "_find_actions", lambda page, jar: {"filterUserLibrary": "new"})
    sent = []

    class R:
        def __init__(self, code, text):
            self.status_code, self.text, self.ok = code, text, code < 400

    answers = {"old": R(409, "Server Action unavailable."),
               "new": R(200, '0:{"a":"$@1"}\n1:{"results":[],"success":true}\n')}

    def post(url, headers=None, **_k):
        sent.append((headers["Next-Action"], headers["User-Agent"]))
        return answers[headers["Next-Action"]]
    monkeypatch.setattr(humble.requests, "post", post)
    assert humble.call("filterUserLibrary", [("0", "[]")], value={"c": "v"}) == {"results": [], "success": True}
    assert [a for a, _ua in sent] == ["old", "new"] and "Mozilla" in sent[0][1]   # a browser User-Agent: Cloudflare
    assert humble.read_json(humble.ACTIONS_FILE)["filterUserLibrary"] == "new"
    answers["new"] = R(200, '1:{"results":[],"success":false,"error":"not_authenticated"}\n')
    try:
        humble.call("filterUserLibrary", [("0", "[]")], value={"c": "v"})
        raise AssertionError("should say signed out")
    except humble.StoreError as e:
        assert "signed you out" in str(e)


def test_action_ids_from_scripts():
    js = ('let a=(0,x.createServerReference)("60b749fe17fac7644be06d284197d0d668a6d83d9c",x.callServer,void 0,'
          'x.findSourceMapURL,"filterUserLibrary"),b=(0,y.createServerReference)("70a194e8e49927e0b185c30831b2da7e0a2696f11f",'
          'y.callServer,void 0,y.findSourceMapURL,"getSignedUrlsForEntitlements");')
    assert dict((n, i) for i, n in humble._REF.findall(js)) == {"filterUserLibrary": "60b749fe17fac7644be06d284197d0d668a6d83d9c",
                                                                 "getSignedUrlsForEntitlements": "70a194e8e49927e0b185c30831b2da7e0a2696f11f"}


def test_mojosetup_unpacks_without_running(tmp_path):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        z.writestr("scripts/mojosetup_init.lua", "--")
        z.writestr("data/noarch/game.x86_64", "\x7fELF....")
        z.writestr("data/noarch/assets/a.pak", "x")
    sh = tmp_path / "game-installer.sh"
    sh.write_bytes(b"#!/bin/sh\necho installer\nexit 0\n" + buf.getvalue())
    staging = tmp_path / "game"
    staging.mkdir()
    humbledl._unpack_linux(str(sh), str(staging))
    assert (staging / "game.x86_64").exists() and (staging / "assets" / "a.pak").exists()
    assert humbledl.find_program(str(staging), "linux") == "game.x86_64"


def test_cookie_paste_forms(monkeypatch, tmp_path):
    monkeypatch.setattr(humble, "AUTH_FILE", tmp_path / "auth.json")
    seen = []
    monkeypatch.setattr(humble, "signed_in", lambda jar: seen.append(jar) or True)
    humble.Humble().login_finish('_simpleauth_sess="abc123|def"; Path=/')
    assert seen[-1] == {"_simpleauth_sess": "abc123|def"} and humble.cookie() == "abc123|def"
    humble.Humble().login_finish("abc123|def")
    assert seen[-1] == {"_simpleauth_sess": "abc123|def"}
    humble.Humble().login_finish("ory_session_x=s1; csrf_token_y=c2")  # the new sign-in's cookies
    assert humble.cookies() == {"ory_session_x": "s1", "csrf_token_y": "c2"}
    monkeypatch.setattr(humble, "signed_in", lambda jar: False)
    try:
        humble.Humble().login_finish("ory_session_x=gone")
        raise AssertionError("an unknown session was accepted")
    except humble.StoreError:
        pass


def test_find_program_skips_helpers(tmp_path):
    from cornerplay import unpack
    (tmp_path / "Game_Data").mkdir()
    (tmp_path / "Game_Data" / "lib.so").write_bytes(b"\x7fELF")
    (tmp_path / "UnityCrashHandler64.exe").write_bytes(b"MZ")
    (tmp_path / "Game.exe").write_bytes(b"MZ" * 10)
    assert unpack.find_program(tmp_path, "windows") == "Game.exe"
    (tmp_path / "Game.x86_64").write_bytes(b"\x7fELF")
    assert unpack.find_program(tmp_path, "linux") == "Game.x86_64"


def test_zip_cannot_escape(tmp_path):
    import io
    import zipfile
    from cornerplay import unpack
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        z.writestr("../../escaped", b"x")
        z.writestr("ok/file", b"y")
    archive = tmp_path / "evil.zip"
    archive.write_bytes(buf.getvalue())
    dest = tmp_path / "dest"
    dest.mkdir()
    assert unpack._safe_extract(str(archive), str(dest))
    assert (dest / "ok" / "file").exists() and not (tmp_path.parent / "escaped").exists()
