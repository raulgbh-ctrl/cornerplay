import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// A settings card: a label, what goes in it, and a hint under it. Lit up when Settings' search finds it.
Rectangle {
    // The window it sits in: Slate's shapes, Settings' search, the Linux-only settings (Main.qml).
    readonly property var w: ApplicationWindow.window || ({ slate: false, prefsQuery: "", linuxOnlySettings: ({}) })
    id: r2
    readonly property var theme: app.theme
    property string label
    property string hint: ""
    property bool linuxOnly: false  // hidden on Windows (Proton, gamescope, GameMode...)
    default property alias body: slot.data
    readonly property bool hit: w.prefsQuery !== "" && (label + " " + hint).toLowerCase().indexOf(w.prefsQuery) !== -1
    // Set once it is built, so a row's own `visible:` (shown when a tool is there) cannot undo it.
    Component.onCompleted: if (linuxOnly && app.onWindows) visible = false
    Layout.fillWidth: true
    implicitHeight: r2col.implicitHeight + 32
    radius: w.slate ? 8 : 16
    color: theme.surfaceContainerHigh
    // A faint hairline so the cards read as soft, separate pieces; the search hit stays bold.
    border.width: hit ? 2 : 1; border.color: hit ? theme.primary : Qt.alpha(theme.onSurface, 0.06)
    ColumnLayout {
        id: r2col
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
        spacing: 8
        Text { visible: r2.label !== ""; text: r2.label; color: r2.theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold
               // Slate: the same tracked label as Home's sections
               font.capitalization: w.slate ? Font.AllUppercase : Font.MixedCase
               font.letterSpacing: w.slate ? 1.6 : 0
               font.family: w.slate ? app.titleFamily : Qt.application.font.family }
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
