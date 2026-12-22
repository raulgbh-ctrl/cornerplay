import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import QtQuick.Shapes

// The stage's own button. It takes after the game's logo (own: lettering.py's facts): set in the typeface the
// name looks most like and in the logo's colour. Its shape goes with the kind of game (themes.STYLES): icicles, a
// wooden sign, a strip of film; with the lettering when the game is nothing in particular; and without a logo that
// could be read, with the picture's style: a slanted slab, an outline, wide capitals, a block.
AbstractButton {
    id: sp
    property string style: "poster"
    property color colour: app.theme.primary   // the game's
    readonly property color key: shape === "cube" ? Qt.tint("#8a6040", Qt.alpha(colour, .16)) : shape === "sphere" ? Qt.tint("#3cb8dc", Qt.alpha(colour, .22)) : colour   // earth, whatever the colour
    property var own: ({})
    property string kind: ""
    readonly property var shapes: ({ snow: "frost", sea: "wave", dread: "drip", manor: "blade", ash: "scrap", war: "hazard", shards: "shard",
        speed: "dash", hud: "sight", glitch: "glitch", pixels: "pixel", dots: "bubble", rays: "burst", torn: "sign", sand: "ticket", steam: "plate",
        cave: "stone", forest: "leaf", blossom: "brush", wash: "brush", slats: "jigsaw", noir: "film", cinema: "film", rain: "neon", myth: "banner",
        map: "plaque", frame: "engraved",
        nuclear: "reactor", fiesta: "papel", pirate: "planks", north: "rune", hell: "flame", jungle: "frond", clues: "note", cards: "card", farm: "crate",
        kitchen: "receipt", toys: "brick", school: "chalk", music: "bars", abyss: "eye",
        magic: "scroll", siege: "battlement", fallen: "arch", lantern: "lantern", stars: "ring", planet: "dome", saber: "saber", airlock: "hatch", heist: "bill", hero: "emblem",
        blueprint: "plan", horde: "claw", mech: "armour", arena: "score", tape: "tape", ink: "blot", loot: "loot", storm: "tagged", blocks: "cube", garden: "petal", tomb: "cartouche",
        dream: "cloud", vampire: "bat", skies: "wings", pals: "sphere" })
    // what it is made of: how the light falls on it, from its upper to its lower edge (> 0 lighter, < 0 darker)
    readonly property string stuff: ({ plate: "metal", blade: "metal", hazard: "metal", reactor: "metal", engraved: "metal",
        plaque: "metal", rune: "stone", stone: "stone", frost: "ice", shard: "ice", wave: "ice", planks: "wood", crate: "wood", sign: "wood", papel: "paper", note: "paper", card: "paper", receipt: "paper",
        ticket: "paper", film: "paper", brick: "gloss", candy: "gloss", bubble: "gloss", bars: "gloss", dash: "gloss", drip: "gloss", eye: "gloss", flame: "ember", scrap: "ember", banner: "cloth",
        frond: "wood", leaf: "wood", scroll: "paper", battlement: "stone", arch: "stone", lantern: "cloth", ring: "gloss", dome: "gloss", hatch: "metal", bill: "paper", emblem: "gloss", claw: "ember",
        armour: "metal", score: "metal", tape: "gloss", blot: "gloss", loot: "gloss", tagged: "metal", petal: "gloss", cartouche: "stone", cloud: "gloss", bat: "ember", wings: "metal", sphere: "gloss" })[shape] || ""
    readonly property var grain: (({ metal: [.22, .05, -.08, .02], ice: [.34, .12, .02, .16], wood: [.10, .02, -.06, -.26], stone: [.14, .02, -.08, -.22], paper: [.06, .03, 0, -.10],
        gloss: [.20, .06, 0, -.10], ember: [.14, .02, -.10, -.24], cloth: [.05, -.04, .05, -.14] })[stuff]) || [0, 0, 0, 0]
    function lit(k) { const v = grain[k]; return open ? fill : v >= 0 ? Qt.tint(fill, Qt.rgba(1, 1, 1, v)) : Qt.tint(fill, Qt.rgba(0, 0, 0, -v)) }
    // a light runs over it when it is pointed at; until then it is still
    property bool live: true
    property real glint: -1
    property real flash: 0
    readonly property bool alive: live && visible && !app.still
    NumberAnimation { id: gleam; target: sp; property: "glint"; from: 0; to: 1; duration: 950; easing.type: Easing.InOutSine; onStopped: sp.glint = -1 }
    NumberAnimation { id: struck; target: sp; property: "flash"; from: .55; to: 0; duration: 380; easing.type: Easing.OutCubic }
    onHoveredChanged: if (hovered && alive) gleam.restart()
    onPressed: if (!app.still) { struck.restart(); if (emblem) leap.restart() }
    property string iconName: "play"
    // The game's own emblem stands before the word and moves the way it does in the scene; pointed at, the button
    // does what things do in that world; pressed, the emblem comes out at you.
    property string emblem: ""
    property int moves: -1
    property var props: []            // other things that belong to the game: they look over the edge when it is pointed at
    property int seed: 0
    readonly property string mark: emblem ? emblem.replace("%23fff", encodeURIComponent(String(ink).length > 7 ? "#" + String(ink).slice(3) : String(ink))) : ""
    readonly property string manner: Object.keys(manners).find(m => manners[m].indexOf(" " + kind + " ") >= 0) || "glow"
    readonly property var manners: ({ glitch: " glitch hud pixels tape saber storm ", flicker: " dread manor abyss horde vampire airlock ink hell nuclear fallen noir cinema ", rev: " speed skies arena rays hero stars slash heist ",
        rattle: " war steam mech blueprint siege loot torn toys dots ash shards cave ", sway: " pals sea pirate forest garden wash jungle blossom lantern farm dream snow fiesta music kitchen magic " })
    property real nerve: 0            // 0..1 and back while it is pointed at
    readonly property real wild: hovered && alive ? 1 : 0
    SequentialAnimation {
        running: sp.wild > 0; loops: Animation.Infinite; onRunningChanged: if (running) calm.stop(); else calm.restart()
        NumberAnimation { target: sp; property: "nerve"; from: 0; to: 1; duration: ({ glitch: 420, flicker: 900, rev: 260, rattle: 340 })[sp.manner] || 1500; easing.type: Easing.InOutSine }
        NumberAnimation { target: sp; property: "nerve"; from: 1; to: 0; duration: ({ glitch: 520, flicker: 700, rev: 260, rattle: 340 })[sp.manner] || 1500; easing.type: Easing.InOutSine }
    }
    NumberAnimation { id: calm; target: sp; property: "nerve"; to: 0; duration: 220; easing.type: Easing.OutCubic }
    property real near: hovered || visualFocus ? 1 : 0       // 0..1: how much it is pointed at
    Behavior on near { enabled: !app.still; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
    readonly property real jolt: manner === "glitch" ? (Math.floor(nerve * 9) % 4 === 1 ? 3 : Math.floor(nerve * 9) % 4 === 3 ? -2 : 0) * unit
                                 : manner === "rattle" ? Math.sin(nerve * 25) * .9 * unit : manner === "rev" ? (nerve - .5) * 1.6 * unit : 0
    opacity: manner === "flicker" && wild ? [1, .82, 1, 1, .7, 1, .9, 1][Math.floor(nerve * 7.99)] : 1
    // how far from the middle the words sit: icicles hang below them, flames stand above
    readonly property real sits: height * (({ frost: -.02, drip: -.1, bubble: -.085, papel: -.02, flame: .06, bat: .03, brick: .05, battlement: .07, dome: .08, cube: .07, lantern: -.0, cloud: .04 })[shape] || 0)
    property real unit: 1
    readonly property bool named: !!own.family
    readonly property string shape: shapes[kind] || (named ? own.shape : ({ slash: "slab", hush: "outline", monolith: "slab" })[style] || "block")
    readonly property string face: named ? own.family : ({ slash: "Barlow Condensed", monolith: "Barlow Condensed", hush: "Lora", poster: "Outfit" })[style] || app.titleFamily
    readonly property int weight: named ? own.weight || 400 : style === "poster" || style === "hush" ? 650 : 700
    readonly property bool caps: named ? !!own.caps : style === "slash" || style === "monolith"
    // drawn as lines instead of filled: the quiet, thin ones
    readonly property bool open: shape === "outline" || shape === "neon" || shape === "sight" || shape === "chalk" || shape === "plan" || shape === "saber" || (shape === "engraved" && weight < 700) || (shape === "pill" && weight < 450)
    readonly property color ink: shape === "cube" ? "white" : open ? (named ? Qt.tint("white", Qt.alpha(key, .75)) : "white") : .299 * key.r + .587 * key.g + .114 * key.b > (["ember", "cloth"].indexOf(stuff) >= 0 ? .56 : .4) ? "#101014" : "white"
    readonly property color fill: open ? Qt.tint(Qt.alpha("#0b0709", .5), Qt.alpha(key, .3 * near)) : Qt.lighter(key, 1 + .12 * near)
    readonly property real tilt: named ? own.lean ? Math.tan(Math.min(20, own.lean) * Math.PI / 180) : shape === "dash" ? .2 : 0 : style === "slash" || shape === "dash" ? .25 : 0
    readonly property font lettered: {
        const varies = ["Cinzel", "Lora", "Grenze Gotisch", "Oxanium", "Pixelify Sans", "Baloo 2", "Outfit"].indexOf(face) >= 0
        return Qt.font({ family: face, weight: weight, variableAxes: varies ? ({ "wght": weight }) : ({}),
                         pixelSize: Math.round((({ "Michroma": 16, "Bungee": 18, "Grenze Gotisch": 25, "Bangers": 24, "Caveat Brush": 24, "Baloo 2": 21 })[face] || 20) * unit),
                         letterSpacing: style === "monolith" && !named ? 4 * unit : shape === "engraved" ? 1.5 * unit : shape === "slab" ? 1 : 0 })
    }
    // room for what stands at the ends
    readonly property real ends: ({ blade: 38, ticket: 34, plate: 36, banner: 38, plaque: 38, scrap: 32, burst: 34, planks: 36, rune: 34, flame: 32, frond: 42, card: 32, crate: 38, eye: 46,
        scroll: 38, arch: 42, lantern: 38, ring: 32, dome: 38, hatch: 34, bill: 34, emblem: 36, score: 36, blot: 38, petal: 38, cartouche: 36, cloud: 38, bat: 46, wings: 46, shard: 36 })[shape] || 30
    leftPadding: (({ dash: 52, saber: 56, sphere: 7 })[shape] || ends) * unit
    rightPadding: (({ sphere: 40, claw: 56, cube: 38, sign: 42, note: 36, brush: 36, jigsaw: 38, cartouche: 44 })[shape] || ends) * unit; topPadding: 0; bottomPadding: 0
    implicitHeight: Math.round(46 * unit)
    implicitWidth: contentItem.implicitWidth + leftPadding + rightPadding
    Accessible.name: text
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    scale: down ? .97 : 1
    Behavior on scale { enabled: !app.still; NumberAnimation { duration: 90 } }
    transform: [Translate { x: sp.jolt; y: sp.manner === "sway" ? -2.5 * sp.nerve * sp.unit : 0 }, Matrix4x4 { matrix: sp.tilt ? Qt.matrix4x4(1, -sp.tilt, 0, sp.height * sp.tilt / 2, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) : Qt.matrix4x4() }]

    // The outline of each shape, i inside the button's edge.
    function outline(w, h, i) {
        const l = i, t = i, r = w - i, b = h - i, p = (x, y) => x.toFixed(1) + " " + y.toFixed(1)
        const poly = a => "M " + a.map(q => p(q[0], q[1])).join(" L ") + " Z"
        if (shape === "engraved") {   // corners cut out round, like a carved plate
            const c = h * .16, a = "A " + p(c, c) + " 0 0 0 "
            return "M " + p(l + c, t) + " L " + p(r - c, t) + " " + a + p(r, t + c) + " L " + p(r, b - c) + " " + a + p(r - c, b)
                 + " L " + p(l + c, b) + " " + a + p(l, b - c) + " L " + p(l, t + c) + " " + a + p(l + c, t) + " Z"
        }
        if (shape === "blade") return poly([[l + h * .32, t], [r - h * .32, t], [r, h / 2], [r - h * .32, b], [l + h * .32, b], [l, h / 2]])
        if (shape === "ticket") {     // a bite out of each side
            const c = h * .17, a = "A " + p(c, c) + " 0 0 0 "
            return "M " + p(l, t) + " L " + p(r, t) + " L " + p(r, h / 2 - c) + " " + a + p(r, h / 2 + c) + " L " + p(r, b)
                 + " L " + p(l, b) + " L " + p(l, h / 2 + c) + " " + a + p(l, h / 2 - c) + " Z"
        }
        if (shape === "cut") { const c = h * .3; return poly([[l + c, t], [r, t], [r, b - c], [r - c, b], [l, b], [l, t + c]]) }
        const n = (k) => Math.abs(Math.sin(k * 127.1 + 3.7) * 43758.5) % 1      // the same uneven edge every time
        if (shape === "frost") {      // icicles of all lengths
            const base = b - h * .2, c = Math.max(4, Math.round(w / (h * .24))), step = (r - l) / c, a = [[l, t], [r, t], [r, base]]
            for (let k = c; k > 0; k--) a.push([l + (k - .5) * step, base + h * .2 * (.25 + .75 * n(k))], [l + (k - 1) * step, base])
            return poly(a)
        }
        if (shape === "wave") {
            const c = Math.max(2, Math.round(w / (h * .9))), step = (r - l) / c, a = h * .055
            let d = "M " + p(l, t + a)
            for (let k = 0; k < c; k++) d += " q " + p(step / 4, -2 * a) + " " + p(step / 2, 0) + " q " + p(step / 4, 2 * a) + " " + p(step / 2, 0)
            d += " L " + p(r, b - a)
            for (let k = 0; k < c; k++) d += " q " + p(-step / 4, 2 * a) + " " + p(-step / 2, 0) + " q " + p(-step / 4, -2 * a) + " " + p(-step / 2, 0)
            return d + " Z"
        }
        if (shape === "drip") {       // it runs down from the lower edge
            const base = b - h * .24, c = Math.max(4, Math.round(w / (h * .36))), step = (r - l) / c
            let d = "M " + p(l, t) + " L " + p(r, t) + " L " + p(r, base)
            for (let k = c; k > 0; k--) {
                const x = l + k * step, down = h * .24 * (k % 2 ? .35 + .65 * n(k) : .1), half = step / 2
                d += " C " + p(x - half * .35, base) + " " + p(x - half * .35, base + down) + " " + p(x - half, base + down)
                   + " C " + p(x - half * 1.65, base + down) + " " + p(x - half * 1.65, base) + " " + p(x - step, base)
            }
            return d + " Z"
        }
        if (shape === "scrap") {      // torn off at both ends
            const c = 6, y = k => t + (b - t) * k / c, d = k => k % 2 ? h * .13 : 0, a = []
            for (let k = 0; k <= c; k++) a.push([r - d(k), y(k)])
            for (let k = c; k >= 0; k--) a.push([l + d(k), y(k)])
            return poly(a)
        }
        if (shape === "reactor") { const c = h * .24; return poly([[l + c, t], [r - c, t], [r, t + c], [r, b - c], [r - c, b], [l + c, b], [l, b - c], [l, t + c]]) }
        if (shape === "papel") {      // cut paper: scallops along its lower edge
            const base = b - h * .15, c = Math.max(3, Math.round(w / (h * .42))), step = (r - l) / c
            let d = "M " + p(l, t) + " L " + p(r, t) + " L " + p(r, base)
            for (let k = c; k > 0; k--) d += " A " + p(step / 2, h * .15) + " 0 0 1 " + p(l + (k - 1) * step, base)
            return d + " Z"
        }
        if (shape === "planks") { const c = h * .1; return poly([[l, t], [r, t], [r, h * .42], [r - c, h / 2], [r, h * .58], [r, b], [l, b], [l, h * .58], [l + c, h / 2], [l, h * .42]]) }   // two boards
        if (shape === "rune") return poly([[l + h * .28, t], [r - h * .28, t], [r - h * .07, t + h * .2], [r, h / 2], [r - h * .07, b - h * .2], [r - h * .28, b], [l + h * .28, b], [l + h * .07, b - h * .2], [l, h / 2], [l + h * .07, t + h * .2]])
        if (shape === "flame") {      // horns at its upper corners
            const y = t + h * .15, c = h * .22
            return "M " + p(l, t) + " Q " + p(l + h * .22, y) + " " + p(l + h * .7, y) + " L " + p(r - h * .7, y) + " Q " + p(r - h * .22, y) + " " + p(r, t) + " L " + p(r, b - c) + " L " + p(r - c, b) + " L " + p(l + c, b) + " L " + p(l, b - c) + " Z"
        }
        if (shape === "frond") return "M " + p(l, h / 2) + " Q " + p(l + h * .3, t) + " " + p(l + h * .95, t) + " L " + p(r - h * .95, t) + " Q " + p(r - h * .3, t) + " " + p(r, h / 2) + " Q " + p(r - h * .3, b) + " " + p(r - h * .95, b) + " L " + p(l + h * .95, b) + " Q " + p(l + h * .3, b) + " " + p(l, h / 2) + " Z"   // a long leaf
        if (shape === "note") { const c = h * .3; return poly([[l, t], [r, t], [r, b - c], [r - c, b], [l, b]]) }
        if (shape === "receipt") {    // torn off the roll
            const c = Math.max(6, Math.round(w / (h * .2))), step = (r - l) / c, d = h * .085, a = []
            for (let k = 0; k < c; k++) a.push([l + k * step, t + d], [l + (k + .5) * step, t])
            a.push([r, t + d], [r, b - d])
            for (let k = c - 1; k >= 0; k--) a.push([l + (k + .5) * step, b], [l + k * step, b - d])
            return poly(a)
        }
        if (shape === "brick") {      // studs on top
            const top = t + h * .13, c = Math.max(3, Math.round(w / (h * .62))), step = (r - l) / c, a = [[l, top]]
            for (let k = 0; k < c; k++) a.push([l + (k + .24) * step, top], [l + (k + .24) * step, t], [l + (k + .76) * step, t], [l + (k + .76) * step, top])
            a.push([r, top], [r, b], [l, b]); return poly(a)
        }
        if (shape === "chalk") {      // by hand, not quite straight
            const wob = (k) => (n(k) - .5) * h * .07 + (i > 2 ? h * .02 : 0)
            return "M " + p(l + h * .08, t + h * .06 + wob(1)) + " Q " + p(w * .3, t + h * .03 + wob(2)) + " " + p(w * .55, t + h * .07 + wob(3)) + " T " + p(r - h * .05, t + h * .06 + wob(4)) + " Q " + p(r - h * .01, h * .4) + " " + p(r - h * .06 + wob(5), b - h * .06)
                 + " Q " + p(w * .7, b - h * .02 + wob(6)) + " " + p(w * .45, b - h * .06 + wob(7)) + " T " + p(l + h * .07, b - h * .05 + wob(8)) + " Q " + p(l + h * .02, h * .6) + " " + p(l + h * .08, t + h * .06 + wob(1)) + " Z"
        }
        if (shape === "eye") return "M " + p(l, h / 2) + " C " + p(l + h * .7, t + h * .1) + " " + p(l + h * 1.0, t) + " " + p(l + h * 1.4, t) + " L " + p(r - h * 1.4, t) + " C " + p(r - h, t) + " " + p(r - h * .7, t + h * .1) + " " + p(r, h / 2)
            + " C " + p(r - h * .7, b - h * .1) + " " + p(r - h, b) + " " + p(r - h * 1.4, b) + " L " + p(l + h * 1.4, b) + " C " + p(l + h, b) + " " + p(l + h * .7, b - h * .1) + " " + p(l, h / 2) + " Z"
        if (shape === "scroll") {     // rolled at both ends
            const c = h * .16
            return "M " + p(l + c, t + c * .5) + " L " + p(r - c, t + c * .5) + " C " + p(r - c * .8, t - c * .15) + " " + p(r, t) + " " + p(r, t + c * .9) + " L " + p(r, b - c * .9) + " C " + p(r, b) + " " + p(r - c * .8, b + c * .15) + " " + p(r - c, b - c * .5)
                 + " L " + p(l + c, b - c * .5) + " C " + p(l + c * .8, b + c * .15) + " " + p(l, b) + " " + p(l, b - c * .9) + " L " + p(l, t + c * .9) + " C " + p(l, t) + " " + p(l + c * .8, t - c * .15) + " " + p(l + c, t + c * .5) + " Z"
        }
        if (shape === "battlement") {
            const c = Math.max(3, Math.round(w / (h * .7))) * 2 + 1, step = (r - l) / c, a = [], d = h * .17
            for (let k = 0; k < c; k++) a.push([l + k * step, t + (k % 2 ? d : 0)], [l + (k + 1) * step, t + (k % 2 ? d : 0)])
            a.push([r, b], [l, b]); return poly(a)
        }
        if (shape === "arch") {       // a gothic plate: each end is a pointed arch lying on its side, with a small step where it begins
            const e = h * .46, k = h * .09
            return "M " + p(l + e, t) + " L " + p(r - e, t) + " L " + p(r - e, t + k) + " Q " + p(r - e * .32, t + h * .13) + " " + p(r, h / 2) + " Q " + p(r - e * .32, b - h * .13) + " " + p(r - e, b - k) + " L " + p(r - e, b)
                 + " L " + p(l + e, b) + " L " + p(l + e, b - k) + " Q " + p(l + e * .32, b - h * .13) + " " + p(l, h / 2) + " Q " + p(l + e * .32, t + h * .13) + " " + p(l + e, t + k) + " Z"
        }
        if (shape === "lantern") return "M " + p(l + h * .4, t) + " L " + p(r - h * .4, t) + " C " + p(r - h * .05, t + h * .12) + " " + p(r, h * .35) + " " + p(r, h * .5) + " C " + p(r, h * .65) + " " + p(r - h * .05, b - h * .12) + " " + p(r - h * .4, b) + " L " + p(l + h * .4, b)
            + " C " + p(l + h * .05, b - h * .12) + " " + p(l, h * .65) + " " + p(l, h * .5) + " C " + p(l, h * .35) + " " + p(l + h * .05, t + h * .12) + " " + p(l + h * .4, t) + " Z"
        if (shape === "dome") return "M " + p(l, b) + " L " + p(l, b - h * .2) + " C " + p(l, t + h * .16) + " " + p(l + h * .5, t) + " " + p(l + h, t) + " L " + p(r - h, t) + " C " + p(r - h * .5, t) + " " + p(r, t + h * .16) + " " + p(r, b - h * .2) + " L " + p(r, b) + " Z"
        if (shape === "saber") return ""
        if (shape === "hatch") { const c = h * .28; return poly([[l + c, t], [w * .36, t], [w * .36 + h * .1, t + h * .1], [w * .64 - h * .1, t + h * .1], [w * .64, t], [r - c, t], [r, t + c], [r, b - c], [r - c, b], [w * .64, b], [w * .64 - h * .1, b - h * .1], [w * .36 + h * .1, b - h * .1], [w * .36, b], [l + c, b], [l, b - c], [l, t + c]]) }
        if (shape === "emblem") return poly([[l, t], [r, t], [r, h * .55], [r - h * .38, b], [l + h * .38, b], [l, h * .55]])
        if (shape === "claw") {       // three cuts through its end
            const d = h * .22, bar = (x, q) => poly([[x, t], [x + q, t], [x + q - d, b], [x - d, b]]) + " "
            return poly([[l, t], [r - h * .56, t], [r - h * .56 - d, b], [l, b]]) + " " + bar(r - h * .44, h * .16) + bar(r - h * .16, h * .16)
        }
        if (shape === "armour") { const c = h * .3; return poly([[l + c, t], [r, t], [r, b - c], [r - c, b], [l, b], [l, t + c]]) }
        if (shape === "blot") {       // it ran, and splashed
            const c = Math.max(7, Math.round(w / (h * .36))), a = []
            for (let k = 0; k < c; k++) a.push([l + h * .3 + (r - l - h * .6) * k / (c - 1), t + h * .07 * n(k + 2)])
            a.push([r - h * .06, t + h * .3], [r, h * .52], [r - h * .12, b - h * .24])
            for (let k = c - 1; k >= 0; k--) a.push([l + h * .3 + (r - l - h * .6) * k / (c - 1), b - h * .08 * n(k + 9)])
            a.push([l + h * .08, b - h * .26], [l, h * .46], [l + h * .1, t + h * .24])
            const mid = (u, v) => [(u[0] + v[0]) / 2, (u[1] + v[1]) / 2]; let d = "", q = mid(a[a.length - 1], a[0]); d = "M " + p(q[0], q[1])
            for (let k = 0; k < a.length; k++) { q = mid(a[k], a[(k + 1) % a.length]); d += " Q " + p(a[k][0], a[k][1]) + " " + p(q[0], q[1]) }
            return d + " Z"
        }
        if (shape === "loot") { const c = h * .22; return poly([[l + c, t], [r - c, t], [r, t + c], [r, b], [l, b], [l, t + c]]) }
        if (shape === "tagged") { const c = h * .3, a = "A " + p(c, c) + " 0 0 1 "; return "M " + p(l + c, t) + " L " + p(r - c, t) + " " + a + p(r, t + c) + " L " + p(r, b - c) + " " + a + p(r - c, b) + " L " + p(l + c, b) + " " + a + p(l, b - c) + " L " + p(l, t + c) + " " + a + p(l + c, t) + " Z" }
        if (shape === "cube") { const d = h * .16; return poly([[l, t + d], [l + d, t], [r, t], [r, b - d], [r - d, b], [l, b]]) }
        if (shape === "sphere") {     // the sphere itself, and the word on a band that comes out of it
            const c = (b - t) / 2, y = h * .15, e = h * .35 - i, x = l + c + Math.sqrt(Math.max(0, c * c - e * e)), a = q => "A " + p(q, q)
            return "M " + p(x, y + i) + " L " + p(r - e, y + i) + " " + a(e) + " 0 0 1 " + p(r - e, h - y - i) + " L " + p(x, h - y - i) + " " + a(c) + " 0 1 1 " + p(x, y + i) + " Z"
        }
        if (shape === "petal") {      // two petals at each end
            const c = h * .5
            return "M " + p(l + c, t) + " L " + p(r - c, t) + " C " + p(r - h * .1, t - h * .02) + " " + p(r + h * .02, h * .3) + " " + p(r - h * .16, h * .5) + " C " + p(r + h * .02, h * .7) + " " + p(r - h * .1, b + h * .02) + " " + p(r - c, b)
                 + " L " + p(l + c, b) + " C " + p(l + h * .1, b + h * .02) + " " + p(l - h * .02, h * .7) + " " + p(l + h * .16, h * .5) + " C " + p(l - h * .02, h * .3) + " " + p(l + h * .1, t - h * .02) + " " + p(l + c, t) + " Z"
        }
        if (shape === "cartouche") {  // the ring that holds a king's name, tied at its end
            const c = (b - t) / 2, e = r - h * .17, a = "A " + p(c, c) + " 0 0 1 "
            return "M " + p(l + c, t) + " L " + p(e - c, t) + " " + a + p(e, h * .5) + " " + a + p(e - c, b) + " L " + p(l + c, b) + " " + a + p(l + c, t) + " Z M " + p(e + h * .03, t) + " L " + p(r, t) + " L " + p(r, b) + " L " + p(e + h * .03, b) + " Z"
        }
        if (shape === "cloud") {
            const c = Math.max(4, Math.round(w / (h * .62))), step = (r - l - h * .4) / c; let d = "M " + p(l + h * .2, b) + " C " + p(l - h * .1, b) + " " + p(l - h * .08, h * .36) + " " + p(l + h * .2, h * .36)
            for (let k = 0; k < c; k++) { const up = h * .27; d += " C " + p(l + h * .2 + step * (k + .02), h * .36 - up * 1.25) + " " + p(l + h * .2 + step * (k + .98), h * .36 - up * 1.25) + " " + p(l + h * .2 + step * (k + 1), h * .36) }
            return d + " C " + p(r + h * .08, h * .36) + " " + p(r + h * .1, b) + " " + p(r - h * .2, b) + " Z"
        }
        if (shape === "bat") {        // two wings, spread
            const y = t + h * .1
            return "M " + p(l, t) + " Q " + p(l + h * .3, y) + " " + p(l + h * .75, y) + " L " + p(r - h * .75, y) + " Q " + p(r - h * .3, y) + " " + p(r, t) + " Q " + p(r - h * .04, h * .46) + " " + p(r - h * .3, h * .58) + " Q " + p(r - h * .5, h * .7) + " " + p(r - h * .56, b)
                 + " L " + p(l + h * .56, b) + " Q " + p(l + h * .5, h * .7) + " " + p(l + h * .3, h * .58) + " Q " + p(l + h * .04, h * .46) + " " + p(l, t) + " Z"
        }
        if (shape === "wings") return poly([[l, t], [r, t], [r - h * .5, b], [l + h * .5, b]])
        if (shape === "hazard") { const c = h * .22; return poly([[l, t], [r - c, t], [r, t + c], [r, b], [l + c, b], [l, b - c]]) }
        if (shape === "shard") return poly([[l + h * .28, t], [r, t], [r - h * .28, b], [l, b]])
        if (shape === "dash") {       // and the lines it leaves behind
            const x = l + h * .62, bar = (y, from) => " M " + p(from, y) + " L " + p(x - h * .1, y) + " L " + p(x - h * .1, y + h * .1) + " L " + p(from, y + h * .1) + " Z"
            return poly([[x, t], [r, t], [r, b], [x, b]]) + bar(t + h * .16, l + h * .22) + bar(t + h * .44, l) + bar(t + h * .72, l + h * .3)
        }
        if (shape === "glitch") {     // some of its lines have slipped
            const rows = [0, -.1, .06, 0, .12, -.05, 0], a = [], k = rows.length, y = q => t + (b - t) * q / k
            rows.forEach((v, q) => a.push([r - h * .12 + h * v, y(q)], [r - h * .12 + h * v, y(q + 1)]))
            for (let q = k - 1; q >= 0; q--) a.push([l + h * .12 + h * rows[q], y(q + 1)], [l + h * .12 + h * rows[q], y(q)])
            return poly(a)
        }
        if (shape === "bubble") {     // said out loud
            const e = b - h * .17, c = (e - t) * .42, a = "A " + p(c, c) + " 0 0 1 "
            return "M " + p(l + c, t) + " L " + p(r - c, t) + " " + a + p(r, t + c) + " L " + p(r, e - c) + " " + a + p(r - c, e) + " L " + p(l + h * .72, e)
                 + " L " + p(l + h * .34, b) + " L " + p(l + h * .42, e) + " L " + p(l + c, e) + " " + a + p(l, e - c) + " L " + p(l, t + c) + " " + a + p(l + c, t) + " Z"
        }
        if (shape === "burst") {
            const c = Math.max(6, Math.round(w / (h * .3))), step = (r - l) / c, d = h * .13, a = []
            for (let k = 0; k < c; k++) a.push([l + k * step + (k ? 0 : d), t + d], [l + (k + .5) * step, t])
            a.push([r - d, t + d], [r, t + h * .32], [r - d, h / 2], [r, b - h * .32], [r - d, b - d])
            for (let k = c - 1; k >= 0; k--) a.push([l + (k + .5) * step, b], [l + k * step + (k ? 0 : d), b - d])
            a.push([l, b - h * .32], [l + d, h / 2], [l, t + h * .32])
            return poly(a)
        }
        if (shape === "sign") return poly([[l, t], [r - h * .4, t], [r, h / 2], [r - h * .4, b], [l, b]])
        if (shape === "stone") return poly([[l + h * .2, t], [r - h * .2, t], [r, t + h * .3], [r - h * .06, b - h * .16], [r - h * .24, b], [l + h * .24, b], [l + h * .06, b - h * .16], [l, t + h * .3]])
        if (shape === "leaf") {
            const c = h * .72 - i, e = h * .12, a = (q) => "A " + p(q, q) + " 0 0 1 "
            return "M " + p(l + c, t) + " L " + p(r - e, t) + " " + a(e) + p(r, t + e) + " L " + p(r, b - c) + " " + a(c) + p(r - c, b) + " L " + p(l + e, b) + " " + a(e) + p(l, b - e) + " L " + p(l, t + c) + " " + a(c) + p(l + c, t) + " Z"
        }
        if (shape === "brush") {      // one stroke, running dry at the end
            const a = [[r - h * .06, t + h * .08], [r - h * .2, t + h * .24], [r, t + h * .32], [r - h * .26, h * .5], [r - h * .04, h * .62], [r - h * .2, b - h * .2], [r - h * .1, b - h * .05]]
            return "M " + p(l + h * .1, t + h * .14) + " Q " + p(w * .3, t - h * .01) + " " + p(w * .55, t + h * .06) + " L " + a.map(q => p(q[0], q[1])).join(" L ")
                 + " Q " + p(w * .5, b + h * .01) + " " + p(l + h * .3, b - h * .03) + " Q " + p(l - h * .06, b - h * .12) + " " + p(l + h * .06, h * .56) + " Q " + p(l + h * .14, h * .34) + " " + p(l + h * .1, t + h * .14) + " Z"
        }
        if (shape === "jigsaw") {
            const k = h * .17, e = r - k * 1.5, a = "A " + p(k, k) + " 0 1 1 ", o = "A " + p(k, k) + " 0 1 0 "
            return "M " + p(l, t) + " L " + p(e, t) + " L " + p(e, h / 2 - k * .7) + " " + a + p(e, h / 2 + k * .7) + " L " + p(e, b) + " L " + p(l, b) + " L " + p(l, h / 2 + k * .7) + " " + o + p(l, h / 2 - k * .7) + " Z"
        }
        if (shape === "banner") { const c = h * .34; return poly([[l, t], [r, t], [r - c, h / 2], [r, b], [l, b], [l + c, h / 2]]) }
        if (shape === "plaque") {
            const c = h * .34, m = h * .2
            return poly([[l + c, t], [r - c, t], [r - c, t + m], [r - c * .55, t + m], [r, h / 2], [r - c * .55, b - m], [r - c, b - m], [r - c, b],
                         [l + c, b], [l + c, b - m], [l + c * .55, b - m], [l, h / 2], [l + c * .55, t + m], [l + c, t + m]])
        }
        if (shape === "comic") return poly([[l + h * .1, t], [r, t], [r - h * .1, b], [l, b]])
        if (shape === "pixel") {      // two steps at each corner
            const s = Math.max(2, Math.round(h / 12))
            return poly([[l + 2 * s, t], [r - 2 * s, t], [r - 2 * s, t + s], [r - s, t + s], [r - s, t + 2 * s], [r, t + 2 * s],
                         [r, b - 2 * s], [r - s, b - 2 * s], [r - s, b - s], [r - 2 * s, b - s], [r - 2 * s, b], [l + 2 * s, b],
                         [l + 2 * s, b - s], [l + s, b - s], [l + s, b - 2 * s], [l, b - 2 * s], [l, t + 2 * s], [l + s, t + 2 * s], [l + s, t + s], [l + 2 * s, t + s]])
        }
        const c = shape === "slab" || shape === "bill" || shape === "plan" || shape === "score" || shape === "film" || shape === "sight" ? 0 : shape === "plate" ? h * .12 : shape === "card" ? h * .16 : shape === "tape" ? h * .1 : shape === "crate" || shape === "bars" ? h * .05 : shape === "block" ? Math.min(12, (h - 2 * i) / 2) : shape === "candy" ? (h - 2 * i) * .42 : (h - 2 * i) / 2
        if (c <= 0) return poly([[l, t], [r, t], [r, b], [l, b]])
        const a = "A " + p(c, c) + " 0 0 1 "
        return "M " + p(l + c, t) + " L " + p(r - c, t) + " " + a + p(r, t + c) + " L " + p(r, b - c) + " " + a + p(r - c, b)
             + " L " + p(l + c, b) + " " + a + p(l, b - c) + " L " + p(l, t + c) + " " + a + p(l + c, t) + " Z"
    }
    // What is drawn on it: snow, rivets, stripes, the holes of a film. "" for the plain ones.
    function marks(w, h) {
        const p = (x, y) => x.toFixed(1) + " " + y.toFixed(1), poly = a => "M " + a.map(q => p(q[0], q[1])).join(" L ") + " Z "
        const dot = (x, y, q) => "M " + p(x - q, y) + " a " + p(q, q) + " 0 1 0 " + p(2 * q, 0) + " a " + p(q, q) + " 0 1 0 " + p(-2 * q, 0) + " Z "
        const box = (x, y, a, b) => poly([[x, y], [x + a, y], [x + a, y + b], [x, y + b]])
        let d = ""
        if (shape === "frost") {      // snow lies on it
            const c = Math.max(3, Math.round(w / (h * .5))), step = w / c
            d = "M " + p(0, 0) + " L " + p(w, 0) + " L " + p(w, h * .1)
            for (let k = c; k > 0; k--) d += " q " + p(-step / 2, h * (k % 2 ? .16 : .07)) + " " + p(-step, 0)
            return d + " Z"
        }
        const dia = (x, y, q) => poly([[x, y - q], [x + q, y], [x, y + q], [x - q, y]])
        if (shape === "papel") {
            const c = Math.max(3, Math.round(w / (h * .42))), step = w / c
            for (let k = 0; k < c; k++) d += dot((k + .5) * step, h * .87, h * .042) + dia((k + .5) * step, h * .11, h * .05) + (k ? dot(k * step, h * .8, h * .026) + dot(k * step, h * .11, h * .022) : "")
            return d
        }
        if (shape === "planks") { for (const x of [h * .22, w - h * .22]) d += dot(x, h * .26, h * .045) + dot(x, h * .74, h * .045); return d }
        if (shape === "note") return poly([[w - h * .3, h - 1], [w - 1, h * .7], [w - h * .28, h * .72]])   // a corner turned up
        if (shape === "crate") { for (const x of [h * .34, w - h * .36]) d += box(x, 0, h * .022, h); for (const x of [h * .18, w - h * .18]) d += dot(x, h * .22, h * .045) + dot(x, h * .78, h * .045); return d }
        if (shape === "sight") {      // brackets at its corners
            const a = h * .3, q = Math.max(2, h * .06)
            for (const x of [0, w]) for (const y of [0, h]) d += box(x ? w - a : 0, y ? h - q : 0, a, q) + box(x ? w - q : 0, y ? h - a : 0, q, a)
            return d
        }
        if (shape === "sign") return dot(h * .2, h / 2, h * .055) + dot(w - h * .3, h / 2, h * .055)
        if (shape === "plate") { for (const x of [h * .2, w - h * .2]) for (const y of [h * .2, h * .8]) d += dot(x, y, h * .07); return d }
        if (shape === "film") {
            const c = Math.max(5, Math.round(w / (h * .32))), step = w / c
            for (let k = 0; k < c; k++) d += box((k + .28) * step, h * .055, step * .44, h * .11) + box((k + .28) * step, h * .835, step * .44, h * .11)
            return d
        }
        if (shape === "scroll") return box(h * .16, h * .1, h * .025, h * .8) + box(w - h * .185, h * .1, h * .025, h * .8) + box(h * .34, h * .17, w - h * .68, h * .02) + box(h * .34, h * .81, w - h * .68, h * .02)
        if (shape === "saber") return box(h * .06, h * .38, h * .74, h * .24) + box(h * .84, h * .32, h * .08, h * .36)
        if (shape === "bill") { const e = h * .025; return box(h * .1, h * .1, w - h * .2, e) + box(h * .1, h * .875, w - h * .2, e) + box(h * .1, h * .1, e, h * .8) + box(w - h * .125, h * .1, e, h * .8) }
        if (shape === "plan") { for (const x of [0, w]) for (const y of [0, h]) d += box(x - h * .12, y - 1, h * .24, 2) + box(x - 1, y - h * .12, 2, h * .24); return d }
        if (shape === "score") { for (let x = h * .12; x < w - h * .08; x += h * .19) d += dot(x, h * .1, h * .042) + dot(x, h * .9, h * .042); for (const y of [.3, .5, .7]) d += dot(h * .12, h * y, h * .042) + dot(w - h * .12, h * y, h * .042); return d }
        if (shape === "cube") { const q = h * .16; return poly([[w - q, q], [w, 0], [w, h - q], [w - q, h]]) + box(0, q, w - q, h * .025) + box(h * .1, h * .3, h * .1, h * .1) + box(h * .2, h * .74, h * .1, h * .1) + box(w - h * .5, h * .26, h * .1, h * .1) + box(w - h * .38, h * .78, h * .1, h * .1) }
        if (shape === "sphere") return poly([[w - h * .42, h * .36], [w - h * .32, h * .5], [w - h * .42, h * .64], [w - h * .52, h * .5]])
        return ""
    }
    background: Item {
        id: bg
        Item {    // what looks over the edge; a button one sees through hides the rest of it all the same
            x: 0; y: -40 * sp.unit; width: bg.width; height: 40 * sp.unit + (sp.open ? 0 : bg.height * .4); clip: sp.open
            Repeater {
                model: sp.props.length && !app.still ? 3 : 0
                Image {
                    required property int index
                    readonly property real up: Math.max(0, Math.min(1, sp.near * 1.6 - .3 * ((index + sp.seed) % 3)))
                    readonly property real turn: ((sp.seed * 7 + index * 53) % 40) - 20
                    width: 27 * sp.unit; height: width; sourceSize: Qt.size(96, 96); mipmap: true
                    visible: up > 0; opacity: up
                    x: bg.width * [.24, .52, .80][index] - width / 2 + ((sp.seed * 13 + index * 31) % 17 - 8) * sp.unit
                    y: 40 * sp.unit + bg.height * .10 - (height * .74 + 2.5 * sp.unit * Math.sin(own_.go * 2 + index * 2.1)) * up
                    rotation: turn * up + 5 * Math.sin(own_.go * 2 + index)
                    source: visible ? (sp.props[index] || "").replace("%23fff", encodeURIComponent(String(Qt.lighter(Qt.rgba(sp.key.r, sp.key.g, sp.key.b, 1), 1.25)))) : ""
                }
            }
        }
        readonly property bool thick: sp.shape === "pixel" || sp.shape === "candy" || sp.shape === "brick"   // these stand on their own edge
        readonly property real drop: thick ? Math.round(sp.height * .09) : 0
        RectangularShadow {           // the light it throws: neon always, the others when pointed at
            property real strong: sp.hovered || sp.visualFocus ? sp.shape === "neon" ? .75 : .5 : sp.shape === "neon" ? .45 : 0
            Behavior on strong { enabled: !app.still; NumberAnimation { duration: 180 } }
            anchors { fill: parent; margins: sp.shape === "neon" ? 0 : sp.height * .1 } visible: strong > 0
            radius: height / 2; blur: 22 * sp.unit; spread: 1; color: Qt.alpha(sp.key, strong)
        }
        Shape {
            y: bg.drop; width: bg.width; height: bg.height
            visible: bg.thick
            preferredRendererType: Shape.CurveRenderer
            ShapePath { strokeWidth: -1; fillColor: Qt.darker(sp.key, 1.7); PathSvg { path: bg.width > 0 ? sp.outline(bg.width, bg.height, 0) : "" } }
        }
        Shape {
            width: bg.width; height: bg.height; y: sp.down ? bg.drop : 0
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: sp.visualFocus ? 3 : sp.open ? 1.5 : -1; strokeColor: sp.visualFocus ? "white" : sp.ink
                fillGradient: LinearGradient {
                    x1: 0; x2: 0; y1: 0; y2: bg.height
                    GradientStop { position: 0; color: sp.lit(0) }
                    GradientStop { position: .42; color: sp.lit(1) }
                    GradientStop { position: .58; color: sp.lit(2) }
                    GradientStop { position: 1; color: sp.lit(3) }
                }
                PathSvg { path: bg.width > 0 ? sp.outline(bg.width, bg.height, 1) : "" }
            }
            ShapePath {   // a second, finer line inside
                strokeWidth: 1; fillColor: "transparent"
                strokeColor: ["engraved", "ticket", "reactor", "card", "rune", "chalk", "arch", "tagged", "hatch", "armour", "tape"].indexOf(sp.shape) >= 0 ? Qt.alpha(sp.ink, .45) : "transparent"
                PathSvg { path: bg.width > 0 ? sp.outline(bg.width, bg.height, Math.max(4, bg.height * .1)) : "" }
            }
            ShapePath {
                strokeWidth: -1; fillColor: sp.shape === "frost" ? "white" : sp.shape === "sight" || sp.shape === "saber" ? sp.ink : sp.shape === "cube" ? Qt.alpha("#2a1608", .5) : sp.shape === "loot" ? Qt.alpha("#0b0709", .8) : sp.shape === "film" ? Qt.alpha("#0b0709", .85) : Qt.alpha(sp.ink, .5)
                PathSvg { path: bg.width > 0 ? sp.marks(bg.width, bg.height) : "" }
            }
        }
        Shape {   // grass grows on it, a pixel at a time
            visible: sp.shape === "cube"; width: bg.width; height: bg.height
            ShapePath {
                strokeWidth: -1; fillColor: sp.hovered ? "#7ccf4c" : "#69b53e"
                PathSvg {
                    path: {
                        if (sp.shape !== "cube" || bg.width <= 0) return ""
                        const h = bg.height, w = bg.width, d = h * .16, q = h * .075, c = Math.floor((w - d) / q)
                        let s = "M 0 " + d + " L " + d + " 0 L " + w + " 0 L " + (w - d) + " " + d
                        for (let k = c; k > 0; k--) { const y = d + q * [1, 2, 1, 1, 3, 2, 1, 2, 2, 1, 3, 1, 2][k % 13]; s += " L " + (k === c ? w - d : k * q) + " " + y + " L " + ((k - 1) * q) + " " + y }
                        return s + " Z"
                    }
                }
            }
        }
        Rectangle { visible: sp.shape === "saber"; x: sp.height * .95; y: parent.height * .16; width: parent.width - x; height: parent.height * .68; radius: height / 2; color: Qt.alpha(sp.key, sp.hovered ? .75 : .5); border { width: 2; color: Qt.tint("white", Qt.alpha(sp.key, .25)) } }
        Shape {   // the light that runs over it, and the flash when it is struck
            width: bg.width; height: bg.height; y: sp.down ? bg.drop : 0
            visible: sp.glint >= 0 || sp.flash > 0
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                id: shine
                readonly property real at: sp.glint * 1.5 - .25
                readonly property color glow: Qt.alpha("white", sp.flash + (sp.glint >= 0 ? sp.open ? .28 : .5 : 0))
                strokeWidth: -1
                fillGradient: LinearGradient {
                    x1: (shine.at - .16) * bg.width; x2: (shine.at + .16) * bg.width; y1: 0; y2: bg.height * .5
                    GradientStop { position: 0; color: Qt.alpha("white", sp.flash) }
                    GradientStop { position: .5; color: shine.glow }
                    GradientStop { position: 1; color: Qt.alpha("white", sp.flash) }
                }
                PathSvg { path: bg.width > 0 && (sp.glint >= 0 || sp.flash > 0) ? sp.outline(bg.width, bg.height, 1) : "" }
            }
        }
    }
    Image {   // pressed: it comes out of the button
        id: leaps
        property real go: 1
        z: 5; visible: go < 1; anchors.centerIn: parent; width: sp.height * 1.1; height: width; source: go < 1 ? sp.emblem : ""; sourceSize: Qt.size(256, 256); mipmap: true
        scale: .5 + 3.2 * go; opacity: .75 * (1 - go); rotation: sp.moves === 5 || sp.moves === 3 ? 70 * go : 0
        NumberAnimation { id: leap; target: leaps; property: "go"; from: 0; to: 1; duration: 620; easing.type: Easing.OutCubic }
    }
    contentItem: Item {
        implicitWidth: row.implicitWidth; implicitHeight: row.implicitHeight
        Row {
            id: row
            anchors.centerIn: parent
            anchors.verticalCenterOffset: sp.sits
            spacing: (sp.shape === "sphere" ? 15 : 9) * sp.unit
            Item {
                visible: sp.mark !== "" && sp.text !== ""; width: Math.round((sp.shape === "sphere" ? 32 : 25) * sp.unit); height: width; anchors.verticalCenter: parent.verticalCenter
                Image {
                    id: own_
                    anchors.fill: parent; source: sp.mark; sourceSize: Qt.size(96, 96); mipmap: true
                    property real go: 0
                    NumberAnimation on go { running: sp.alive && sp.mark !== "" && sp.near > 0; from: 0; to: Math.PI * 2; duration: 3600; loops: Animation.Infinite; onRunningChanged: if (!running) own_.go = 0 }
                    readonly property real big: 2.2 * sp.near
                    rotation: sp.moves === 3 || sp.moves === 5 ? 9 * big * Math.sin(go) : sp.moves === 4 ? 12 * big * Math.sin(go) : sp.moves === 7 ? 7 * big * Math.sin(go * 3) : 0
                    transformOrigin: sp.moves === 4 ? Item.Top : Item.Center
                    scale: sp.moves === 6 ? 1 + .09 * big * Math.max(0, Math.sin(go * 2)) : 1
                    transform: Translate { x: sp.moves === 2 ? 1.6 * own_.big * sp.unit * Math.sin(own_.go) : 0; y: sp.moves === 0 ? -1.8 * own_.big * sp.unit * Math.sin(own_.go) : sp.moves === 1 ? 1.8 * own_.big * sp.unit * Math.sin(own_.go) : 0 }
                }
            }
            Icon { anchors.verticalCenter: parent.verticalCenter; name: sp.iconName; size: Math.round(17 * sp.unit); color: sp.ink; visible: sp.iconName !== "" }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: sp.caps ? sp.text.toUpperCase() : sp.text
                color: sp.ink
                font: sp.lettered
            }
        }
    }
}
