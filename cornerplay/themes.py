"""How a game's stage is dressed (qml/shaders/stage.frag draws it): as the place the game happens in. Snow
falls in a frozen world, light ripples in one under the sea, a western is torn, sun-burnt paper.

The place (WORLDS) comes from the tags players gave the game on Steam, whichever store the copy is from, and
from the words of its title and description. A game without a clear one is dressed as the kind of game it is
(TAGS): a puzzle is tiles, a comic is print. One that is nothing in particular keeps the style of its picture
(stage.style). Horror is a mood, not a place: it takes the light away in any of them (GRIM).
"""
import re

# Steam's tag numbers, their names, and how much each says about a game's kind.
TAGS = {
    "dread": {1667: ("Horror", 1), 3978: ("Survival Horror", 1.1), 1721: ("Psychological Horror", 1.1),
        7432: ("Lovecraftian", 1.1), 1659: ("Zombies", 0.8), 4345: ("Gore", 0.3), 4342: ("Dark", 0.3),
        42089: ("Jump Scare", 0.6), 12686: ("Vampires", 0.6), 3952: ("Gothic", 0.6), 9541: ("Demons", 0.5),
        4604: ("Dark Fantasy", 0.4), 10808: ("Supernatural", 0.3), 52406: ("Cult", 0.5), 17015: ("Werewolves", 0.6)},
    "glitch": {4115: ("Cyberpunk", 1.7), 5030: ("Dystopian", 0.5), 5502: ("Hacking", 1), 4137: ("Transhumanism", 0.8),
        4295: ("Futuristic", 0.35), 5752: ("Robots", 0.4), 7926: ("Artificial Intelligence", 0.6),
        61357: ("Electronic Music", 0.4), 5432: ("Programming", 0.8)},
    "hud": {1755: ("Space", 1.1), 3942: ("Sci-fi", 0.8), 16598: ("Space Sim", 1.1), 4291: ("Spaceships", 0.8),
        1673: ("Aliens", 0.7), 4821: ("Mechs", 0.9), 4295: ("Futuristic", 0.4), 6702: ("Mars", 0.9), 15045: ("Flight", 0.6),
        5794: ("Science", 0.4), 4835: ("6DOF", 0.5)},
    "frame": {1684: ("Fantasy", 0.8), 4172: ("Medieval", 0.9), 4604: ("Dark Fantasy", 0.9), 4057: ("Magic", 0.6),
        29482: ("Souls-like", 0.5), 4046: ("Dragons", 0.8), 4474: ("CRPG", 0.7), 122: ("RPG", 0.2),
        16094: ("Mythology", 0.9), 4608: ("Swordplay", 0.4), 4535: ("Dwarves", 0.8), 6054: ("Elves", 0.8),
        11634: ("Vikings", 0.9), 4434: ("JRPG", 0.5), 1720: ("Dungeon Crawler", 0.5), 10695: ("Party-Based RPG", 0.5),
        1754: ("MMORPG", 0.4)},
    "pixels": {3964: ("Pixel Graphics", 1.2), 4004: ("Retro", 0.5), 117648: ("8-bit Music", 0.5), 1732: ("Voxel", 1.1),
        3916: ("Old School", 0.3), 6691: ("1990's", 0.3), 7743: ("1980s", 0.3)},
    "dots": {4195: ("Cartoony", 0.8), 4562: ("Cartoon", 0.8), 1751: ("Comic Book", 1.6), 4136: ("Funny", 0.4),
        1719: ("Comedy", 0.6), 7178: ("Party Game", 0.6), 10397: ("Memes", 0.5), 4878: ("Parody", 0.6),
        1651: ("Satire", 0.5), 5923: ("Dark Humor", 0.3), 4252: ("Stylized", 0.15)},
    "torn": {1647: ("Western", 1.7), 1681: ("Pirates", 1.4), 3835: ("Post-apocalyptic", 1.1), 1662: ("Survival", 0.3),
        1777: ("Steampunk", 0.9), 13577: ("Sailing", 0.6), 9564: ("Hunting", 0.7),
        1100689: ("Open World Survival Craft", 0.6), 5160: ("Dinosaurs", 0.7), 13382: ("Archery", 0.3)},
    "speed": {699: ("Racing", 1.4), 1644: ("Driving", 0.9), 701: ("Sports", 0.9), 1753: ("Skateboarding", 1),
        252854: ("BMX", 1), 1254546: ("Football (Soccer)", 1), 1254552: ("Football (American)", 1), 1746: ("Basketball", 1),
        198913: ("Motorbike", 0.9), 15868: ("Motocross", 1), 1100687: ("Automobile Sim", 0.9), 4036: ("Parkour", 0.7),
        8666: ("Runner", 0.8), 7309: ("Skiing", 1), 28444: ("Snowboarding", 1), 4102: ("Combat Racing", 1),
        7622: ("Offroad", 0.8), 7038: ("Golf", 0.7), 19568: ("Cycling", 0.9), 47827: ("Wrestling", 0.8)},
    "map": {9: ("Strategy", 0.7), 1676: ("RTS", 0.8), 4364: ("Grand Strategy", 1.2), 1670: ("4X", 1.2),
        4328: ("City Builder", 1), 1741: ("Turn-Based Strategy", 0.8), 3987: ("Historical", 0.7), 4684: ("Wargame", 0.8),
        12472: ("Management", 0.6), 220585: ("Colony Sim", 0.8), 7332: ("Base Building", 0.6), 1645: ("Tower Defense", 0.8),
        4695: ("Economy", 0.5), 6948: ("Rome", 0.6), 1616: ("Trains", 0.7), 10383: ("Transportation", 0.7),
        8945: ("Resource Management", 0.5), 1643: ("Building", 0.4), 5300: ("God Game", 0.7), 255534: ("Automation", 0.6),
        26921: ("Political Sim", 0.6)},
    "wash": {97376: ("Cozy", 1), 1654: ("Relaxing", 0.8), 87918: ("Farming Sim", 1), 10235: ("Life Sim", 0.8),
        4726: ("Cute", 0.6), 30358: ("Nature", 0.7), 6815: ("Hand-drawn", 0.5), 552282: ("Wholesome", 0.8),
        5411: ("Beautiful", 0.4), 17894: ("Cats", 0.5), 15564: ("Fishing", 0.7), 5900: ("Walking Simulator", 0.4),
        5350: ("Family Friendly", 0.4), 597: ("Casual", 0.2), 4305: ("Colorful", 0.2), 5608: ("Emotional", 0.4),
        9626: ("Animals", 0.4), 3920: ("Cooking", 0.6), 889937: ("Decorating", 0.6)},
    "shards": {1663: ("FPS", 0.6), 1774: ("Shooter", 0.5), 4168: ("Military", 0.9), 1678: ("War", 0.8),
        4150: ("World War II", 1), 5382: ("World War I", 1), 1708: ("Tactical", 0.3), 3814: ("Third-Person Shooter", 0.6),
        620519: ("Hero Shooter", 0.7), 19: ("Action", 0.25), 353880: ("Looter Shooter", 0.6), 1687: ("Stealth", 0.6),
        97070: ("Assassins", 0.7), 5363: ("Destruction", 0.6), 1646: ("Hack and Slash", 0.4), 176981: ("Battle Royale", 0.7),
        7423: ("Sniper", 0.8), 13276: ("Tanks", 0.8)},
    "noir": {5613: ("Detective", 1.1), 6052: ("Noir", 1.6), 5716: ("Mystery", 0.6), 6378: ("Crime", 0.9),
        8369: ("Investigation", 0.9), 1680: ("Heist", 0.7), 4064: ("Thriller", 0.5), 5372: ("Conspiracy", 0.5),
        1776: ("Espionage", 0.8)},
    "cinema": {1742: ("Story Rich", 0.5), 4145: ("Cinematic", 0.9), 6426: ("Choices Matter", 0.5), 7702: ("Narrative", 0.8),
        11014: ("Interactive Fiction", 0.6), 3799: ("Visual Novel", 0.5), 18594: ("FMV", 0.8),
        4559: ("Quick-Time Events", 0.5), 5900: ("Walking Simulator", 0.5), 5608: ("Emotional", 0.4),
        6971: ("Multiple Endings", 0.2), 15277: ("Philosophical", 0.4), 3796: ("Based On A Novel", 0.5)},
    "rays": {4085: ("Anime", 0.8), 1671: ("Superhero", 1.6), 1743: ("Fighting", 1), 4158: ("Beat 'em up", 0.8),
        4736: ("2D Fighter", 1), 6506: ("3D Fighter", 1), 4777: ("Spectacle fighter", 0.8), 4885: ("Bullet Hell", 0.5),
        1773: ("Arcade", 0.5), 6915: ("Martial Arts", 0.8), 1688: ("Ninja", 0.6), 10617: ("Samurai", 0.5),
        323922: ("Musou", 1), 3955: ("Character Action Game", 0.7)},
    "slats": {1664: ("Puzzle", 0.7), 5537: ("Puzzle Platformer", 0.9), 6129: ("Logic", 0.8), 4094: ("Minimalist", 0.7),
        4400: ("Abstract", 0.8), 13782: ("Experimental", 0.4), 1665: ("Match 3", 0.8), 1666: ("Card Game", 0.6),
        32322: ("Deckbuilding", 0.6), 1770: ("Board Game", 0.7), 17389: ("Tabletop", 0.6), 1625: ("Platformer", 0.3),
        3877: ("Precision Platformer", 0.4), 1710: ("Surreal", 0.4), 1714: ("Psychedelic", 0.5), 1752: ("Rhythm", 0.7),
        1621: ("Music", 0.4), 1738: ("Hidden Object", 0.5)},
}

