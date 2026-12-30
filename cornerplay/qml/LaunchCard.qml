import QtQuick
import QtQuick.Controls
import QtQuick.Effects

// The launch moment, like a console: when a game starts, its name comes up over its own picture and
// light goes across it, "Getting ready…" and then "Starting…". It steps aside once
// the game's window takes over (Cornerplay loses focus), or after a moment.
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
    Behavior on opacity { NumberAnimation { duration: app.still ? 0 : 240; easing.type: Easing.OutCubic } }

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
                else { lc.state_ = st; if (st === "ok" && !app.still) { lift.stop(); name.opacity = 1; name.scale = 1; full.restart() }
                       fade.interval = st === "ok" ? 4000 : 3500; fade.restart() }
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
        onClosingChanged: if (closing) Qt.callLater(leave)   // (with Reduce motion it is gone at once, which would change what is being read here)
        NumberAnimation on dive { id: going; running: false; from: 0; to: .8; duration: app.still ? 0 : 5000; easing.type: Easing.OutCubic }
    }
    onKeyChanged: if (key !== "" && into.living) going.restart()
    Rectangle {  // ...and dims
        anchors.fill: parent
        color: Qt.alpha("black", !into.staged ? 0.72 : lc.state_ === "ok" ? 0.15 : 0.45)
        Behavior on color { enabled: !app.still; ColorAnimation { duration: 450 } }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: lc.done(); onWheel: w => w.accepted = true }
    }
    Column {
        anchors.centerIn: parent
        spacing: 32
        Item {
            id: name
            anchors.horizontalCenter: parent.horizontalCenter
            width: logo.width; height: logo.height
            // It comes in, then the light goes across the name: quickly at first, waiting near the end until the game is there.
            property real light: 0
            readonly property bool drawn: lc.visible && !app.light && GraphicsInfo.api !== GraphicsInfo.Software
            LogoTitle {
                id: logo
                study: true
                width: implicitWidth; height: implicitHeight
                logos: lc.game.logos || []
                title: lc.game.title || ""
                color: "white"
                kind: into.style; centred: true
                pixelSize: Math.round(lc.height * .1)
                logoHeight: Math.round(lc.height * .22); largest: logoHeight
                maxWidth: Math.round(Math.min(lc.width * .6, lc.height * .8))
            }
            ShaderEffect {
                visible: name.drawn
                readonly property real pad: 24
                x: -pad; y: -pad; width: logo.width + 2 * pad; height: logo.height + 2 * pad
                property var source: ShaderEffectSource { sourceItem: name.drawn ? logo : null; hideSource: name.drawn; sourceRect: Qt.rect(-24, -24, logo.width + 48, logo.height + 48) }
                property real at: app.still ? 1 : name.light
                property real shape: width / Math.max(1, height)
                property color key: lc.glow
                fragmentShader: "shaders/launch.frag.qsb"
            }
            ParallelAnimation {
                id: lift
                NumberAnimation { target: name; property: "opacity"; from: 0; to: 1; duration: 320; easing.type: Easing.OutCubic }
                NumberAnimation { target: name; property: "scale"; from: .96; to: 1; duration: 520; easing.type: Easing.OutCubic }
                NumberAnimation { target: name; property: "light"; from: 0; to: .72; duration: 6000; easing.type: Easing.OutCubic }
            }
            NumberAnimation { id: full; target: name; property: "light"; to: 1; duration: 420; easing.type: Easing.InOutSine }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: lc.state_ === "fail" ? qsTr("Could not start it (see the message below)")
                  : lc.state_ === "ok" ? qsTr("Starting…") : qsTr("Getting ready…")
            color: "white"
            font.pixelSize: Math.max(18, Math.round(lc.height * .02)); font.weight: Font.DemiBold; font.family: logo.own.small || Qt.application.font.family
            layer.enabled: name.drawn
            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "black"; shadowOpacity: 1; shadowBlur: 1; blurMax: 20; shadowScale: 1.04; shadowVerticalOffset: 1; autoPaddingEnabled: true }
        }
    }
}
