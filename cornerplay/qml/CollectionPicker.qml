import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
KDialog {
    id: collPick
    theme: win.theme
    property string key: ""
    property var inList: []
    heading: qsTr("Collections")
    headingIcon: "bookmark"
    width: Math.min(win.width - 60, 420)
    function show(k, title) { key = k; heading = title; inList = app.game(k).collections || []; open() }
    Connections { target: app; function onCollectionsChanged() { if (collPick.opened) collPick.inList = app.game(collPick.key).collections || [] } }
    contentItem: ColumnLayout {
        spacing: 8
        Text {
            visible: app.collections.length === 0
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: qsTr("No collections yet. Make one for the games you play together, a backlog, anything.")
            color: theme.onSurfaceVariant; font.pixelSize: 13
        }
        Repeater {
            model: app.collections
            Rectangle {
                required property string modelData
                readonly property bool on: collPick.inList.indexOf(modelData) !== -1
                Layout.fillWidth: true
                height: 44; radius: 10
                color: collRowHover.hovered ? theme.surfaceContainerHigh : "transparent"
                Rectangle {
                    x: 12; anchors.verticalCenter: parent.verticalCenter
                    width: 20; height: 20; radius: 6
                    color: parent.on ? theme.primary : "transparent"
                    border.width: parent.on ? 0 : 2; border.color: theme.outline
                    Icon { anchors.centerIn: parent; visible: parent.parent.on; name: "check"; size: 14; color: theme.onPrimary }
                }
                Text { x: 44; anchors.verticalCenter: parent.verticalCenter; text: parent.modelData; color: theme.onSurface; font.pixelSize: 14 }
                HoverHandler { id: collRowHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: app.setInCollection(collPick.key, parent.modelData, !parent.on) }
            }
        }
        KButton {
            theme: win.theme
            Layout.fillWidth: true
            text: qsTr("New collection")
            iconName: "plus"
            onClicked: { const k = collPick.key; collPick.close(); win.need(newCollLoader).ask(k) }
        }
    }
}
