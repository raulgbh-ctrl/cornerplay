import QtQuick
import QtQuick.Controls.Basic

TextField {
    id: f
    required property var theme
    property string iconName: ""   // optional icon inside the field, on the left
    property color fill: theme.surfaceContainerHigh
    property real corner: 8
    implicitHeight: 38
    leftPadding: iconName ? 38 : 12; rightPadding: 12
    font.pixelSize: 13
    color: theme.onSurface
    placeholderTextColor: theme.outline
    selectionColor: theme.primaryContainer
    selectedTextColor: theme.onPrimaryContainer
    selectByMouse: true
    Accessible.name: f.placeholderText   // a field is named by what it asks for
    background: Rectangle {
        radius: f.corner
        color: f.fill
        border.width: f.activeFocus ? 1 : 0
        border.color: f.theme.primary
        Icon {
            visible: f.iconName !== ""
            x: 13; anchors.verticalCenter: parent.verticalCenter
            name: f.iconName; size: 16
            color: f.activeFocus ? f.theme.primary : f.theme.outline
        }
    }
}
