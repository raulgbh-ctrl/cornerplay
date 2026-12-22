import QtQuick
import QtQuick.Controls
import QtQuick.Effects

// The launch moment, like a console: when a game starts, its cover lifts into the middle of
// the window with a glow in its colour, "Getting ready…" and then "Starting…". It steps aside
// once the game's window takes over (Cornerplay loses focus), or after a moment.
Item {
    id: lc
    objectName: "launchCard"
    property var theme: app.theme
    property string key: ""
    property var game: ({})
    property string state_: ""   // "start", "ok", "fail"
    property color glow: theme.primary
    property bool onPage: false      // its page is open at the picture: that is where the launch starts from
    property bool stay: false
    property Item blurSource: null   // what to frost behind the card (the library)
    parent: Overlay.overlay
    anchors.fill: parent
    visible: opacity > 0.01
    opacity: key !== "" ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: app.still ? 0 : 260; easing.type: Easing.OutCubic } }

    function show(k) {
        const over = parent           // (it has no Overlay of its own while it is nowhere)
        parent = null; parent = over  // over what is open (the game's page is a popup), under what opens from now on
        stay = onPage; key = k; game = app.game(k); state_ = "start"
        const c = app.gameColour(k); glow = c || theme.primary
        if (!app.still) lift.restart(); giveUp.restart()
    }
    function done() { key = ""; giveUp.stop(); fade.stop() }

    Connections {
        target: app
        function onLaunching(k, st) {
            if (st === "start") lc.show(k)
            else if (k === lc.key) {
                if (st === "cancel") lc.done()
                else { lc.state_ = st; fade.interval = st === "ok" ? 4000 : 3500; fade.restart() }
            }
        }
        function onGameColourReady(k, c) { if (k === lc.key && c) lc.glow = c }
    }
    // The game is up: its window has the focus now.
    Connections {
        target: Qt.application
        function onStateChanged() { if (lc.key && lc.state_ === "ok" && Qt.application.state !== Qt.ApplicationActive) lc.done() }
    }
    Timer { id: fade; onTriggered: lc.done() }
    Timer { id: giveUp; interval: 20000; onTriggered: lc.done() }

    readonly property bool frost: !!blurSource && visible && !app.light && GraphicsInfo.api !== GraphicsInfo.Software
    ShaderEffectSource {  // a snapshot of the room, taken as the card appears (see show())
        id: snapRoom
        anchors.fill: parent
        visible: false
        sourceItem: lc.frost ? lc.blurSource : null
        live: false; hideSource: false
    }
    onFrostChanged: if (frost) snapRoom.scheduleUpdate()
    MultiEffect {  // the room goes soft...
        anchors.fill: parent
        visible: lc.frost
        source: snapRoom
        autoPaddingEnabled: false
        blurEnabled: true; blur: 1.0; blurMax: 56
    }
    // the camera goes into the game's own picture instead. Once the game is starting the picture closes
    // the way its page opened, and leaves the game's darkest colour for the game to come up on.
    Rectangle { anchors.fill: parent; color: into.deep; visible: into.living && into.staged && lc.state_ === "ok" }
    LiveStage {
        id: into
        anchors.fill: parent
        readonly property bool living: !app.light && GraphicsInfo.api !== GraphicsInfo.Software
        sources: living && lc.visible ? (lc.game.heroes || []) : []
        alive: !app.still
        entrance: !lc.stay
        scrim: 0
        readonly property bool closing: living && staged && reveal >= 1 && lc.state_ === "ok"
        onClosingChanged: if (closing) leave()
        NumberAnimation on dive { id: going; running: false; from: 0; to: .8; duration: app.still ? 0 : 5000; easing.type: Easing.OutCubic }
    }
    onKeyChanged: if (key !== "" && into.living) going.restart()
    Rectangle {  // ...and dims
        anchors.fill: parent
        color: Qt.alpha("black", !into.staged ? 0.72 : lc.state_ === "ok" ? 0.15 : 0.45)
        Behavior on color { enabled: !app.still; ColorAnimation { duration: 500 } }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: lc.done(); onWheel: w => w.accepted = true }
    }
    Column {
        anchors.centerIn: parent
        spacing: 26
        Item {
            id: coverBox
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.round(Math.min(lc.height * 0.36, 260)); height: Math.round(width * 1.46)
            // A glow in the game's own colour, breathing while it starts.
            RectangularShadow {
                anchors.fill: parent
                visible: !app.light && GraphicsInfo.api !== GraphicsInfo.Software
                radius: 8; blur: 70; spread: 6
                color: Qt.alpha(lc.glow, 0.55)
                SequentialAnimation on opacity {
                    running: lc.visible && lc.state_ === "start" && !app.still
                    loops: Animation.Infinite
                    NumberAnimation { from: 1; to: 0.45; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 0.45; to: 1; duration: 900; easing.type: Easing.InOutSine }
                }
            }
            RoundedArt {
                anchors.fill: parent
                radius: 8
                Rectangle { anchors.fill: parent; color: lc.theme.surfaceContainerHigh }
                ArtImage { anchors.fill: parent; sources: lc.game.covers || []; sourceSize.width: 520 }
            }
            Rectangle { anchors.fill: parent; radius: 8; color: "transparent"; border.width: 1; border.color: Qt.alpha("white", 0.16) }
            ParallelAnimation {
                id: lift
                NumberAnimation { target: coverBox; property: "scale"; from: 0.88; to: 1; duration: 520; easing.type: Easing.BezierSpline; easing.bezierCurve: [.2, 0, 0, 1, 1, 1] }
                NumberAnimation { target: coverBox; property: "y"; from: 40; to: 0; duration: 520; easing.type: Easing.BezierSpline; easing.bezierCurve: [.2, 0, 0, 1, 1, 1] }
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: lc.game.title || ""
            color: "white"
            font.pixelSize: 26; font.weight: Font.Bold
        }
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 12
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: lc.state_ === "fail" ? qsTr("Could not start it (see the message below)")
                      : lc.state_ === "ok" ? qsTr("Starting… have fun!") : qsTr("Getting ready…")
                color: Qt.alpha("white", 0.8)
                font.pixelSize: 16
            }
            Item {   // the game's own emblem fills with its colour while it starts
                id: loads
                visible: into.emblem !== "" && lc.state_ !== "fail"; width: 72; height: 72
                anchors.horizontalCenter: parent.horizontalCenter
                property real go: 0
                NumberAnimation on go { running: loads.visible && lc.visible && !app.still; from: 0; to: Math.PI * 2; duration: 2600; loops: Animation.Infinite }
                rotation: into.moves === 3 || into.moves === 5 ? 14 * Math.sin(go) : into.moves === 4 ? 12 * Math.sin(go) : 0
                scale: into.moves === 6 ? 1 + .1 * Math.max(0, Math.sin(go * 2)) : 1
                transform: Translate { x: into.moves === 2 || into.moves === 7 ? 9 * Math.sin(loads.go) : 0; y: into.moves === 0 || into.moves === 7 ? -6 * Math.sin(loads.go * 2) : into.moves === 1 ? 6 * Math.sin(loads.go) : 0 }
                Image { anchors.fill: parent; source: into.emblem; sourceSize: Qt.size(192, 192); mipmap: true; opacity: .28 }
                Item {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    clip: true; height: parent.height * (lc.state_ === "ok" ? 1 : app.still ? .5 : .5 - .5 * Math.cos(loads.go / 2))
                    Behavior on height { enabled: lc.state_ === "ok" && !app.still; NumberAnimation { duration: 350 } }
                    Image { anchors.bottom: parent.bottom; width: 72; height: 72; source: into.emblem ? into.emblem.replace("%23fff", encodeURIComponent(Qt.lighter(lc.glow, 1.25).toString())) : ""; sourceSize: Qt.size(192, 192); mipmap: true }
                }
            }
            Rectangle {  // a short bar that glides back and forth while it starts
                anchors.horizontalCenter: parent.horizontalCenter
                width: 180; height: 4; radius: 2
                color: Qt.alpha("white", 0.15)
                visible: lc.state_ !== "fail" && !loads.visible
                clip: true
                Rectangle {
                    width: lc.state_ === "ok" ? parent.width : 60; height: parent.height; radius: 2
                    color: lc.glow
                    Behavior on width { NumberAnimation { duration: 300 } }
                    SequentialAnimation on x {
                        running: lc.visible && lc.state_ === "start" && !app.still
                        loops: Animation.Infinite
                        NumberAnimation { from: 0; to: 120; duration: 800; easing.type: Easing.InOutQuad }
                        NumberAnimation { from: 120; to: 0; duration: 800; easing.type: Easing.InOutQuad }
                    }
                    onWidthChanged: if (lc.state_ === "ok") x = 0
                }
            }
        }
    }
}
