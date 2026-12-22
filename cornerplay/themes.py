"""How a game's stage is dressed (qml/shaders/stage.frag draws it): as the place the game happens in. Snow
falls in a frozen world, light ripples in one under the sea, a western is torn, sun-burnt paper.

The place (WORLDS) comes from the tags players gave the game on Steam, whichever store the copy is from, and
from the words of its title and description. A game without a clear one is dressed as the kind of game it is
(TAGS): a puzzle is tiles, a comic is print. One that is nothing in particular keeps the style of its picture
(stage.style). Horror is a mood, not a place: it takes the light away in any of them (GRIM).
"""
import re

from . import identity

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
    "sand": ({6702: 1.0}, r"desert\b|deserts\b|dunes?\b|sandstorm|sahara|oasis|arabia\w*|persia\w*|red planet"),
    "torn": ({1647: 1.7}, r"wild west|\bwestern\b|frontier|cowboys?|outlaws?|gunslinger\w*|sheriff\w*|saloon"),
    "blossom": ({10617: 1.3, 1688: 1.0}, r"samurai|ninjas?\b|shinobi|feudal japan|sengoku|yokai|ronin|\bedo\b|shogun\w*|katana|geisha"),
    "steam": ({1777: 1.5, 255534: 0.9, 1616: 0.9, 5981: 0.7}, r"steampunk|clockwork|factor(?:y|ies)\b|industrial\w*|steam[- ]powered|machinery|railway\w*|railroad\w*|locomotives?|foundry|conveyor\w*|\bgears?\b"),
    "cave": ({21006: 1.4, 1720: 0.55, 4535: 0.7}, r"dungeons?\b|caves?\b|caverns?\b|underground|catacombs?|crypts?\b|\bmines?\b|mineshaft|labyrinth\w*|subterranean|depths of|sewers?\b|tombs?\b"),
    "myth": ({16094: 1.3, 6948: 1.4}, r"greek|greece|olymp(?:us|ian)\w*|\brome\b|\broman\w*|spart(?:a|an)\w*|zeus|hades|underworld|ancient gods?|mytholog\w+|gladiator\w*|titans? of|minotaur\w*|\btemples?\b"),
    "manor": ({3952: 1.2}, r"mansion|manor|victorian|gothic|haunted|asylum|orphanage|\bbutler|old house|graveyard|cemetery|ghosts?\b"),
    "war": ({4150: 1.6, 5382: 1.6, 5179: 1.0, 4168: 0.8, 1678: 0.7, 13276: 0.9}, r"world war|\bwwi+\b|battlefields?\b|frontlines?|trench(?:es)?\b|soldiers?\b|warfare|\bmilitary|\btanks?\b|normandy|d-day|stalingrad|\bnazis?\b|special forces|\bsquads?\b"),
    "ash": ({3835: 1.5}, r"post[- ]apocalyp\w+|apocalyp\w+|wasteland\w*|ruined world|after the (?:end|fall)|end of the world|\bvolcan\w+"),
    "glitch": ({4115: 1.7, 5502: 1.0, 5030: 0.6, 4137: 0.8, 7926: 0.6}, r"cyberpunk|megacity|megacorp\w*|hack(?:er|ers|ing)\b|neon|cyber\w*|dystopian?|virtual reality|androids?\b|cybernetic\w*"),
    "hud": ({1755: 0.5, 1673: 0.9, 3942: 0.6}, r"sci-?fi|science fiction|aliens?\b|extraterrestrial\w*|laborator(?:y|ies)|\bfuturistic|\bhologra\w+|\bexperiments?\b|space ?suits?|\btechnolog\w+"),
    "forest": ({30358: 1.1, 9564: 0.8}, r"forests?\b|\bwoods\b|wilderness|gardens?\b|meadows?|national park|\btrees?\b|countryside|nature\b|\bvalley\b"),
    "rain": ({6378: 0.9, 6052: 1.0, 5673: 0.7, 4328: 0.7}, r"\bcity\b|cities\b|streets?\b|downtown|metropolis|new york|los angeles|chicago|tokyo|london|paris\b|hong kong|mafia|mobsters?|gangs?\b|gangsters?|skyscrapers?|urban"),
    "frame": ({4604: 0.4, 1684: 0.7, 4046: 0.9, 6054: 0.9}, r"kingdoms?\b|dragons?\b|elves|fairy[- ]?tales?|fantasy|\brealm\w*|swords?\b|\bthrone|enchanted|\bquest\b"),
    "nuclear": ({}, r"nuclear|fallout\b|atomic|radioactiv\w+|radiation|\bvault[- ]?\d*\b(?= dweller|-tec)|bomb shelter|bunkers?\b|irradiated|cold war|preppers?\b|chernobyl|meltdown|mutants?\b"),
    "fiesta": ({}, r"mexic\w+|luchador\w*|lucha libre|d[ií]a de (?:los )?muertos|day of the dead|\baztecs?\b|\bmayan?s?\b|mariachi\w*|tequila|piñata\w*|cartels?\b|guacamelee"),
    "pirate": ({1681: 1.8, 13577: 1.1, 6910: 0.8}, r"pirates?\b|buccaneer\w*|corsairs?\b|caribbean|treasure island|high seas|galleons?\b|\bcaptain (?:blood|of a ship)|privateer\w*|set sail|seven seas|naval battles?"),
    "north": ({11634: 1.7}, r"vikings?\b|\bnorse\b|ragnar[oö]k|valhalla|midgard|asgard|\bodin\b|\bthor\b|\bj[oö]tun\w*|\brunes?\b|berserkers?|scandinavian?|valkyrie\w*"),
    "hell": ({9541: 1.3}, r"\bhell\b|hellish|inferno|demons?\b|demonic|damned\b|purgatory|satan\w*|\bdevils?\b|\bimps?\b|brimstone"),
    "jungle": ({5160: 1.1}, r"jungles?\b|rainforests?|tropical|amazon\b|dinosaurs?|jurassic|prehistoric|primeval|stone age|\bislands?\b|\bmonkeys?\b|expedition|\bsavage\b"),
    "clues": ({5613: 1.5, 8369: 1.2, 5716: 0.75}, r"detectives?|investigat\w+|murders?\b|sherlock|crime scenes?|\bclues?\b|\bsuspects?\b|interrogat\w+|whodunit|\bmystery\b|mysteries|evidence|missing person"),
    "cards": ({1666: 1.3, 32322: 1.4, 13070: 1.5, 17389: 0.6}, r"\bcards?\b|deck[- ]?build\w*|\bdecks?\b|poker|casino|gambl\w+|solitaire|mahjong|blackjack|\bdice\b|roulette"),
    "farm": ({87918: 1.8, 22602: 1.4}, r"\bfarm(?:s|er|ers|ing|land)?\b|harvest\w*|\bcrops?\b|livestock|ranch\w*|homestead|tractors?\b|\bbarn\b"),
    "kitchen": ({3920: 1.7}, r"\bcook(?:s|ing|ed)?\b|restaurants?|\bchefs?\b|kitchens?\b|baker(?:y|ies)|\btaverns?\b|caf[eé]s?\b|\bburgers?\b|recipes?\b|\bdiner\b|food truck|ingredients|sushi|culinary"),
    "toys": ({1736: 2.0}, r"\blego\b|\btoys?\b|building blocks?|bricks?\b|plastic soldiers?|action figures?|playsets?|\bdolls?\b"),
    "school": ({}, r"\bschools?\b|students?\b|academy|classrooms?|teachers?\b|\bcampus\b|universit(?:y|ies)|scholarship|\bboarding school|pupils?\b"),
    "music": ({1752: 1.8, 1621: 0.8, 61357: 0.8}, r"\brhythm\b|\bmusical\b|\bto the beat|\bguitars?\b|\brock band\b|\bconcerts?\b|\bdj\b|soundtrack comes alive|\bdance\b|\bsongs?\b"),
    "abyss": ({7432: 1.8}, r"lovecraft\w*|cthulhu|eldritch|cosmic horror|\bdagon\b|old ones|unspeakable|tentacle\w*|\babyss\b|madness"),
    "magic": ({4057: 1.2}, r"wizard\w*|witch(?:es|craft)?\b|\bspells?\b|sorcer\w+|\bmages?\b|arcane|\bmagic\w*|alchem\w+|enchant\w+|hogwarts|\bwands?\b"),
    "siege": ({4172: 1.1}, r"medieval|\bsieges?\b|\bknights?\b|castles?\b|\bkings?\b|crusade\w*|middle ages|\bfeudal (?:lord|europe)|\bplague\b|\bthrone\b|armou?red|\blances?\b"),
    "fallen": ({29482: 1.2, 4604: 1.1}, r"cathedral|\bsouls?[- ]?like|sanctuary|\bcursed\b|\bcrusaders?\b|forsaken|corrupted|fallen (?:gods?|kingdom|angels?)|dark fantasy|\bundead kingdom"),
    "lantern": ({}, r"three kingdoms|\bchina\b|chinese|\bdynasty|wuxia|xianxia|kung[- ]?fu|\bshaolin|exorcists?\b|\bjade\b|\bemperor of"),
    "stars": ({1755: 1.2, 16598: 1.6, 4291: 1.1}, r"galax(?:y|ies)|galactic|spaceships?|starships?|starfighter|interstellar|cosmos|hyperspace|\bfleets?\b|\bouter space|deep space|asteroids?|\bspace\b|\bcosmic\b(?! horror)|\bstars\b|solar system|\borbit\w*|\bmoon\b"),
    "planet": ({6702: 2.0}, r"\bmars\b|martian|terraform\w*|alien (?:world|planet)|\bcolon(?:y|ies|ists?) on|red planet|exoplanet|\bplanet\b"),
    "saber": ({}, r"star wars|\bjedi\b|\bsith\b|light ?sabers?"),
    "airlock": ({}, r"space ?station|derelict|airlock|\bcrew\b(?=.{0,80}(?:ship|station|space))|zero[- ]g\b|life support|astronauts?|aboard (?:the|a) (?:space|ship)"),
    "heist": ({1680: 1.7, 6378: .8}, r"\bheists?\b|\brobber(?:y|ies)|\bbanks?\b(?= (?:job|robb|heist))|\brob\b|criminals?\b|\bcops?\b|getaway|hitm[ae]n|assassin for hire|911|dispatcher"),
    "hero": ({1671: 1.8}, r"super ?hero\w*|super ?villain\w*|marvel\b|\bbatman|gotham|justice league|avengers|x-men|spider-man|superpowers?"),
    "blueprint": ({4328: 1.3, 1643: 1.0, 255534: .9, 220585: .5}, r"\bbuild(?:er|ing)? (?:and|your|a|machines|vehicles)|city[- ]build\w*|tycoon|construct\w*|engineer\w*|design (?:and|your)|\bphysics-based build"),
    "horde": ({1659: 1.6}, r"zombies?\b|undead hordes?|the infected|\bhordes? of|walking dead|\bwalkers\b|zeds?\b|outbreak"),
    "mech": ({4821: 1.8}, r"\bmechs?\b|mecha\b|exosuits?|giant robots?|\btitans?\b(?= pilot)|war ?machines?|armou?red core"),
    "arena": ({701: 1.0, 47827: 1.6, 1254546: 1.5, 1254552: 1.5, 1746: 1.5, 7038: 1.4, 1753: 1.0}, r"\bstadiums?|championships?|wrestl\w+|\bgolf\w*|football|\bsoccer|basketball|tennis|\bsports?\b|\bboxing|\bboxer|tournament|skateboard\w*|quidditch"),
    "tape": ({42089: .9}, r"\bvhs\b|found footage|camcorder|\banimatronics?|security cameras?|creepy neighbou?r|\b(?:19)?90s horror"),
    "ink": ({}, r"\bink\b|1930s|rubber ?hose|old cartoons?|animation studio|black and white cartoon"),
    "loot": ({353880: 1.7}, r"borderlands|vault hunters?|\bloot(?:er)?[- ]shooter|bazillions?|billions of guns|\bpandora\b"),
    "storm": ({176981: 1.8}, r"battle royale|last (?:one|man|player|squad) standing|parachut\w+|\bdrop in\b|\bzone closes"),
    "blocks": ({1732: 1.7}, r"\bvoxels?\b|\bblocks?\b(?= (?:world|by|and|build))|blocky|minecraft|made of (?:blocks|cubes)|sandbox world"),
    "garden": ({}, r"botan\w+|\bflowers?\b|\bgarden\w*|horticultur\w+|\bbloom\w*|butterfl\w+|frogs?\b|\bbees?\b"),
    "tomb": ({}, r"egypt\w*|pharaohs?|pyramids?|\btombs?\b|mumm(?:y|ies)|hieroglyph\w*|archaeolog\w*|sarcophag\w+|ancient ruins"),
    "dream": ({1710: 1.4}, r"\bdream\w*|surreal|impossible (?:architecture|geometry)|\bthe (?:human )?mind\b|subconscious|imagination|optical illusions?|nightmares and"),
    "vampire": ({12686: 1.7, 17015: 1.3, 3952: .5}, r"vampir\w+|dracula|werewol(?:f|ves)|castlevania|\bblood ?lines?\b|nosferatu|\bbats\b"),
    "skies": ({15045: 1.5}, r"\bjets?\b|fighter (?:planes?|pilots?)|\baircraft|\bdogfights?|\baviat\w+|\bpilots?\b|airplanes?|\bflight\b|airships?|\bskies\b"),
    "pals": ({916648: 1.9}, r"creature[- ]collect\w*|monster[- ](?:taming|catching|collect\w*)|(?:catch|tame|collect) (?:and \w+ )?(?:the )?(?:\w+ )?(?:creatures|monsters|beasts)|\bcalled .?pals\b"),
}
# Places the tags and the words get wrong, by title.
KNOWN = [(re.compile(t, re.I), w) for t, w in (
    (r"^the long dark|^god of war", "snow"), (r"^far cry primal|^monster hunter|^horizon (?:zero|forbidden)|^witcher|^the witcher", "forest"),
    (r"^dishonored|^bioshock infinite", "steam"), (r"^world of warcraft|^genshin|^dauntless|^rogue legacy", "frame"), (r"^hades", "myth"),
    (r"^sekiro|^nioh|^ghost of", "blossom"), (r"^dune\b|^journey$|^homeworld: deserts|^assassin.?s creed.*origins", "sand"), (r"^red dead", "torn"),
    (r"^grand theft auto|^sleeping dogs|^watch.?dogs|^batman|^telltale batman|^the wolf among", "rain"),
    (r"^subnautica|^abz", "sea"), (r"^doom(?!blade)|^the ultimate doom|^final doom", "hell"), (r"^fallout|^wasteland|^metro (?:2033|last|exodus)|^s\.?t\.?a\.?l\.?k|^atom rpg", "nuclear"),
    (r"^guacamelee|^grim fandango|^mulaka", "fiesta"), (r"^bully\b|^two point campus", "school"), (r"^disco elysium|^l\.?a\.? noire|^sherlock|^paradise killer|^return of the obra", "clues"),
    (r"^valheim|^jotun|^assassin.?s creed.*valhalla|^northgard|^bad north", "north"), (r"^lego|^toy ", "toys"), (r"^horizon chase|^dying light 1", "speed"), (r"^dying light|^dead island|^left 4 dead|^killing floor", "ash"),
    (r"^sea of thieves|^skull and bones|^assassin.?s creed.*(?:black flag|rogue)", "pirate"), (r"^stardew|^farming simulator|^sugardew|^rustler", "farm"),
    # what these games are does not show in their tags or their text
    (r"^borderlands|^tiny tina.?s wonder|^new tales from the border|^trigun|^nightingale", "torn"), (r"^60 (?:minutes|seconds)", "nuclear"),
    (r"^dysmantle|^undying|^pubg|^unturned", "ash"), (r"^conan|^30 birds|^just cause 4|^sable$|^spec ops", "sand"), (r"^don.?t starve|^just cause|^minecraft|^pine$|^tomb raider i-iii|^caveman", "jungle"),
    (r"^death stranding|^mountaineer", "rain"), (r"^yakuza|^like a dragon(?!.*pirate)|^sifu|^payday|^hitman|^saints row", "rain"), (r"^deus ex|^gamedec|^overload|^gravity circuit|^clone drone", "glitch"),
    (r"^half-life(?! 2$)|^quake ii|^hellpoint|^a story about my uncle|^terratech|^high on life|^evolve|^predecessor|^overwatch", "hud"),
    (r"^bloodstained|^higurashi|^the binding of isaac", "manor"), (r"^brotato|^rugrats|^fall guys|^moving out|^totally reliable|^just die|^south park|^the jackbox|^goat simulator|^squirrel with", "toys"),
    (r"^b(?:ō|o): path", "blossom"), (r"^eschalon|^styx|^lure of the temptress|^besiege|^epistory|^earthlock|^songs of|^clash - |^afterimage|^godfall|^next up hero|^bloodshed", "frame"),
    (r"^super meat boy|^scourgebringer|^felix the reaper|^megabonk|^mortal kombat", "hell"), (r"^rocket league|^trackmania|^wrc|^torque drift|^wwe|^hot wheels", "speed"), (r"^multiversus|^divine knockout|^marvel rivals", "rays"),
    (r"^abriss|^portal|^q\.?u\.?b\.?e|^infinifactory", "steam"), (r"^love$|^hue$", "pixels"), (r"^check in, please", "kitchen"), (r"^alone with you|^hiveswap", "hud"), (r"^kamaeru", "forest"), (r"^industria|^deathloop|^team fortress|^zero hour|^insurgency", "war"),
    (r"^dreamscaper|^psychonauts|^figment", "wash"), (r"^cuphead|^bendy", "cinema"), (r"^assassin.?s creed syndicate|^deadlock", "steam"),
     (r"^overcooked|^plateup|^cook, serve", "kitchen"),
    (r"^titanfall|^call of duty(?!.*(?:infinite|advanced))|^battlefield", "war"))]
