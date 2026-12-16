import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
Item {
    id: expandCard
    z: 55
    visible: false
    property var g: ({})
    property string key: ""
    property string trailer: ""
    property real fromScale: 0.5
    width: 460; height: 300
    function showOver(card, k) {
        key = k; g = app.game(k); trailer = ""
        const p = card.mapToItem(win.contentItem, 0, 0)
        width = Math.round(Math.min(520, Math.max(380, card.width * 2.3)))
        height = Math.round(width * 0.62)
        x = Math.max(8, Math.min(win.width - width - 8, p.x + card.width / 2 - width / 2))
        y = Math.max(8, Math.min(win.height - height - 8, p.y + card.height / 2 - height / 2))
        fromScale = card.width / width
        visible = true
        grow.restart()
        const d = app.gameDetails(k)
        if (win.trailersOk && d.trailer) trailerSoon.restart()
    }
    function hide() { if (!visible) return; trailerSoon.stop(); trailer = ""; visible = false; win.quietUntil = Date.now() + 300 }
    Connections { target: app; enabled: expandCard.visible
                  function onDetailsReady(k, d) { if (k === expandCard.key && win.trailersOk && d.trailer && !expandCard.trailer) trailerSoon.restart() } }
    Timer { id: trailerSoon; interval: 600; onTriggered: expandCard.trailer = app.gameDetails(expandCard.key).trailer || "" }
    Timer { id: leaveTimer; interval: 180; onTriggered: if (!expandHover.hovered) expandCard.hide() }
    Connections { target: win; function onPopupOpenChanged() { if (win.popupOpen) expandCard.hide() } }
    ParallelAnimation {
        id: grow
        NumberAnimation { target: expandCard; property: "scale"; from: expandCard.fromScale; to: 1; duration: app.still ? 0 : 240; easing.type: Easing.OutCubic }
        NumberAnimation { target: expandCard; property: "opacity"; from: 0.3; to: 1; duration: app.still ? 0 : 180 }
    }
    // Takes every click and the hover (a click must never reach the cover underneath); a
    // click outside the buttons opens the game's page.
    MouseArea {
        id: expandHover
        anchors.fill: parent
        z: 1
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        cursorShape: Qt.PointingHandCursor
        onContainsMouseChanged: if (!containsMouse) leaveTimer.restart()
        onClicked: mouse => { if (mouse.button === Qt.LeftButton) { const k = expandCard.key; expandCard.hide(); win.select(k) } }
        onWheel: wheel => { expandCard.hide(); wheel.accepted = false }
    }
    RectangularShadow {
        anchors.fill: parent; radius: 18; blur: 40; offset.y: 16
        color: Qt.alpha("black", 0.6)
        visible: GraphicsInfo.api !== GraphicsInfo.Software
    }
    Rectangle {
        id: expandBody
        anchors.fill: parent
        z: 2
        radius: 18
        color: theme.surfaceContainerHigh
        border.width: 1; border.color: Qt.alpha("white", 0.1)
        RoundedArt {
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: parent.height * 0.62
            radius: 18
            ArtImage {
                anchors.fill: parent
                sources: (expandCard.g.heroes || []).concat(expandCard.g.covers || [])
                sourceSize.width: 1040
            }
            Loader {
                anchors.fill: parent
                active: expandCard.trailer !== "" && typeof canPlayVideo !== "undefined" && canPlayVideo
                source: "TvTrailer.qml"
                onLoaded: item.source = Qt.binding(() => expandCard.trailer)
            }
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: parent.height * 0.55
                gradient: Gradient {
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 1; color: theme.surfaceContainerHigh }
                }
            }
        }
        LogoTitle {
            anchors { left: parent.left; leftMargin: 18; bottom: infoRow.top; bottomMargin: 8 }
            logos: expandCard.g.logos || []
            title: expandCard.g.title || ""
            color: theme.onSurface
            pixelSize: 22
            logoHeight: Math.round(expandCard.height * 0.2)
            maxWidth: expandCard.width * 0.6
        }
        RowLayout {
            id: infoRow
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 16 }
            spacing: 10
            KButton {
                theme: win.tinted(app.gameColour(expandCard.key))
                primary: true
                text: expandCard.g.installed ? qsTr("Play") : qsTr("Install")
                iconName: expandCard.g.installed ? "play" : "download"
                onClicked: { const k = expandCard.key; expandCard.hide(); if (expandCard.g.installed) win.activate(k); else win.install(k) }
            }
            KButton {
                theme: win.theme
                text: qsTr("Details")
                onClicked: { const k = expandCard.key; expandCard.hide(); win.select(k) }
            }
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                text: [expandCard.g.storeName || "", (expandCard.g.playtime || 0) > 0 ? qsTr("%1 h played").arg(Math.max(1, Math.round(expandCard.g.playtime / 3600))) : qsTr("Not played yet")].join("  \u00B7  ")
                color: theme.onSurfaceVariant; font.pixelSize: 12; elide: Text.ElideLeft
            }
        }
    }
}
