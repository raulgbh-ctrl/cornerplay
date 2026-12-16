import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
KDialog {
    id: problemBox
    theme: win.theme
    property string key: ""
    property var p: ({})
    property bool canHeal: false
    onAboutToShow: canHeal = app.canHeal(key)
    heading: (p.title || qsTr("The game")) + qsTr(" closed right away")
    headingIcon: "x"
    width: Math.min(win.width - 60, 540)
    contentItem: ColumnLayout {
        spacing: 12
        // The cause, unless it only says again what the heading says ("It closed right away").
        Text { Layout.fillWidth: true; text: problemBox.p.cause || ""; color: theme.onSurface; font.pixelSize: 16; font.weight: Font.DemiBold; wrapMode: Text.WordWrap
               visible: text !== "" && problemBox.heading.toLowerCase().indexOf(text.toLowerCase().replace(/^it /, "")) === -1 }
        Text { Layout.fillWidth: true; text: problemBox.p.detail || ""; color: theme.onSurfaceVariant; font.pixelSize: 13; wrapMode: Text.WordWrap }
        // What the log said, word for word (as Lutris shows it), to search for or to share.
        Rectangle {
            Layout.fillWidth: true
            visible: !!problemBox.p.line
            implicitHeight: lineText.implicitHeight + 20
            radius: 10
            color: theme.surfaceContainerHighest
            Text {
                id: lineText
                anchors { left: parent.left; right: copyLine.left; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 8 }
                text: problemBox.p.line || ""; textFormat: Text.PlainText
                color: theme.onSurfaceVariant; font.family: "monospace"; font.pixelSize: 11
                wrapMode: Text.WrapAnywhere; maximumLineCount: 4; elide: Text.ElideRight
            }
            Rectangle {
                id: copyLine
                anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                width: 30; height: 30; radius: 15
                color: copyHover.hovered ? theme.surfaceContainerHigh : "transparent"
                Icon { anchors.centerIn: parent; name: "copy"; size: 15; color: theme.onSurfaceVariant }
                HoverHandler { id: copyHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: app.copy(problemBox.p.line) }
                ToolTip.visible: copyHover.hovered; ToolTip.text: qsTr("Copy"); ToolTip.delay: 400
            }
        }
        Flow {
            Layout.fillWidth: true
            spacing: 8
            // Fix it for me (healing.py): tries the fixes that suit this, starting the game after each
            KButton { theme: win.theme; primary: true; visible: !problemBox.p.gaveUp && problemBox.canHeal
                      text: qsTr("Fix it for me"); iconName: "sparkles"
                      onClicked: { app.healStart(problemBox.key); problemBox.close() } }
            KButton { theme: win.theme; primary: true; visible: problemBox.p.fix === "repair"; text: qsTr("Repair files"); iconName: "refresh-cw"
                      onClicked: { app.fixProblem(problemBox.key, "repair"); problemBox.close() } }
            KButton { theme: win.theme; primary: true; visible: String(problemBox.p.fix || "").startsWith("winetricks:")
                      text: problemBox.p.fixLabel || qsTr("Install it"); iconName: "download"
                      onClicked: { app.fixProblem(problemBox.key, problemBox.p.fix); problemBox.close() } }
            KButton { theme: win.theme; primary: true; visible: problemBox.p.fix === "userns"; text: qsTr("Allow it"); iconName: "check"
                      onClicked: { app.fixProblem(problemBox.key, "userns"); problemBox.close() } }
            KButton { theme: win.theme; primary: true; visible: problemBox.p.fix === "steam"; text: qsTr("Start Steam"); iconName: "play"
                      onClicked: { app.fixProblem(problemBox.key, "steam"); problemBox.close() } }
            KButton { theme: win.theme; primary: true; visible: problemBox.p.fix === "vcrun"; text: qsTr("Install Visual C++"); iconName: "download"
                      onClicked: { app.fixProblem(problemBox.key, "vcrun"); problemBox.close() } }
            KButton { theme: win.theme; primary: true; visible: problemBox.p.fix === "dotnet"; text: qsTr("Install .NET"); iconName: "download"
                      onClicked: { app.fixProblem(problemBox.key, "dotnet"); problemBox.close() } }
            KButton { theme: win.theme; primary: problemBox.p.fix === "proton"; visible: problemBox.p.fix === "proton" || problemBox.p.fix === "vcrun"
                      text: qsTr("Try another Proton"); iconName: "settings-2"; onClicked: { problemBox.close(); win.need(gameOptsLoader).show(problemBox.key) } }
            KButton { theme: win.theme; primary: true; visible: problemBox.p.fix === "native"; text: qsTr("Use the Windows version"); iconName: "settings-2"
                      onClicked: { problemBox.close(); win.need(gameOptsLoader).show(problemBox.key) } }
            KButton { theme: win.theme; primary: true; visible: problemBox.p.fix === "vulkan"; text: qsTr("Open Health check"); iconName: "check"
                      onClicked: { problemBox.close(); healthBox.show() } }
            KButton { theme: win.theme; primary: true; visible: problemBox.p.fix === "storage"; text: qsTr("Free up space"); iconName: "trash-2"
                      onClicked: { problemBox.close(); win.need(storageLoader).tidy = true; win.need(storageLoader).show() } }
            KButton { theme: win.theme; text: qsTr("Open log"); iconName: "folder-open"; onClicked: app.openLog(problemBox.key) }
            KButton { theme: win.theme; visible: !!win.selectedKey || true; text: qsTr("ProtonDB"); iconName: "external-link"
                      onClicked: { const id = app.game(problemBox.key).steamAppId; app.openUrl(id ? "https://www.protondb.com/app/" + id : "https://www.protondb.com") } }
        }
    }
}