PLACE = .75      # less than this is not a clear place
FAINT = .3       # one word of it: enough for a game that says nothing else
GRIM = {1667: 1, 3978: 1.1, 1721: 1.1, 42089: .6, 7432: .6, 4345: .15}   # horror

# Which of the four settings of the words (StageWords.qml) goes with each.
BASE = {"shards": "slash", "speed": "slash", "glitch": "slash", "dread": "hush", "sea": "hush", "manor": "hush", "war": "slash", "rain": "slash",
        "nuclear": "slash", "hell": "slash", "abyss": "hush", "north": "hush", "music": "slash",
        "fallen": "hush", "vampire": "hush", "tape": "hush", "dream": "hush", "heist": "slash", "storm": "slash", "mech": "slash", "arena": "slash", "loot": "slash", "horde": "slash", "hero": "slash", "skies": "slash"}
# What is heard there, when the sounds are on (a game that is nothing in particular: a quiet evening): a loop in sounds/ (packaging/make-ambience.py).
SOUNDS = {"snow": "snow", "sea": "sea", "sand": "sand", "torn": "sand", "forest": "forest", "wash": "forest", "blossom": "stream", "steam": "works",
          "cave": "cave", "myth": "heights", "manor": "house", "dread": "house", "war": "front", "ash": "embers", "hud": "ship", "glitch": "ship",
          "rain": "rain", "noir": "rain", "frame": "fire",
          "shards": "front", "speed": "track", "pixels": "arcade", "dots": "arcade", "slats": "glass", "map": "heights", "rays": "drums",
          "nuclear": "embers", "fiesta": "fire", "pirate": "sea", "north": "heights", "hell": "embers", "jungle": "forest", "clues": "rain", "cards": "glass",
          "farm": "forest", "kitchen": "fire", "toys": "glass", "school": "evening", "music": "drums", "abyss": "cave",
          "magic": "fire", "siege": "fire", "fallen": "cave", "lantern": "stream", "stars": "ship", "planet": "sand", "saber": "ship", "airlock": "ship", "heist": "rain", "hero": "rain", "blueprint": "works",
          "horde": "embers", "mech": "works", "arena": "track", "tape": "house", "ink": "house", "loot": "sand", "storm": "front", "blocks": "forest", "garden": "forest", "tomb": "cave", "dream": "glass",
          "vampire": "house", "skies": "heights", "pals": "forest"}
