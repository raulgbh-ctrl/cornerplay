import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// An on/off setting, as a card row: saves settingKey, or calls act with the new state.
Rectangle {
    // The window it sits in: Slate's shapes, Settings' search, the Linux-only settings (Main.qml).
    readonly property var w: ApplicationWindow.window || ({ slate: false, prefsQuery: "", linuxOnlySettings: ({}) })
    id: tg
    readonly property var theme: app.theme
    property string label
    property string settingKey
    property var act: null  // set: called with the new state instead of saving settingKey
    property var state: undefined  // set: shown instead of the setting (with act)
    readonly property bool hit: w.prefsQuery !== "" && label.toLowerCase().indexOf(w.prefsQuery) !== -1
    property bool linuxOnly: w.linuxOnlySettings[settingKey] === true  // hidden on Windows
    Component.onCompleted: if (linuxOnly && app.onWindows) visible = false  // wins over the row's own visible:
    Layout.fillWidth: true
    implicitHeight: Math.max(50, tgText.implicitHeight + 26)  // a long label wraps instead of losing its end
    radius: 16
    color: theme.surfaceContainerHigh
    border.width: hit ? 2 : 1; border.color: hit ? theme.primary : Qt.alpha(theme.onSurface, 0.06)
    Text {
        id: tgText
        anchors { left: parent.left; leftMargin: 14; right: sw.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
        text: tg.label; color: tg.theme.onSurface; font.pixelSize: 13
        wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight
    }
    Switch {
        anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        id: sw
        checked: tg.state !== undefined ? tg.state === true : app.settingsMap[tg.settingKey] === true
        onToggled: tg.act ? tg.act(checked) : app.setSetting(tg.settingKey, checked)
        indicator: Rectangle {
            implicitWidth: 40; implicitHeight: 22; radius: 11
            y: parent.height / 2 - height / 2
            color: sw.checked ? theme.primary : theme.surfaceContainerHighest
            Rectangle {
                x: sw.checked ? parent.width - width - 3 : 3
                y: 3; width: 16; height: 16; radius: 8
                color: sw.checked ? theme.onPrimary : theme.outline
            }
        }
    }
}
