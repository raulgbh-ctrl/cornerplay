import QtQuick
import QtQuick.Effects

// A game's own logo (transparent art) when one loads, otherwise its title in big type.
Item {
    id: lt
    property var logos: []
    property string title: ""
    property color color: "white"
    property int pixelSize: 36
    property int logoHeight: 96
    property int maxWidth: 520
    property int largest: logoHeight   // it may grow to this: loaded once at that size, it does not blink on the way
    property string family: app.titleFamily  // TV mode's skins choose their own
    readonly property bool hasLogo: logo.status === Image.Ready
    // How the logo that shows is lettered (lettering.py): what stands beside it can follow. {} until known.
    property var lettering: ({})
    property bool study: false
    property string kind: ""        // how its stage is dressed: sets the name of a game without a logo
    property bool centred: false
    readonly property var made: kind !== "" && (!hasLogo || lettering.none) ? app.titleFace(kind) : ({})
    readonly property var own: hasLogo && !lettering.none ? lettering : pending ? ({}) : made   // what stands beside it follows this
    property bool fades: true      // false: it takes over from the same logo, already up
    // The logo is on its way: its place is kept, and the plain title does not flash up before it.
    readonly property bool failed: logo.status === Image.Error && logo.at >= (logos || []).length - 1 || String(logo.source) === ""
    property bool late: false
    readonly property bool pending: !hasLogo && !failed && !late
    property string read: ""        // the logo whose lettering is known
    readonly property bool settled: hasLogo ? !study || read === shown : !pending
    onPendingChanged: { if (pending) patience.restart(); else patience.stop() }
    onLogosChanged: { late = false; waited = false }
    Component.onCompleted: if (pending) patience.restart()
    Timer { id: patience; interval: 500; onTriggered: lt.late = true }
    readonly property string shown: study && hasLogo ? String(logo.source) : ""
    onShownChanged: Qt.callLater(look)   // a logo Qt still holds is ready while its size is being worked out
    onTitleChanged: if (shown) look()
    function look() { if (shown) learn(shown, app.lettering(shown, title)); else if (boxOf !== String(logo.source)) lettering = ({}) }   // only loading again: as it was
    function learn(url, facts) {
        lettering = facts
        if (facts.box) { boxOf = url; box = facts.box; read = url } else if (facts.none) read = url   // it cannot be read: it shows as it is
    }
    // The part of the picture the logo is drawn in (left, top, right, bottom): only that takes up room.
    // Kept with its address, as a trimmed logo is loaded again, bigger.
    property var box: [0, 0, 1, 1]
    property string boxOf: ""
    readonly property var trim: boxOf !== "" && boxOf === String(logo.source) ? box : [0, 0, 1, 1]
    // It comes up once its place in the picture is known, not small first; a logo that cannot be read does not wait long.
    property bool waited: false
    readonly property bool measured: !study || read === String(logo.source) || waited
    // (Bound, not started when the logo comes in: one the game's page has shown already is there at once, and never "comes in".)
    Timer { interval: 1500; running: lt.hasLogo && !lt.measured; onTriggered: lt.waited = true }
    readonly property real cutW: trim[2] - trim[0]
    readonly property real cutH: trim[3] - trim[1]
    readonly property real shape: hasLogo && logo.implicitHeight > 0 ? logo.implicitWidth * cutW / (logo.implicitHeight * cutH) : 1
    readonly property real drawnW: Math.min(maxWidth, logoHeight * shape)
    Connections {
        target: lt.study ? app : null
        function onLetteringReady(url, title, facts) { if (url === lt.shown && title === lt.title) { lt.learn(url, facts); lt.read = url } }
    }
    implicitWidth: hasLogo ? drawnW : Math.min(maxWidth, text.implicitWidth)
    implicitHeight: hasLogo || pending ? logoHeight : text.implicitHeight

    readonly property bool relit: !!lettering.lift || (lettering.gain || 1) > 1
    Item {
        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
        width: lt.maxWidth
        height: lt.logoHeight
        ArtImage {
            id: logo
            width: lt.drawnW / lt.cutW
            height: lt.drawnW / lt.shape / lt.cutH
            x: -lt.trim[0] * width
            y: (lt.logoHeight - lt.drawnW / lt.shape) / 2 - lt.trim[1] * height
            sources: lt.logos || []
            fillMode: Image.PreserveAspectFit
            // In steps: it grows with a game's page, and every new size is another copy, loaded and kept by Qt.
            sourceSize.height: Math.min(720, Math.ceil(Math.max(lt.largest, lt.logoHeight) / 90 / lt.cutH) * 180)
            opacity: status === Image.Ready && lt.measured ? 1 : 0
            Behavior on opacity { enabled: !app.still && lt.fades; NumberAnimation { duration: 220 } }
            // Dark letters, or dim ones, are lit up: on the dark stage they could not be read.
            layer.enabled: lt.relit && status === Image.Ready && GraphicsInfo.api !== GraphicsInfo.Software
            layer.effect: ShaderEffect {
                property real lift: lt.lettering.lift ? 1 : 0
                property real gain: lt.lettering.gain || 1
                fragmentShader: "shaders/logo.frag.qsb"
            }
        }
        // A soft shadow keeps them readable on bright art.
        layer.enabled: logo.status === Image.Ready && GraphicsInfo.api !== GraphicsInfo.Software
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: "black"
            shadowOpacity: lt.relit ? 0.8 : 0.55
            shadowBlur: lt.relit ? 0.6 : 0.35
            blurMax: 24
            shadowScale: 1.03
            shadowVerticalOffset: 2
            autoPaddingEnabled: true
        }
    }
    // No logo: the name, as big as fits, in a typeface that goes with the game. What follows a colon is a second line.
    Item {
        id: text
        readonly property bool dressed: !!lt.made.family
        readonly property var parts: dressed && lt.title.match(/^(.{2,}?)(?::\s+|\s+[–-]\s+)(.+)$/) || ["", lt.title, ""]
        readonly property int side: lt.centred ? Text.AlignHCenter : Text.AlignLeft
        visible: !lt.hasLogo && !lt.pending
        implicitWidth: Math.max(name.contentWidth, second.visible ? second.contentWidth : 0)
        implicitHeight: name.contentHeight + (second.visible ? second.contentHeight : 0)
        width: lt.maxWidth; height: implicitHeight
        x: lt.centred ? (lt.width - width) / 2 : 0
        transform: Matrix4x4 { matrix: lt.made.lean ? Qt.matrix4x4(1, -Math.tan(lt.made.lean * Math.PI / 180), 0, text.height * .18, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) : Qt.matrix4x4() }
        layer.enabled: visible && dressed && GraphicsInfo.api !== GraphicsInfo.Software
        layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "black"; shadowOpacity: .7; shadowBlur: .5; blurMax: 24; shadowVerticalOffset: 2; autoPaddingEnabled: true }
        function axes(family, weight) {
            return ["Cinzel", "Lora", "Grenze Gotisch", "Oxanium", "Pixelify Sans", "Baloo 2", "Outfit"].indexOf(family) >= 0 ? ({ "wght": weight }) : ({})
        }
        Text {
            id: name
            width: parent.width
            height: text.dressed ? lt.logoHeight * (second.visible ? .74 : 1) : implicitHeight
            text: lt.made.caps ? text.parts[1].toUpperCase() : text.parts[1]
            color: lt.color
            font.pixelSize: lt.pixelSize; minimumPixelSize: 12
            fontSizeMode: text.dressed ? Text.Fit : Text.FixedSize
            font.family: lt.made.family || lt.family
            font.weight: lt.made.weight || Font.Black
            font.variableAxes: text.axes(lt.made.family, lt.made.weight)
            lineHeight: ({ "Baloo 2": .72, "Grenze Gotisch": .82 })[lt.made.family] || (text.dressed ? .92 : 1)
            horizontalAlignment: text.side
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
        Text {
            id: second
            visible: text.parts[2] !== ""
            width: parent.width; y: name.contentHeight
            text: text.parts[2]
            color: lt.color; opacity: .85
            font.pixelSize: Math.max(11, Math.round(lt.logoHeight * .17))
            font.family: lt.made.small || lt.family
            font.weight: Font.DemiBold
            font.variableAxes: text.axes(lt.made.small, 650)
            horizontalAlignment: text.side
            elide: Text.ElideRight
        }
    }
}