STYLES = ("slash", "hush", "monolith", "poster", *TAGS, *(w for w in WORLDS if w not in TAGS))
# What a game's options call them.
LABELS = {
    "pals": "Creature catching",
    "abyss": "Cosmic horror", "airlock": "Lost spaceship", "arena": "Stadium", "ash": "After the end", "blocks": "Voxel blocks", "blossom": "Old Japan",
    "blueprint": "Blueprint", "cards": "Card table", "cave": "Caves", "cinema": "Film", "clues": "Detective's desk", "dots": "Comic print",
    "dread": "Horror", "dream": "Dream", "fallen": "Fallen cathedral", "farm": "Farm", "fiesta": "Mexican fiesta", "forest": "Forest",
    "frame": "Storybook", "garden": "Garden", "glitch": "Cyberpunk", "heist": "Heist", "hell": "Hell", "hero": "Superheroes",
    "horde": "Zombies", "hud": "Science fiction", "ink": "Ink cartoon", "jungle": "Jungle", "kitchen": "Kitchen", "lantern": "Old China",
    "loot": "Loot and dust", "magic": "Magic", "manor": "Haunted manor", "map": "Old map", "mech": "War machines", "music": "Music",
    "myth": "Ancient myths", "noir": "Noir", "north": "Vikings", "nuclear": "Nuclear wasteland", "pirate": "Pirates", "pixels": "Pixel art",
    "planet": "Another planet", "rain": "Rainy city", "rays": "Anime fight", "saber": "Blades of light", "sand": "Desert", "school": "School",
    "sea": "Under the sea", "shards": "Shattered glass", "siege": "Castle siege", "skies": "Up in the clouds", "slats": "Puzzle", "snow": "Snow",
    "speed": "Racing", "stars": "Among the stars", "steam": "Steam and brass", "storm": "Last circle", "tape": "Old videotape", "tomb": "Egyptian tomb",
    "torn": "Wild West", "toys": "Toy box", "vampire": "Vampires", "war": "Battlefield", "wash": "Watercolour"}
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


