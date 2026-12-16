import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
KDialog {
    id: keysBox
    theme: win.theme
    heading: qsTr("Keyboard shortcuts")
    headingIcon: "keyboard"
    width: Math.min(win.width - 80, 760)
    readonly property var groups: [
        { title: qsTr("Library"), keys: [
            ["Ctrl+F", qsTr("Search (or just start typing)")],
            ["Enter", qsTr("Play the selected game")],
            ["\u2190 \u2191 \u2192 \u2193", qsTr("Move between covers")],
            ["Ctrl+R / F5", qsTr("Refresh every store")],
            ["Ctrl+N", qsTr("Add a game")],
            ["Esc", qsTr("Close a page or pop-up")] ] },
        { title: qsTr("Tools"), keys: [
            ["Ctrl+K", qsTr("Jump to a game or an action")],
            ["Ctrl+P", qsTr("What should I play?")],
            ["Ctrl+I", qsTr("Stats")],
            ["Ctrl+Shift+S", qsTr("Screenshots")],
            ["Ctrl+,", qsTr("Settings")],
            ["Ctrl+Tab", qsTr("Next tab in Settings")],
            ["F1 / ?", qsTr("This list")],
            ["Ctrl+Q", qsTr("Quit")] ] },
        { title: qsTr("TV mode"), keys: [
            ["F11", qsTr("Open or leave TV mode")],
            ["F10", qsTr("Main menu (the Guide button)")],
            ["F9", qsTr("Quick access")],
            ["F2", qsTr("A game\u2019s options")],
            ["Esc", qsTr("Back")] ] }
    ]
    contentItem: GridLayout {
        columns: keysBox.width > 640 ? 2 : 1
        columnSpacing: 36
        rowSpacing: 18
        Repeater {
            model: keysBox.groups
            ColumnLayout {
                required property var modelData
                Layout.alignment: Qt.AlignTop
                Layout.fillWidth: true
                spacing: 8
                Text { text: modelData.title; color: theme.primary; font.pixelSize: 13; font.weight: Font.Bold
                       font.letterSpacing: 1.2; font.capitalization: Font.AllUppercase }
                Repeater {
                    model: modelData.keys
                    RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 12
                        Text { Layout.fillWidth: true; text: modelData[1]; color: theme.onSurface; font.pixelSize: 14; elide: Text.ElideRight }
                        Row {
                            spacing: 4
                            Repeater {
                                model: modelData[0].split(" / ")
                                Rectangle {
                                    required property string modelData
                                    height: 24; width: Math.max(24, keyText.implicitWidth + 14); radius: 6
                                    color: theme.surfaceContainerHigh
                                    border.width: 1; border.color: theme.outlineVariant
                                    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                                height: 2; radius: 6; color: Qt.alpha(theme.onSurface, 0.10) }
                                    Text { id: keyText; anchors.centerIn: parent; text: modelData; color: theme.onSurface
                                           font.pixelSize: 12; font.weight: Font.DemiBold }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
