"""Makes qml/shaders/stage/N.qsb, one for each world, from stage.frag (tools/shaders.sh runs it).

One effect that can draw every world would have to be compiled whole before the first banner shows: a third of a
second of standing still. So each gets its own, with only what that world draws left in it: is(N.0) is answered
here, and what can never happen is taken out. by(N.0), the way in, is left to ask for the few that go with the
world (doors in LiveArt.qml).
"""
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parents[1] / "cornerplay" / "qml"
SOURCE, OUT = HERE / "shaders" / "stage.frag", HERE / "shaders" / "stage"


def closing(s, i):
    """Where the bracket opened at s[i] closes."""
    shut, depth = {"(": ")", "{": "}"}[s[i]], 0
    for j in range(i, len(s)):
        depth += (s[j] == s[i]) - (s[j] == shut)
        if not depth:
            return j
    raise ValueError("a bracket stays open: " + s[i:i + 80])


def split(s, sign):
    """s cut at each sign that is not inside brackets."""
    out, depth, at, i = [], 0, 0, 0
    while i < len(s):
        depth += (s[i] in "([") - (s[i] in ")]")
        if not depth and s.startswith(sign, i):
            out.append(s[at:i])
            i = at = i + len(sign)
        else:
            i += 1
    return [p.strip() for p in [*out, s[at:]]]


def known(cond):
    """A condition with everything that is certain taken out: "true", "false", or what is left to ask."""
    if len(split(cond, "?")) > 1:
        return cond
    ors = []
    for one in split(cond, "||"):
        ands = []
        for a in split(one, "&&"):
            a = {"!true": "false", "!false": "true"}.get(a, a)
            if a.startswith("(") and closing(a, 0) == len(a) - 1:
                inner = known(a[1:-1])
                a = inner if inner in ("true", "false") else f"({inner})"
            ands.append(a)
        one = "false" if "false" in ands else " && ".join(a for a in ands if a != "true") or "true"
        ors.append(one)
    return "true" if "true" in ors else " || ".join(o for o in ors if o != "false") or "false"


def statement(s, i):
    """(the statement that starts at s[i], simplified; where it ends)."""
    while s[i].isspace():
        i += 1
    if s[i] == "{":
        end = closing(s, i)
        return "{" + body(s[i + 1:end]) + "}", end + 1
    if re.match(r"if\s*\(", s[i:]):
        a = s.index("(", i)
        b = closing(s, a)
        cond = known(s[a + 1:b])
        then, end = statement(s, b + 1)
        other, after = "", re.match(r"\s*else\b", s[end:])
        if after:
            other, end = statement(s, end + after.end())
        if cond in ("true", "false"):
            return (then if cond == "true" else other) or ";", end
        return f"if ({cond}) {then}" + (f" else {other}" if other else ""), end
    if re.match(r"for\s*\(", s[i:]):
        b = closing(s, s.index("(", i))
        inner, end = statement(s, b + 1)
        return s[i:b + 1] + " " + inner, end
    end, depth = i, 0
    while s[end] != ";" or depth:
        depth += (s[end] in "({") - (s[end] in ")}")
        end += 1
    return s[i:end + 1], end + 1


def body(s):
    out, i, s = [], 0, s.rstrip()
    while i < len(s):
        one, i = statement(s, i)
        if one not in (";", "{}"):
            out.append(one)
    return "\n" + "\n".join(out) + "\n"


def world(source, n, ways=()):
    """The source of the effect that draws world n and no other, with these ways in (its own, if none are named)."""
    ways = set(ways) or {n}
    s = re.sub(r"//[^\n]*", "", source)
    s = re.sub(r"bool is\(float m\) \{[^}]*\}\n", "", s)
    s = re.sub(r"\bis\((\d+)\.0\)", lambda m: "true" if int(m[1]) == n else "false", s)
    s = re.sub(r"\bby\((\d+)\.0\)", lambda m: "false" if int(m[1]) not in ways else "true" if len(ways) == 1 else m[0], s)
    s = re.sub(r"mod\(mode, 100\.0\) < ([\d.]+)", lambda m: "true" if n < float(m[1]) else "false", s)
    if re.search(r"\bis\(|mod\(mode", s):
        raise ValueError("a world is asked for in a way this tool does not know")
    first = re.search(r"^\w+ \w+\([^)]*\) \{", s, re.M).start()
    head, rest, parts = s[:first], s[first:], []
    while rest.strip():
        a = rest.index("{")
        b = closing(rest, a)
        parts.append((re.search(r"(\w+)\(", rest)[1], rest[:a].strip() + " {" + body(rest[a + 1:b]) + "}\n"))
        rest = rest[b + 1:]
    while True:   # helpers that nobody calls any more
        used = [p for p in parts if p[0] == "main" or any(re.search(rf"\b{p[0]}\(", q[1]) for q in parts if q is not p)]
        if len(used) == len(parts):
            return head + "".join(p[1] for p in parts)
        parts = used


def modes():
    return sorted({int(n) for n in re.findall(r"\bmode: (\d+)", (HERE / "LiveArt.qml").read_text(encoding="utf-8"))})


def doors():
    """The ways in for each world, by number."""
    qml = (HERE / "LiveArt.qml").read_text(encoding="utf-8")
    number = {name: int(n) for name, n in re.findall(r"\b(\w+):\s+\{ mode: (\d+)", qml)}
    block = re.search(r"property var doors: \(\{(.*?)\}\)", qml, re.S)[1]
    return {number[name]: [number[w] for w in re.findall(r"\w+", ways)] for name, ways in re.findall(r"(\w+):\s*\[([^]]*)\]", block)}


def stamp():
    """What the effects were made from: the source, and which ways in go with which world."""
    return hashlib.sha256(SOURCE.read_bytes() + repr(sorted(doors().items())).encode()).hexdigest()


def main():
    qsb, source = os.environ.get("QSB", "/usr/lib/qt6/bin/qsb"), SOURCE.read_text(encoding="utf-8")
    ways = doors()
    with tempfile.TemporaryDirectory() as tmp:
        def make(n):
            f = Path(tmp) / f"{n}.frag"
            f.write_text(world(source, n, ways.get(n, ())), encoding="utf-8")
            subprocess.run([qsb, "--qsbversion", "64", "--glsl", "100 es,120,150,300 es", "--hlsl", "50", "-o", f.with_suffix(".qsb"), f], check=True)
        with ThreadPoolExecutor(4) as pool:
            list(pool.map(make, modes()))
        OUT.mkdir(exist_ok=True)
        for old in OUT.glob("*.qsb"):
            old.unlink()
        for f in Path(tmp).glob("*.qsb"):
            shutil.copyfile(f, OUT / f.name)
    (OUT / "made-from").write_text(stamp() + "\n", encoding="utf-8")


if __name__ == "__main__":
    sys.exit(main())
