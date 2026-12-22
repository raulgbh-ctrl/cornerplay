"""What makes one game's stage unlike any other's: its world (themes.WORLDS), an emblem, how that moves, three
more things that belong to it, how fast everything goes and where things stand.

A game says itself what it is about: the words of its title and description, and its tags, are looked for among the
names of three thousand shapes (emblems.zip, from game-icons.net). identities.txt says it for games whose words
mislead. No two games of a library get the same emblem. What was found is kept (identities.json), so a game looks
the same on every visit; its options can choose another world or emblem.
"""
import json
import re
import threading
import unicodedata
import zipfile
import zlib
from functools import lru_cache
from pathlib import Path
from urllib.parse import quote

from .config import DATA_DIR

HERE = Path(__file__).parent
KEPT = DATA_DIR / "identities.json"
VERSION = 1
MOVES = ("rise", "fall", "drift", "orbit", "swing", "tumble", "pulse", "swarm")
_lock = threading.RLock()

# How the emblem moves when nothing says so: as things do in that world.
WAYS = {"rise": "hell ash magic nuclear farm garden horde kitchen jungle vampire", "fall": "snow blossom storm fallen heist war cards noir", "drift": "sea skies stars sand forest cave rain speed torn wash map",
        "orbit": "hud planet airlock abyss steam mech slats blueprint", "swing": "lantern pirate siege north manor clues ink frame myth tomb", "tumble": "pals blocks toys dots arena loot school pixels rays shards fiesta",
        "pulse": "glitch hero dread tape saber music cinema", "swarm": ""}
# Steam's tags that say how fast a game is (over 1) or how calm.
PACE = {19: 1.08, 1774: 1.12, 1663: 1.1, 699: 1.25, 4777: 1.2, 4885: 1.25, 1775: 1.06, 1646: 1.15, 4255: 1.15, 1734: 1.2, 3877: 1.15, 4150: 1.0,
        1654: .8, 97376: .75, 5900: .8, 1664: .85, 9: .88, 1741: .85, 4166: .92, 1721: .8, 7702: .85, 3799: .8, 87918: .8, 12472: .88, 1742: .95}
# Words that name a shape but not what a game is about, and shapes' words that mean something else in a description.
IDLE = set("""the and with for from your you are all one two three four five six seven new old game games play player players time times world worlds hand hands head heads face man men up down out open big small full half
    point points set team action look turn way make take fast slow hard light heavy dark black white red blue green gold golden silver top left right end start first last long short run running walk fall falling break breaking
    broken control box boxes level levels line lines free form body power energy impact strike double triple single thrown throwing explosion shot target ring rings shape star stars block mask wing field ground wall round
    spring rank select private self share save saves read page key keys card hidden choice journey experience unique original classic remastered complete edition definitive enhanced deluxe pay buy sell swap story person
    crossed flying flaming burning crowned winged spiked iron steel metal stone wood wooden fire water ice air earth shield sword bolt armor cut cross sharp plain flat tall high low hot cold deep back front side
    life death dead hearts heart mind eye eyes soul souls love sound hit kick punch slash bash rush push pull move stack pile cluster burst blast wave spark flame shining glowing floating rolling spinning striking
    interlaced surrounded divided nested discover build building fight fighting strong master human evil hell magic help ally trade join idea info record history target targets contract private general major quick
    battle command conquest resources return trail track tracks stage scale match lead land bright clear cover crush drop drops drive engine gate guard hold house jump kind lock machine mine model order party path piece place
    plan print rally roll shadow shop sign sing smart smash spread stand step stop storm string strength support table talk test think throw thrust tie token tower trap trick trip wound warning vision visible invisible
    clear uncertainty conversation discussion inspiration progression relationship duration distraction confrontation unlocking upgrade upgrades choice load on off as in of to at by a an is it be well giant road present character south north east west america korea africa asia korean american grand bed dog-days harmony bull park bench dark-squad digital glowing private echo
    can will has have his her their they who what when where how why not but than then into onto over under after before only every each any some more most many much few such own other another same very just still even ever never
    set sets setting cooking-glove survive surviving destroy save saving choose collect customize create creating craft crafting unlock learn earn win lose lost find finding seek chase escape explore exploring exploration adventure
    friends friend family people crew member members player-base online multiplayer single coop mode modes edition studio award winning award-winning simulator simulation tycoon strategy tactical tactics action-packed epic story-driven
    skills skill abilities ability class classes experience features feature content access early demo free cost price value total sum mass mob tick tap bow belt spill leak flood sink swap split square circle triangle diamond pearl
    crystal ray beam orb bubble bubbles egg shell claw claws fang tail horn tooth bone bones skull skeleton blood wounds hat coat dress shirt boot boots glove gloves cloak hood outfit weapon weapons knife knives gun guns
    rifle pistol bullet bullets bomb bombs missile missiles rocket-launcher laser smoke dust fog cloud rain storm wind lightning thunder sunset sunrise night day morning year years week hour minute minutes second seconds""".split())
