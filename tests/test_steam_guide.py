"""TV mode warns when Steam also reacts to the Guide button (Big Picture opening with
Cornerplay's menu). Steam writes Controller_CheckGuideButton "0" only once it is turned off."""
from types import SimpleNamespace

from cornerplay.appparts.protonmix import ProtonMixin


def _app(path):
    return SimpleNamespace(stores={"steam": SimpleNamespace(localconfig=lambda: path)})


def _cfg(tmp_path, body):
    p = tmp_path / "localconfig.vdf"
    p.write_text('"UserLocalConfigStore"\n{\n' + body + '}\n')
    return p


def test_default_is_a_clash(tmp_path):
    assert ProtonMixin.steamGuideClash(_app(_cfg(tmp_path, '\t"Deck_GuidedTourVersionSeen"\t\t"1"\n')))


def test_turned_off(tmp_path):
    assert not ProtonMixin.steamGuideClash(_app(_cfg(tmp_path, '\t"Controller_CheckGuideButton"\t\t"0"\n')))


def test_turned_on_again(tmp_path):
    assert ProtonMixin.steamGuideClash(_app(_cfg(tmp_path, '\t"Controller_CheckGuideButton"\t\t"1"\n')))


def test_no_steam(tmp_path):
    assert not ProtonMixin.steamGuideClash(_app(None))
    assert not ProtonMixin.steamGuideClash(_app(tmp_path / "missing.vdf"))
