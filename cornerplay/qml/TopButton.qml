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
    readonly property bool bare: tb.label !== ""   // words on a flat tile, no icon
    implicitWidth: bare ? Math.max(92, tbRow.implicitWidth + 32) : tb.label ? tbRow.implicitWidth + 24 : 40; implicitHeight: 40; radius: 8
    ToolTip.visible: tb.tip !== "" && tbHover.hovered
    ToolTip.text: tb.tip
    ToolTip.delay: 500
    Accessible.name: tb.label || tb.tip
    color: on ? win.tileOn : tbHover.hovered ? app.theme.surfaceContainerHigh : win.panel
    PanelLight { lamp: win.lamp; radius: tb.radius }
    Row {
        id: tbRow
        anchors.centerIn: parent
        spacing: 7
        Item {
            visible: !tb.bare
            anchors.verticalCenter: parent.verticalCenter
            width: 16; height: width
            Icon { anchors.centerIn: parent; name: tb.icon; size: 16
                   color: tb.on ? app.theme.onPrimaryContainer : app.theme.onSurfaceVariant}
        }
        Text { visible: tb.label !== ""; anchors.verticalCenter: parent.verticalCenter; text: tb.label; font.pixelSize: 14; color: tb.on ? "white" : "#d8d0d0" }
        Rectangle { visible: tb.badge > 0; anchors.verticalCenter: parent.verticalCenter; width: 18; height: 18; radius: 6; color: app.theme.primary
                    Text { anchors.centerIn: parent; text: tb.badge; color: app.theme.onPrimary; font.pixelSize: 10; font.weight: Font.Bold } }
    }
    HoverHandler { id: tbHover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: tb.picked() }
}
