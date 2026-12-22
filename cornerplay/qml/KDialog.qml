import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects

Popup {
    id: d
    required property var theme
    property string heading: ""
    property string headingIcon: ""   // optional icon before the heading
    parent: Overlay.overlay
    // Centred, plus a small rise that the opening animation brings to 0 (it slides up).
    property real rise: 0
    x: Math.round((parent ? parent.width - width : 0) / 2)
    y: Math.round((parent ? parent.height - height : 0) / 2 + rise)
    modal: true
    focus: true
    padding: 24
    topPadding: 64
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    // Tell the window a pop-up is up: the library underneath then ignores the pointer.
    onVisibleChanged: { const w = ApplicationWindow.window; if (w && w.notePopup) w.notePopup(d, visible) }
    Component.onDestruction: { const w = ApplicationWindow.window; if (w && w.notePopup) w.notePopup(d, false) }
    // Behind the pop-up the app goes soft and dim, like frosted glass (the main window names
    // what to blur as blurTarget; without it, or without a GPU, it just dims).
    readonly property Item blurTarget: ApplicationWindow.window ? ApplicationWindow.window.blurTarget || null : null
    // A snapshot of the app, taken as the pop-up opens and blurred once (not a live blur).
    readonly property bool frost: !!blurTarget && !app.light && GraphicsInfo.api !== GraphicsInfo.Software
    onAboutToShow: if (frost) Qt.callLater(() => { if (d.snap) d.snap.scheduleUpdate() })
    // Opened from another pop-up (Ctrl+K, a menu) that hands the focus back as it closes: take
    // it, so Esc and the keys reach this one. A field the dialog focused itself keeps it.
    onOpened: Qt.callLater(() => { if (d.opened && !d.activeFocus) d.forceActiveFocus() })
    property var snap: null
    Overlay.modal: Item {
        Behavior on opacity { enabled: !app.light; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }   // the room dims, it is not switched off
        ShaderEffectSource {
            id: snapApp
            anchors.fill: parent
            visible: false
            sourceItem: d.frost && d.visible ? d.blurTarget : null
            live: false; hideSource: false
            Component.onCompleted: { d.snap = snapApp; scheduleUpdate() }
        }
        MultiEffect {
            anchors.fill: parent
            visible: d.frost
            source: snapApp
            autoPaddingEnabled: false
            blurEnabled: true; blur: 0.8; blurMax: 48
        }
        Rectangle { anchors.fill: parent; color: Qt.alpha("black", 0.6) }
    }
    background: Rectangle {
        id: frame
        radius: 10
        color: Qt.alpha(d.theme.surfaceContainerLow, 0.98)
        border.width: 1
        border.color: d.theme.surfaceContainerHighest
        // The window's light runs along its edges too.
        readonly property var lamp: ApplicationWindow.window ? ApplicationWindow.window.lamp || null : null
        HoverHandler { enabled: !!frame.lamp; onPointChanged: if (hovered) frame.lamp.move(point.scenePosition) }
        Loader { anchors.fill: parent; active: !!frame.lamp && frame.lamp.on && d.visible; sourceComponent: PanelLight { lamp: frame.lamp; radius: 10 } }
        RectangularShadow {
            z: -1
            anchors.fill: parent
            visible: !app.light && GraphicsInfo.api !== GraphicsInfo.Software
            radius: parent.radius
            blur: 48; offset.y: 18
            color: Qt.alpha("black", 0.45)
        }
        Icon {
            visible: d.headingIcon !== "" && d.heading !== ""
            x: 24; y: 25
            name: d.headingIcon; size: 20
            color: d.theme.onSurfaceVariant
        }
        Text {
            x: d.headingIcon ? 54 : 24; y: 21
            text: d.heading
            color: d.theme.onSurface
            font.pixelSize: 23; font.weight: Font.DemiBold; font.family: app.titleFamily; font.letterSpacing: .5
        }
        Rectangle {  // close
            anchors { right: parent.right; top: parent.top; margins: 16 }
            width: 32; height: 32; radius: 8
            color: closeHover.hovered ? d.theme.surfaceContainerHighest : Qt.alpha(d.theme.surfaceContainerHigh, 0.8)
            Behavior on color { ColorAnimation { duration: 120 } }
            Icon { anchors.centerIn: parent; name: "x"; size: 16; color: d.theme.onSurfaceVariant }
            HoverHandler { id: closeHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: d.close() }
        }
    }
    enter: Transition {
        enabled: !app.light
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 180; easing.type: Easing.OutCubic }
        NumberAnimation { property: "rise"; from: app.still ? 0 : 28; to: 0; duration: 320; easing.type: Easing.BezierSpline; easing.bezierCurve: [.2, 0, 0, 1, 1, 1] }
        NumberAnimation { property: "scale"; from: app.still ? 1 : 0.97; to: 1; duration: 320; easing.type: Easing.BezierSpline; easing.bezierCurve: [.2, 0, 0, 1, 1, 1] }
    }
    exit: Transition {
        enabled: !app.light
        NumberAnimation { property: "opacity"; to: 0; duration: 160; easing.type: Easing.OutCubic }
        NumberAnimation { property: "scale"; to: app.still ? 1 : 0.98; duration: 160; easing.type: Easing.OutCubic }
    }
}
