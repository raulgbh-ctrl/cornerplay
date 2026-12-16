import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
KDialog {
    id: conflict
    theme: win.theme
    property string key: ""
    property string title: ""
    property string local: ""
    property string cloud: ""
    heading: qsTr("Which saves should ") + title + qsTr(" use?")
    onOpened: useCloud.forceActiveFocus()
    width: Math.min(win.width - 60, 560)
    closePolicy: Popup.CloseOnEscape
    contentItem: ColumnLayout {
        spacing: 14
        Text {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: theme.onSurfaceVariant
            font.pixelSize: 13
            text: qsTr("Saves changed both on this PC and in the cloud since the last sync, probably because you played on another computer. The one you don't pick is replaced.")
        }
        KButton {
            id: useCloud
            theme: win.theme; primary: true; Layout.fillWidth: true
            KeyNavigation.down: keepLocal
            Keys.onReturnPressed: clicked()
            text: qsTr("Use the cloud save") + (conflict.cloud ? "  (" + conflict.cloud + ")" : "")
            onClicked: { conflict.close(); app.resolveConflict(conflict.key, "cloud") }
        }
        KButton {
            id: keepLocal
            theme: win.theme; Layout.fillWidth: true
            KeyNavigation.up: useCloud
            KeyNavigation.down: skipSync
            Keys.onReturnPressed: clicked()
            text: qsTr("Keep this PC's save") + (conflict.local ? "  (" + conflict.local + ")" : "")
            onClicked: { conflict.close(); app.resolveConflict(conflict.key, "local") }
        }
        KButton {
            id: skipSync
            theme: win.theme; Layout.fillWidth: true
            KeyNavigation.up: keepLocal
            Keys.onReturnPressed: clicked()
            text: qsTr("Play without syncing this time")
            onClicked: { conflict.close(); app.resolveConflict(conflict.key, "skip") }
        }
    }
}
