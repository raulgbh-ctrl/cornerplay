import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs
import "protondb.js" as ProtonDB

// A quiet top-bar button: icon + label, a count badge, an "on" state.
Rectangle {
    id: tb
    property string icon
    property string label
    property string tip: ""      // icon-only buttons: the name shows on hover
    property int badge: 0
    property bool on: false
    signal picked()
    Accessible.role: Accessible.Button
    Accessible.focusable: true
    Accessible.onPressAction: picked()
    implicitWidth: tb.label ? tbRow.implicitWidth + 24 : Math.max(38, tbRow.implicitWidth + 22); implicitHeight: 38; radius: 10
    ToolTip.visible: tb.tip !== "" && tbHover.hovered
    ToolTip.text: tb.tip
    ToolTip.delay: 500
    Accessible.name: tb.label || tb.tip
    color: on ? app.theme.primaryContainer : tbHover.hovered ? app.theme.surfaceContainerHigh : "transparent"
    Row {
        id: tbRow
        anchors.centerIn: parent
        spacing: 7
        Item {  // Slate: the icon on a coloured tile, like the sidebar's
            anchors.verticalCenter: parent.verticalCenter
            width: win.slate ? 24 : 16; height: width
            Rectangle { anchors.fill: parent; visible: win.slate; radius: 7; color: win.navColour(tb.icon) }
            Icon { anchors.centerIn: parent; name: tb.icon; size: win.slate ? 14 : 16
                   color: win.slate ? "white" : tb.on ? app.theme.onPrimaryContainer : app.theme.onSurfaceVariant }
        }
        Text { visible: tb.label !== ""; anchors.verticalCenter: parent.verticalCenter; text: tb.label; font.pixelSize: 13; color: tb.on ? app.theme.onPrimaryContainer : app.theme.onSurface }
        Rectangle { visible: tb.badge > 0; anchors.verticalCenter: parent.verticalCenter; width: 18; height: 18; radius: 9; color: app.theme.primary
                    Text { anchors.centerIn: parent; text: tb.badge; color: app.theme.onPrimary; font.pixelSize: 10; font.weight: Font.Bold } }
    }
    HoverHandler { id: tbHover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: tb.picked() }
}
