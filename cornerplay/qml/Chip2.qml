import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs
import "protondb.js" as ProtonDB

// A filter chip (on / off).
Rectangle {
    id: c2
    property string label
    property string icon: ""
    property bool on: false
    signal picked()
    // Screen readers: a toggle button, pressed while on.
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.checkable: true
    Accessible.checked: on
    Accessible.focusable: true
    Accessible.onPressAction: picked()
    height: 30; radius: 15
    width: c2row.implicitWidth + 24
    color: on ? app.theme.primaryContainer : c2Hover.hovered ? app.theme.surfaceContainerHigh : "transparent"
    border.width: on ? 0 : 1; border.color: app.theme.outlineVariant
    Row {
        id: c2row
        anchors.centerIn: parent
        spacing: 6
        Icon { visible: c2.icon !== ""; anchors.verticalCenter: parent.verticalCenter; name: c2.icon; size: 13
               color: c2.on ? app.theme.onPrimaryContainer : app.theme.onSurfaceVariant }
        Text { anchors.verticalCenter: parent.verticalCenter; text: c2.label; font.pixelSize: 12
               color: c2.on ? app.theme.onPrimaryContainer : app.theme.onSurfaceVariant }
    }
    HoverHandler { id: c2Hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: c2.picked() }
}
