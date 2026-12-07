import QtQuick

// One row of a small menu: icon, text, danger in red.
Rectangle {
    id: mr
    property string icon
    property string text
    property bool danger: false
    signal picked()
    // Screen readers: a menu entry.
    Accessible.role: Accessible.MenuItem
    Accessible.name: text
    Accessible.focusable: true
    Accessible.onPressAction: picked()
    width: parent ? parent.width : 220; height: 38; radius: 8
    color: mrHover.hovered ? (mr.danger ? Qt.alpha(app.theme.error, 0.16) : app.theme.surfaceContainerHighest) : "transparent"
    Icon { x: 12; anchors.verticalCenter: parent.verticalCenter; name: mr.icon; size: 16; color: mr.danger ? app.theme.error : app.theme.onSurfaceVariant }
    Text { x: 40; anchors.verticalCenter: parent.verticalCenter; text: mr.text; font.pixelSize: 13; color: mr.danger ? app.theme.error : app.theme.onSurface }
    HoverHandler { id: mrHover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: mr.picked() }
}
