import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
KDialog {
    id: savesBox
    theme: win.theme
    property string key: ""
    property var meta: ({})
    property var rows: []
    property string armed: ""
    heading: qsTr("Save backups")
    headingIcon: "cloud"
    width: Math.min(win.width - 60, 560)
    function show(k, title) { key = k; heading = qsTr("Save backups \u00B7 ") + title; rows = []; meta = {}; armed = ""; app.loadSaveBackups(k); open() }
    Connections { target: app; function onSavesReady(key, list) { if (key !== savesBox.key) return
                                                                 savesBox.meta = list[0] || {}; savesBox.rows = list.slice(1) } }
    contentItem: ColumnLayout {
        spacing: 12
        Text {
            Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 13
            text: !savesBox.meta.indexed ? qsTr("Cornerplay is still fetching where games keep their saves; try again in a minute.")
                  : !savesBox.meta.known ? qsTr("Cornerplay does not know where this game keeps its saves (it is not in Ludusavi's list).")
                  : savesBox.meta.found ? qsTr("Backed up before each start. Kept: the last %1, then one a day for a week and one a week for two months; a pinned one stays for good. Restoring keeps a copy of what is there now.").arg(app.settingsMap.backup_keep)
                  : qsTr("No saves on this PC yet: they are backed up once the game has made some.")
        }
        // the other PCs' latest saves (the sync folder or the cloud drive)
        Repeater {
            model: savesBox.meta.others || []
            Rectangle {
                required property var modelData
                Layout.fillWidth: true
                height: 52; radius: 12
                color: Qt.alpha(theme.primary, 0.12)
                Column {
                    x: 14; anchors.verticalCenter: parent.verticalCenter
                    Text { text: qsTr("From %1").arg(modelData.from); color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold }
                    Text { text: qsTr("Its latest save, %1").arg(modelData.when); color: theme.onSurfaceVariant; font.pixelSize: 12 }
                }
                KButton {
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    theme: win.theme
                    text: savesBox.armed === "pc:" + modelData.machine ? qsTr("Really put back?") : qsTr("Use this one")
                    iconName: "download"
                    onClicked: { if (savesBox.armed !== "pc:" + modelData.machine) { savesBox.armed = "pc:" + modelData.machine; return }
                                 savesBox.armed = ""; app.takeSavesFrom(savesBox.key, modelData.machine) }
                }
            }
        }
        Flickable {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(backupCol.implicitHeight, win.height * 0.45)
            contentHeight: backupCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: backupCol.implicitHeight > height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
        ColumnLayout {
            id: backupCol
            width: parent.width
            spacing: 8
        Repeater {
            model: savesBox.rows
            Rectangle {
                required property var modelData
                Layout.fillWidth: true
                height: 52; radius: 12
                color: theme.surfaceContainerHigh
                Column {
                    x: 14; anchors.verticalCenter: parent.verticalCenter
                    Text { text: modelData.when; color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold }
                    Text { text: modelData.reason + "  \u00B7  " + modelData.files + (modelData.files === 1 ? qsTr(" file, ") : qsTr(" files, ")) + modelData.sizeText
                           color: theme.onSurfaceVariant; font.pixelSize: 12 }
                }
                KButton {
                    id: restoreBtn
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    theme: win.theme
                    text: savesBox.armed === modelData.name ? qsTr("Really put back?") : qsTr("Restore")
                    iconName: "refresh-cw"
                    onClicked: { if (savesBox.armed !== modelData.name) { savesBox.armed = modelData.name; return }
                                 savesBox.armed = ""; app.restoreSaves(savesBox.key, modelData.name) }
                }
                KButton {
                    id: pinBtn
                    anchors { right: restoreBtn.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    theme: win.theme; iconName: "bookmark"; primary: !!modelData.pinned
                    ToolTip.visible: hovered; ToolTip.text: modelData.pinned ? qsTr("Pinned: kept for good. Unpin") : qsTr("Pin: keep this one for good")
                    onClicked: app.pinSaves(savesBox.key, modelData.name, !modelData.pinned)
                }
            }
        }
        }
        }
        RowLayout {
            spacing: 8
            KButton { theme: win.theme; primary: true; text: qsTr("Back up now"); iconName: "download"; enabled: !!savesBox.meta.known
                      onClicked: app.backupSavesNow(savesBox.key) }
            KButton { theme: win.theme; text: qsTr("Open folder"); iconName: "folder-open"; onClicked: app.openSaveBackups(savesBox.key) }
        }
    }
}
