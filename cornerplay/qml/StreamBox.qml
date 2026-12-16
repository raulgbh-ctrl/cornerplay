import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
KDialog {
    id: streamBox
    objectName: "streamBox"
    theme: win.theme
    readonly property var h: app.hostApps
    readonly property string pc: app.settingsMap.stream_pc || ""
    heading: pc ? qsTr("Play on %1").arg(pc) : qsTr("Play on another screen")
    headingIcon: "tv"
    width: Math.min(win.width - 60, 560)
    function show() { open(); app.refreshSunshine(); if (pc) app.loadHostApps() }
    readonly property bool noMoonlight: app.sunshine.moonlight === false
    ColumnLayout {
        width: parent.width
        spacing: 12
        Text {
            visible: !streamBox.pc
            Layout.fillWidth: true; wrapMode: Text.WordWrap
            color: theme.onSurfaceVariant; font.pixelSize: 13
            text: qsTr("Set the gaming PC first: Settings > Advanced > This PC is the screen.")
        }
        KButton {
            visible: !streamBox.pc
            theme: win.theme; primary: true; text: qsTr("Open Settings")
            onClicked: { streamBox.close(); const p = win.needPrefs(); p.tab = 5; p.open() }
        }
        Text {
            visible: !!streamBox.pc && !!streamBox.h.busy
            color: theme.onSurfaceVariant; font.pixelSize: 13
            text: qsTr("Asking %1 for its games…").arg(streamBox.pc)
        }
        ColumnLayout {
            visible: !!streamBox.pc && !streamBox.h.busy && !!streamBox.h.error
            Layout.fillWidth: true; spacing: 10
            Text {
                Layout.fillWidth: true; wrapMode: Text.WordWrap
                color: theme.onSurface; font.pixelSize: 13
                text: qsTr("Could not get its games: %1").arg(streamBox.h.error || "")
            }
            RowLayout {
                visible: streamBox.noMoonlight && !!app.sunshine.moonlightCmd
                Layout.fillWidth: true; spacing: 8
                KField { theme: win.theme; Layout.fillWidth: true; readOnly: true; text: app.sunshine.moonlightCmd || "" }
                KButton { theme: win.theme; primary: true; text: qsTr("Copy"); iconName: "copy"
                          onClicked: { app.copyText(app.sunshine.moonlightCmd || ""); toasts.append({ message: qsTr("Copied: paste it in a terminal") }) } }
            }
            Flow {
                Layout.fillWidth: true; spacing: 8
                KButton { visible: !streamBox.noMoonlight; theme: win.theme; primary: true; text: qsTr("Pair with it"); iconName: "link"; onClicked: app.pairWithPc() }
                KButton { visible: !!app.settingsMap.stream_mac; theme: win.theme; text: qsTr("Wake it"); onClicked: app.wakePc() }
                KButton { theme: win.theme; text: qsTr("Try again"); iconName: "refresh-cw"; onClicked: app.loadHostApps() }
            }
            Rectangle {
                visible: app.pairPin !== ""
                Layout.fillWidth: true
                implicitHeight: boxPin.implicitHeight + 24
                radius: 10; color: Qt.alpha(theme.primary, 0.12)
                ColumnLayout {
                    id: boxPin
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
                    Text { text: app.pairPin; color: theme.primary; font.pixelSize: 30; font.weight: Font.Bold; font.letterSpacing: 6 }
                    Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurface; font.pixelSize: 12
                           text: qsTr("Type this PIN on %1: Cornerplay > Settings > Advanced > Pair a device, or Sunshine's page > PIN.").arg(streamBox.pc) }
                }
            }
        }
        ListView {
            id: hostList
            visible: !!streamBox.pc && !streamBox.h.busy && !streamBox.h.error
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(contentHeight, win.height * 0.55)
            clip: true; spacing: 6
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: KScrollBar { }
            model: streamBox.h.apps || []
            delegate: Rectangle {
                id: hostRow
                required property var modelData
                width: hostList.width - 12; height: 52; radius: 10
                color: hostHover.hovered ? theme.surfaceContainerHigh : theme.surfaceContainer
                readonly property bool tvMode: modelData.name === "Cornerplay (TV mode)"
                Icon { x: 14; anchors.verticalCenter: parent.verticalCenter; name: hostRow.tvMode ? "tv" : "gamepad-2"; size: 18; color: theme.onSurfaceVariant }
                Text {
                    x: 44; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 44 - streamBtn.width - 24
                    text: hostRow.tvMode ? qsTr("Cornerplay's TV mode (the whole library)") : hostRow.modelData.name
                    color: theme.onSurface; font.pixelSize: 14; elide: Text.ElideRight
                }
                KButton {
                    id: streamBtn
                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    theme: win.theme; primary: hostRow.tvMode || hostHover.hovered; text: qsTr("Play"); iconName: "play"
                    onClicked: { app.streamApp(hostRow.tvMode ? "" : hostRow.modelData.name); streamBox.close() }
                }
                HoverHandler { id: hostHover }
            }
        }
        Text {
            visible: hostList.visible && hostList.count === 0
            Layout.fillWidth: true; wrapMode: Text.WordWrap
            color: theme.onSurfaceVariant; font.pixelSize: 13
            text: qsTr("It offers nothing yet. On %1: Settings > Advanced > Add Cornerplay to Sunshine.").arg(streamBox.pc)
        }
    }
}