# Where a game happens: Steam's tags that say so (number: weight), and words of its title and description.
WORLDS = {
    "snow": ({9803: 1.6, 7309: 1.5, 28444: 1.5}, r"snow\w*|frozen|frost\w*|\bice\b|\bicy|winter|arctic|antarctic\w*|blizzard|glaci\w+|eternal cold|himalaya\w*|siberia\w*|skiing"),
    "sea": ({9157: 1.7, 19780: 1.6}, r"underwater|under the sea|undersea|submarine|ocean (?:floor|depths|planet|world)|deep sea|\bdiv(?:er|ing)\b|scuba|coral|sunken|seabed|beneath the waves|\bshark"),
    "sand": ({6702: 1.0}, r"desert\b|deserts\b|dunes?\b|sandstorm|egypt\w*|pyramids?|pharaoh\w*|sahara|oasis|arabia\w*|persia\w*|red planet"),
    "torn": ({1647: 1.7, 1681: 1.5}, r"wild west|\bwestern\b|frontier|cowboys?|outlaws?|gunslinger\w*|pirates?\b|buccaneer\w*|caribbean|treasure island"),
    "blossom": ({10617: 1.3, 1688: 1.0}, r"samurai|ninjas?\b|shinobi|feudal japan|sengoku|yokai|ronin|\bedo\b|shogun\w*|katana|geisha"),
    "steam": ({1777: 1.5, 255534: 0.9, 1616: 0.9, 5981: 0.7}, r"steampunk|clockwork|factor(?:y|ies)\b|industrial\w*|steam[- ]powered|machinery|railway\w*|railroad\w*|locomotives?|foundry|conveyor\w*|\bgears?\b"),
    "cave": ({21006: 1.4, 1720: 0.55, 4535: 0.7}, r"dungeons?\b|caves?\b|caverns?\b|underground|catacombs?|crypts?\b|\bmines?\b|mineshaft|labyrinth\w*|subterranean|depths of|sewers?\b|tombs?\b"),
    "myth": ({16094: 1.3, 6948: 1.4}, r"greek|greece|olymp(?:us|ian)\w*|\brome\b|\broman\w*|spart(?:a|an)\w*|zeus|hades|underworld|ancient gods?|mytholog\w+|gladiator\w*|titans? of|minotaur\w*|\btemples?\b"),
    "manor": ({3952: 1.2, 12686: 1.1}, r"mansion|manor|victorian|gothic|vampires?|haunted|asylum|orphanage|castlevania|\bbutler|old house|graveyard|cemetery|ghosts?\b"),
    "war": ({4150: 1.6, 5382: 1.6, 5179: 1.0, 4168: 0.8, 1678: 0.7, 13276: 0.9}, r"world war|\bwwi+\b|battlefields?\b|frontlines?|trench(?:es)?\b|soldiers?\b|warfare|\bmilitary|\btanks?\b|normandy|d-day|stalingrad|\bnazis?\b|special forces|\bsquads?\b"),
    "ash": ({3835: 1.5, 1659: 0.9}, r"post[- ]apocalyp\w+|apocalyp\w+|wasteland\w*|zombies?\b|nuclear|fallout|ruined world|after the (?:end|fall)|the infected|outbreak|end of the world|radioactive|\bvolcan\w+|\bhell\b|inferno|demons?\b"),
    "glitch": ({4115: 1.7, 5502: 1.0, 5030: 0.6, 4137: 0.8, 7926: 0.6}, r"cyberpunk|megacity|megacorp\w*|hack(?:er|ers|ing)\b|neon|cyber\w*|dystopian?|virtual reality|androids?\b|cybernetic\w*"),
    "hud": ({1755: 1.2, 16598: 1.3, 4291: 0.9, 1673: 0.6, 3942: 0.45, 6702: 0.6}, r"\bspace\b|outer space|galax(?:y|ies)|galactic|spaceships?|starships?|space ?station|planets?\b|cosmos|cosmic|interstellar|astronauts?|alien (?:world|planet)|\bstars\b|solar system|\borbit\w*|\bmoon\b"),
    "forest": ({30358: 1.1, 87918: 1.1, 22602: 0.7, 4520: 0.9, 5160: 0.9, 9564: 0.8}, r"forests?\b|\bwoods\b|jungle\w*|wilderness|gardens?\b|farms?\b|farming|meadows?|national park|rainforest|\btrees?\b|countryside|tropical|island|nature\b|\bvalley\b|dinosaurs?"),
    "rain": ({6378: 0.9, 6052: 1.0, 5673: 0.7, 5613: 0.5, 4328: 0.7}, r"\bcity\b|cities\b|streets?\b|downtown|metropolis|new york|los angeles|chicago|tokyo|london|paris\b|hong kong|mafia|mobsters?|gangs?\b|gangsters?|underworld of crime|police|detectives?|skyscrapers?|urban|crime"),
    "frame": ({4172: 1.0, 4604: 0.75, 1684: 0.6, 4046: 0.8, 11634: 0.9, 6054: 0.8, 4057: 0.4}, r"medieval|kingdoms?\b|castles?\b|knights?\b|dragons?\b|wizard\w*|witch\w*|magic\w*|sorcer\w+|elves|vikings?\b|fantasy|\brealm\w*|swords?\b|\bthrone|enchanted|\bquest\b"),
}
# Places the tags and the words get wrong, by title.
KNOWN = [(re.compile(t, re.I), w) for t, w in (
    (r"^the long dark|^god of war", "snow"), (r"^far cry primal|^monster hunter|^horizon (?:zero|forbidden)|^witcher|^the witcher", "forest"),
    (r"^dishonored|^bioshock infinite", "steam"), (r"^world of warcraft|^genshin|^dauntless|^rogue legacy", "frame"), (r"^hades", "myth"),
    (r"^sekiro|^nioh|^ghost of", "blossom"), (r"^dune\b|^journey$|^homeworld: deserts|^assassin.?s creed.*origins", "sand"), (r"^red dead", "torn"),
    (r"^dying light|^horizon chase", ""), (r"^grand theft auto|^sleeping dogs|^watch.?dogs|^batman|^telltale batman|^the wolf among", "rain"),
    (r"^subnautica|^abz", "sea"), (r"^doom(?!blade)|^the ultimate doom|^final doom", "ash"), (r"^titanfall|^call of duty(?!.*(?:infinite|advanced))|^battlefield", "war"))]
