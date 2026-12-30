"""Store accounts: Blizzard, Humble, Steam on the web, sign-ins kept fresh, signing in, Xbox.

A part of app.AioLaunch (see appparts/__init__.py)."""
import os

from PySide6.QtCore import (QByteArray, QObject,
                            QTimer, Property, Signal, Slot)



from ..net import why
from .. import steamweb
from .. import pkgs
from ..config import settings
from ..runner import StoreError
from ..stores import battlenet
from ..appcore import (web_types, _t)
from .signals import SharedSignals


class AccountsMixin:

    # --- Blizzard account (owned Battle.net games) -------------------------
    BLIZZARD_LOGIN = "https://account.battle.net/oauth2/authorization/account-settings"

    # Run out: not linked, so Accounts offers "Link account" again (the games stay listed).
    blizzardLinked = Property(bool, lambda s: not (battlenet.owned() or {"expired": True}).get("expired"),
                              notify=SharedSignals.storesChanged)
    _blizzard_signing_in = False  # the sign-in window waits to hear how it went

    @Slot()
    def blizzardLink(self):
        if not self.web_login:
            self.toast.emit(f"Linking a Blizzard account needs Qt WebEngine ({pkgs.hint('webengine')})")
            return
        self._blizzard_signing_in = True
        self.loginWeb.emit("blizzard", "Blizzard", self.BLIZZARD_LOGIN)

    @Slot(str)
    def blizzardOwned(self, payload):
        """The hidden page read the account's games: keep them and show the new ones."""
        import json
        try:
            raw = json.loads(payload)
        except ValueError:
            return self.blizzardFailed("Blizzard sent something Cornerplay could not read")
        first = battlenet.owned() is None or self._blizzard_signing_in
        self._blizzard_signing_in = False
        games = battlenet.save_owned(raw)
        if first:
            self.loginDone.emit("blizzard", True, f"Blizzard account linked: {len(games)} games found")
        self.refresh("battlenet")

    @Slot(str)
    def blizzardFailed(self, reason):
        if battlenet.owned() is None or self._blizzard_signing_in:
            self.loginDone.emit("blizzard", False, reason)  # still in the sign-in window
        elif "expired" in reason:
            if battlenet.mark_expired():  # told once; Accounts keeps saying it
                self.toast.emit("Battle.net: Blizzard wants your password again to update your owned games. "
                                "Your games stay listed; Accounts > Battle.net > Link account when you like.")
            self.storesChanged.emit()
        else:
            self.toast.emit(f"Battle.net: {reason}")

    # --- Humble Bundle: the sign-in window hands over its session cookies ---------------
    # Asking the cookie store for everything afterwards (loadAllCookies) only brings back a few
    # cookies, not the HttpOnly session ones, so the window's cookies are collected as they are set,
    # from a clean start: the private profile outlives one sign-in.
    @Slot(QObject)
    def humbleWebStart(self, profile):
        self._humble_jar = {}
        try:
            store = profile.cookieStore()
        except (AttributeError, RuntimeError):
            self._humble_store = None
            return
        old = getattr(self, "_humble_store", None)
        if old is not None:
            for sig, fn in ((old.cookieAdded, self._humble_added), (old.cookieRemoved, self._humble_removed)):
                try:
                    sig.disconnect(fn)
                except (RuntimeError, TypeError):
                    pass
        store.deleteAllCookies()
        store.cookieAdded.connect(self._humble_added)
        store.cookieRemoved.connect(self._humble_removed)
        self._humble_store = store

    @staticmethod
    def _humble_cookie(c):
        if not c.domain().lstrip(".").endswith("humblebundle.com"):
            return None
        return bytes(c.name()).decode(), bytes(c.value()).decode()

    def _humble_added(self, c):
        kv = self._humble_cookie(c)
        if kv:
            self._humble_jar[kv[0]] = kv[1]

    def _humble_removed(self, c):
        kv = self._humble_cookie(c)
        if kv and self._humble_jar.get(kv[0]) == kv[1]:
            self._humble_jar.pop(kv[0], None)

    @Slot(QObject)
    def humbleWebDone(self, profile):
        """The Humble sign-in reached the library: sign in with the humblebundle.com cookies the
        window was given (never the password)."""
        jar = dict(getattr(self, "_humble_jar", {}) or {})
        if getattr(self, "_humble_store", None) is None:
            return self.loginDone.emit("humble", False, "Could not read the Humble sign-in; paste the cookie instead")
        if not jar:
            return self.loginDone.emit("humble", False, "Humble did not keep you signed in; try again")
        self.loginFinish("humble", "; ".join(f"{k}={v}" for k, v in jar.items()))

    # --- Steam account on the web: for every owned game without a Web API key, and Steam Family ---
    steamWebLinked = Property(bool, lambda s: steamweb.signed_in(), notify=SharedSignals.storesChanged)
    steamWebAccount = Property(str, lambda s: steamweb.account(), notify=SharedSignals.storesChanged)
    steamWebExpired = Property(bool, lambda s: steamweb.expired(), notify=SharedSignals.storesChanged)

    @Slot()
    def steamWebLink(self):
        if not self.web_login:
            self.toast.emit(f"Signing in to Steam needs Qt WebEngine ({pkgs.hint('webengine')})")
            return
        web_types()
        self.loginWeb.emit("steamweb", "Steam", steamweb.LOGIN_URL)

    @Slot()
    def steamWebUnlink(self):
        steamweb.forget()
        self._dlc_cache.clear()  # which Steam DLC you own is no longer known
        self.storesChanged.emit()
        self.refresh("steam")

    @Slot(QObject)
    def steamWebStart(self, profile):
        """Collect the Steam cookies as the sign-in window is given them (HttpOnly ones included)."""
        self._steam_jar = {}
        try:
            store = profile.cookieStore()
        except (AttributeError, RuntimeError):
            self._steam_store = None
            return
        old = getattr(self, "_steam_store", None)
        if old is not None:
            for sig, fn in ((old.cookieAdded, self._steam_added), (old.cookieRemoved, self._steam_removed)):
                try:
                    sig.disconnect(fn)
                except (RuntimeError, TypeError):
                    pass
        store.deleteAllCookies()
        store.cookieAdded.connect(self._steam_added)
        store.cookieRemoved.connect(self._steam_removed)
        self._steam_store = store

    @staticmethod
    def _steam_cookie(c):
        domain = c.domain()
        if not steamweb.ours(domain):
            return None
        return {"name": bytes(c.name()).decode(), "value": bytes(c.value()).decode(),
                "domain": domain, "path": c.path() or "/"}

    def _steam_added(self, c):
        kv = self._steam_cookie(c)
        if kv:
            self._steam_jar[(kv["domain"], kv["name"])] = kv

    def _steam_removed(self, c):
        kv = self._steam_cookie(c)
        if kv and (self._steam_jar.get((kv["domain"], kv["name"])) or {}).get("value") == kv["value"]:
            self._steam_jar.pop((kv["domain"], kv["name"]), None)

    @Slot(QObject)
    def steamWebDone(self, profile):
        """The Steam sign-in reached the account page: keep the session (never the password)."""
        jar = list((getattr(self, "_steam_jar", {}) or {}).values())

        def work():
            try:
                steamweb.save(jar)
                sid = steamweb.steamid()
                steamweb.token()  # proves Steam accepts the session
            except (steamweb.NotSignedIn, OSError) as e:
                return lambda msg=str(e): self.loginDone.emit("steamweb", False, msg)
            except Exception as e:
                steamweb.forget()
                return lambda msg=f"Could not sign in to Steam: {why(e)}": self.loginDone.emit("steamweb", False, msg)
            name = steamweb.person(sid) if sid else ""
            steamweb.save(jar, name)

            def ok():
                self._dlc_cache.clear()  # DLC lists read before now did not know which Steam DLC you own
                self.loginDone.emit("steamweb", True, "Signed in to Steam" + (f" as {name}" if name else ""))
                self.storesChanged.emit()
                self.refresh("steam")
            return ok
        self._bg(work)

    @Slot(QObject)
    def blizzardClearCookies(self, profile):
        try:
            profile.cookieStore().deleteAllCookies()
            profile.clearHttpCache()
        except (AttributeError, RuntimeError):
            pass

    @Slot()
    def blizzardUnlink(self):
        battlenet.forget_owned()
        web_types()
        self.blizzardForget.emit()
        self.toast.emit("Blizzard account unlinked")
        self.refresh("battlenet")

    # --- store sign-ins kept fresh (keepalive.py) ------------------------------------------------
    signinsChanged = Signal()
    signins = Property("QVariantMap", lambda s: dict(s._signins), notify=signinsChanged)
    _signins = {}  # store id -> "ok" / "expired" / "offline" / "skipped", from the last round

    def _keepalive_start(self):
        if self.demo or getattr(self, "_keepalive_on", False) or not settings.get("keep_signed_in"):
            return
        from .. import keepalive
        self._keepalive_on = True
        QTimer.singleShot(keepalive.FIRST * 1000, self._keepalive_round)

    def _keepalive_round(self):
        from .. import keepalive
        if not settings.get("keep_signed_in"):
            self._keepalive_on = False  # turned off: the next refresh starts it again once it is on
            return
        stores = {sid: st for sid, st in self.stores.items() if sid in keepalive.CHECKS}

        def work():
            try:
                res = keepalive.refresh_all(stores)
            except Exception:
                res = {}
            return lambda: self._keepalive_done(res)
        self._bg(work)

    def _keepalive_done(self, results):
        from .. import keepalive
        seen = getattr(self, "_keepalive_seen", None) or keepalive.Seen()
        self._keepalive_seen = seen
        for sid in seen.news(results):
            name = self.stores[sid].name if sid in self.stores else sid
            self.toast.emit(f"{name} wants you to sign in again (Accounts > {name}), so its games start without asking")
        if results != self._signins:
            self._signins = dict(results)
            self.signinsChanged.emit()
        QTimer.singleShot(keepalive.EVERY * 1000, self._keepalive_round)

    @Slot()
    def refreshSignins(self):
        """Settings > Accounts: renew every store's sign-in now."""
        self.toast.emit("Checking your store sign-ins…")
        from .. import keepalive
        stores = {sid: st for sid, st in self.stores.items() if sid in keepalive.CHECKS}

        def work():
            res = keepalive.refresh_all(stores)

            def done():
                seen = getattr(self, "_keepalive_seen", None) or keepalive.Seen()
                self._keepalive_seen = seen
                seen.news(res)
                self._signins = dict(res)
                self.signinsChanged.emit()
                bad = [self.stores[s].name for s, r in res.items() if r == keepalive.EXPIRED]
                self.toast.emit(("Sign in again: " + ", ".join(bad)) if bad else "Every store sign-in is fresh")
            return done
        self._bg(work)

    web_login = False  # set by __main__ when Qt's web engine is available

    @Slot(str)
    @Slot(str, bool)
    def loginBegin(self, store_id, browser=False):
        """browser=True forces the old open-in-browser-and-paste flow."""
        store = self.stores[store_id]

        def work():
            info = store.login_begin()
            if info.get("xbox_signin") and self.web_login and not browser:
                from .. import xodus  # Xbox on Linux: Microsoft's page in Cornerplay's own window
                if not xodus.backend():
                    xodus.install_backend(log=lambda *_: None)
                return lambda: (web_types(), self.xboxSignin.emit())
            if "command" in info:
                first_nexus = store_id == "xbox" and os.name != "nt" and not store.logged_in()

                def start():
                    self._detach(info["command"], info.get("env", {}), "", f"{store_id}-client")
                    if first_nexus:  # stores/xbox.py: Nexus Launcher is downloaded first (about 130 MB)
                        self.toast.emit(_t("Installing Nexus Launcher for Xbox and Game Pass (about 130 MB); it opens when ready: sign in there, then press Refresh"))
                    else:
                        self.toast.emit(f"Opening {store.name}; sign in there, then press Refresh")
                return start
            if self.web_login and not browser:
                return lambda: (web_types(), self.loginWeb.emit(store_id, store.name, info["url"]))
            return lambda: (self.loginReady.emit(store_id, info["url"], info["prompt"]))
        self._bg(work)

    # --- Xbox sign-in inside Cornerplay (xboxauth.py) -------------------------------------------
    @Slot(QObject)
    def xboxLoginStart(self, profile):
        """XboxLogin.qml is ready: start the backend's sign-in, showing its pages in that window.
        The profile gets the sign-in host's browser name and, for each page the backend opens, the
        headers it asked for (on that page's first request only)."""
        from .. import xboxauth, xodus
        old = getattr(self, "_xbox_login", None)
        if old:
            old.cancel()
        try:
            from PySide6.QtWebEngineCore import QWebEngineUrlRequestInterceptor, QWebEngineUrlRequestInfo

            class Headers(QWebEngineUrlRequestInterceptor):
                pending = None

                def interceptRequest(self, info):
                    h = self.pending
                    if (h is not None and info.resourceType() == QWebEngineUrlRequestInfo.ResourceType.ResourceTypeMainFrame
                            and xboxauth.trusted(info.requestUrl().toString())):
                        self.pending = None
                        for k, v in h.items():
                            info.setHttpHeader(QByteArray(k.encode()), QByteArray(v.encode()))
            self._xbox_headers = Headers(profile)
            profile.setUrlRequestInterceptor(self._xbox_headers)
            profile.setHttpUserAgent(xboxauth.USER_AGENT)
        except (ImportError, AttributeError, RuntimeError, TypeError):
            self._xbox_headers = None
        exe = xodus.backend()
        if not exe:
            self.loginDone.emit("xbox", False, _t("The Xbox backend could not be downloaded: check the connection"))
            return

        def on_open(session, url, headers):
            def show():
                if self._xbox_headers is not None:
                    self._xbox_headers.pending = headers
                self.xboxAuthOpen.emit(session, url)
            self._after.emit(show)

        def on_done(ok, message):
            def work():
                if ok:
                    xodus.read_profile(force=True)
                    from .. import nexus
                    nexus.owned(force=True)
                    tag = nexus.gamertag()

                    def done():
                        self.loginDone.emit("xbox", True, f"Signed in to Xbox as {tag}" if tag else "Signed in to Xbox")
                        self.refresh("xbox")
                    return done
                return lambda: self.loginDone.emit("xbox", False, message)
            self._bg(work)

        self._xbox_login = xboxauth.Login(
            exe, on_open,
            lambda session, ctx: self._after.emit(lambda: self.xboxAuthContext.emit(session, xboxauth.context_script(ctx))),
            lambda session: self._after.emit(lambda: self.xboxAuthClose.emit(session)),
            on_done)
        try:
            self._xbox_login.start()
        except OSError as e:
            self.loginDone.emit("xbox", False, f"The Xbox backend could not start: {e}")

    @Slot(int, str)
    def xboxAuthNotify(self, session, payload):
        login = getattr(self, "_xbox_login", None)
        if login:
            login.notify(session, payload)

    @Slot(int)
    def xboxAuthCancel(self, session):
        login = getattr(self, "_xbox_login", None)
        if login:
            login.cancel(session)

    @Slot(str, result=bool)
    def xboxAuthTrusted(self, url):
        from ..xboxauth import trusted
        return trusted(url)

    @Slot(str, str)
    def loginFinish(self, store_id, text):
        store = self.stores[store_id]

        def work():
            try:
                store.login_finish(text)
            except StoreError as e:
                return lambda msg=str(e): self.loginDone.emit(store_id, False, msg)

            def ok():
                self.loginDone.emit(store_id, True, f"Signed in to {store.name}")
                self.refresh(store_id)
            return ok
        self._bg(work)

    @Slot(str)
    def logout(self, store_id):
        store = self.stores[store_id]

        def work():
            store.logout()
            return lambda: (self.toast.emit(f"Signed out of {store.name}"), self.refresh(store_id))
        self._bg(work)
