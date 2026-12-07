"""The file lists inside Bethesda archives, for mods.conflicts: .bsa (Oblivion, Skyrim LE and SE,
versions 103 to 105) and .ba2 (Fallout 4, Starfield; general and texture archives).

Only the names are read, never the data, so a big texture archive costs a few kilobytes. A file
that is not an archive of these kinds (or is cut short) gives an empty list, never an error.
"""
import struct

MAX_FILES = 500_000


def _bsa(f):
    head = f.read(36)
    if len(head) < 36:
        return []
    _magic, version, offset, flags, folders, files, _fnl, _filenl = struct.unpack("<4sIIIIIII", head[:32])
    if version not in (103, 104, 105) or files > MAX_FILES or folders > MAX_FILES:
        return []
    if not flags & 1 or not flags & 2:  # no folder or file names stored: nothing to compare
        return []
    rec = 24 if version == 105 else 16
    f.seek(offset)
    counts = []
    for _ in range(folders):
        r = f.read(rec)
        if len(r) < rec:
            return []
        counts.append(struct.unpack_from("<I", r, 8)[0])
    dirs = []
    for n in counts:
        ln = f.read(1)
        if not ln:
            return []
        name = f.read(ln[0]).rstrip(b"\0").decode("latin-1")
        dirs.append((name, n))
        f.seek(16 * n, 1)  # the file records: hashes, sizes, offsets
    raw = f.read(_filenl)
    names = raw.split(b"\0")
    out, i = [], 0
    for d, n in dirs:
        for _ in range(n):
            if i >= len(names):
                return out
            out.append((d + "\\" + names[i].decode("latin-1")) if d else names[i].decode("latin-1"))
            i += 1
    return out


def _ba2(f):
    head = f.read(24)
    if len(head) < 24:
        return []
    _magic, _version, _kind, files, table = struct.unpack("<4sI4sIQ", head)
    if files > MAX_FILES or not table:
        return []
    f.seek(table)
    out = []
    for _ in range(files):
        ln = f.read(2)
        if len(ln) < 2:
            break
        n = struct.unpack("<H", ln)[0]
        out.append(f.read(n).decode("utf-8", "replace"))
    return out


def names(path):
    """The paths inside an archive, lower case with "/" ("textures/armor/x.dds"), or []."""
    try:
        with open(path, "rb") as f:
            magic = f.read(4)
            f.seek(0)
            got = _bsa(f) if magic == b"BSA\0" else _ba2(f) if magic == b"BTDX" else []
    except (OSError, struct.error, ValueError):
        return []
    return [n.replace("\\", "/").lower().lstrip("/") for n in got if n]