def place(tags, title, text, least=None):
    """Where the game happens (WORLDS), or "". The title says most, then the tags, then how often its
    description speaks of the place, the first sentence before the rest."""
    hand = identity.by_hand(title)
    if hand:
        return hand[0]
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
    return best if score[best] >= (least or PLACE) else ""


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
    hand = identity.by_hand(title)
    if hand:
        return hand[0], dark, blocky
    kind = place(tags, title, text) or (of_tags(tags) if tags else of_words(" ".join([title, *genres, text])))
    kind = kind or place(tags, title, text, FAINT) or of_words(" ".join([title, *genres, text]))   # better a faint word than nothing
    return ("dread" if dark and kind in ("", *(k for k in TAGS if k not in WORLDS)) else kind), dark, blocky


def dress(facts, kind, dark=False, blocky=False):
    """stage.py's facts of a picture, dressed for this game."""
    name = kind or facts.get("style") or "poster"
    if dark:
        facts = dict(facts, grim=True)
    if blocky and name in WORLDS:
        facts = dict(facts, blocky=True)
    return dict(facts, style=name, sound=SOUNDS.get(name, "evening"), base=BASE.get(name, name if name in ("slash", "hush", "monolith", "poster") else "poster"))


def tag_names(tags, most=10):
    """What Steam calls the tags that were voted for most, as far as they are known here."""
    names = {i: n for group in TAGS.values() for i, (n, _w) in group.items()}
    return [names[t] for t, _n in sorted(tags, key=lambda x: -x[1]) if t in names][:most]
