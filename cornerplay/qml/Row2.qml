import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// A setting with room for more than a switch: a label, what goes in it, and a hint under it. Lit up when Settings' search finds it.
Rectangle {
    // The window it sits in: Settings' search, the Linux-only settings (Main.qml).
    readonly property var w: ApplicationWindow.window || ({ prefsQuery: "", linuxOnlySettings: ({}) })
    id: r2
    readonly property var theme: app.theme
    property string label
    property string hint: ""
    property bool linuxOnly: false  // hidden on Windows (Proton, gamescope, GameMode...)
    default property alias body: slot.data
    readonly property bool hit: w.prefsQuery !== "" && (label + " " + hint).toLowerCase().indexOf(w.prefsQuery) !== -1
    // Set once it is built, so a row's own `visible:` (shown when a tool is there) cannot undo it.
    Component.onCompleted: if (linuxOnly && app.onWindows) visible = false
    readonly property int inset: hit ? 14 : 0   // in line with the headings and buttons; found by the search, room inside its box
    Layout.fillWidth: true
    implicitHeight: r2col.implicitHeight + 28
    radius: 8
    color: hit ? Qt.alpha(theme.primary, 0.10) : "transparent"
    border.width: hit ? 1 : 0; border.color: theme.primary
    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: r2.inset; rightMargin: r2.inset } height: 1; color: r2.theme.outlineVariant; opacity: 0.6 }
    ColumnLayout {
        id: r2col
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14; leftMargin: r2.inset; rightMargin: r2.inset }
        spacing: 8
        Text { visible: r2.label !== ""; text: r2.label; color: r2.theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold }
        ColumnLayout { id: slot; Layout.fillWidth: true }
        Text {
            visible: r2.hint !== ""
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: r2.hint
            color: r2.theme.outline
            font.pixelSize: 12
            lineHeight: 1.15
            linkColor: r2.theme.primary
            onLinkActivated: link => app.openUrl(link)
        }
    }
}