# What people write, and the shape that is meant.
MEANT = {"detective": "magnifying-glass", "investigation": "magnifying-glass", "investigate": "magnifying-glass", "samurai": "samurai-helmet", "ninja": "ninja-head", "zombies": "shambling-zombie", "undead": "raise-skeleton", "vampires": "vampire-dracula",
         "space": "ringed-planet", "galaxy": "galaxy", "spaceship": "spaceship", "car": "race-car", "cars": "race-car", "racing": "race-car", "train": "steam-locomotive", "trains": "steam-locomotive", "plane": "airplane", "planes": "airplane",
         "submarine": "submarine", "underwater": "scuba-mask", "farm": "farm-tractor", "crops": "wheat", "cooking": "cooking-pot", "restaurant": "chef-toque", "knight": "visored-helm", "knights": "visored-helm", "dungeon": "dungeon-gate",
         "dungeons": "dungeon-gate", "wizard": "wizard-staff", "witch": "witch-flight", "witches": "witch-flight", "spells": "spell-book", "demons": "horned-skull", "demon": "daemon-skull", "ghosts": "ghost", "haunted": "spooky-house",
         "mansion": "spooky-house", "cowboy": "cowboy-boot", "cowboys": "cowboy-boot", "outlaw": "revolver", "robots": "vintage-robot", "robot": "robot-golem", "mech": "battle-mech", "mechs": "battle-mech", "hacker": "circuitry", "hacking": "circuitry",
         "alien": "alien-skull", "aliens": "ufo", "football": "soccer-ball", "soccer": "soccer-ball", "tennis": "tennis-racket", "basketball": "basketball-ball", "music": "musical-notes", "rhythm": "drum", "guitar": "guitar", "cats": "cat",
         "dogs": "sitting-dog", "dinosaurs": "dinosaur-rex", "dragons": "dragon-head", "kingdom": "castle", "kingdoms": "castle", "city": "modern-city", "cities": "modern-city", "soldiers": "helmet-head-shot", "trenches": "trench-assault",
         "sniper": "crosshair", "puzzle": "jigsaw-piece", "puzzles": "jigsaw-piece", "dream": "dream-catcher", "dreams": "dream-catcher", "nightmare": "evil-moon", "island": "island", "viking": "viking-helmet", "vikings": "viking-helmet",
         "climb": "mountain-climbing", "climbing": "mountain-climbing", "mountain": "mountains", "thief": "robber-mask", "heist": "robber-mask", "mafia": "fedora", "wasteland": "gas-mask", "radiation": "radioactive", "nuclear": "nuclear-bomb",
         "ocean": "big-wave", "sea": "sailboat", "ship": "galleon", "pirates": "pirate-flag", "insects": "ant", "chess": "chess-king", "poker": "poker-hand", "dice": "rolling-dices", "tanks": "battle-tank", "desert": "cactus", "snow": "snowflake-2",
         "frozen": "snowflake-1", "forest": "forest", "flowers": "flowers", "garden": "flower-pot", "egypt": "egyptian-sphinx", "greek": "greek-temple", "gods": "zeus-sword", "witchcraft": "cauldron", "alchemy": "bubbling-flask",
         "hospital": "hospital-cross", "doctor": "doctor-face", "prison": "handcuffs", "golf": "golf-flag", "fishing": "fishing-pole", "hunting": "hunting-horn", "skateboard": "skateboard", "boxing": "boxing-glove", "superhero": "cape"}


# Said of so many games that they tell nothing about one.
BLAND = {"jigsaw-piece", "puzzle", "puzzle-piece", "run", "walk", "rogue", "burn", "despair", "shadow-grasp", "rank-3", "new-shoot", "musical-notes", "joystick", "gamepad", "crosshair", "stairs", "cube", "cubes", "help", "speech"}


def plain(title):
    """A title as it is compared: small letters, no accents, no marks."""
    t = re.sub(r"['’`]", " ", re.sub("[™®©]", " ", title.lower()))
    t = "".join(c for c in unicodedata.normalize("NFKD", t) if not unicodedata.combining(c))
    return re.sub(r"[\W_]+", " ", unicodedata.normalize("NFC", t)).strip()


@lru_cache(1)
def _table():
    out = {}
    for line in (HERE / "identities.txt").read_text(encoding="utf-8").splitlines():
        if line.startswith(("#", "spare ", "iconic:")) or ":" not in line:
            continue
        world, rest = line.split(":", 1)
        for one in rest.split(";"):
            name, what = one.split(" = ")
            emblem, moves = what.split()
            out[name.strip()] = (world.strip(), emblem, moves)
    return out


