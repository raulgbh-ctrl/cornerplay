import QtQuick

// The first screen of a game's page: its art fills the window and only the
// name, the one button you came for and the cover stand on it. Everything else is a scroll away.
Item {
    id: sf
    required property var page     // GamePage
    required property var win
    required property var stage    // the LiveStage behind it
    readonly property var g: win.selected
    readonly property int critics: (page.info.metacritic || {}).score || 0
    readonly property alias cover: coverBox
    readonly property alias words: words
    readonly property real past: Math.min(1, page.flick.contentY / Math.max(1, height * .55))
    opacity: 1 - past
    visible: opacity > 0
    // where the cover stands: the cover flight (CoverFlight.qml) needs it before the page is up
    function coverRect(facts) {
        const left = facts.side === "right" && facts.style !== "monolith"
        return Qt.rect(left ? 64 : width - 64 - coverBox.width, height - coverBox.height - 60, coverBox.width, coverBox.height)
    }
    StageWords {
        id: words
        x: sf.stage.x; y: sf.stage.y; width: sf.stage.width; height: sf.stage.height   // they stand in the picture as it grows
        stage: sf.stage
        grown: sf.page.grown; full: sf.height
        keep: coverBox.flip ? 0 : (coverBox.width + 64) * sf.page.grown
        game: sf.page.visible ? sf.g : ({})
        status: [sf.g.update ? qsTr("Update ready") : "", app.playedText(sf.g.playtime || 0, sf.g.lastPlayed || 0) || (sf.g.installed ? qsTr("Not played yet") : ""),
                 sf.critics ? "Metacritic " + sf.critics : ""].filter(t => t).join("  ·  ")
        onPlay: sf.page.start()
        onCancel: app.cancel(sf.win.selectedKey)
    }
    Item {
        id: coverBox
        readonly property bool flip: !sf.stage.mono && sf.stage.words === "right"
        width: Math.round(Math.min(230, sf.height * .24)); height: Math.round(width * 1.5)
        x: flip ? 64 : sf.width - 64 - width
        // On its way it is the flying cover that shows; when none flies it comes up with the page.
        opacity: sf.page.flying ? 0 : Math.max(0, Math.min(1, sf.page.grown * 2 - 1))
        y: sf.height - height - 60 + (1 - sf.page.grown) * 28
        RoundedArt {
            anchors.fill: parent; radius: 6
            ArtImage { anchors.fill: parent; sources: sf.page.visible ? (sf.g.covers || []) : []; sourceSize.width: 480 }
        }
        PanelLight { lamp: sf.win.lamp; radius: 6 }
    }
    // more below
    Rectangle {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 22 }
        opacity: Math.max(0, sf.page.grown * 10 - 9)   // not over the library, before the picture is under it
        width: cue.implicitWidth + 32; height: 40; radius: 8
        color: Qt.alpha("#130d0e", cueHover.hovered ? .95 : .7)
        PanelLight { lamp: sf.win.lamp; radius: 8 }
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Trailer, pictures and details")
        Accessible.onPressAction: sf.page.toDetails()
        Row {
            id: cue
            anchors.centerIn: parent; spacing: 8
            Text { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Trailer, pictures and details"); color: "#d8d0d0"; font.pixelSize: 14 }
            Icon { anchors.verticalCenter: parent.verticalCenter; name: "chevron-down"; size: 16; color: "#d8d0d0" }
        }
        HoverHandler { id: cueHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: sf.page.toDetails() }
    }
}
