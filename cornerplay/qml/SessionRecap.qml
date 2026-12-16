import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
Item {
    id: recap
    z: 999
    parent: Overlay.overlay
    property string key: ""
    property var d: ({})
    property var unlocked: []   // achievements unlocked in the session (app.achievementsUnlocked)
    property bool shown: false
    width: 380; height: recapBody.implicitHeight + 32
    anchors { right: parent.right; bottom: parent.bottom; margins: 24 }
    visible: opacity > 0
    opacity: shown && !win.tv ? 1 : 0
    transform: Translate { y: recap.shown ? 0 : 24; Behavior on y { enabled: !app.still; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } } }
    Behavior on opacity { NumberAnimation { duration: app.still ? 0 : 220 } }
    Connections {
        target: app
        function onSessionRecap(key, d) { recap.key = key; recap.d = d; recap.unlocked = []; recapNote.visible = false; recap.shown = true; recapLife.restart() }
        // A moment after the game closed: the session's achievements. On the card while it
        // shows; otherwise a toast, for the ones nobody told you of yet (Steam's own pop-up did).
        function onAchievementsUnlocked(key, items) {
            if (recap.shown && recap.key === key) { recap.unlocked = items; recapLife.restart(); return }
            if (items.length && !win.tv && items.some(a => a.told === false))
                win.say(items.length === 1 ? qsTr("Achievement unlocked in %1: %2").arg(app.game(key).title || "").arg(items[0].name)
                                           : qsTr("%1 achievements unlocked in %2").arg(items.length).arg(app.game(key).title || ""))
        }
    }
    function hours(s) { return s >= 3600 ? (Math.round(s / 360) / 10) + " h" : Math.max(1, Math.round(s / 60)) + " min" }
    function len(m) { return m >= 60 ? Math.floor(m / 60) + " h " + (m % 60 ? m % 60 + " min" : "") : m + " min" }
    // Stays 14 s, or as long as the pointer is on it or the note is being written.
    Timer { id: recapLife; interval: 14000; running: false; onTriggered: if (!recapHover.hovered && !recapNote.activeFocus) recap.shown = false; else restart() }
    HoverHandler { id: recapHover }
    Rectangle {
        anchors.fill: parent
        radius: 20
        color: theme.surfaceContainerHigh
        border.width: 1
        border.color: theme.dark === false ? Qt.alpha("black", 0.08) : Qt.alpha("white", 0.1)
        RectangularShadow { z: -1; anchors.fill: parent; visible: !app.light && GraphicsInfo.api !== GraphicsInfo.Software
                            radius: parent.radius; blur: 32; offset.y: 10; color: Qt.alpha("black", 0.45) }
    }
    RowLayout {
        id: recapBody
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
        spacing: 14
        RoundedArt {
            Layout.alignment: Qt.AlignTop
            width: 64; height: 90; radius: 10
            Rectangle { anchors.fill: parent; color: theme.surfaceContainerHighest }
            ArtImage { anchors.fill: parent; sources: recap.d.covers || []; sourceSize.width: 128 }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            Text { Layout.fillWidth: true; text: qsTr("Good session"); color: theme.primary; font.pixelSize: 11; font.weight: Font.Bold
                   font.letterSpacing: 1.2; font.capitalization: Font.AllUppercase }
            Text { Layout.fillWidth: true; text: recap.d.title || ""; color: theme.onSurface; font.pixelSize: 16
                   font.family: app.titleFamily; font.weight: Font.DemiBold; elide: Text.ElideRight }
            Text { Layout.fillWidth: true; color: theme.onSurfaceVariant; font.pixelSize: 13; wrapMode: Text.WordWrap
                   text: qsTr("You played ") + recap.len(recap.d.minutes || 0) + (recap.d.total > 0 ? qsTr(" · ") + recap.hours(recap.d.total) + qsTr(" in total") : "") }
            // The achievements you got in it; a click lists the game's (AchievementsDialog.qml).
            RowLayout {
                Layout.fillWidth: true
                visible: recap.unlocked.length > 0
                spacing: 6
                Icon { name: "trophy"; size: 14; color: "#f2c230" }
                Text { Layout.fillWidth: true; color: theme.onSurface; font.pixelSize: 13; elide: Text.ElideRight
                       text: (recap.unlocked.length === 1 ? qsTr("1 achievement: ") : qsTr("%1 achievements: ").arg(recap.unlocked.length))
                             + recap.unlocked.map(a => a.name).join(", ") }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: { win.need(achBoxLoader).show(recap.key, recap.d.title || ""); recap.shown = false } }
            }
            Row {
                spacing: 2
                Repeater {
                    model: 5
                    Item {
                        required property int index
                        width: 24; height: 24
                        Icon { anchors.centerIn: parent; size: 18
                               name: index < (recap.d.rating || 0) ? "star-filled" : "star"
                               color: index < (recap.d.rating || 0) ? "#ffd166" : theme.outline }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: { const r = (recap.d.rating || 0) === index + 1 ? 0 : index + 1
                                                 app.setRating(recap.key, r); recap.d = Object.assign({}, recap.d, { rating: r }); recapLife.restart() } }
                    }
                }
            }
            RowLayout {
                spacing: 8
                KButton { theme: win.theme; implicitHeight: 32; iconName: "check"
                          text: recap.d.status === "finished" ? qsTr("Finished") : qsTr("I finished it")
                          primary: recap.d.status === "finished"
                          onClicked: { app.setStatus(recap.key, "finished"); recap.d = Object.assign({}, recap.d, { status: "finished" }); recapLife.restart() } }
                KButton { theme: win.theme; implicitHeight: 32; iconName: "bookmark"; text: qsTr("Note")
                          onClicked: { recapNote.visible = true; recapNote.text = app.game(recap.key).note || ""; recapNote.forceActiveFocus() } }
                Item { Layout.fillWidth: true }
                KButton { theme: win.theme; implicitHeight: 32; flat: true; iconName: "x"; onClicked: recap.shown = false }
            }
            KField {
                id: recapNote
                theme: win.theme
                Layout.fillWidth: true
                visible: false
                placeholderText: qsTr("Where you got to, what to try next")
                onAccepted: { app.setNote(recap.key, text); visible = false; recapLife.restart() }
                onEditingFinished: app.setNote(recap.key, text)
            }
        }
    }
}
