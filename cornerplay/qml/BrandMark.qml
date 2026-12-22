import QtQuick
import QtQuick.Shapes

// The Cornerplay mark: light spreading from the corner, and play standing in it; in the theme's colours
// (the same shapes as cornerplay.svg, on a 512 grid). play() animates it in (splash, TV intro): the rings
// spread one after the other, then the play button grows. Animators run on Qt's render thread, so the
// start-up animation stays smooth while the library loads.
Item {
    id: bm
    property int size: 36
    property var theme: app.theme
    readonly property color accent: theme.primary  // the wallpaper's accent, grey included
    readonly property color tile: theme.surfaceContainerHighest
    readonly property real u: size / 512
    width: size; height: size

    readonly property alias playing: intro.running
    function play() {
        if (app.light) return
        intro.stop()
        for (const r of [ring1, ring2, ring3]) { r.scale = .6; r.opacity = 0 }
        tri.scale = 0
        intro.start()
    }

    Rectangle {
        anchors.fill: parent
        radius: bm.size * 0.227
        color: bm.tile
    }
    // A quarter of a disc in the bottom left corner, inside the tile's round corners.
    component Ring: Shape {
        id: ring
        property real reach
        property color ink
        // the widest one meets the round corners above and to the right
        readonly property bool wide: reach > 396
        readonly property real sx: wide ? 26.1 : 0
        readonly property real sy: wide ? 42.7 : 512 - reach
        anchors.fill: parent
        transformOrigin: Item.BottomLeft
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: ring.ink; strokeColor: "transparent"; strokeWidth: 0
            startX: 0; startY: 396 * bm.u
            PathLine { x: 0; y: Math.max(116, ring.sy) * bm.u }
            PathArc { x: ring.sx * bm.u; y: ring.sy * bm.u; radiusX: 116 * bm.u; radiusY: 116 * bm.u }
            PathArc { x: (512 - ring.sy) * bm.u; y: (512 - ring.sx) * bm.u; radiusX: ring.reach * bm.u; radiusY: ring.reach * bm.u }
            PathArc { x: Math.min(396, 512 - ring.sy) * bm.u; y: 512 * bm.u; radiusX: 116 * bm.u; radiusY: 116 * bm.u }
            PathLine { x: 116 * bm.u; y: 512 * bm.u }
            PathArc { x: 0; y: 396 * bm.u; radiusX: 116 * bm.u; radiusY: 116 * bm.u }
        }
    }
    Ring { id: ring3; reach: 470; ink: Qt.tint(bm.tile, Qt.alpha(bm.accent, .20)) }
    Ring { id: ring2; reach: 368; ink: Qt.tint(bm.tile, Qt.alpha(bm.accent, .52)) }
    Ring { id: ring1; reach: 262; ink: bm.accent }
    Shape {
        id: tri
        x: 176 * bm.u; y: 78 * bm.u; width: 256 * bm.u; height: width   // around the middle of the triangle
        preferredRendererType: Shape.CurveRenderer
        component Side: ShapePath {
            joinStyle: ShapePath.RoundJoin
            startX: 87 * bm.u; startY: 57 * bm.u
            PathLine { x: 210 * bm.u; y: 128 * bm.u }
            PathLine { x: 87 * bm.u; y: 199 * bm.u }
            PathLine { x: 87 * bm.u; y: 57 * bm.u }
        }
        Side { fillColor: bm.tile; strokeColor: bm.tile; strokeWidth: 72 * bm.u }
        Side { fillColor: bm.theme.onSurface; strokeColor: bm.theme.onSurface; strokeWidth: 40 * bm.u }
    }

    component Spread: SequentialAnimation {
        id: spread
        property Item ring
        property int wait: 0
        PauseAnimation { duration: spread.wait }
        ParallelAnimation {
            ScaleAnimator { target: spread.ring; from: .6; to: 1; duration: 420; easing.type: Easing.OutCubic }
            OpacityAnimator { target: spread.ring; from: 0; to: 1; duration: 220 }
        }
    }
    SequentialAnimation {
        id: intro
        ParallelAnimation {
            Spread { ring: ring1 }
            Spread { ring: ring2; wait: 90 }
            Spread { ring: ring3; wait: 180 }
        }
        ScaleAnimator { target: tri; from: 0; to: 1; duration: 320; easing.type: Easing.OutBack; easing.overshoot: 1.6 }
    }
}
