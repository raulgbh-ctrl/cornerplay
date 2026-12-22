import QtQuick

// The words on a stage, set in the game's own style: its name, the one button and a short line.
// The banner and a game's page both use it, so the words stand in the same place as the picture grows.
Item {
    id: sw
    required property var stage          // LiveStage
    property var game: ({})
    property string status: ""
    property real grown: 1               // 0 in the banner, 1 filling the window: how big the words are for its height
    property real keep: 0                // room at the right edge that is taken (the page's cover)
    property string label: game.installed ? qsTr("Play") : qsTr("Install")
    signal play()
    signal cancel()
    readonly property string style: stage.base || "poster"
    readonly property bool mono: stage.mono
    readonly property bool hush: style === "hush"
    readonly property bool flip: !mono && !hush && stage.words === "right"
    readonly property real u: Math.max(.55, height / (560 + 340 * grown))
    // the game's own logo decides how its button and line are set; until it is known, the picture's style
    readonly property var own: logo.lettering
    readonly property color key: own.colour || stage.key
    readonly property string face: own.small || ({ slash: "Barlow Condensed", monolith: "Barlow Condensed", hush: "Lora", poster: "Outfit" })[style]
    readonly property real enter: stage.late ? 1 : Math.max(0, Math.min(1, stage.reveal))
    readonly property real far: app.still ? 0 : ({ slash: 260, poster: 120 })[style] || 0
    visible: (stage.staged || stage.late) && opacity > 0
    opacity: Math.min(1, enter * 1.6)
    transform: Translate { x: (1 - sw.enter) * (sw.flip ? 1 : -1) * sw.far; y: app.still || sw.far ? 0 : (1 - sw.enter) * 26 }

    Binding { target: sw.stage; property: "lettering"; value: sw.own }   // the title standing in the picture, too
    Rectangle {  // poster: a flat block beside the words
        visible: (sw.stage.style || "poster") === "poster"
        width: 12 * sw.u; height: col.height; y: col.y; x: sw.flip ? col.x + col.width + 24 * sw.u : col.x - 36 * sw.u
        color: sw.key
    }
    Column {
        id: col
        width: sw.hush ? sw.width * .6 : sw.mono ? sw.width * .55 : sw.width * .33
        spacing: 22 * sw.u
        x: sw.hush ? (sw.width - width) / 2 : sw.mono ? 80 * sw.u : sw.flip ? sw.width - width - 96 * sw.u : 96 * sw.u
        y: sw.hush || sw.mono ? sw.height - height - (34 + 70 * sw.grown) * sw.u : (sw.height - height) * .56
        LogoTitle {
            id: logo
            study: true
            visible: !sw.mono   // its title stands in the picture
            x: sw.hush ? (col.width - width) / 2 : 0   // not an anchor: letting go of one leaves it where it was
            logos: sw.game.logos || []
            title: sw.game.title || ""
            color: "white"; family: sw.face
            pixelSize: Math.round(({ slash: 64, hush: 54, monolith: 60, poster: 58 })[sw.style] * sw.u)
            logoHeight: Math.round(170 * sw.u)
            maxWidth: Math.round(Math.min(col.width, 520 * sw.u))
        }
        Row {
            spacing: 22 * Math.min(1, sw.u * 1.2)
            x: sw.hush ? (col.width - width) / 2 : 0   // not an anchor: letting go of one leaves it where it was
            StagePlay {
                id: playBtn
                visible: !sw.game.job
                unit: 56 / 46 * sw.u; iconName: ""
                style: sw.style; key: sw.key; own: sw.own
                text: sw.label
                onClicked: sw.play()
            }
            KButton {
                id: cancelBtn
                theme: app.theme
                visible: !!sw.game.job
                text: qsTr("Cancel"); iconName: "x"
                onClicked: sw.cancel()
            }
            Text {
                id: line
                anchors.verticalCenter: parent.verticalCenter
                // never past the edge, nor under the cover: a second line in a small window
                readonly property real edge: sw.width - sw.keep - 20
                readonly property real room: (sw.hush ? 2 * (edge - sw.width / 2) : edge - col.x) - (playBtn.visible ? playBtn.width : cancelBtn.width) - parent.spacing
                width: Math.min(implicitWidth, Math.max(90, room))
                wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                text: sw.game.job ? (sw.game.job === "uninstall" ? qsTr("Removing…") : sw.game.progress < 0 ? qsTr("Starting…")
                                     : (sw.game.job === "update" ? qsTr("Updating  ") : qsTr("Installing  ")) + Math.floor(sw.game.progress || 0) + "%")
                                  // a Minecraft instance shows Minecraft's logo: its own name goes here
                                  : (sw.game.store === "prism" && (sw.game.title || "").toLowerCase().indexOf("minecraft") < 0 ? sw.game.title + "  ·  " : "") + (full.width > room && sw.status.indexOf("  ·  ") > 0 ? sw.status.slice(0, sw.status.lastIndexOf("  ·  ")) : sw.status)
                TextMetrics { id: full; font: line.font; text: sw.status }   // no room for all of it: the last part goes, before a second line
                color: "white"; font.family: sw.face; font.weight: Font.DemiBold; font.pixelSize: Math.round(22 * sw.u)
                font.variableAxes: ["Lora", "Outfit", "Oxanium", "Baloo 2", "Pixelify Sans"].indexOf(sw.face) >= 0 ? ({ "wght": 650 }) : ({})
                style: Text.Raised; styleColor: Qt.alpha("black", .5)
            }
        }
    }
}
