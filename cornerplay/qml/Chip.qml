import QtQuick
import QtQuick.Controls.Basic

// A chip that can be on (active): optional store logo or icon, and a label.
Rectangle {
    // Slate's sharper shapes (Settings > Appearance), read from the window it sits in.
    readonly property bool slate: !!ApplicationWindow.window && !!ApplicationWindow.window.slate
    id: chip
    readonly property var theme: app.theme
    property string label
    property bool active: false
    property string dot: ""
    property string store: ""
    property string icon: ""
    signal picked()
    implicitWidth: chipText.implicitWidth + (dot || icon ? 42 : 26)
    implicitHeight: 32
    radius: slate ? 8 : 16
    color: active ? theme.primaryContainer : chipHover.hovered ? theme.surfaceContainerHighest : theme.surfaceContainerHigh
    border.width: 1
    border.color: active ? theme.primary : theme.outlineVariant
    StoreIcon { visible: chip.dot !== ""; x: 11; anchors.verticalCenter: parent.verticalCenter; size: 14; store: chip.store; color: chip.dot || "transparent" }
    Icon {
        visible: chip.dot === "" && chip.icon !== ""
        x: 12; anchors.verticalCenter: parent.verticalCenter
        name: chip.icon; size: 15
        color: chip.active ? theme.onPrimaryContainer : theme.onSurfaceVariant
    }
    Text {
        id: chipText
        x: chip.dot || chip.icon ? 31 : 13
        anchors.verticalCenter: parent.verticalCenter
        text: chip.label
        color: chip.active ? theme.onPrimaryContainer : theme.onSurface
        font.pixelSize: 13
    }
    HoverHandler { id: chipHover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: chip.picked() }
}