@lru_cache(1)
def _spare():
    lines = (line[6:].split(":", 1) for line in (HERE / "identities.txt").read_text(encoding="utf-8").splitlines() if line.startswith("spare "))
    return {world: names.split() for world, names in lines}


@lru_cache(1)
def _iconic():
    """The games that open the way their world does, and no other way."""
    lines = (line[7:].split(";") for line in (HERE / "identities.txt").read_text(encoding="utf-8").splitlines() if line.startswith("iconic:"))
    return frozenset(t.strip() for line in lines for t in line)


@lru_cache(4096)
def _named(title):
    """The name in identities.txt that this title begins with, or ""."""
    words, table = plain(title).split(" "), _table()
    return next((name for n in range(len(words), 0, -1) if (name := " ".join(words[:n])) in table), "")


def by_hand(title):
    """(world, emblem, moves) of a game in identities.txt, or None."""
    return _table().get(_named(title))


def _way(title):
    """Which of the ways into its world is this game's (doors in LiveArt.qml): 0, the first, for the iconic ones."""
    return 0 if _named(title) in _iconic() else zlib.crc32(plain(title).encode()) >> 5 & 1023


@lru_cache(1)
def _drawings():
    """emblems.zip, kept open: finding its 3874 shapes again for every picture held up the window for 6 ms each time."""
    return zipfile.ZipFile(HERE / "emblems.zip")


@lru_cache(1)
def _shapes():
    """Every emblem's name, and the words that lead to it."""
    names = tuple(_drawings().namelist())
    lead = {}
    for name in names:
        for w in name.split("-"):
            if len(w) > 2 and w not in IDLE and not w.isdigit():
                lead.setdefault(w, []).append(name)
    return frozenset(names), lead


def _scores(title, text, tags):
    """How well each shape goes with what is said about a game."""
    names, lead = _shapes()
    first = re.split(r"[.!?]\s", text, maxsplit=1)[0]
    score = {}
    for part, worth in ((title, 3), (" ".join(tags), 1.1), (first, 1.3), (text[len(first):1500], .6)):
        words = plain(part).split()
        said = set(words)
        for at, w in enumerate(dict.fromkeys(words)):
            here = worth * (1 - min(.4, at * .01))
            if w in MEANT:
                score[MEANT[w]] = score.get(MEANT[w], 0) + here * 1.3
            one = w if w in lead else w[:-1] if w.endswith("s") and w[:-1] in lead else ""
            for name in lead.get(one, ()):
                parts = name.split("-")
                both = sum(p in said or p + "s" in said for p in parts) / len(parts)     # "cat" is a cat before it is a cat's mask
                score[name] = score.get(name, 0) + here * both ** 3 / len(lead[one]) ** .15
    return {n: s for n, s in score.items() if n in names}


def _best(title, text, tags, taken):
    return max(((s, n) for n, s in _scores(title, text, tags).items() if n not in taken), default=(0, ""))


def _props(title, world, tags, text, emblem):
    """Three more shapes that belong to a game, beside its emblem: what else it speaks of, then what is found in its world."""
    out, used = [], set(emblem.split("-"))

    def take(name):
        words = {w for w in name.split("-") if len(w) > 2}
        if len(out) < 3 and name in _shapes()[0] and name not in BLAND and not words & used:
            out.append(name)
            used.update(words)
    for s, n in sorted(((s, n) for n, s in _scores(title, text, tags).items() if s >= .8), reverse=True)[:12]:
        if len(out) < 2:      # one at least is the world's
            take(n)
    pool = sorted({*_spare().get(world, ()), *(e for w, e, _m in _table().values() if w == world)}) or sorted(_shapes()[0])
    at = zlib.crc32(plain(title).encode()) >> 3
    for k in range(len(pool)):
        take(pool[(at + k * 7) % len(pool)] if len(pool) % 7 else pool[(at + k) % len(pool)])
    return out


def _of_world(world, title, taken):
    """An emblem that suits the world, for a game that says nothing: another one for every title."""
    names, _lead = _shapes()
    turn = zlib.crc32(plain(title).encode())
    # first the spare ones, then those of the games it could have been
    for pool in (_spare().get(world, ()), sorted({e for w, e, _m in _table().values() if w == world})):
        for k in range(len(pool)):
            name = pool[(turn + k) % len(pool)]
            if name in names and name not in taken:
                return name
    rest = sorted(names - set(taken)) or sorted(names)
    return rest[turn % len(rest)]


