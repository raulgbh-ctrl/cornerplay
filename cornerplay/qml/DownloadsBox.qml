import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
KDialog {
    id: downloadsBox
    objectName: "downloadsBox"
    theme: win.theme
    heading: qsTr("Downloads")
    headingIcon: "download"
    width: Math.min(win.width - 60, 640)
    height: Math.min(win.height - 60, 560, implicitHeight)  // as tall as the list, up to the window
    function nice(secs) { return secs < 60 ? qsTr("under a minute left") : secs < 3600 ? Math.round(secs / 60) + qsTr(" min left")
                                 : Math.floor(secs / 3600) + " h " + Math.round((secs % 3600) / 60) + qsTr(" min left") }
    contentItem: ColumnLayout {
        spacing: 12
        EmptyScene {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: 240; Layout.preferredHeight: 160
            visible: app.downloads.length === 0
            theme: win.theme; kind: "cat"
        }
        Text {
            Layout.fillWidth: true
            visible: app.downloads.length === 0
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("Nothing is downloading.")
            color: theme.onSurfaceVariant; font.pixelSize: 13
        }
        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            implicitHeight: contentHeight
            clip: true
            spacing: 8
            model: app.downloads
            ScrollBar.vertical: KScrollBar { }
            delegate: Rectangle {
                required property var modelData
                required property int index
                width: ListView.view.width
                height: 76; radius: 12
                color: theme.surfaceContainerHigh
                border.width: modelData.state === "running" ? 1 : 0; border.color: theme.primary
                RowLayout {
                    anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                    spacing: 12
                    RoundedArt {
                        Layout.preferredWidth: 40; Layout.preferredHeight: 56
                        radius: 6
                        ArtImage { anchors.fill: parent; sources: modelData.covers || []; sourceSize.width: 80 }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        Text { Layout.fillWidth: true; text: modelData.title; color: theme.onSurface; font.pixelSize: 14
                               font.weight: Font.DemiBold; elide: Text.ElideRight }
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            color: theme.onSurfaceVariant; font.pixelSize: 12
                            text: {
                                const d = modelData
                                const what = ({ install: qsTr("Installing"), update: qsTr("Updating"), dlc: qsTr("Installing DLC"),
                                                verify: qsTr("Checking files"), move: qsTr("Moving"), fix: qsTr("Fixing") })[d.kind] || d.kind
                                if (d.state === "queued") return qsTr("Waiting its turn  ·  ") + what
                                if (d.state === "tonight") return qsTr("Tonight, %1:00 to %2:00").arg(String(app.settingsMap.auto_update_from).padStart(2, "0")).arg(String(app.settingsMap.auto_update_to).padStart(2, "0"))
                                if (d.state === "paused") return qsTr("Paused") + (d.progress >= 0 ? "  ·  " + Math.floor(d.progress) + "%" : "")
                                const parts = [what + (d.progress >= 0 ? " " + Math.floor(d.progress) + "%" : "…")]
                                if (d.speed > 0) parts.push(d.speed >= 1e6 ? (d.speed / 1e6).toFixed(1) + " MB/s" : Math.round(d.speed / 1e3) + " kB/s")
                                if (d.eta >= 0) parts.push(downloadsBox.nice(d.eta))
                                return parts.join("  ·  ")
                            }
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            height: 5; radius: 3
                            color: theme.surfaceContainerHighest
                            Rectangle { height: parent.height; radius: 3; width: parent.width * Math.max(0, modelData.progress) / 100
                                        color: modelData.state === "running" ? theme.primary : theme.outline }
                        }
                    }
                    KButton { theme: win.theme; visible: modelData.state === "queued"; iconName: "chevron-up"; text: ""
                              enabled: index > 0 && app.downloads[index - 1].state === "queued"
                              ToolTip.visible: hovered; ToolTip.text: qsTr("Earlier"); onClicked: app.moveDownload(modelData.key, -1) }
                    KButton { theme: win.theme; visible: modelData.state === "queued"; iconName: "chevron-down"; text: ""
                              enabled: index + 1 < app.downloads.length && app.downloads[index + 1].state === "queued"
                              ToolTip.visible: hovered; ToolTip.text: qsTr("Later"); onClicked: app.moveDownload(modelData.key, 1) }
                    KButton { theme: win.theme; visible: modelData.state === "tonight"; text: qsTr("Install now"); iconName: "download"
                              onClicked: { app.installTonight(modelData.key, false); win.install(modelData.key) } }
                    KButton { theme: win.theme; visible: modelData.pausable && modelData.state !== "paused" && modelData.state !== "tonight"; text: qsTr("Pause")
                              onClicked: app.pauseDownload(modelData.key) }
                    KButton { theme: win.theme; primary: true; visible: modelData.state === "paused"; text: qsTr("Resume"); iconName: "download"
                              onClicked: app.resumeDownload(modelData.key) }
                    KButton { theme: win.theme; iconName: "x"; text: ""; ToolTip.visible: hovered; ToolTip.text: qsTr("Cancel")
                              onClicked: app.cancel(modelData.key) }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Text { text: qsTr("Speed limit"); color: theme.onSurface; font.pixelSize: 13 }
            KField {
                theme: win.theme
                Layout.preferredWidth: 90
                placeholderText: qsTr("none")
                text: app.settingsMap.download_limit > 0 ? String(app.settingsMap.download_limit) : ""
                validator: DoubleValidator { bottom: 0; top: 10000; decimals: 1; notation: DoubleValidator.StandardNotation }
                onEditingFinished: app.setSetting("download_limit", parseFloat(text.replace(",", ".")) || 0)
            }
            Text { Layout.fillWidth: true; text: qsTr("MB/s for Epic, GOG and Amazon (empty: as fast as it goes)")
                   color: theme.onSurfaceVariant; font.pixelSize: 12; elide: Text.ElideRight }
        }
    }
}
