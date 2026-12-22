import QtQuick

// Under a game page's first screen and what it is: its trailer playing without sound,
// the store's pictures large, then your own. Each comes in as you reach it, and loads only then.
Column {
    id: sm
    required property var page     // GamePage
    required property var win
    readonly property var theme: page.tint
    readonly property var info: page.info
    readonly property var pictures: info.screenshots || []
    readonly property bool video: typeof canPlayVideo !== "undefined" && canPlayVideo
    readonly property real radius: 8
    readonly property real startY: y - page.flick.contentY   // where this starts in the view
    spacing: 48
    signal watch()

    // Something that rises into place the first time it is scrolled to.
    component Rise: Item {
        id: rise
        readonly property real at: sm.startY + y
        property bool met: false
        readonly property bool near: at < page.flick.height + 500 && at + height > -500   // worth having loaded
        readonly property bool seen: at < page.flick.height - Math.min(120, height * .3)
        onSeenChanged: if (seen) met = true
        width: sm.width
        opacity: met || app.still ? 1 : 0
        transform: Translate { y: rise.met || app.still ? 0 : 46; Behavior on y { enabled: !app.still; NumberAnimation { duration: 520; easing.type: Easing.OutCubic } } }
        Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 420 } }
    }
    component Shot: Item {
        id: shot
        property var list: []
        property int at: 0
        property bool load: true
        readonly property var pic: list[at] || ({})
        scale: shotHover.hovered && !app.still ? 1.015 : 1
        z: shotHover.hovered ? 1 : 0
        Behavior on scale { enabled: !app.still; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        RoundedArt {
            anchors.fill: parent; radius: sm.radius
            Rectangle { anchors.fill: parent; color: sm.theme.surfaceContainerHigh }
            Image {
                anchors.fill: parent
                source: shot.load ? (shot.width > 420 ? shot.pic.full || shot.pic.thumb || "" : shot.pic.thumb || shot.pic.full || "") : ""
                fillMode: Image.PreserveAspectCrop; asynchronous: true
                sourceSize.width: Math.min(1920, Math.max(320, Math.ceil(shot.width * app.dpr / 160) * 160))
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 260 } }
            }
        }
        Rectangle { anchors.fill: parent; radius: sm.radius; color: "transparent"; border.width: shotHover.hovered ? 2 : 1
                    border.color: shotHover.hovered ? sm.page.tint.primary : Qt.alpha("white", .1) }
        HoverHandler { id: shotHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: sm.win.parts.viewer.show(shot.list, shot.at) }
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Picture %1 of %2").arg(at + 1).arg(list.length)
        Accessible.onPressAction: sm.win.parts.viewer.show(shot.list, shot.at)
    }
    Rise {
        id: film
        visible: sm.video && !!sm.info.trailer
        height: Math.round(width * 9 / 16)
        readonly property bool playing: visible && near && at + height * .5 > 0 && at + height * .5 < sm.page.flick.height
                                        && sm.page.opened && !app.still && Qt.application.state === Qt.ApplicationActive && app.nowPlaying.length === 0
        RoundedArt {
            anchors.fill: parent; radius: sm.radius
            Rectangle { anchors.fill: parent; color: "black" }
            Image {
                anchors.fill: parent; asynchronous: true; fillMode: Image.PreserveAspectCrop
                source: film.near && sm.pictures.length ? sm.pictures[0].full || sm.pictures[0].thumb : ""
                sourceSize.width: 1280; opacity: .55
            }
            Loader {
                anchors.fill: parent
                active: film.playing
                source: "TvTrailer.qml"
                onLoaded: item.source = Qt.binding(() => sm.info.trailer || "")
            }
        }
        Rectangle { anchors.fill: parent; radius: sm.radius; color: "transparent"; border.width: 1; border.color: Qt.alpha("white", .1) }
        Rectangle {
            anchors { left: parent.left; bottom: parent.bottom; margins: 20 }
            width: soundRow.implicitWidth + 34; height: 42; radius: 8
            color: Qt.alpha("black", soundHover.hovered ? .8 : .6)
            Row { id: soundRow; anchors.centerIn: parent; spacing: 8
                  Icon { anchors.verticalCenter: parent.verticalCenter; name: "play"; size: 16; color: "white" }
                  Text { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Watch the trailer with sound"); color: "white"; font.pixelSize: 14; font.weight: Font.DemiBold } }
            HoverHandler { id: soundHover; cursorShape: Qt.PointingHandCursor }
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Watch the trailer with sound")
            Accessible.onPressAction: sm.watch()
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: sm.watch() }
    }
    // The store's pictures: one large with two beside it, then rows of three.
    component Wall: Rise {
        id: wall
        property var list: []
        property string head: ""
        readonly property real gap: 14
        readonly property real third: Math.floor((width - 2 * gap) / 3)
        readonly property real small: Math.round(third * 9 / 16)
        readonly property bool lead: list.length >= 3
        readonly property int rest: list.length - (lead ? 3 : 0)
        visible: list.length > 0
        height: headText.height + 16 + (lead ? small * 2 + gap : 0) + (rest > 0 ? Math.ceil(rest / 3) * (small + gap) - (lead ? 0 : gap) : 0)
        Heading { face: page.face; id: headText; text: wall.head }
        Repeater {
            model: wall.list.length
            Shot {
                required property int index
                readonly property int n: wall.lead ? index - 3 : index
                readonly property real y0: headText.height + 16
                readonly property real yy: n >= 0 ? y0 + (wall.lead ? wall.small * 2 + 2 * wall.gap : 0) + Math.floor(n / 3) * (wall.small + wall.gap)
                                                  : y0 + (index === 2 ? wall.small + wall.gap : 0)
                list: wall.list; at: index
                x: n >= 0 ? (n % 3) * (wall.third + wall.gap) : index === 0 ? 0 : 2 * (wall.third + wall.gap)
                y: yy
                width: n < 0 && index === 0 ? wall.third * 2 + wall.gap : wall.third
                height: n < 0 && index === 0 ? wall.small * 2 + wall.gap : wall.small
                load: wall.at + yy < sm.page.flick.height + 500 && wall.at + yy + height > -900
            }
        }
    }
    Wall { list: sm.pictures; head: qsTr("Pictures") }
    Wall { list: sm.page.shots; head: qsTr("Your screenshots") }
}
