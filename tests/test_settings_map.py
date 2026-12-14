"""app.settingsMap is a property map: a QML binding on one setting follows that setting (from
the interface or from Python, also from a worker thread), and every key is there from the start."""
import threading

from PySide6.QtCore import QByteArray, QCoreApplication, QUrl
from PySide6.QtGui import QGuiApplication
from PySide6.QtQml import QQmlComponent, QQmlEngine

from cornerplay import app as app_module
from cornerplay.config import DEFAULTS, settings


def _binding(cp, key):
    QGuiApplication.instance() or QGuiApplication([])
    engine = QQmlEngine()
    engine.rootContext().setContextProperty("app", cp)
    comp = QQmlComponent(engine)
    comp.setData(QByteArray(f"import QtQuick\nQtObject {{ property var v: app.settingsMap.{key}; "
                            f"property var w: app.settingsMap[\"{key}\"] }}".encode()), QUrl())
    obj = comp.create()
    assert obj is not None, comp.errorString()
    engine._keep = comp  # the component owns the object: keep it alive
    return engine, obj


def test_a_binding_follows_its_setting():
    cp = app_module.AioLaunch(demo=True)
    engine, obj = _binding(cp, "a11y_motion")
    before = bool(settings.get("a11y_motion"))
    assert obj.property("v") is before and obj.property("w") is before
    cp.setSetting("a11y_motion", not before)              # from the interface
    assert obj.property("v") is (not before)
    settings.set("a11y_motion", before)                   # from Python
    assert obj.property("v") is before
    t = threading.Thread(target=lambda: settings.set("a11y_motion", not before))  # from a worker
    t.start(); t.join()
    QCoreApplication.processEvents()
    assert obj.property("v") is (not before)
    settings.set("a11y_motion", before)


def test_every_key_is_there_from_the_start():
    cp = app_module.AioLaunch(demo=True)
    assert set(cp.settingsMap.keys()) >= set(DEFAULTS)
