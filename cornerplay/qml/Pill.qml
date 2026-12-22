import QtQuick
import QtQuick.Controls.Basic

// A small label on a flat tile: optional store logo (store), a coloured dot (dot), text; accent for the one that matters.
Rectangle {
    id: pill
    readonly property var theme: app.theme
    property string label: ""
    property string store: ""
    property string dot: ""
    property bool accent: false
    height: 28
    radius: 6
    width: pillRow.implicitWidth + 24
    color: accent ? Qt.alpha(theme.primary, 0.18) : theme.surfaceContainerHigh
    border.width: accent ? 1 : 0
    border.color: Qt.alpha(theme.primary, 0.6)
    Row {
        id: pillRow
        anchors.centerIn: parent
        spacing: 7
        Rectangle {
            visible: pill.store === "" && pill.dot !== ""
            anchors.verticalCenter: parent.verticalCenter
            width: 9; height: 9; radius: 5
            color: pill.dot || "transparent"
        }
        StoreIcon {
            visible: pill.store !== ""
            anchors.verticalCenter: parent.verticalCenter
            size: 14; store: pill.store; color: pill.dot || "white"
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: pill.label
            color: theme.onSurface
            font.pixelSize: 12
            font.weight: pill.accent ? Font.DemiBold : Font.Normal
        }
    }
}
