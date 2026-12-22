import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// An on/off setting, one line with a hairline under it: saves settingKey, or calls act with the new state.
Rectangle {
    // The window it sits in: Settings' search, the Linux-only settings (Main.qml).
    readonly property var w: ApplicationWindow.window || ({ prefsQuery: "", linuxOnlySettings: ({}) })
    id: tg
    readonly property var theme: app.theme
    property string label
    property string settingKey
    property var act: null  // set: called with the new state instead of saving settingKey
    property var state: undefined  // set: shown instead of the setting (with act)
    readonly property bool hit: w.prefsQuery !== "" && label.toLowerCase().indexOf(w.prefsQuery) !== -1
    property bool linuxOnly: w.linuxOnlySettings[settingKey] === true  // hidden on Windows
    Component.onCompleted: if (linuxOnly && app.onWindows) visible = false  // wins over the row's own visible:
    readonly property int inset: hit ? 14 : 0   // as in Row2
    Layout.fillWidth: true
    implicitHeight: Math.max(46, tgText.implicitHeight + 24)  // a long label wraps instead of losing its end
    radius: 8
    color: hit ? Qt.alpha(theme.primary, 0.10) : "transparent"
    border.width: hit ? 1 : 0; border.color: theme.primary
    HoverHandler { id: rowHover }
    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: tg.inset; rightMargin: tg.inset } height: 1; color: tg.theme.outlineVariant; opacity: 0.6 }
    Text {
        id: tgText
        anchors { left: parent.left; leftMargin: tg.inset; right: sw.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
        text: tg.label; color: rowHover.hovered ? "white" : tg.theme.onSurface; font.pixelSize: 13
        wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight
    }
    Switch {
        anchors { right: parent.right; rightMargin: tg.inset - 6; verticalCenter: parent.verticalCenter }
        id: sw
        checked: tg.state !== undefined ? tg.state === true : app.settingsMap[tg.settingKey] === true
        onToggled: tg.act ? tg.act(checked) : app.setSetting(tg.settingKey, checked)
        indicator: Rectangle {
            implicitWidth: 38; implicitHeight: 20; radius: 6
            y: parent.height / 2 - height / 2
            color: sw.checked ? theme.primary : theme.surfaceContainerHighest
            Rectangle {
                x: sw.checked ? parent.width - width - 3 : 3
                y: 3; width: 14; height: 14; radius: 4
                Behavior on x { enabled: !app.still; NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                color: sw.checked ? theme.onPrimary : theme.outline
            }
        }
    }
}