PLACE = .75      # less than this is not a clear place
GRIM = {1667: 1, 3978: 1.1, 1721: 1.1, 42089: .6, 7432: .6, 4345: .15}   # horror

# Which of the four settings of the words (StageWords.qml) goes with each.
BASE = {"shards": "slash", "speed": "slash", "glitch": "slash", "dread": "hush", "sea": "hush", "manor": "hush", "war": "slash", "rain": "slash"}
# What is heard there, when the sounds are on (a game that is nothing in particular: a quiet evening): a loop in sounds/ (packaging/make-ambience.py).
SOUNDS = {"snow": "snow", "sea": "sea", "sand": "sand", "torn": "sand", "forest": "forest", "wash": "forest", "blossom": "stream", "steam": "works",
          "cave": "cave", "myth": "heights", "manor": "house", "dread": "house", "war": "front", "ash": "embers", "hud": "ship", "glitch": "ship",
          "rain": "rain", "noir": "rain", "frame": "fire",
          "shards": "front", "speed": "track", "pixels": "arcade", "dots": "arcade", "slats": "glass", "map": "heights", "rays": "drums"}
STYLES = ("slash", "hush", "monolith", "poster", *TAGS, *(w for w in WORLDS if w not in TAGS))
CLEAR = .8   # less than this says too little

