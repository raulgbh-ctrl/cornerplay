import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
KDialog {
    id: healthBox
    objectName: "healthBox"
    theme: win.theme
    heading: qsTr("Health check")
    headingIcon: "check"
    property var rows: []
    property bool busy: false
    readonly property int bad: rows.filter(r => r.ok === false).length
    function show() { busy = true; app.checkHealth(); open() }
    Connections { target: app; function onHealthReady(rows) { healthBox.rows = rows; healthBox.busy = false } }
    Timer { interval: 5000; running: true; onTriggered: app.checkHealth() }  // once, quietly, after start
    width: Math.min(win.width - 60, 680)
    height: Math.min(win.height - 60, 720)
    contentItem: ColumnLayout {
        spacing: 10
        Text {
            Layout.fillWidth: true
            text: healthBox.busy ? qsTr("Checking…") : healthBox.bad ? healthBox.bad + (healthBox.bad === 1 ? qsTr(" thing needs") : qsTr(" things need")) + qsTr(" fixing")
                                                                : qsTr("Everything games need is in place")
            color: healthBox.bad ? theme.error : theme.onSurfaceVariant; font.pixelSize: 14; font.weight: Font.DemiBold
        }
        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 6
            model: healthBox.rows
            ScrollBar.vertical: KScrollBar { }
            delegate: Rectangle {
                required property var modelData
                width: ListView.view.width
                height: Math.max(56, hcol.implicitHeight + 18)
                radius: 12
                color: modelData.ok === false ? Qt.alpha(theme.error, 0.12) : theme.surfaceContainerHigh
                Rectangle {
                    x: 14; anchors.verticalCenter: parent.verticalCenter
                    width: 22; height: 22; radius: 11
                    color: modelData.ok === true ? "#6fd08c" : modelData.ok === false ? theme.error : theme.surfaceContainerHighest
                    Icon { anchors.centerIn: parent; visible: modelData.ok !== null; name: modelData.ok ? "check" : "x"; size: 13; color: "#111" }
                }
                Column {
                    id: hcol
                    x: 48; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 48 - hfix.width - 24
                    spacing: 3
                    Text { width: parent.width; text: modelData.name; color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold }
                    Text { width: parent.width; text: modelData.detail; color: theme.onSurfaceVariant; font.pixelSize: 12; wrapMode: Text.WordWrap }
                    Text { width: parent.width; visible: modelData.fix.kind === "command"; text: modelData.fix.command || ""
                           color: theme.primary; font.family: "monospace"; font.pixelSize: 12; wrapMode: Text.WrapAnywhere }
                }
                KButton {
                    id: hfix
                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    theme: win.theme
                    visible: !!modelData.fix.kind
                    primary: modelData.ok === false
                    text: modelData.fix.kind === "command" ? qsTr("Copy") : (modelData.fix.label || qsTr("Fix"))
                    onClicked: {
                        const f = modelData.fix
                        if (f.kind === "command") app.copyText(f.command)
                        else if (f.action === "openStorage") { healthBox.close(); win.need(storageLoader).show() }
                        else if (f.action === "loginBegin") { healthBox.close(); app.loginBegin(f.arg) }
                        else if (f.action === "fetchBackends") app.fetchBackends()
                        else if (f.action === "downloadGe") app.downloadGe()
                        else if (f.action === "allowUserns") { app.allowUserns(); healthBox.close() }
                    }
                }
            }
        }
        RowLayout {
            spacing: 8
            KButton { theme: win.theme; text: qsTr("Check again"); iconName: "refresh-cw"; enabled: !healthBox.busy; onClicked: healthBox.show() }
            KButton { theme: win.theme; text: qsTr("Copy a report"); iconName: "copy"; enabled: !healthBox.busy; onClicked: app.copyAppReport() }
        }
    }
}
