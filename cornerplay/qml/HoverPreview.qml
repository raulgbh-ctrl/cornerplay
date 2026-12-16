import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
Item {
    id: preview
    property var g: ({})
    visible: false
    z: 50
    width: 260
    // Room for the wide art only once it has loaded: a link that fails (or is slow) left an
    // empty block on top of the card. The card grows into it smoothly when it arrives.
    readonly property bool art: (g.heroes || []).length > 0 && previewArt.status === Image.Ready
    height: pcol.implicitHeight + 26 + (art ? 78 : 0)
    Behavior on height { enabled: !app.still && preview.visible; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    opacity: visible ? 1 : 0
    scale: visible ? 1 : 0.96
    Behavior on opacity { NumberAnimation { duration: 140 } }
    Behavior on scale { enabled: !app.still; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    RectangularShadow {
        anchors.fill: parent
        visible: !app.light && GraphicsInfo.api !== GraphicsInfo.Software
        radius: 16; blur: 30; offset.y: 10
        color: Qt.alpha("black", 0.5)
    }
    RoundedArt {
        anchors.fill: parent
        radius: 16
        Rectangle { anchors.fill: parent; color: theme.surfaceContainerHigh }
        // The game's wide art along the top, fading into the card.
        ArtImage {
            id: previewArt
            width: parent.width; height: 104
            sources: preview.visible ? (preview.g.heroes || []) : []
            sourceSize.width: 520
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }
        Rectangle {
            visible: preview.art
            width: parent.width; height: 104
            gradient: Gradient {
                GradientStop { position: 0.35; color: "transparent" }
                GradientStop { position: 1.0; color: Qt.alpha(theme.surfaceContainerHigh, 0.97) }
            }
        }
    }
    Rectangle {
        anchors.fill: parent; radius: 16; color: "transparent"
        border.width: 1; border.color: theme.dark === false ? Qt.alpha("black", 0.08) : Qt.alpha("white", 0.09)
    }
    Column {
        id: pcol
        x: 16; y: preview.art ? 90 : 14
        Behavior on y { enabled: !app.still && preview.visible; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        width: parent.width - 32
        spacing: 6
        Text { width: parent.width; text: preview.g.title || ""; color: theme.onSurface; font.pixelSize: 15; font.weight: Font.Bold; wrapMode: Text.WordWrap }
        Row { spacing: 6
              StoreTile { anchors.verticalCenter: parent.verticalCenter; size: 16; store: preview.g.store || "" }
              Text { text: (preview.g.storeName || "") + (preview.g.installed ? qsTr("  ·  installed") : qsTr("  ·  not installed")); color: theme.onSurfaceVariant; font.pixelSize: 12 } }
        Text { width: parent.width; visible: text !== ""; text: preview.g.key ? app.playedText(preview.g.playtime, preview.g.lastPlayed) : ""
               color: theme.onSurfaceVariant; font.pixelSize: 12; wrapMode: Text.WordWrap }
        Text { visible: !!preview.g.status || !!preview.g.rating; color: theme.onSurfaceVariant; font.pixelSize: 12
               text: [({ playing: qsTr("Playing"), want: qsTr("Want to play"), finished: qsTr("Finished"), dropped: qsTr("Dropped") })[preview.g.status] || "",
                      preview.g.rating ? "\u2605".repeat(preview.g.rating) : ""].filter(x => x).join("   ") }
        Text { visible: !!preview.g.protondb; color: theme.onSurfaceVariant; font.pixelSize: 12
               text: qsTr("ProtonDB: ") + (preview.g.protondb || "").charAt(0).toUpperCase() + (preview.g.protondb || "").slice(1) }
    }
}
