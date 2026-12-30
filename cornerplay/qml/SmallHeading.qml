import QtQuick

// The heading of a group inside a window or a list, the same everywhere. A section of a page has Heading.
Text {
    color: app.theme.onSurfaceVariant
    font.pixelSize: 13; font.weight: Font.DemiBold
    Accessible.role: Accessible.Heading
    Accessible.name: text
}
