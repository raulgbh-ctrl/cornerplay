import struct

from cornerplay import bsa, mods


def _bsa(path, version, folders):
    """A minimal BSA with names (the data itself is not needed)."""
    rec = 24 if version == 105 else 16
    files = [(d, n) for d, ns in folders.items() for n in ns]
    fnames = b"".join(n.encode() + b"\0" for _, n in files)
    out = bytearray(struct.pack("<4sIIIIIIIHH", b"BSA\0", version, 36, 3, len(folders), len(files), 0, len(fnames), 0, 0))
    for d, ns in folders.items():
        out += struct.pack("<QI", 0, len(ns)) + (b"\0" * (rec - 12))
    for d, ns in folders.items():
        out += bytes([len(d) + 1]) + d.encode() + b"\0" + b"\0" * 16 * len(ns)
    out += fnames
    path.write_bytes(bytes(out))


def _ba2(path, names):
    table = 24
    body = b"".join(struct.pack("<H", len(n)) + n.encode() for n in names)
    path.write_bytes(struct.pack("<4sI4sIQ", b"BTDX", 1, b"GNRL", len(names), table) + body)


def test_reads_bsa_and_ba2_names(tmp_path):
    for v in (104, 105):
        _bsa(tmp_path / f"a{v}.bsa", v, {"textures\\armor": ["Iron.dds", "steel.dds"], "meshes": ["x.nif"]})
        assert bsa.names(tmp_path / f"a{v}.bsa") == ["textures/armor/iron.dds", "textures/armor/steel.dds", "meshes/x.nif"]
    _ba2(tmp_path / "b.ba2", ["Textures\\Power.dds", "Meshes\\a.nif"])
    assert bsa.names(tmp_path / "b.ba2") == ["textures/power.dds", "meshes/a.nif"]
    (tmp_path / "junk.bsa").write_bytes(b"BSA\0\x01")
    assert bsa.names(tmp_path / "junk.bsa") == [] and bsa.names(tmp_path / "missing.bsa") == []


def test_archive_against_loose_file_is_a_conflict():
    gid = "skyrimspecialedition"
    a = mods._staging(gid, "a") / "Data"
    a.mkdir(parents=True)
    _bsa(a / "A.bsa", 105, {"textures\\armor": ["iron.dds"]})
    b = mods._staging(gid, "b") / "Data" / "textures" / "armor"
    b.mkdir(parents=True)
    (b / "Iron.dds").write_bytes(b"x")
    s = mods.load(gid)
    s["mods"] = {"a": {"name": "A"}, "b": {"name": "B"}}
    s["profiles"][s["profile"]] = ["a", "b"]
    mods.save(gid, s)
    assert mods.conflicts(gid)["b"]["wins"] == {"a": 1}
