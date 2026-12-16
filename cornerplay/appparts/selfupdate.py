"""Cornerplay itself: what is new, its own updates, the tray and starting with the PC, and
the Flatpak's import of the regular install's library.

A part of app.AioLaunch (see appparts/__init__.py)."""
import os
import time
from pathlib import Path

from PySide6.QtCore import QProcess, QTimer, Property, Signal, Slot
from PySide6.QtGui import QGuiApplication


import sys

from .. import backup, host, hostimport, updates
from .. import __version__
from ..config import settings
from ..net import redact
from ..osinfo import python_argv
from ..appcore import _t
from .signals import SharedSignals




class SelfMixin:

    @Slot(result="QVariantList")
    def whatsNew(self):
        """The notes of every version since the one last seen ([] on a fresh install or none new)."""
        from .. import whatsnew
        return whatsnew.pending()[:3]

    @Slot()
    def whatsNewSeen(self):
        from .. import whatsnew
        whatsnew.mark_seen()

    # --- Cornerplay's own updates ---------------------------------------------
    _update = {}
    _updating = False

    def _check_update(self, force=False):
        if self._update_timer is None and not self.demo:  # left open (in the tray) for days: look again hourly
            self._update_timer = QTimer(self)
            self._update_timer.setInterval(3600 * 1000)
            self._update_timer.timeout.connect(lambda: self._check_update())
            self._update_timer.start()
        if self.demo or not (force or settings.get("update_check")) or self._update.get("installed"):
            return
        mode = updates.mode()
        if mode == "package":
            if force:
                self.toast.emit(_t("Your package manager keeps Cornerplay up to date"))
            return
        if mode == "git" and not force and time.time() - self._git_checked < updates.TTL:
            return

        def work():
            if mode == "git":
                self._git_checked = time.time()
                info = updates.git_latest()
            else:
                info = updates.latest(force)  # a Flatpak from Flathub gets {} here: Flatpak updates it

            def apply():
                if info is None:  # GitHub could not be asked: keep any offer already showing
                    if force:
                        self.toast.emit(_t("Could not reach GitHub to check for a new Cornerplay"))
                    return
                self._update = info
                self.updateChanged.emit()
                if force and not info:
                    self.toast.emit(_t("You have the newest Cornerplay") + f" ({__version__})")
            return apply
        self._bg(work)

    _git_checked = 0.0
    _update_timer = None

    @Slot()
    def checkAppUpdate(self):
        """Settings > Advanced > Check now."""
        self.toast.emit(_t("Checking for a new Cornerplay…"))
        self._check_update(force=True)

    updateMode = Property(str, lambda s: updates.mode(), constant=True)
    appVersion = Property(str, lambda s: __version__, constant=True)

    appUpdate = Property("QVariantMap", lambda s: dict(s._update, busy=s._updating), notify=SharedSignals.updateChanged)

    @Slot()
    def installUpdate(self):
        """Download the new installer and run it (no root: --no-system); then offer a restart."""
        if self._demo_refuses():
            return
        info = self._update
        if not (info.get("asset") or info.get("kind") == "git") or self._updating:  # a git copy has no download
            return
        self._updating = True
        self.updateChanged.emit()
        try:  # the settings as they were, for Settings > Back up > Undo the last update's settings
            backup.before_update(info.get("version") or "new")
        except (OSError, ValueError) as e:
            self.toast.emit(_t("Settings were not backed up before the update: %1").replace("%1", str(e)))

        if info.get("kind") == "git":
            # Edits of your own in the folder are fine: git pulls around them and refuses only
            # when the new commits touch the same files (then its own words say which).
            p = QProcess(self)

            def pulled(code, _s):
                err = bytes(p.readAllStandardError()).decode(errors="replace").strip()
                if code and err:
                    self._updating = False
                    self.updateChanged.emit()
                    clash = [ln.strip() for ln in err.splitlines() if ln.startswith("\t")]  # git lists the files tab-indented
                    why = (_t("your own edits to %1 are in the way").replace("%1", ", ".join(clash[:3])) if clash
                           else err.splitlines()[0].removeprefix("error: ").removeprefix("fatal: "))
                    self.toast.emit(_t("The update did not install: %1").replace("%1", why[:200]))
                    return
                self._update_done(code, info["version"])
            p.finished.connect(pulled)
            argv = updates.git_pull_argv()
            p.start(argv[0], argv[1:])
            self._update_proc = p
            return

        def work():
            try:
                path = updates.download(info["asset"], info.get("sha256", ""), info.get("version", ""))
            except Exception as e:
                def failed(msg=redact(e)):
                    self._updating = False
                    self.updateChanged.emit()
                    self.toast.emit(f"The update was not installed: {msg}")
                return failed

            def run():
                p = QProcess(self)
                p.finished.connect(lambda code, _s: self._update_done(code, info["version"]))
                if info.get("kind") == "windows":
                    # The installer replaces Cornerplay's files, so Cornerplay steps out of its way;
                    # the installer starts the new version when it is done.
                    self._updating = False
                    QProcess.startDetached(str(path), ["/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/relaunch=yes"])
                    self.toast.emit(f"Installing Cornerplay {info['version']}: it opens again in a moment")
                    from PySide6.QtCore import QTimer
                    QTimer.singleShot(1500, QGuiApplication.quit)
                    return
                if info.get("kind") == "flatpak":
                    cmd = updates.install_flatpak_argv(path)  # the host's flatpak installs it over this one
                    p.start(cmd[0], cmd[1:])
                else:
                    p.start("sh", [str(path), "--yes", "--no-system"])
                self._update_proc = p
            return run
        self._bg(work)

    def _update_done(self, code, version):
        self._updating = False
        if code == 0:
            self._update = {"version": version, "installed": True}
            self.toast.emit(f"Cornerplay {version} is installed. Restart to use it.")
        else:
            self.toast.emit("The update did not install; try again, or download it from GitHub")
        self.updateChanged.emit()

    @Slot()
    def restartApp(self):
        args = [a for a in sys.argv[1:] if a == "--tv"]
        if host.IN_FLATPAK:
            # A new start of the Flatpak, from the host: it runs the newest installed version
            # (after an update), where a start from inside this sandbox would run this one again.
            cmd = host.argv(["flatpak", "run", host.APP_ID, *args])
            QProcess.startDetached(cmd[0], cmd[1:])
            QGuiApplication.quit()
            return
        from ..osinfo import FROZEN
        if FROZEN:  # the Windows build: Cornerplay.exe again
            QProcess.startDetached(sys.executable, args)
            QGuiApplication.quit()
            return
        # The launcher the installer wrote knows where the new copy and its Python live.
        import shutil
        launcher = shutil.which("cornerplay") or str(Path.home() / ".local/bin/cornerplay")
        args = [a for a in sys.argv[1:] if a == "--tv"]
        if os.path.exists(launcher):
            QProcess.startDetached(launcher, args)
        else:
            _argv = python_argv("cornerplay", *args)
            QProcess.startDetached(_argv[0], _argv[1:])
        QGuiApplication.quit()

    # --- the tray and starting with the PC (tray.py) ---------------------------------
    tray = None  # set by tray.Tray

    trayAvailable = Property(bool, lambda s: bool(s.tray and s.tray.available), constant=True)

    @Slot(result=bool)
    def keepInTray(self):
        """Closing the window: stay in the tray instead of quitting."""
        return bool(self.tray and self.tray.keep_on_close())

    @Slot(bool)
    def setStartWithPc(self, on):
        from .. import tray as tray_mod
        err = tray_mod.set_autostart(on)
        if err:
            self.toast.emit(f"Could not change starting with the PC: {err}")
            return
        settings.set("start_with_pc", bool(on))
        self.settingsChanged.emit()
        self.toast.emit("Cornerplay starts in the tray when you log in" if on else "Cornerplay no longer starts with the PC")

    @Slot()
    def dismissUpdate(self):
        self._update = {}
        self.updateChanged.emit()

    # --- the Flatpak: bring the regular install's library over ---------------------
    hostImportChanged = Signal()
    _host_import = {}
    _host_import_checked = False

    def _check_host_import(self):
        """Once per start, in the Flatpak: has the regular install been used on this PC?"""
        if self.demo or not host.IN_FLATPAK or self._host_import_checked:
            return
        self._host_import_checked = True

        def work():
            offer = hostimport.available()
            return lambda: (setattr(self, "_host_import", {"offer": offer}), self.hostImportChanged.emit())
        self._bg(work)

    inFlatpak = Property(bool, lambda s: host.IN_FLATPAK, constant=True)
    # Windows: games run natively, so Proton, gamescope, MangoHud and the other Linux tools are hidden.
    onWindows = Property(bool, lambda s: __import__("cornerplay.osinfo", fromlist=["WINDOWS"]).WINDOWS, constant=True)
    # Started as the whole session from the login screen (cornerplay/session/cornerplay-session).
    inSession = Property(bool, lambda s: os.environ.get("CORNERPLAY_SESSION") == "1", constant=True)
    hostImport = Property("QVariantMap", lambda s: dict(s._host_import), notify=hostImportChanged)

    @Slot()
    def importFromHost(self):
        """Copy the regular install's settings, sign-ins and library into the Flatpak, then restart."""
        if self._demo_refuses() or not host.IN_FLATPAK or self._host_import.get("busy"):
            return
        self._host_import = {"busy": True}
        self.hostImportChanged.emit()

        def work():
            try:
                hostimport.run()
            except RuntimeError as e:
                def failed(msg=redact(e)):
                    self._host_import = {}
                    self.hostImportChanged.emit()
                    self.toast.emit(f"Nothing was brought over: {msg}")
                return failed

            def done():
                self.toast.emit("Your library, settings and sign-ins are here. Cornerplay restarts to load them…")
                QTimer.singleShot(1500, self.restartApp)
            return done
        self._bg(work)

    @Slot()
    def dismissHostImport(self):
        hostimport.dismiss()
        self._host_import = {}
        self.hostImportChanged.emit()
