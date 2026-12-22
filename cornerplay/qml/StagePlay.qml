import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes

// The stage's own button. It takes after the game's logo (own: lettering.py's facts): set in the typeface the
// name looks most like, in the logo's colour, on a shape that goes with it. Without a logo that could be read
// it follows the picture's style: a slanted slab, an outline, wide capitals, a block.
AbstractButton {
    id: sp
    property string style: "poster"
    property color key: app.theme.primary
    property var own: ({})
    property string iconName: "play"
    property real unit: 1
    readonly property bool named: !!own.family
    readonly property string shape: named ? own.shape : ({ slash: "slab", hush: "outline", monolith: "slab" })[style] || "block"
    readonly property string face: named ? own.family : ({ slash: "Barlow Condensed", monolith: "Barlow Condensed", hush: "Lora", poster: "Outfit" })[style] || app.titleFamily
    readonly property int weight: named ? own.weight || 400 : style === "poster" || style === "hush" ? 650 : 700
    readonly property bool caps: named ? !!own.caps : style === "slash" || style === "monolith"
    // drawn as lines instead of filled: the quiet, thin ones
    readonly property bool open: shape === "outline" || (shape === "engraved" && weight < 700) || (shape === "pill" && weight < 450)
    readonly property color ink: open ? (named ? Qt.tint("white", Qt.alpha(key, .75)) : "white") : .299 * key.r + .587 * key.g + .114 * key.b > .4 ? "#101014" : "white"
    readonly property color fill: open ? Qt.alpha(hovered ? key : "#0b0709", hovered ? .3 : .5) : hovered ? Qt.lighter(key, 1.12) : key
    readonly property real tilt: named ? own.lean ? Math.tan(Math.min(20, own.lean) * Math.PI / 180) : 0 : style === "slash" ? .25 : 0
    readonly property font lettered: {
        const varies = ["Cinzel", "Lora", "Grenze Gotisch", "Oxanium", "Pixelify Sans", "Baloo 2", "Outfit"].indexOf(face) >= 0
        return Qt.font({ family: face, weight: weight, variableAxes: varies ? ({ "wght": weight }) : ({}),
                         pixelSize: Math.round((({ "Michroma": 16, "Bungee": 18, "Grenze Gotisch": 25, "Bangers": 24, "Caveat Brush": 24, "Baloo 2": 21 })[face] || 20) * unit),
                         letterSpacing: style === "monolith" && !named ? 4 * unit : shape === "engraved" ? 1.5 * unit : shape === "slab" ? 1 : 0 })
    }
    leftPadding: (shape === "blade" || shape === "ticket" ? 34 : 26) * unit; rightPadding: leftPadding; topPadding: 0; bottomPadding: 0
    implicitHeight: Math.round(46 * unit)
    implicitWidth: contentItem.implicitWidth + leftPadding + rightPadding
    Accessible.name: text
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    scale: down ? .97 : 1
    Behavior on scale { enabled: !app.still; NumberAnimation { duration: 90 } }
    transform: Matrix4x4 { matrix: sp.tilt ? Qt.matrix4x4(1, -sp.tilt, 0, sp.height * sp.tilt / 2, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) : Qt.matrix4x4() }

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
        if (shape === "comic") return poly([[l, t + h * .1], [r - h * .06, t], [r, b - h * .08], [l + h * .1, b]])
        if (shape === "pixel") {      // two steps at each corner
            const s = Math.max(2, Math.round(h / 12))
            return poly([[l + 2 * s, t], [r - 2 * s, t], [r - 2 * s, t + s], [r - s, t + s], [r - s, t + 2 * s], [r, t + 2 * s],
                         [r, b - 2 * s], [r - s, b - 2 * s], [r - s, b - s], [r - 2 * s, b - s], [r - 2 * s, b], [l + 2 * s, b],
                         [l + 2 * s, b - s], [l + s, b - s], [l + s, b - 2 * s], [l, b - 2 * s], [l, t + 2 * s], [l + s, t + 2 * s], [l + s, t + s], [l + 2 * s, t + s]])
        }
        const c = shape === "slab" ? 0 : shape === "block" ? Math.min(12, (h - 2 * i) / 2) : shape === "candy" ? (h - 2 * i) * .42 : (h - 2 * i) / 2
        if (c <= 0) return poly([[l, t], [r, t], [r, b], [l, b]])
        const a = "A " + p(c, c) + " 0 0 1 "
        return "M " + p(l + c, t) + " L " + p(r - c, t) + " " + a + p(r, t + c) + " L " + p(r, b - c) + " " + a + p(r - c, b)
             + " L " + p(l + c, b) + " " + a + p(l, b - c) + " L " + p(l, t + c) + " " + a + p(l + c, t) + " Z"
    }
    background: Item {
        id: bg
        readonly property bool thick: sp.shape === "pixel" || sp.shape === "candy"   // these stand on their own edge
        readonly property real drop: thick ? Math.round(sp.height * .09) : 0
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
                fillColor: sp.fill
                PathSvg { path: bg.width > 0 ? sp.outline(bg.width, bg.height, 1) : "" }
            }
            ShapePath {   // a second, finer line inside
                strokeWidth: 1; fillColor: "transparent"
                strokeColor: sp.shape === "engraved" || sp.shape === "ticket" ? Qt.alpha(sp.ink, .45) : "transparent"
                PathSvg { path: bg.width > 0 ? sp.outline(bg.width, bg.height, Math.max(4, bg.height * .1)) : "" }
            }
        }
    }
    contentItem: Item {
        implicitWidth: row.implicitWidth; implicitHeight: row.implicitHeight
        Row {
            id: row
            anchors.centerIn: parent
            spacing: 9 * sp.unit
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
