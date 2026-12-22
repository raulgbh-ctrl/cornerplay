import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs
import "protondb.js" as ProtonDB

RowLayout {
    id: sh
    property string sid
    property string title
    property string icon: ""
    property string extra: ""
    property string folded: ""  // shown next to the title while the section is folded away ("4 games")
    signal extraPicked()
    // Screen readers: the heading folds and unfolds its section (pressed).
    Accessible.role: Accessible.Button
    Accessible.name: title
    Accessible.focusable: true
    Accessible.onPressAction: win.toggleHome(sid)
    width: parent ? parent.width : 0
    spacing: 8
    Icon { visible: sh.icon !== ""; name: sh.icon; size: 15; color: app.theme.onSurfaceVariant }
    Heading { text: sh.title }
    Text { visible: sh.folded !== "" && win.homeFolded(sh.sid); text: "\u00B7  " + sh.folded; color: app.theme.outline; font.pixelSize: 13 }
    Icon { name: win.homeFolded(sh.sid) ? "chevron-right" : "chevron-down"; size: 14; color: app.theme.outline }
    Item { Layout.fillWidth: true }
    Text {  // an extra, quiet action
        visible: sh.extra !== "" && shHover.hovered
        text: sh.extra; color: app.theme.primary; font.pixelSize: 12
        TapHandler { onTapped: sh.extraPicked() }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
    }
    HoverHandler { id: shHover }
    TapHandler { onTapped: win.toggleHome(sh.sid) }
}
