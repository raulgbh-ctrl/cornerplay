import QtQuick
import "protondb.js" as ProtonDB
import QtQuick.Layouts

// A game's own page in TV mode (A on a cover): its art, what it is, how long you played,
// achievements, time to beat, your screenshots and the store's, and Play / Install, Options and
// Favourite, all with the controller. A again plays: from the shelf, A A starts a game.
// Up and down move between the buttons and the screenshots; A on a screenshot shows it full
// size (left and right browse); B goes back. Between them, when the game has recorded sessions,
// the performance coach's tips (coach.py, as on the desktop's game page): A does a tip's action.
Rectangle {
    id: page
    TvShield {}  // clicks on the empty parts stop here, never reaching the covers behind
    objectName: "tvPage"
    required property var theme
    required property var tint
    // One hundredth of the screen's height, but never more than on an 1100 px tall screen: a tall
    // or 4K screen gets the same, comfortable sizes as Home instead of ever-bigger buttons.
    readonly property real u: Math.min(height, 1100) / 100
    property var game: ({})
    property var info: ({})
    property var ach: ({})
    property var shots: []          // yours (screenshots.py), then the store's
    property int row: 0             // 0: buttons, 1: screenshots, 2: the coach's tips
    property var tips: []           // app.perfTips: [{id, title, detail, action}]
    property int tip: 0
    property int button: 0
    property int shot: 0
    property bool viewing: false
    signal options()
    signal achievementsAsked()   // TvAchievements.qml, from the Achievements button
    signal closed()
    color: theme.background
    visible: false

    property var heal: ({})         // Fix it for me at work (heal.py): {at, of, label}
    readonly property var allShots: shots.concat((info.screenshots || []))
    readonly property var buttons: [
        { id: "main", label: game.installed ? qsTr("Play") : qsTr("Install"), icon: game.installed ? "play" : "download", primary: true },
        ...(!game.installed && game.streamFrom && !game.job ? [{ id: "stream", label: qsTr("Stream from ") + game.streamFrom, icon: "tv" }] : []),
        ...(heal.at > 0 ? [{ id: "healstop", label: qsTr("Stop trying fixes"), icon: "x" }] : []),
        { id: "options", label: qsTr("Options"), icon: "ellipsis" },
        { id: "fav", label: game.favourite ? qsTr("Favourite") : qsTr("Add to favourites"), icon: game.favourite ? "star-filled" : "star" }
    ].concat(ach.total || (ach.partial && ach.done) ? [{ id: "ach", label: qsTr("Achievements"), icon: "trophy" }] : [])

    function show(g, details, achievements) {
        game = g; info = details || {}; ach = achievements || {}
        shots = []; row = 0; button = 0; shot = 0; viewing = false
        tips = app.perfTips(g.key); tip = Math.max(0, tips.findIndex(t => tipAction(t)))  // the first tip with something to do
        heal = app.healState(g.key)
        app.loadScreenshots(g.key)
        hiding.stop()
        closing = false
        visible = true
        appear.restart()
        forceActiveFocus()
    }
    // closing: still fading out, but already gone as far as the keys go (refocus skips it).
    property bool closing: false
    enabled: !closing   // a click during the fade-out must not press a button on the page
    function close() { app.uiSound("back"); viewing = false; closing = true; hiding.restart(); closed() }
    // Opening: the page settles in from slightly larger, as if the cover came forward; closing
    // fades it away (the home screen has the focus again at once).
    transformOrigin: Item.Center
    ParallelAnimation {
        id: appear
        NumberAnimation { target: page; property: "opacity"; from: app.still ? 1 : 0; to: 1; duration: 240; easing.type: Easing.OutCubic }
        NumberAnimation { target: page; property: "scale"; from: app.still ? 1 : 1.04; to: 1; duration: 320; easing.type: Easing.OutCubic }
    }
    SequentialAnimation {
        id: hiding
        NumberAnimation { target: page; property: "opacity"; to: 0; duration: app.still ? 0 : 180 }
        ScriptAction { script: { page.visible = false; page.opacity = 1; page.closing = false } }
    }
    function press() {
        const b = buttons[button]
        app.uiSound("select")
        if (b.id === "main") {
            const target = app.launchTarget(game.key)
            if (target) app.play(target)
            else if (!game.installed && (game.copies || []).length <= 1) app.install(game.key)
            else options()   // several copies: choose which to play or install
        } else if (b.id === "stream") app.streamGame(game.key)
        else if (b.id === "healstop") { app.healStop(game.key); button = 0 }
        else if (b.id === "options") options()
        else if (b.id === "fav") { app.toggleFavourite(game.key); game = app.game(game.key) }
        else if (b.id === "ach") achievementsAsked()
    }
    // Storage and What changed open desktop dialogs: on the TV those tips only say what to look at.
    function tipAction(t) { return t && t.action && t.action.kind !== "storage" && t.action.kind !== "changes" ? t.action : null }
    function applyTip() {
        const t = tips[tip], a = tipAction(t)
        if (!a) return
        app.uiSound("select")
        app.applyTip(game.key, a)
        tips = app.perfTips(game.key).filter(x => x.id !== t.id)
        tip = Math.min(tip, Math.max(0, tips.length - 1))
        if (!tips.length) row = 0
    }
    // Down: buttons, then tips, then screenshots (each only when there is something to show).
    function down() {
        if (row === 0 && tips.length) row = 2
        else if ((row === 0 || row === 2) && allShots.length) row = 1
        else return
        app.uiSound("move")
    }
    function up() {
        if (row === 1 && tips.length) row = 2
        else if (row === 1 || row === 2) row = 0
        else return
        app.uiSound("move")
    }
    Connections {
        target: app
        function onScreenshotsReady(key, rows) { if (key === page.game.key) page.shots = rows }
        function onGameChanged(key) { if (page.visible && (key === "" || key === page.game.key)) page.game = app.game(page.game.key) }
        function onDetailsReady(key, d) { if (key === page.game.key) page.info = d }
        function onHealChanged(key) { if (key === page.game.key) page.heal = app.healState(key) }
        function onAchievementsReady(key, d) { if (key === page.game.key) page.ach = d }
        function onAbChanged(key) { if (page.visible && key === page.game.key) { page.tips = app.perfTips(key); page.tip = Math.min(page.tip, Math.max(0, page.tips.length - 1)) } }
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_F10 || event.key === Qt.Key_F9) { event.accepted = false; return }  // Guide / quick access, over this page
        event.accepted = true
        const k = event.key
        if (viewing) {
            if (k === Qt.Key_Left) shot = (shot + allShots.length - 1) % allShots.length
            else if (k === Qt.Key_Right) shot = (shot + 1) % allShots.length
            else if (k === Qt.Key_Escape || k === Qt.Key_Backspace || k === Qt.Key_Return) { viewing = false; app.uiSound("back") }
            return
        }
        if (k === Qt.Key_Escape || k === Qt.Key_Backspace) close()
        else if (k === Qt.Key_F2) options()
        else if (k === Qt.Key_Up) up()
        else if (k === Qt.Key_Down) down()
        else if (k === Qt.Key_Left) {
            if (row === 0 && button > 0) { button--; app.uiSound("move") }
            else if (row === 2 && tip > 0) { tip--; app.uiSound("move") }
            else if (row === 1 && shot > 0) { shot--; app.uiSound("move") }
        } else if (k === Qt.Key_Right) {
            if (row === 0 && button < buttons.length - 1) { button++; app.uiSound("move") }
            else if (row === 1 && shot < allShots.length - 1) { shot++; app.uiSound("move") }
            else if (row === 2 && tip < tips.length - 1) { tip++; app.uiSound("move") }
        } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
            if (row === 0) press()
            else if (row === 2) applyTip()
            else { viewing = true; app.uiSound("select") }
        }
    }

    // The game's wide art, faded into the page.
    Image {
        anchors.fill: parent
        source: (page.game.heroes || [])[0] || page.game.cover || ""
        sourceSize.width: Math.ceil(Screen.width * app.dpr)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        opacity: 0.55
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.alpha(page.theme.background, 0.97) }
            GradientStop { position: 0.55; color: Qt.alpha(page.theme.background, 0.75) }
            GradientStop { position: 1.0; color: Qt.alpha(page.theme.background, 0.2) }
        }
    }

    ColumnLayout {
        id: topCol
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: page.u * 5 }
        spacing: page.u * 1.6
        // Logo, or the title when there is none.
        Item {
            Layout.preferredHeight: page.u * 11
            Layout.preferredWidth: page.width * 0.36
            Image {
                id: logo
                anchors.fill: parent
                source: (page.game.logos || [])[0] || ""
                sourceSize.height: Math.ceil(page.u * 11 * 2)  // twice the slot it fills (the logo's own size when smaller)
                fillMode: Image.PreserveAspectFit
                horizontalAlignment: Image.AlignLeft
                asynchronous: true
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                visible: logo.status !== Image.Ready
                text: page.game.title || ""
                color: page.theme.onSurface
                wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                font.pixelSize: Math.round(page.u * 5); font.weight: Font.Bold; font.family: app.titleFamily
            }
        }
        Text {
            text: {
                const parts = [page.game.storeName || ""]
                const h = (page.game.playtime || 0) / 3600
                if (h > 0) parts.push((h >= 10 || h === Math.round(h) ? Math.round(h) : h.toFixed(1)) + qsTr(" h played"))
                else parts.push(qsTr("Not played yet"))
                if (page.ach.total) parts.push(qsTr("Achievements") + " " + page.ach.done + " / " + page.ach.total)
                if (page.info.ttbLabel) parts.push(page.info.ttbLabel)
                if ((page.info.metacritic || {}).score) parts.push("Metacritic " + page.info.metacritic.score)
                if (page.game.protondb) parts.push("ProtonDB " + ProtonDB.label(page.game.protondb))
                return parts.filter(p => p).join("   ·   ")
            }
            color: page.theme.onSurfaceVariant
            font.pixelSize: Math.round(page.u * 1.9)
        }
        // Play / Install, Options, Favourite
        Row {
            spacing: 14
            Repeater {
                model: page.buttons
                Rectangle {
                    required property var modelData
                    required property int index
                    readonly property bool focused: page.row === 0 && page.button === index
                    height: page.u * 5.6
                    width: bRow.implicitWidth + page.u * 4.4
                    radius: height / 2
                    color: modelData.primary ? page.tint.primary : Qt.alpha(page.theme.surfaceContainerHigh, 0.9)
                    border.width: focused ? 3 : 0
                    border.color: page.theme.onSurface
                    scale: focused ? 1.04 : 1
                    Behavior on scale { enabled: !app.still; NumberAnimation { duration: 120 } }
                    Row {
                        id: bRow
                        anchors.centerIn: parent
                        spacing: 10
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: modelData.icon; size: page.u * 2.2
                               color: modelData.primary ? page.tint.onPrimary : page.theme.onSurface }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: modelData.label
                               color: modelData.primary ? page.tint.onPrimary : page.theme.onSurface
                               font.pixelSize: Math.round(page.u * 2.1); font.weight: Font.DemiBold }
                    }
                    TapHandler { onTapped: { page.row = 0; page.button = index; page.press() } }
                }
            }
        }
        Text {
            Layout.preferredWidth: Math.min(page.width * 0.45, page.u * 70)
            visible: !!page.info.description
            text: page.info.description || ""
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight
            color: page.theme.onSurface; opacity: 0.9
            font.pixelSize: Math.round(page.u * 1.75)
            lineHeight: 1.15
        }
        Text {
            visible: (page.info.genres || []).length > 0 || !!page.info.developer
            text: [(page.info.genres || []).slice(0, 4).join(", "), page.info.developer || "", page.info.year || ""].filter(x => x).join("   ·   ")
            color: page.theme.onSurfaceVariant
            font.pixelSize: Math.round(page.u * 1.6)
        }
        // The coach: what this game's recorded sessions say, each tip with one action.
        Text {
            visible: page.tips.length > 0
            Layout.topMargin: page.u * 0.6
            text: qsTr("Tips from how it ran")
            color: page.theme.onSurfaceVariant
            font.pixelSize: Math.round(page.u * 1.7); font.weight: Font.DemiBold
        }
        Row {
            visible: page.tips.length > 0
            spacing: 14
            Repeater {
                model: page.tips
                Rectangle {
                    id: tipCard
                    required property var modelData
                    required property int index
                    readonly property bool focused: page.row === 2 && page.tip === index
                    readonly property var act: page.tipAction(modelData)
                    width: Math.min(page.u * 46, (page.width - page.u * 10) / Math.max(1, page.tips.length) - 14)
                    height: tipCol.implicitHeight + page.u * 2.4
                    radius: 8
                    color: Qt.alpha(page.tint.primary, focused ? 0.22 : 0.12)
                    border.width: focused ? 3 : 1
                    border.color: focused ? page.theme.onSurface : Qt.alpha(page.tint.primary, 0.35)
                    scale: focused ? 1.03 : 1
                    Behavior on scale { enabled: !app.still; NumberAnimation { duration: 120 } }
                    Column {
                        id: tipCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: page.u * 1.2 }
                        spacing: page.u * 0.5
                        Row {
                            spacing: 10
                            Icon { anchors.verticalCenter: parent.verticalCenter; size: page.u * 2.2; color: page.theme.onSurfaceVariant
                                   name: ({ slower: "history", hot: "zap", uneven: "gauge", proton: "settings-2", abtest: "refresh-cw", load: "download" })[tipCard.modelData.id] || "info" }
                            Text { anchors.verticalCenter: parent.verticalCenter; width: tipCol.width - page.u * 2.2 - 10
                                   text: tipCard.modelData.title; color: page.theme.onSurface; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                                   font.pixelSize: Math.round(page.u * 1.8); font.weight: Font.DemiBold }
                        }
                        Text { width: tipCol.width; text: tipCard.modelData.detail; color: page.theme.onSurfaceVariant
                               wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight; font.pixelSize: Math.round(page.u * 1.5) }
                        Text { visible: !!tipCard.act; text: "\u25B8 " + (tipCard.act ? tipCard.act.label : "")
                               color: page.tint.primary; font.pixelSize: Math.round(page.u * 1.6); font.weight: Font.DemiBold }
                    }
                    TapHandler { onTapped: { page.row = 2; page.tip = tipCard.index; page.applyTip() } }
                }
            }
        }
    }

    // Screenshots: yours first, then the store's.
    Column {
        anchors { left: parent.left; right: parent.right; bottom: hints.top; leftMargin: page.u * 5; bottomMargin: page.u * 2.5 }
        spacing: 10
        visible: page.allShots.length > 0
        Text {
            text: page.shots.length ? qsTr("Your screenshots and the store's") : qsTr("Screenshots")
            color: page.theme.onSurfaceVariant
            font.pixelSize: Math.round(page.u * 1.7); font.weight: Font.DemiBold
        }
        ListView {
            id: strip
            width: parent.width
            // Big: as tall as the room under the description allows (over twice the old strip),
            // never less than the old size.
            height: Math.round(Math.max(page.u * 13, Math.min(page.u * 30,
                    hints.y - page.u * 2.5 - (topCol.y + topCol.height) - page.u * 3 - page.u * 1.7 - 10 - 20)))
            orientation: ListView.Horizontal
            spacing: 14
            clip: false
            interactive: false
            model: page.allShots
            currentIndex: page.shot
            highlightMoveDuration: 200
            preferredHighlightBegin: 0; preferredHighlightEnd: width * 0.6
            highlightRangeMode: ListView.ApplyRange
            delegate: Item {
                required property var modelData
                required property int index
                readonly property bool focused: page.row === 1 && page.shot === index
                width: strip.height * 16 / 9; height: strip.height
                scale: focused ? 1.05 : 1
                z: focused ? 1 : 0
                Behavior on scale { enabled: !app.still; NumberAnimation { duration: 120 } }
                RoundedArt {
                    anchors.fill: parent
                    radius: 8
                    Rectangle { anchors.fill: parent; color: page.theme.surfaceContainerHigh }
                    Image { anchors.fill: parent; source: modelData.thumb; fillMode: Image.PreserveAspectCrop; asynchronous: true
                            sourceSize.width: 960 }
                }
                Rectangle { anchors.fill: parent; radius: 8; color: "transparent"; border.width: focused ? 4 : 0; border.color: page.theme.onSurface }
                Rectangle {  // yours, marked
                    visible: !!modelData.path
                    anchors { left: parent.left; top: parent.top; margins: 8 }
                    width: mine.implicitWidth + 14; height: 24; radius: 6
                    color: Qt.alpha("black", 0.6)
                    Text { id: mine; anchors.centerIn: parent; text: qsTr("Yours"); color: "white"; font.pixelSize: 12 }
                }
                TapHandler { onTapped: { page.row = 1; page.shot = index; page.viewing = true } }
            }
        }
    }

    TvHints {
        id: hints
        anchors { left: parent.left; bottom: parent.bottom; margins: page.u * 4 }
        theme: page.theme
        hints: [{ b: "a", k: "Enter", t: page.viewing ? qsTr("Close") : page.row === 0 ? qsTr("Choose")
                                         : page.row === 2 ? (page.tipAction(page.tips[page.tip]) ? page.tipAction(page.tips[page.tip]).label : qsTr("Choose")) : qsTr("Full size") },
                { b: "x", k: "F2", t: qsTr("Options") }, { b: "b", k: "Esc", t: qsTr("Back") }]
    }

    // A screenshot, full size.
    Rectangle {
        anchors.fill: parent
        visible: page.viewing
        color: "black"
        readonly property var cur: page.allShots[page.shot] || ({})
        Image { anchors.fill: parent; anchors.margins: page.height * 0.04; source: parent.cur.full || parent.cur.thumb || ""
                sourceSize.width: Math.ceil(Screen.width * app.dpr); fillMode: Image.PreserveAspectFit; asynchronous: true }
        Text {
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 18 }
            text: (page.shot + 1) + " / " + page.allShots.length
            color: Qt.alpha("white", 0.8); font.pixelSize: Math.round(page.height * 0.022)
        }
        TvShield { onClicked: page.viewing = false }  // a click closes it, and only that: nothing under it is pressed
    }
}