_BY_ID = {}
for _kind, _tags in TAGS.items():
    for _id, (_name, _w) in _tags.items():
        _BY_ID.setdefault(_id, []).append((_kind, _w))
_WORDS = [(re.compile(r"\b" + re.escape(name.lower().removesuffix(" graphics")) + r"\b"), kind, w)
          for kind, tags in TAGS.items() for name, w in tags.values() if w >= .7]

_PLACES = {name: re.compile(words) for name, (_ids, words) in WORLDS.items()}


def of_tags(tags):
    """The kind for [[tag number, votes], …]; "" when nothing stands out."""
    top = max((n for _t, n in tags), default=0)
    score = {}
    for tag, votes in tags:
        for kind, w in _BY_ID.get(tag, ()):
            score[kind] = score.get(kind, 0) + w * votes / max(1, top)
    best = max(score, key=score.get, default="")
    return best if best and score[best] >= CLEAR else ""


def of_words(text):
    """The kind from a title, genres and a description."""
    text, score = text.lower(), {}
    for word, kind, w in _WORDS:
        if word.search(text):
            score[kind] = score.get(kind, 0) + w
    return max(score, key=score.get, default="")


def place(tags, title, text):
    """Where the game happens (WORLDS), or "". The title says most, then the tags, then how often its
    description speaks of the place, the first sentence before the rest."""
    for known, name in KNOWN:
        if known.search(title):
            return name
    top = max((n for _t, n in tags), default=0)
    score = {}
    for name, (ids, _w) in WORLDS.items():
        said = sum(ids.get(t, 0) * (.35 + .65 * n / max(1, top)) for t, n in tags)
        found = {m.group(0) for m in _PLACES[name].finditer(text.lower())}
        first = {m.group(0) for m in _PLACES[name].finditer(re.split(r"[.!?]\s", text.lower(), maxsplit=1)[0])}
        score[name] = said + .8 * bool(_PLACES[name].search(title.lower())) + min(.9, .3 * len(found) + .2 * len(first))
    best = max(score, key=score.get)
    return best if score[best] >= PLACE else ""


