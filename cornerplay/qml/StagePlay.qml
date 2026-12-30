import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes

// The stage's own button. It takes after the game's logo (own: lettering.py's facts): set in the typeface the name
// looks most like, in the logo's colour. Its outline is one of eight, and goes with the kind of game (themes.STYLES);
// all are the same height, symmetrical, and hold the word in their middle.
AbstractButton {
    id: sp
    property string style: "poster"
    property color colour: app.theme.primary   // the game's
    property var own: ({})
    property string kind: ""
    property real unit: 1
    property Component lead: null        // before the word: a controller's button (TvView)
    // While something is done to the game, the button says so and fills with its colour.
    property string job: ""
    property real progress: -1           // 0 .. 100, or below 0 when nobody knows
    readonly property bool busy: job !== ""
    readonly property string doing: ({ install: qsTr("Installing"), update: qsTr("Updating"), dlc: qsTr("Installing DLC"), move: qsTr("Moving"), verify: qsTr("Checking files"),
                                       fix: qsTr("Fixing"), queued: qsTr("Queued"), paused: qsTr("Paused") })[job] || qsTr("Removing")
    readonly property bool counts: busy && progress >= 0 && job !== "queued" && job !== "uninstall"
    readonly property string says: !busy ? text : counts ? doing + " " + Math.floor(progress) + "%" : ["queued", "paused", "uninstall"].indexOf(job) >= 0 ? doing : qsTr("Starting…")
    property real filled: !busy ? 1 : counts ? Math.min(1, progress / 100) : 0
    Behavior on filled { enabled: sp.busy && !app.still; NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
    readonly property var shapes: ({
        steam: "cut", war: "cut", hud: "cut", glitch: "cut", stars: "cut", airlock: "cut", mech: "cut", heist: "cut", arena: "cut", nuclear: "cut", storm: "cut", rain: "cut", loot: "cut", blueprint: "cut", saber: "cut", planet: "cut",
        frame: "notch", myth: "notch", map: "notch", siege: "notch", fallen: "notch", magic: "notch", cards: "notch", tomb: "notch", pirate: "notch", sand: "notch",
        manor: "point", vampire: "point", hell: "point", dread: "point", horde: "point", north: "point", ash: "point",
        sea: "pill", snow: "pill", forest: "pill", jungle: "pill", farm: "pill", garden: "pill", blossom: "pill", dream: "pill", lantern: "pill", pals: "pill", kitchen: "pill", skies: "pill", wash: "pill", abyss: "pill", cave: "pill",
        toys: "soft", dots: "soft", fiesta: "soft", school: "soft", clues: "soft", noir: "soft", cinema: "soft", tape: "soft", ink: "soft", music: "soft", torn: "soft", slats: "soft",
        speed: "slant", rays: "slant", hero: "slant", shards: "slant", pixels: "pixel", blocks: "cube" })
    // a game of no particular kind: what goes with its lettering
    readonly property var lettered_: ({ engraved: "notch", ticket: "notch", slab: "slant", comic: "slant", pixel: "pixel", cut: "cut", blade: "point", pill: "pill", candy: "pill", bubble: "pill" })
    readonly property bool named: !!own.family
    readonly property string shape: shapes[kind] || (named ? own.family === "Bungee" ? "cut" : lettered_[own.shape] : style === "slash" ? "slant" : "") || "soft"
    // earth for a world of blocks; a plain white logo gives warm paper, not a glaring slab
    readonly property color key: shape === "cube" ? Qt.tint("#8a6040", Qt.alpha(colour, .16)) : Math.min(colour.r, colour.g, colour.b) > .93 ? "#ece7e1" : colour
    readonly property color ink: shape === "cube" ? "white" : .299 * key.r + .587 * key.g + .114 * key.b > .4 ? "#101014" : "white"
    readonly property string face: named ? own.family : ({ slash: "Barlow Condensed", monolith: "Barlow Condensed", hush: "Lora", poster: "Outfit" })[style] || app.titleFamily
    readonly property int weight: named ? own.weight || 400 : style === "poster" || style === "hush" ? 650 : 700
    readonly property bool caps: named ? !!own.caps : style === "slash" || style === "monolith"
    readonly property real lean: named && own.lean ? Math.tan(Math.min(15, own.lean) * Math.PI / 180) : shape === "slant" ? .14 : 0
    readonly property font lettered: {
        const varies = ["Cinzel", "Lora", "Grenze Gotisch", "Oxanium", "Pixelify Sans", "Baloo 2", "Outfit"].indexOf(face) >= 0
        return Qt.font({ family: face, weight: weight, variableAxes: varies ? ({ "wght": weight }) : ({}),
                         pixelSize: Math.round((({ "Michroma": 16, "Bungee": 18, "Grenze Gotisch": 25, "Bangers": 24, "Caveat Brush": 24, "Baloo 2": 21 })[face] || 20) * unit),
                         letterSpacing: style === "monolith" && !named ? 2 * unit : shape === "notch" ? unit : 0 })
    }
    readonly property real sits: shape === "cube" ? height * .07 : 0   // the grass takes some of its height
    leftPadding: 32 * unit; rightPadding: 32 * unit; topPadding: 0; bottomPadding: 0
    implicitHeight: Math.round(46 * unit)
    implicitWidth: Math.max(Math.round(132 * unit), contentItem.implicitWidth + leftPadding + rightPadding)
    Accessible.name: says
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    scale: down ? .97 : 1
    Behavior on scale { enabled: !app.still; NumberAnimation { duration: 120 } }

    // The outline in a box of w by h.
    function outline(w, h) {
        const p = (x, y) => x.toFixed(1) + " " + y.toFixed(1), poly = a => "M " + a.map(q => p(q[0], q[1])).join(" L ") + " Z"
        const corners = (c, sweep) => {
            const a = "A " + p(c, c) + " 0 0 " + sweep + " "
            return "M " + p(c, 0) + " L " + p(w - c, 0) + " " + a + p(w, c) + " L " + p(w, h - c) + " " + a + p(w - c, h) + " L " + p(c, h) + " " + a + p(0, h - c) + " L " + p(0, c) + " " + a + p(c, 0) + " Z"
        }
        if (shape === "cut") { const c = h * .17; return poly([[c, 0], [w - c, 0], [w, c], [w, h - c], [w - c, h], [c, h], [0, h - c], [0, c]]) }
        if (shape === "point") { const c = h * .2; return poly([[c, 0], [w - c, 0], [w, h / 2], [w - c, h], [c, h], [0, h / 2]]) }
        if (shape === "slant") { const c = h * .14; return poly([[c, 0], [w, 0], [w - c, h], [0, h]]) }
        if (shape === "cube") { const c = h * .16; return poly([[0, c], [c, 0], [w, 0], [w, h - c], [w - c, h], [0, h]]) }
        if (shape === "pixel") {      // two steps at each corner
            const s = Math.max(2, Math.round(h / 12))
            return poly([[2 * s, 0], [w - 2 * s, 0], [w - 2 * s, s], [w - s, s], [w - s, 2 * s], [w, 2 * s], [w, h - 2 * s], [w - s, h - 2 * s], [w - s, h - s], [w - 2 * s, h - s],
                         [w - 2 * s, h], [2 * s, h], [2 * s, h - s], [s, h - s], [s, h - 2 * s], [0, h - 2 * s], [0, 2 * s], [s, 2 * s], [s, s], [2 * s, s]])
        }
        return shape === "notch" ? corners(h * .13, 0) : corners(shape === "pill" ? h / 2 : h * .14, 1)
    }
    background: Item {
        id: bg
        component Drawn: Shape {
            id: drawn
            property real inset: 0
            property alias fill: line.fillColor
            property alias edge: line.strokeColor
            property alias thick: line.strokeWidth
            x: inset; y: inset; width: bg.width - 2 * inset; height: bg.height - 2 * inset
            preferredRendererType: Shape.CurveRenderer
            ShapePath { id: line; strokeWidth: -1; fillColor: "transparent"; PathSvg { path: drawn.width > 0 && drawn.height > 0 ? sp.outline(drawn.width, drawn.height) : "" } }
        }
        Drawn { visible: sp.busy; fill: Qt.tint("#141216", Qt.alpha(sp.key, .3)); thick: 1; edge: Qt.alpha(sp.key, .5) }
        Item {   // as far as the colour has come
            width: bg.width * sp.filled; height: bg.height; clip: sp.busy
            Drawn {
                fill: Qt.lighter(sp.key, sp.hovered || sp.visualFocus ? 1.12 : 1)
                Behavior on fill { enabled: !app.still; ColorAnimation { duration: 180 } }
            }
            Drawn { visible: sp.shape === "notch"; inset: Math.max(4, bg.height * .1); thick: 1; edge: Qt.alpha(sp.ink, .28) }
            Shape {   // a block has a side in the shade, and grass on it, a pixel at a time
                visible: sp.shape === "cube"; width: bg.width; height: bg.height
                readonly property real d: bg.height * .16
                ShapePath { strokeWidth: -1; fillColor: Qt.alpha("#2a1608", .5); PathSvg { path: sp.shape !== "cube" ? "" : `M ${bg.width - bg.height * .16} ${bg.height * .16} L ${bg.width} 0 L ${bg.width} ${bg.height * .84} L ${bg.width - bg.height * .16} ${bg.height} Z` } }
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
        }
        Drawn { visible: sp.visualFocus; inset: -4; thick: 2; edge: "white" }
    }
    contentItem: Item {
        id: inside
        implicitWidth: lit.implicitWidth; implicitHeight: lit.implicitHeight
        TextMetrics { id: widest; font: sp.lettered; text: sp.caps ? (sp.doing + " 100%").toUpperCase() : sp.doing + " 100%" }
        component Face: Row {
            property color ink
            spacing: 8 * sp.unit
            Loader { anchors.verticalCenter: parent.verticalCenter; sourceComponent: sp.lead; visible: !!sp.lead }
            Text {
                id: word_
                anchors.verticalCenter: parent.verticalCenter
                text: sp.caps ? sp.says.toUpperCase() : sp.says
                width: sp.counts ? Math.ceil(widest.advanceWidth) + 1 : implicitWidth   // it keeps its width while it counts
                horizontalAlignment: Text.AlignHCenter
                color: parent.ink
                font: sp.lettered
                transform: Matrix4x4 { matrix: sp.lean ? Qt.matrix4x4(1, -sp.lean, 0, word_.height * sp.lean / 2, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) : Qt.matrix4x4() }
            }
        }
        // the word twice, each in the ink that is read on its side of the edge
        Item {
            x: -sp.leftPadding; width: sp.width * sp.filled; height: sp.height; clip: sp.busy
            Face { id: lit; ink: sp.ink; x: (sp.width - width) / 2; y: (sp.height - height) / 2 + sp.sits }
        }
        Item {
            visible: sp.busy; x: sp.width * sp.filled - sp.leftPadding; width: sp.width * (1 - sp.filled); height: sp.height; clip: true
            Face { ink: "white"; x: (sp.width - width) / 2 - sp.width * sp.filled; y: lit.y }
        }
    }
}
