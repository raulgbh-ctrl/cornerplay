import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// A group of settings that folds: its name, what is in it, and the rows under it once it is open.
// While Settings is searched, the groups with a match are open and the others are away.
ColumnLayout {
    id: fold
    objectName: "settingsFold"
    readonly property var w: ApplicationWindow.window || ({ prefsQuery: "" })
    readonly property var theme: app.theme
    property string title
    property string about          // shown while it is folded
    property bool open: false
    property bool there: true      // false: this PC has none of it
    default property alias rows: body.data
    readonly property bool hit: w.prefsQuery !== "" && title.toLowerCase().indexOf(w.prefsQuery) !== -1
    readonly property bool found: w.prefsQuery !== "" && (hit || matches(body))
    readonly property bool shown: w.prefsQuery !== "" ? found : open
    function matches(item) {
        for (const c of item.children || []) if (c.hit === true || matches(c)) return true
        return false
    }
    visible: there && (w.prefsQuery === "" || found)
    Layout.fillWidth: true
    spacing: 0
    AbstractButton {
        id: head
        Layout.fillWidth: true
        implicitHeight: 56
        focusPolicy: Qt.StrongFocus
        text: fold.title
        onClicked: fold.open = !fold.open
        Accessible.name: fold.title
        Accessible.description: fold.about
        Accessible.checkable: true
        Accessible.checked: fold.shown
        Keys.onReturnPressed: click()
        Keys.onEnterPressed: click()
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle {
            radius: 8
            color: "transparent"
            border.width: head.visualFocus ? 2 : 0; border.color: fold.theme.outline
            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: fold.theme.outlineVariant; opacity: .6; visible: !fold.shown }
        }
        contentItem: RowLayout {
            spacing: 16
            Heading { text: fold.title; color: head.hovered ? fold.theme.onSurface : "#cfc6c6" }
            Text {
                Layout.fillWidth: true
                text: fold.about
                opacity: fold.shown ? 0 : 1
                Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 120 } }
                color: fold.theme.outline; font.pixelSize: 12; elide: Text.ElideRight; horizontalAlignment: Text.AlignRight
            }
            Icon {
                name: "chevron-down"; size: 16; color: head.hovered ? fold.theme.onSurface : fold.theme.onSurfaceVariant
                rotation: fold.shown ? 180 : 0
                Behavior on rotation { enabled: !app.still; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            }
        }
    }
    ColumnLayout {
        id: body
        visible: fold.shown
        Layout.fillWidth: true
        Layout.bottomMargin: 16
        spacing: 6
        opacity: fold.shown ? 1 : 0
        Behavior on opacity { enabled: !app.still && fold.shown; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    }
}
