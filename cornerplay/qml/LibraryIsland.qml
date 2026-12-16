import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
Rectangle {
    id: island
    visible: !!app.settingsMap.look_island && !win.tv && !win.detailOpen
    z: 45
    readonly property var dl: (app.downloads || []).find(d => d.state === "running") || null
    readonly property var playing: (app.nowPlaying || [])[0] || null
    readonly property string kind: playing ? "play" : dl ? "dl" : "clock"
    readonly property var g: kind === "play" ? app.game(playing.key) : kind === "dl" ? app.game(dl.key) : ({})
    property string now: ""
    Timer { interval: 1000; repeat: true; running: island.visible; triggeredOnStart: true
            onTriggered: island.now = Qt.formatTime(new Date(), "HH:mm") + "  ·  " + Qt.formatDate(new Date(), "ddd d MMM") }
    x: sidebar.width + (win.width - sidebar.width - width) / 2
    y: 20
    height: 40
    width: islandRow.implicitWidth + 30
    Behavior on width { enabled: !app.still; NumberAnimation { duration: 320; easing.type: Easing.OutBack } }
    radius: 20
    color: Qt.alpha("black", islandHover.hovered ? 0.82 : 0.72)
    border.width: 1; border.color: Qt.alpha("white", 0.08)
    Row {
        id: islandRow
        anchors.centerIn: parent
        spacing: 10
        RoundedArt {
            visible: island.kind !== "clock"
            width: 22; height: 30; radius: 5; anchors.verticalCenter: parent.verticalCenter
            ArtImage { anchors.fill: parent; sources: island.g.covers || []; sourceSize.width: 60 }
        }
        Rectangle { visible: island.kind === "play"; width: 8; height: 8; radius: 4; color: "#6dc04b"; anchors.verticalCenter: parent.verticalCenter }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: island.kind === "clock" ? island.now : (island.g.title || "")
            color: "white"; font.pixelSize: 13; font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
        }
        Item {  // the download's progress, as a short bar and its percentage
            visible: island.kind === "dl"
            width: 110; height: 20; anchors.verticalCenter: parent.verticalCenter
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 66; height: 4; radius: 2; color: Qt.alpha("white", 0.2)
                Rectangle { width: parent.width * Math.max(0, (island.dl ? island.dl.progress : 0) / 100); height: 4; radius: 2; color: theme.primary } }
            Text { x: 74; anchors.verticalCenter: parent.verticalCenter; text: island.dl && island.dl.progress >= 0 ? Math.floor(island.dl.progress) + "%" : "…"
                   color: Qt.alpha("white", 0.8); font.pixelSize: 12; font.features: { "tnum": 1 } }
        }
    }
    HoverHandler { id: islandHover; cursorShape: island.kind === "clock" ? Qt.ArrowCursor : Qt.PointingHandCursor }
    TapHandler { onTapped: { if (island.kind === "dl") win.need(downloadsBoxLoader).open(); else if (island.kind === "play") win.select(island.playing.key) } }
}