def make(title, world, tags=(), names=(), text="", taken=()):
    """A game's identity, from what it says about itself. taken: the emblems other games have."""
    seed = zlib.crc32(plain(title).encode())
    hand = by_hand(title)
    if hand:
        emblem, moves = hand[1:]
    else:
        good, emblem = _best(title, text, names, taken)
        if good < .9:
            emblem = _of_world(world, title, taken)
        usual = next((m for m, ws in WAYS.items() if world in ws.split()), "")
        moves = usual if usual and seed % 3 else MOVES[(seed >> 4) % 7]
    top = max((n for _t, n in tags), default=0)
    pace = 1.0
    for tag, votes in tags:
        if tag in PACE and top:
            pace *= 1 + (PACE[tag] - 1) * votes / top
    return {"emblem": emblem, "moves": moves, "pace": round(max(.65, min(1.4, pace * (.94 + .12 * (seed >> 9 & 255) / 255))), 3), "seed": (seed >> 17) % 997, "hand": bool(hand), "world": world, "way": _way(title),
            "props": _props(title, world, names, text, emblem)}


@lru_cache(128)
def picture(*emblems):
    """The emblem (or several, side by side) in white, as a picture QML can load; "" when there is none by that name."""
    try:
        paths = [_drawings().read(e).decode() for e in emblems]
    except (KeyError, OSError):
        return ""
    drawn = "".join(f'<path fill="#fff" transform="translate({584 * k})" d="{p}"/>' for k, p in enumerate(paths))
    return "data:image/svg+xml;utf8," + quote(f'<svg xmlns="http://www.w3.org/2000/svg" width="{256 * len(paths)}" height="256" viewBox="-36 -36 {584 * len(paths)} 584">{drawn}</svg>')


# --- kept, so that a game looks the same on every visit ----------------------------------------------
_kept = None


def _all():
    global _kept
    if _kept is None:
        try:
            got = json.loads(KEPT.read_text(encoding="utf-8"))
            _kept = {k: v for k, v in got["games"].items() if isinstance(v, dict) and v.get("moves") in MOVES and {"emblem", "pace", "seed"} <= v.keys()} if got.get("version") == VERSION else {}
        except (OSError, ValueError, KeyError, TypeError, AttributeError):
            _kept = {}
    return _kept


def _write():
    try:
        KEPT.parent.mkdir(parents=True, exist_ok=True)
        tmp = KEPT.with_suffix(".tmp")
        tmp.write_text(json.dumps({"version": VERSION, "games": _kept}, ensure_ascii=False, indent=0), encoding="utf-8")
        tmp.replace(KEPT)
    except OSError:
        pass   # a full disk: it is chosen again next time


def _others(at, library):
    """The emblems that are gone: those kept for other games, and those the table has for the rest of the library."""
    return {v["emblem"] for k, v in _all().items() if k != at} | {hand[1] for t in library if plain(t) != at and (hand := by_hand(t))}


def of(title, world, tags=(), names=(), text="", sure=True, library=()):
    """The identity of this game, the same on every visit. sure: False while its description is still on its way (not kept then).
    library: the titles of all games."""
    with _lock:
        kept, at = _all(), plain(title)
        got, hand = kept.get(at), by_hand(title)
        if got and (got.get("own") or (hand and got["emblem"] == hand[1] and got["moves"] == hand[2]) or (not hand and not got.get("hand"))):
            if got.get("world") != world or not {"props", "way"} <= got.keys():      # it has moved to another world, or was chosen before there were any
                got.update(props=_props(title, world, names, text, got["emblem"]), way=_way(title), world=world)
                if sure:
                    _write()
            return got
        new = make(title, world, tags, names, text, () if hand else _others(at, library))
        if sure:
            kept[at] = new
            _write()
        return new


def another(title, world, tags=(), names=(), text="", library=()):
    """Another emblem for this game, asked for in its options; it stays."""
    with _lock:
        kept, at = _all(), plain(title)
        old = {**make(title, world, tags, names, text), **kept.get(at, {})}
        tried = [*old.get("tried", []), old["emblem"]][-40:]
        taken = _others(at, library) | set(tried)
        good, emblem = _best(title, text, names, taken)
        kept[at] = dict(old, emblem=emblem if good >= .4 else _of_world(world, title, taken), own=True, tried=tried)
        _write()
        return kept[at]


def reset(title):
    """Back to what the game itself says."""
    with _lock:
        if _all().pop(plain(title), None) is not None:
            _write()


def wear(facts, who):
    """themes.dress()'s facts with the identity in it, as the stage wants it."""
    if not who:
        return facts
    return dict(facts, emblem=picture(who["emblem"]), emblemName=who["emblem"], props=picture(*who["props"]), propList=[picture(p) for p in who["props"]], moves=MOVES.index(who["moves"]), pace=who["pace"], seed=who["seed"], way=who["way"])
