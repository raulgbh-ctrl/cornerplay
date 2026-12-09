"""comet: an open-source stand-in for GOG Galaxy's background service (github.com/imLinguin/comet,
Apache-2.0, the one Heroic uses). A GOG game built with the Galaxy SDK talks to it on
127.0.0.1:9977 for achievements, stats and leaderboards; without Galaxy or comet running the
game cannot unlock anything. session.py starts comet beside each GOG game (Linux) and stops it
when the game closes.

- The binary and the dummy service are one pinned release, checked against the sha256 GitHub
  publishes for each file (ASSETS); fetch() downloads them once.
- comet reads the GOG sign-in itself (--from-heroic): it looks for heroic/gog_store/auth.json
  under $XDG_CONFIG_PATH, the same layout as Cornerplay's gog_auth.json. auth_view() is a
  private folder where that path links to Cornerplay's file, so no token is ever on a command
  line.
- A Windows game under Proton looks for Galaxy's "GalaxyCommunication" service first, and gives
  up without it. comet's dummy service stands in: install_service_argv() registers it in the
  game's prefix (once per prefix; service_installed() tells).
"""
import os
import platform
import zipfile
from pathlib import Path

from .config import DATA_DIR

VERSION = "0.4.1"
BASE = f"https://github.com/imLinguin/comet/releases/download/v{VERSION}/"
ASSETS = {  # machine -> (file, sha256), from the release's published digests
    "x86_64": ("comet-x86_64-unknown-linux-gnu", "868dd0b510f2c1c63a524b8e0466dd92bb2aecdb697217a690bf9effd04d3a5a"),
    "aarch64": ("comet-aarch64-unknown-linux-gnu", "33c52a7f4747e4e3340b1de955683679e33d01ba1a4fd2f9d79d7eb4dc229fc8"),
}
SERVICE = ("dummy-service.zip", "e89e837fb33d11e4757fe4ff46255ea35d95e1ed32750ef804a28bee8ef7de53")
HOME = DATA_DIR / "comet"
FOLDER = HOME / VERSION
REDISTS = Path("drive_c/ProgramData/GOG.com/Galaxy/redists")  # where the service's .exe lands in a prefix


def _asset():
    if os.name == "nt":
        return None  # Windows: GOG Galaxy itself, or the game runs without it
    return ASSETS.get(platform.machine().lower().replace("amd64", "x86_64").replace("arm64", "aarch64"))


def supported() -> bool:
    return _asset() is not None


def binary():
    """comet's path when it is here, else None."""
    a = _asset()
    p = FOLDER / "comet" if a else None
    return str(p) if p and p.is_file() and os.access(p, os.X_OK) else None


def service_dir():
    p = FOLDER / "dummy-service"
    return p if (p / "install-dummy-service.bat").is_file() and (p / "GalaxyCommunication.exe").is_file() else None


def ready() -> bool:
    return bool(binary() and service_dir())


def fetch():
    """Download comet and its dummy service (checked), unless they are here. Raises on failure."""
    from .net import download_checked
    a = _asset()
    if not a:
        raise RuntimeError("comet has no build for this PC")
    FOLDER.mkdir(parents=True, exist_ok=True)
    if not binary():
        download_checked(BASE + a[0], FOLDER / "comet", a[1], mode=0o755)
    if not service_dir():
        z = download_checked(BASE + SERVICE[0], FOLDER / SERVICE[0], SERVICE[1])
        out = FOLDER / "dummy-service"
        out.mkdir(exist_ok=True)
        with zipfile.ZipFile(z) as zf:
            for name in ("GalaxyCommunication.exe", "install-dummy-service.bat", "update-permissions.exe"):
                with zf.open(name) as src, open(out / name, "wb") as dst:
                    dst.write(src.read())
        os.unlink(z)
    # Older versions go: one comet at a time.
    for old in HOME.iterdir():
        if old.is_dir() and old.name not in (VERSION, "auth"):
            import shutil
            shutil.rmtree(old, ignore_errors=True)


def auth_view(auth_file) -> str:
    """A folder to give comet as $XDG_CONFIG_PATH: its heroic/gog_store/auth.json is a link to
    Cornerplay's GOG sign-in (auth_file)."""
    root = HOME / "auth"
    link = root / "heroic" / "gog_store" / "auth.json"
    link.parent.mkdir(parents=True, exist_ok=True)
    os.chmod(root, 0o700)
    if not (link.is_symlink() and os.readlink(link) == str(auth_file)):
        try:
            link.unlink()
        except FileNotFoundError:
            pass
        link.symlink_to(auth_file)
    return str(root)


def command(username) -> list:
    """comet for one game: it signs in from auth_view() and quits once the game has gone."""
    return [binary(), "--from-heroic", "--username", username or "Player", "--quit"]


def service_installed(prefix) -> bool:
    return bool(prefix) and (Path(prefix) / REDISTS / "GalaxyCommunication.exe").is_file()


def install_service_argv(run) -> list:
    """The command that registers the dummy service in a prefix: the Wine runner (umu-run or
    wine; the prefix and Proton come from the game's environment) running its .bat."""
    bat = service_dir() / "install-dummy-service.bat"
    return [run, "cmd", "/c", "Z:" + str(bat).replace("/", "\\")]
