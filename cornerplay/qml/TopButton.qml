import QtQuick
import QtQuick.Controls.Basic

// A top-bar button: a quiet icon beside the art, a tile only while pointed at or on. Its name shows on hover.
Rectangle {
    id: tb
    property string icon
    property string tip: ""
    property string more: ""     // a second line for the tooltip
    property int badge: 0
    property bool on: false
    property bool busy: false    // at work: the icon turns, and it cannot be pressed again
    readonly property bool hovered: tbHover.hovered
    signal picked()
    Accessible.role: Accessible.Button
    Accessible.focusable: true
    Accessible.name: tb.tip
    Accessible.onPressAction: if (!busy) picked()
    implicitWidth: 40; implicitHeight: 40; radius: 8
    ToolTip.visible: tb.tip !== "" && tbHover.hovered
    ToolTip.text: tb.tip + (tb.more ? "\n" + tb.more : "")
    ToolTip.delay: 300
    color: on ? win.tileOn : tbHover.hovered ? Qt.alpha(app.theme.onSurface, .10) : Qt.alpha(app.theme.onSurface, 0)
    Behavior on color { enabled: !app.still; ColorAnimation { duration: 120 } }
    Icon {
        id: tbIcon
        anchors.centerIn: parent; name: tb.icon; size: 19
        color: tb.on ? app.theme.onPrimaryContainer : tbHover.hovered ? app.theme.onSurface : app.theme.onSurfaceVariant
        RotationAnimation on rotation { running: tb.busy && !app.still; from: 0; to: 360; duration: 1100; loops: Animation.Infinite
                                        onRunningChanged: if (!running) tbIcon.rotation = 0 }
    }
    Rectangle {
        visible: tb.badge > 0
        anchors { right: parent.right; top: parent.top; margins: 2 }
        width: 16; height: 16; radius: 8; color: app.theme.primary
        Text { anchors.centerIn: parent; text: tb.badge; color: app.theme.onPrimary; font.pixelSize: 11; font.weight: Font.Bold }
    }
    HoverHandler { id: tbHover; cursorShape: Qt.PointingHandCursor }
    TapHandler { enabled: !tb.busy; onTapped: tb.picked() }
}
