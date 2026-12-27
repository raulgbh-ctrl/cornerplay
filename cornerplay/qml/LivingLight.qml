import QtQuick

// The window's one light: where it is, its colour, how bright. Everything lit reads it from here.
// It is out, and nothing is drawn, but for the moment an achievement lights up the room. It does not follow the pointer.
QtObject {
    id: ll
    property bool on: false
    property color colour: "#888888"      // the game's
    property bool still: false
    readonly property real x: 990         // over the banner
    readonly property real y: 330
    property real night: 0                // 1 late in the evening: dimmer and warmer
    property real surge: 0                // the room lights up for a moment (an achievement)
    readonly property real strength: on ? (1 - night * .35) * surge * 1.9 : 0
    property color glow: Qt.tint(colour, Qt.alpha("#ff9a50", night * .45))
    Behavior on glow { enabled: ll.on && !ll.still; ColorAnimation { duration: 500 } }
    function flash() { if (on && !still) surging.restart() }
    property SequentialAnimation surging: SequentialAnimation {
        NumberAnimation { target: ll; property: "surge"; to: 1; duration: 260; easing.type: Easing.OutCubic }
        NumberAnimation { target: ll; property: "surge"; to: 0; duration: 1600; easing.type: Easing.InOutSine }
    }
}
