"""Signals more than one part of AioLaunch names in a Property's notify: defined once, here,
so each part can say notify=SharedSignals.x (a part cannot see another part's class body)."""
from PySide6.QtCore import Signal


class SharedSignals:
    themeChanged = Signal()
    settingsChanged = Signal()
    storesChanged = Signal()
    epicFreeChanged = Signal()
    humbleShopChanged = Signal()
    updateChanged = Signal()
    wishlistChanged = Signal()
    syncChanged = Signal()
    remoteChanged = Signal()
    gameNightChanged = Signal()
