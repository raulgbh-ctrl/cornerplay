import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
KDialog {
    id: logBox
    objectName: "logBox"
    theme: win.theme
    headingIcon: "search"
    property string key: ""
    property var r: ({})
    readonly property bool none: !r.path   // no log written yet (the game never started through Proton here)
    function show(k, title) { key = k; heading = qsTr("Proton log · ") + (title || app.game(k).title || ""); r = app.readProtonLog(k); open() }
    function showKey(k) { show(k, "") }
    width: Math.min(win.width - 60, 680)
    // As tall as what it holds, up to the window: a short answer makes a short dialog.
    height: Math.min(win.height - 60, 640, implicitHeight)
    contentItem: Flickable {
        clip: true
        implicitHeight: contentHeight
        contentHeight: logCol.implicitHeight
        ScrollBar.vertical: KScrollBar { }
        ColumnLayout {
            id: logCol
            width: parent.width
            spacing: 12
            Text { visible: logBox.none; Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 14
                   text: qsTr("No Proton log for this game yet: one is written each time it starts.") }
            Text { visible: !logBox.none; Layout.fillWidth: true; color: theme.outline; font.pixelSize: 12
                   text: qsTr("From %1 · %2 lines").replace("%1", logBox.r.when || "").replace("%2", logBox.r.lines || 0) }
            // The verdict, with its fix
            Rectangle {
                visible: !!logBox.r.cause
                Layout.fillWidth: true; radius: 12; color: Qt.alpha(theme.error, 0.12)
                implicitHeight: verdictCol.implicitHeight + 24
                ColumnLayout {
                    id: verdictCol
                    x: 14; y: 12; width: parent.width - 28
                    spacing: 6
                    Text { Layout.fillWidth: true; text: logBox.r.cause || ""; color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; wrapMode: Text.WordWrap }
                    Text { Layout.fillWidth: true; text: logBox.r.detail || ""; color: theme.onSurfaceVariant; font.pixelSize: 13; wrapMode: Text.WordWrap }
                    KButton { visible: !!logBox.r.fix && logBox.r.fix !== "proton"; theme: win.theme; primary: true
                              text: logBox.r.fixLabel || qsTr("Fix it"); onClicked: { app.fixProblem(logBox.key, logBox.r.fix); logBox.close() } }
                }
            }
            Text { visible: !logBox.none && !logBox.r.cause && !(logBox.r.errors || []).length && !(logBox.r.crash || {}).what; Layout.fillWidth: true
                   text: qsTr("Nothing in this log looks wrong."); color: theme.onSurfaceVariant; font.pixelSize: 14 }
            // Where it crashed
            Text { visible: !!(logBox.r.crash && logBox.r.crash.what); Layout.fillWidth: true; wrapMode: Text.WordWrap
                   color: theme.onSurface; font.pixelSize: 13
                   text: qsTr("Crashed: %1").replace("%1", (logBox.r.crash || {}).what || "")
                         + ((logBox.r.crash || {}).where ? qsTr(" in %1").replace("%1", logBox.r.crash.where + ((logBox.r.crash.offset) ? " +0x" + logBox.r.crash.offset : "")) : "") }
            // Libraries it could not find
            Repeater {
                model: logBox.r.missing || []
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Text { Layout.fillWidth: true; color: theme.onSurface; font.pixelSize: 13; wrapMode: Text.WordWrap
                           text: qsTr("Missing %1 (wanted by %2)").replace("%1", modelData.dll).replace("%2", modelData.by) }
                    KButton { visible: !!modelData.fix && modelData.fix !== logBox.r.fix; theme: win.theme; text: qsTr("Install it")
                              onClicked: app.fixProblem(logBox.key, modelData.fix) }
                }
            }
            Text { visible: (logBox.r.errors || []).length > 0; text: qsTr("First errors"); color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold }
            Repeater {
                model: logBox.r.errors || []
                delegate: Text { required property var modelData; Layout.fillWidth: true; text: modelData; wrapMode: Text.WrapAnywhere
                                 color: theme.onSurfaceVariant; font.family: "monospace"; font.pixelSize: 11 }
            }
            Text { visible: (logBox.r.graphics || []).length > 0; text: qsTr("Graphics"); color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold }
            Repeater {
                model: logBox.r.graphics || []
                delegate: Text { required property var modelData; Layout.fillWidth: true; text: modelData; wrapMode: Text.WrapAnywhere
                                 color: theme.onSurfaceVariant; font.family: "monospace"; font.pixelSize: 11 }
            }
            RowLayout {
                spacing: 8
                KButton { visible: !logBox.none; theme: win.theme; text: qsTr("Open the whole log"); iconName: "folder-open"; onClicked: app.openProtonLog(logBox.key) }
                KButton { visible: !logBox.none; theme: win.theme; text: qsTr("Copy its path"); onClicked: app.copyText(logBox.r.path || "") }
                KButton { theme: win.theme; text: qsTr("Copy a report"); iconName: "copy"; primary: !logBox.none && !logBox.r.cause
                          onClicked: app.copyReport(logBox.key) }
            }
        }
    }
}