def grim(tags, text=""):
    """Whether it is a horror game."""
    top = max((n for _t, n in tags), default=0)
    if not tags:
        return bool(re.search(r"\bhorror\b|terrifying|nightmar", text.lower()))
    return sum(GRIM.get(t, 0) * n / max(1, top) for t, n in tags) >= .85


def of_game(tags, title, genres, text):
    """How to dress this game: its place or else its kind, whether it is horror, whether it is pixel art."""
    dark, top = grim(tags, text), max((n for _t, n in tags), default=0)
    blocky = any(t == 3964 and n >= .45 * top for t, n in tags) if tags else "pixel" in text.lower()
    kind = place(tags, title, text) or (of_tags(tags) if tags else of_words(" ".join([title, *genres, text])))
    return ("dread" if dark and kind in ("", *(k for k in TAGS if k not in WORLDS)) else kind), dark, blocky


def dress(facts, kind, dark=False, blocky=False):
    """stage.py's facts of a picture, dressed for this game."""
    name = kind or facts.get("style") or "poster"
    if dark:
        facts = dict(facts, grim=True)
    if blocky and name in WORLDS:
        facts = dict(facts, blocky=True)
    return dict(facts, style=name, sound=SOUNDS.get(name, "evening"), base=BASE.get(name, name if name in ("slash", "hush", "monolith", "poster") else "poster"))
