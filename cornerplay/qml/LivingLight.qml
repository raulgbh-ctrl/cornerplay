import QtQuick

// The window's one light: where it is, its colour, how bright.
// Everything lit reads it from here. It glides after the pointer and then stops: at rest nothing is drawn.
QtObject {
    id: ll
    property bool on: false
    property point at: Qt.point(990, 330) // the pointer, in the window; until it moves, over the banner
    property color colour: "#888888"      // the game's
    property bool still: false
    property real x: at.x
    property real y: at.y
    Behavior on x { enabled: ll.on && !ll.still; SmoothedAnimation { velocity: -1; duration: 240 } }
    Behavior on y { enabled: ll.on && !ll.still; SmoothedAnimation { velocity: -1; duration: 240 } }
    property real night: 0                // 1 late in the evening: dimmer and warmer
    property real surge: 0                // the room lights up for a moment (an achievement)
    readonly property real strength: on ? (1 - night * .35) * (1 + surge * .9) : 0
    property color glow: Qt.tint(colour, Qt.alpha("#ff9a50", night * .45))
    Behavior on glow { enabled: ll.on && !ll.still; ColorAnimation { duration: 500 } }
    function move(p) { if (Math.abs(p.x - at.x) + Math.abs(p.y - at.y) >= 2) at = p }
    function flash() { if (on && !still) surging.restart() }
    // -1 to 1 over an item of the window, for the stage
    function over(px, py, w, h) {
        if (still || !on || w <= 0 || h <= 0) return Qt.point(0, 0)
        return Qt.point(Math.max(-1, Math.min(1, (x - px) / w * 2 - 1)), Math.max(-1, Math.min(1, (y - py) / h * 2 - 1)))
    }
    property SequentialAnimation surging: SequentialAnimation {
        NumberAnimation { target: ll; property: "surge"; to: 1; duration: 260; easing.type: Easing.OutCubic }
        NumberAnimation { target: ll; property: "surge"; to: 0; duration: 1600; easing.type: Easing.InOutSine }
    }
}
