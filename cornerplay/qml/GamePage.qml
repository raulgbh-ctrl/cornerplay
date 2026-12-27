import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import "protondb.js" as ProtonDB

// A game's page: a full page over the library (the sidebar stays), opened by win.select(key).
// Built the first time a game is opened (Main.qml, needPage), then kept. win is the main
// window: the selected game (win.selected, win.selectedKey) and the dialogs it opens (win.parts).
KDialog {
    id: detail
    objectName: "detail"
    required property var win  // the main window: the selected game, its helpers and dialogs (Main.qml)
    readonly property alias flick: detailFlick        // the cover flight (Main.qml, flyer) lands on its cover
    readonly property Item coverBox: front.cover
    // The first screen is the game's art, staged; scrolling goes past it to the trailer,
    // the pictures and everything else. The page opens in the art's own way (LiveArt's entrance).
    readonly property bool settled: grown >= 1 && stage.reveal >= 1
    function frontRect(key) { const h = win.artOf(app.game(key)); return front.coverRect(h.length ? app.stageFacts(h[0]) : {}) }
    function start() {
        app.preferCopy(win.selectedKey)
        if (win.selected.installed) { app.uiSound("desk:select"); win.playOrUpdate(win.selectedKey) } else win.install(win.selectedKey)
    }
    function toDetails() { jumpAnim.to = Math.min(detailFlick.contentHeight - detailFlick.height, height - 90); jumpAnim.restart() }
    // It grows out of the banner, at the pace of the game's own style, and goes back into it.
    property real grown: 1
    property rect grownFrom: Qt.rect(0, 0, 0, 0)
    readonly property int foldMs: 440
    property bool flying: false   // its cover is on the way (CoverFlight.qml)
    readonly property int growMs: ({ slash: 520, hush: 900, monolith: 760 })[app.stageFacts(win.artOf(win.selected)[0] || "").base] || 620
    onAboutToShow: {
        opacity = 1; scale = 1; early = false; landing = true
        growAnim.stop()
        grownFrom = win.bannerRect()
        fromBanner = !app.still && win.heroInfo.key === win.selectedKey && win.bannerUp()
        grown = 0; fading = false; hold.restart()
    }
    // The banner's own game: the picture is up already, it only grows. Any other opens in its own way.
    property bool fromBanner: false
    // It sets off once its picture is there, or there is nothing to see growing; a slow one is not waited for.
    Timer { id: hold; interval: 320; onTriggered: detail.grow() }
    readonly property bool pictured: stage.staged && stage.shown !== ""   // (a stage without a picture counts as staged)
    onPicturedChanged: if (pictured && hold.running) grow()
    function grow() { hold.stop(); if (app.still) { grown = 1; return } growAnim.duration = growMs; growAnim.restart() }
    // Closed while it still grows, or after the window changed size: back to where the banner is now.
    // How far it hides the library: that only steps back at first, and goes as the picture comes in over it.
    readonly property real covers: Math.max(grown * (.55 + .45 * grown), Math.min(grown, stage.reveal))
    property bool fading: false   // closed from further down, or with motion reduced: it fades over the library
    // Closed again before its picture was half in: there is nothing to fold away yet. It fades, and the banner takes
    // the game after that, in the game's own way (win.needPage).
    property bool early: false
    property bool landing: true   // the banner is there to fold into; scrolled out of sight, the page fades instead
    onAboutToHide: { landing = win.bannerUp(); early = !app.still && stage.reveal < .5; stage.settle(early ? 0 : foldMs * .7); fading = !leaves; hold.stop(); growAnim.stop(); if (leaves) grownFrom = win.bannerRect() }
    Glide { id: growAnim; target: detail; property: "grown"; to: 1 }
    theme: detail.tint
    heading: ""
    // The panel takes on the game's own colour (from its cover).
    property string accent: ""
    // The whole page is in the game's look: its darkest colour for the ground, its own colour in the lines and
    // buttons, and the lettering of its logo in the headings.
    readonly property var tint: {
        const t = win.tinted(stage.style !== "" ? stage.key : accent)
        if (!stage.staged || stage.style === "") return t
        const k = stage.key, on = a => Qt.tint(stage.deep, Qt.alpha(k, a))
        return Object.assign({}, t, { background: String(on(.015)), surface: String(on(.03)), surfaceContainerLow: String(on(.02)), surfaceContainer: String(on(.03)),
                                      surfaceContainerHigh: String(on(.10)), surfaceContainerHighest: String(on(.18)), outlineVariant: String(on(.20)),
                                      outline: String(Qt.tint("#8f8a8a", Qt.alpha(k, .28))), onSurfaceVariant: String(Qt.tint("#c4bebe", Qt.alpha(k, .20))) })
    }
    // what is heard here (Settings > Sound), but not over a trailer
    readonly property string sound: visible && !(trailerLoader.item && trailerLoader.item.opened) ? stage.sound : ""
    readonly property bool atPicture: visible && grown === 1 && detailFlick.contentY < height * .5
    readonly property string face: stage.lettering.small || ""
    Connections {
        target: app
        function onGameColourReady(key, colour) { if (key === win.selectedKey) detail.accent = colour }
        function onDetailsReady(key, d) { if (key === win.selectedKey) detail.info = d }
        function onHealChanged(key) { if (key === win.selectedKey) detail.heal = app.healState(key) }
        function onScreenshotsReady(key, rows) { if (key === win.selectedKey) detail.shots = rows }
        function onAchievementsReady(key, d) { if (key === win.selectedKey) detail.ach = d }
        function onDlcsReady(key, rows, note) { if (key === win.selectedKey) detail.dlcCount = rows.filter(r => r.primary !== false).length }
        function onPatchNotesReady(key, rows) { if (key === win.selectedKey) detail.notes = rows }
        function onGameBundlesReady(key, data) { if (key === win.selectedKey) detail.bundles = data }
        function onModsReady(key, view) { if (key === win.selectedKey) detail.modInfo = app.modSupport(key) }
    }
    // Description, genres, developer and year (see details.py); filled in when they arrive.
    property var info: ({})
    property var heal: ({})     // Fix it for me at work (heal.py): {at, of, label}
    property var shots: []      // your own screenshots of it (screenshots.py)
    property var ach: ({})      // achievements (Steam, GOG, Xbox): {done, total}, Xbox adds score
    property int dlcCount: -1   // -1 until known
    property var notes: []      // patch notes and news from the developer (patchnotes.py)
    property var modInfo: ({})  // {gid, name, source, installed, enabled} when it can be modded
    property var bundles: ({})  // Steam bundles with this game, priced for you (steambundles.py)
    property int noteOpen: -1   // the one shown in full
    onOpened: load()
    // Everything about the selected game. Also called when another game is picked while the page is up
    // (Ctrl+K, "More like this"); stay: another store's copy of the same game, so the page keeps its place.
    function load(stay) {
        accent = app.gameColour(win.selectedKey); info = app.gameDetails(win.selectedKey)
        ach = app.achievements(win.selectedKey)
        about.reset()
        heal = app.healState(win.selectedKey)
        dlcCount = -1
        shots = []
        app.loadScreenshots(win.selectedKey)
        if (win.selected.hasDlc) app.loadDlcs(win.selectedKey)
        similar = app.similarGames(win.selectedKey)
        plays = app.gameSessions(win.selectedKey)
        fit = ({}); app.loadCompat(win.selectedKey)
        known = ({}); app.loadKnownFixes(win.selectedKey)
        ran = app.perfHistory(win.selectedKey)
        tips = app.perfTips(win.selectedKey)
        ab = app.abTest(win.selectedKey)
        notes = []; noteOpen = -1; app.loadPatchNotes(win.selectedKey)
        modInfo = app.modSupport(win.selectedKey)
        bundles = ({}); app.loadGameBundles(win.selectedKey)
        if (!stay) { jumpAnim.stop(); detailFlick.contentY = 0 }
    }
    // A full page over the library (the sidebar stays): Back or Esc returns to where you were.
    y: 0
    height: win.height
    rise: 0
    Overlay.modal: Item { }
    padding: Math.round(96 * Math.max(.55, height / 900))   // the edge the logo and Play stand on (StageWords)
    topPadding: 0
    readonly property real pageTop: height + 40 + about.implicitHeight + 56 + (media.implicitHeight > 0 ? media.implicitHeight + 56 : 0)
    bottomPadding: 0
    property var similar: []
    property var plays: ({})
    property var fit: ({})
    property var ran: ({})
    property var tips: []     // the performance coach (coach.py): suggestions from how it ran
    property var ab: ({})
    Connections { target: app; function onAbChanged(key) { if (key === win.selectedKey) { detail.ab = app.abTest(key); detail.ran = app.perfHistory(key); detail.tips = app.perfTips(key) } } }
    Connections { target: app; function onCompatReady(key, v) { if (key === win.selectedKey) detail.fit = v } }
    Connections { target: app; function onFixesReady(key, v) { if (key === win.selectedKey) detail.known = v } }
    property var known: ({})   // PCGamingWiki's known fixes (pcgw.py)
    Connections { target: app; function onDetailsGrew() { if (detail.opened) detail.similar = app.similarGames(win.selectedKey) } }
    enter: Transition { }
    readonly property bool leaves: stage.staged && detailFlick.contentY < 60 && !app.still && !early && landing
    exit: Transition {
        enabled: !app.light
        // From its first screen the page leaves the way it came.
        NumberAnimation { property: "opacity"; from: 1; to: detail.leaves ? 1 : 0; duration: detail.early || !detail.landing ? 220 : 140 }
        Glide { target: detail; property: "grown"; to: detail.leaves ? 0 : detail.grown; duration: detail.leaves ? detail.foldMs : 140 }
    }
    onClosed: { win.selectedKey = ""; about.calm() }
    background: Rectangle {
        radius: 0
        color: detail.settled ? theme.surfaceContainer : "transparent"   // the library shows until the stage has come in
        LiveStage {
            id: stage
            readonly property rect o: detail.grownFrom
            readonly property real t: detail.grown
            opacity: detail.grown > 0 ? 1 : 0   // waiting for its picture, it stands empty over the banner
            x: o.x * (1 - t); y: o.y * (1 - t)
            width: o.width * (1 - t) + parent.width * t; height: o.height * (1 - t) + parent.height * t
            readonly property real gone: Math.max(0, Math.min(1, detailFlick.contentY / Math.max(1, height)))
            sources: detail.visible ? win.artOf(win.selected) : []
            title: detail.visible ? win.selected.title || "" : ""   // closed, it holds nothing: a title without art is a plain ground, which then stood over the banner as the next page opened
            entrance: !detail.fromBanner
            dive: app.still ? 0 : gone * .7
            warmth: win.lamp.night
            alive: !app.still; moving: detailFlick.contentY < height * .8 && !win.tv
            Rectangle { z: 2; anchors.fill: parent; color: theme.surfaceContainer; opacity: Math.min(.91, stage.gone * 1.35) }   // a breath of it stays behind the details
        }
        clip: true  // the art drifts up out of the page as it scrolls
        StageFront {
            id: front
            parent: detailFlick.parent
            z: 28
            x: 0; y: -detailFlick.contentY
            width: detail.width; height: detail.height
            page: detail; win: detail.win; stage: stage
        }
        Rectangle {  // Back to the library (Esc too)
            parent: detailFlick.parent
            z: 31
            anchors { left: parent ? parent.left : undefined; top: parent ? parent.top : undefined; margins: 18 }
            anchors.leftMargin: 14; anchors.topMargin: 16   // where the sidebar's first tile stands
            opacity: detail.grown
            width: 40; height: 40; radius: 8
            Accessible.role: Accessible.Button; Accessible.name: qsTr("Library"); Accessible.onPressAction: detail.close()
            color: Qt.alpha("#1a1314", closeHover.hovered ? 1 : 0.7)
            Icon { anchors.centerIn: parent; name: "arrow-left"; size: 16; color: "white" }
            HoverHandler { id: closeHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: detail.close() }
        }
        // Past the first screen: one flat bar along the top with the name, the sections and Play.
        Rectangle {
            id: stickyBar
            parent: detailFlick.parent
            z: 30
            width: detail.width; height: 72
            readonly property bool shown: detailFlick.contentY > detail.height - 130
            visible: opacity > 0
            opacity: shown ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
            color: Qt.alpha(theme.background, 0.97)
            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: theme.outlineVariant }
            RowLayout {
                anchors { fill: parent; leftMargin: 74; rightMargin: 24 }
                spacing: 12
                RoundedArt {
                    Layout.preferredWidth: 32; Layout.preferredHeight: 46; radius: 4
                    ArtImage { anchors.fill: parent; sources: win.selected.covers || []; sourceSize.width: 80 }
                }
                Text { text: win.selected.title || ""; color: theme.onSurface; font.pixelSize: 22; font.weight: Font.DemiBold
                       font.family: detail.face || app.titleFamily; elide: Text.ElideRight; Layout.maximumWidth: 320 }
                AchRing { visible: (detail.ach.total || 0) > 0; done: detail.ach.done || 0; total: detail.ach.total || 0; size: 36 }
                Item {  // the sections, where there is room for them: Play always is
                    Layout.fillWidth: true
                    implicitHeight: 32
                    Row {
                        anchors.right: parent.right
                        spacing: 12
                        readonly property bool fits: implicitWidth <= parent.width
                        opacity: fits ? 1 : 0; enabled: fits
                        Repeater {
                            model: [{ t: qsTr("Overview"), to: null }, { t: qsTr("About"), to: about }, { t: qsTr("Pictures"), to: media }, { t: qsTr("Will it run"), to: fitCard }, { t: qsTr("Your sessions"), to: detailPlays },
                                    { t: qsTr("News"), to: detailNotes }, { t: qsTr("More like this"), to: detailSimilar }].filter(x => !x.to || x.to.visible)
                            Rectangle {
                                id: tabPill
                                required property var modelData
                                height: 32; radius: 6; width: tabText.implicitWidth + 24
                                color: tabHov.hovered ? Qt.alpha(theme.onSurface, 0.1) : "transparent"
                                Text { id: tabText; anchors.centerIn: parent; text: tabPill.modelData.t; color: theme.onSurfaceVariant; font.pixelSize: 13; font.weight: Font.DemiBold }
                                HoverHandler { id: tabHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: { if (tabPill.modelData.to) detailFlick.jumpTo(tabPill.modelData.to); else { jumpAnim.to = 0; jumpAnim.restart() } } }
                            }
                        }
                    }
                }
                KButton {
                    theme: detail.tint; primary: true
                    visible: !win.selected.job
                    text: win.selected.installed ? qsTr("Play") : qsTr("Install")
                    iconName: win.selected.installed ? "play" : "download"
                    onClicked: detail.start()
                }
            }
            MouseArea { anchors.fill: parent; z: -1; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = false }  // nothing under it is pressed
        }
    }
    contentItem: Flickable {
        id: detailFlick
        objectName: "detailFlick"
        function scrollTo(v) { contentY = Math.max(0, Math.min(contentHeight - height, Number(v))) }  // tools/shoot.py
        clip: true
        contentHeight: detailPage.y + detailPage.implicitHeight + 40
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: KScrollBar { atEdge: true }
        function jumpTo(item) {
            if (!item || !item.visible) return
            const to = Math.max(0, Math.min(item.mapToItem(detailFlick.contentItem, 0, 0).y - 96, contentHeight - height))  // just under the slim bar
            jumpAnim.to = to; jumpAnim.restart()
        }
        NumberAnimation { id: jumpAnim; target: detailFlick; property: "contentY"; duration: app.still ? 0 : 320; easing.type: Easing.OutCubic }
    GameAbout {
        id: about
        y: detail.height + 40
        width: detailFlick.width
        page: detail; win: detail.win
        opacity: detail.settled ? 1 : 0
    }
    StageMedia {
        id: media
        y: about.y + about.implicitHeight + 56
        width: detailFlick.width
        page: detail; win: detail.win
        opacity: detail.settled ? 1 : 0
        onWatch: { trailerLoader.active = true; trailerLoader.item.play(detail.info.trailer, win.selected.title) }
    }
    ColumnLayout {
        id: detailPage
        opacity: detail.settled ? 1 : 0
        y: detail.pageTop
        width: detailFlick.width
        spacing: 44
    // Known fixes from PCGamingWiki: Linux ones first; a command-line fix can be added (or copied, for Steam).
    Rectangle {
        visible: (detail.known.fixes || []).length > 0
        Layout.fillWidth: true
        implicitHeight: knownCol.implicitHeight + 32
        radius: 8
        color: theme.surfaceContainerHigh
        ColumnLayout {
            id: knownCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
            spacing: 10
            RowLayout {
                Layout.fillWidth: true
                Icon { name: "info"; size: 16; color: theme.onSurfaceVariant }
                Heading { face: detail.face; Layout.fillWidth: true; text: qsTr("Known fixes") }
                Text { text: qsTr("PCGamingWiki ↗"); color: theme.primary; font.pixelSize: 12
                       HoverHandler { cursorShape: Qt.PointingHandCursor }
                       TapHandler { onTapped: app.openUrl(detail.known.url) } }
            }
            Repeater {
                model: (detail.known.fixes || []).slice(0, 6)
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 10
                    Rectangle {
                        visible: modelData.linux
                        implicitWidth: lxText.implicitWidth + 12; implicitHeight: 20; radius: 6
                        color: theme.primaryContainer
                        Text { id: lxText; anchors.centerIn: parent; text: "Linux"; color: theme.onPrimaryContainer; font.pixelSize: 11; font.weight: Font.DemiBold }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text { Layout.fillWidth: true; text: modelData.title; color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
                        Text { Layout.fillWidth: true; text: modelData.summary; color: theme.onSurfaceVariant; font.pixelSize: 12; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight }
                    }
                    KButton {
                        theme: detail.tint; implicitHeight: 32
                        visible: !!modelData.args
                        text: win.selected.store === "steam" ? qsTr("Copy %1").arg(modelData.args) : qsTr("Add %1").arg(modelData.args)
                        iconName: win.selected.store === "steam" ? "copy" : "plus"
                        onClicked: win.selected.store === "steam" ? (app.copyText(modelData.args + " %command%"), app.toast(qsTr("Copied: paste it into the game's launch options in Steam")))
                                                                  : app.addLaunchArgs(win.selectedKey, modelData.args)
                    }
                    KButton { theme: detail.tint; implicitHeight: 32; quiet: true; iconName: "external-link"; onClicked: app.openUrl(modelData.url) }
                }
            }
        }
    }
    // On this PC: will it run (requirements against this PC), what Linux players report, and
    // one-click tweaks that often fix things.
    Rectangle {
        id: fitCard
        visible: !!detail.fit.level && (detail.fit.level !== "unknown" || (detail.fit.linux || []).length > 0 || (detail.fit.tweaks || []).length > 0 || !!detail.fit.denuvo || (detail.fit.peers || []).length > 0 || !!detail.fit.acRuntime)
        Layout.fillWidth: true
        implicitHeight: fitCol.implicitHeight + 32
        radius: 8
        readonly property color tone: ({ great: theme.good, ok: theme.good, borderline: "#ffcc66", low: "#ff7a6b", no: "#ff7a6b" })[detail.fit.level] || theme.outline
        color: theme.surfaceContainerHigh
        ColumnLayout {
            id: fitCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
            spacing: 10
            RowLayout {
                spacing: 10
                Rectangle { width: 10; height: 10; radius: 5; color: fitCard.tone }
                Text {
                    text: ({ great: qsTr("Runs well on this PC"), ok: qsTr("Should run on this PC"), borderline: qsTr("Borderline on this PC: lower settings"),
                             low: qsTr("Probably too much for this PC"), no: qsTr("Players report it does not run on Linux"), unknown: qsTr("On this PC") })[detail.fit.level] || ""
                    color: theme.onSurface; font.pixelSize: 16; font.weight: Font.DemiBold
                }
                Text { visible: !!(detail.fit.system || {}).gpu; color: theme.outline; font.pixelSize: 12; elide: Text.ElideRight
                       Layout.fillWidth: true
                       text: "  " + ((detail.fit.system || {}).gpu || "") + "  \u00B7  " + Math.round((detail.fit.system || {}).ram || 0) + qsTr(" GB RAM") }
            }
            // Players with a graphics card like this PC's who got it running (ProtonDB's open data).
            Text {
                visible: (detail.fit.peers || []).length > 0
                text: qsTr("Players with a PC like yours")
                color: theme.outline; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.1; font.capitalization: Font.AllUppercase
                Layout.topMargin: 4
            }
            Repeater {
                model: detail.fit.peers || []
                Rectangle {
                    id: peer
                    required property var modelData
                    readonly property bool hasSettings: win.selected.store === "steam" ? !!modelData.options
                                                        : !!(modelData.apply.env || modelData.apply.args || modelData.apply.proton
                                                             || modelData.apply.gamemode || modelData.apply.mangohud)
                    Layout.fillWidth: true
                    implicitHeight: peerCol.implicitHeight + 20
                    radius: 8
                    color: Qt.alpha(theme.onSurface, 0.05)
                    ColumnLayout {
                        id: peerCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                        spacing: 4
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Rectangle { width: 8; height: 8; radius: 4; color: peer.modelData.perf ? theme.good : "#ffcc66" }
                            Text { text: peer.modelData.gpu; color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight
                                   Layout.maximumWidth: 260 }
                            Text { text: (peer.modelData.match === "same" ? qsTr("your graphics card") : qsTr("a similar card"))
                                         + "  \u00B7  " + peer.modelData.when
                                   color: theme.outline; font.pixelSize: 11; Layout.fillWidth: true; elide: Text.ElideRight }
                            KButton {
                                visible: peer.hasSettings
                                theme: detail.tint; implicitHeight: 30
                                text: win.selected.store === "steam" ? qsTr("Copy launch options") : qsTr("Use these settings")
                                iconName: win.selected.store === "steam" ? "copy" : "check"
                                onClicked: {
                                    const k = win.selectedKey, s = peer.modelData.apply
                                    if (s.proton && win.selected.store !== "steam") win.protonChange(k, () => app.usePeerSettings(k, s))
                                    else app.usePeerSettings(k, s)
                                }
                            }
                        }
                        Text {
                            visible: peer.hasSettings
                            Layout.fillWidth: true; wrapMode: Text.WrapAnywhere
                            font.family: "monospace"; font.pixelSize: 11; color: theme.onSurfaceVariant
                            text: [peer.modelData.apply.proton ? qsTr("Proton: ") + peer.modelData.apply.proton : "", peer.modelData.options].filter(t => t).join("   ")
                        }
                        Text {
                            visible: !!peer.modelData.note
                            Layout.fillWidth: true; wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight
                            text: "\u201C" + peer.modelData.note + "\u201D"; textFormat: Text.PlainText
                            color: theme.onSurfaceVariant; font.pixelSize: 12; font.italic: true
                        }
                    }
                }
            }
            Text {
                visible: (detail.fit.peers || []).length > 0
                text: qsTr("From ProtonDB reports (open data, updated monthly)")
                color: theme.outline; font.pixelSize: 11
            }
            // Anti-cheat that works on Linux, but its Proton runtime (a free Steam tool) is missing.
            RowLayout {
                visible: !!detail.fit.acRuntime
                Layout.fillWidth: true
                spacing: 10
                Icon { name: "shield-alert"; size: 16; color: "#ffcc66" }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap
                    text: qsTr("Its anti-cheat needs Steam's free %1 (Cornerplay uses it by itself once it is installed).").arg((detail.fit.acRuntime || {}).name || "")
                    color: theme.onSurfaceVariant; font.pixelSize: 12
                }
                KButton { theme: detail.tint; implicitHeight: 30; text: qsTr("Install in Steam"); iconName: "download"
                          onClicked: { app.openUrl(detail.fit.acRuntime.url); win.say(qsTr("Steam is installing it; open the game's page again afterwards")) } }
            }
            // Denuvo: a change of Proton can count as a new PC, and only a few are allowed a day.
            RowLayout {
                visible: !!detail.fit.denuvo
                Layout.fillWidth: true
                spacing: 10
                Icon { Layout.alignment: Qt.AlignTop; name: "shield-alert"; size: 16; color: "#ffcc66" }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap
                    text: qsTr("Uses Denuvo: each change of Proton version can count as a new PC, and Denuvo allows only a few a day. Pick one that works and keep it.")
                    color: theme.onSurfaceVariant; font.pixelSize: 12
                }
            }
            // Each part: what this PC has against what the game asks for.
            Repeater {
                model: detail.fit.rows || []
                RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 10
                    Text { text: modelData.level === "low" ? "\u2715" : modelData.level === "borderline" ? "!" : "\u2713"
                           color: ({ great: theme.good, ok: theme.good, borderline: "#ffcc66", low: "#ff7a6b" })[modelData.level]
                           font.pixelSize: 13; font.weight: Font.Bold; Layout.preferredWidth: 14 }
                    Text { text: qsTr(modelData.part); color: theme.onSurfaceVariant; font.pixelSize: 13; Layout.preferredWidth: 110 }
                    Text { Layout.fillWidth: true; elide: Text.ElideRight; color: theme.onSurface; font.pixelSize: 13
                           text: modelData.have + "  <font color='" + theme.outline + "'>" + qsTr("needs ") + modelData.needs + "</font>"
                           textFormat: Text.StyledText }
                }
            }
            Repeater {
                model: detail.fit.linux || []
                RowLayout {
                    required property var modelData
                    spacing: 10
                    Text { text: modelData.level === "low" ? "\u2715" : modelData.level === "borderline" ? "!" : "\u2713"
                           color: ({ great: theme.good, ok: theme.good, borderline: "#ffcc66", low: "#ff7a6b" })[modelData.level]
                           font.pixelSize: 13; font.weight: Font.Bold; Layout.preferredWidth: 14 }
                    Text { text: modelData.text; color: theme.onSurface; font.pixelSize: 13 }
                }
            }
            // Tweaks: suggested ones first, each one click on or off (it applies at the next start).
            Text {
                visible: (detail.fit.tweaks || []).length > 0
                Layout.topMargin: 6
                text: qsTr("If it misbehaves, try")
                color: theme.outline; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.1; font.capitalization: Font.AllUppercase
            }
            Flow {
                visible: (detail.fit.tweaks || []).length > 0
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: (detail.fit.tweaks || []).slice().sort((a, b) => (b.suggested - a.suggested))
                    Rectangle {
                        id: tw
                        required property var modelData
                        height: 32; radius: 6
                        width: twRow.implicitWidth + 24
                        color: modelData.on ? Qt.alpha(theme.primary, 0.2) : twHover.hovered ? theme.surfaceContainerHighest : theme.surfaceContainerHigh
                        border.width: modelData.suggested && !modelData.on ? 1 : 0; border.color: Qt.alpha(theme.primary, 0.5)
                        Row {
                            id: twRow
                            anchors.centerIn: parent
                            spacing: 6
                            Icon { anchors.verticalCenter: parent.verticalCenter; size: 13; name: tw.modelData.on ? "check" : tw.modelData.suggested ? "sparkles" : "plus"
                                   color: tw.modelData.on || tw.modelData.suggested ? theme.primary : theme.onSurfaceVariant }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: qsTr(tw.modelData.label); color: theme.onSurface; font.pixelSize: 12 }
                        }
                        HoverHandler { id: twHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: { const k = win.selectedKey, id = tw.modelData.id, on = !tw.modelData.on
                                                 if (id === "ge") win.protonChange(k, () => app.setTweak(k, id, on)); else app.setTweak(k, id, on) } }
                        ToolTip.visible: twHover.hovered; ToolTip.delay: 400; ToolTip.text: qsTr(tw.modelData.why)
                    }
                }
            }
        }
    }
    // Your sessions: the last few times you played, and the hours of the last 30 days.
    ColumnLayout {
        id: detailPlays
        visible: (detail.plays.recent || []).length > 0
        Layout.fillWidth: true
        spacing: 10
        Row {
            spacing: 10
            Heading { face: detail.face; text: qsTr("Your sessions") }
            Text { anchors.baseline: parent.children[0].baseline; color: theme.outline; font.pixelSize: 12
                   text: detail.plays.count + qsTr(" in all") + ((detail.plays.monthHours || 0) > 0 ? qsTr("  \u00B7  ") + detail.plays.monthHours + qsTr(" h in the last 30 days") : "") }
        }
        Flow {
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: detail.plays.recent || []
                Rectangle {
                    required property var modelData
                    readonly property real peak: Math.max(...(detail.plays.recent || [{ minutes: 1 }]).map(r => r.minutes))
                    width: 132; height: 64; radius: 8
                    color: theme.surfaceContainerHigh
                    Column {
                        x: 12; y: 10; spacing: 2
                        Text { text: modelData.minutes >= 60 ? Math.floor(modelData.minutes / 60) + " h " + (modelData.minutes % 60 ? modelData.minutes % 60 + " min" : "") : modelData.minutes + " min"
                               color: theme.onSurface; font.pixelSize: 16; font.weight: Font.DemiBold }
                        Text { text: modelData.when + "  \u00B7  " + modelData.hour; color: theme.onSurfaceVariant; font.pixelSize: 11 }
                    }
                    // How long, against the longest of these sessions.
                    Rectangle {
                        anchors { left: parent.left; bottom: parent.bottom; margins: 10 }
                        height: 3; radius: 2
                        width: (parent.width - 20) * modelData.minutes / parent.peak
                        color: theme.primary
                    }
                }
            }
        }
    }
    // Proton A/B test (abtest.py): a few minutes on each of two versions, then which to keep.
    Rectangle {
        id: abBox
        readonly property var t: detail.ab || ({})
        readonly property bool proton: !!win.selected.installed && ["epic", "gog", "amazon", "humble", "custom"].indexOf(win.selected.store) !== -1
                                       && win.selected.platform !== "linux"
        function nm(p) { return p ? p.split("/").filter(x => x).pop() : qsTr("UMU-Proton") }
        visible: proton
        Layout.fillWidth: true
        implicitHeight: abCol.implicitHeight + 28
        radius: 8
        color: theme.surfaceContainerHigh
        ColumnLayout {
            id: abCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 10
            RowLayout {
                spacing: 8
                Icon { name: "gauge"; size: 16; color: theme.onSurfaceVariant }
                Heading { face: detail.face; text: qsTr("Which Proton runs it best?"); Layout.fillWidth: true }
            }
            // Not testing: pick the other version and how long.
            RowLayout {
                visible: !abBox.t.step
                spacing: 10
                Text { text: qsTr("Compare yours with"); color: theme.onSurfaceVariant; font.pixelSize: 13 }
                KCombo { id: abOther; theme: detail.tint; Layout.fillWidth: true; Layout.minimumWidth: 220
                         model: (app.protonVersions || []).filter(v => v.value !== (app.gameOptions(win.selectedKey).proton || app.settingsMap.proton || "")) }
                Text { text: qsTr("for"); color: theme.onSurfaceVariant; font.pixelSize: 13 }
                KCombo { id: abMin; theme: detail.tint; Layout.preferredWidth: 110
                         model: [{ label: qsTr("5 min"), value: 5 }, { label: qsTr("10 min"), value: 10 }, { label: qsTr("15 min"), value: 15 }]
                         Component.onCompleted: select(10) }
                KButton { theme: detail.tint; primary: true; text: qsTr("Start test"); iconName: "play"
                          onClicked: app.abStart(win.selectedKey, abOther.currentValue, abMin.currentValue) }
            }
            Text {
                visible: !abBox.t.step
                Layout.fillWidth: true; wrapMode: Text.WordWrap
                text: qsTr("Play the game for a few minutes and quit, then once more: it starts on the other version. Cornerplay measures both with MangoHud (frames, 1% lows, stutters, start-up time) and says which to keep.")
                color: theme.outline; font.pixelSize: 12
            }
            // Testing: which step, on which version.
            RowLayout {
                visible: abBox.t.step === "a" || abBox.t.step === "b"
                spacing: 10
                Text {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap
                    text: (abBox.t.step === "a" ? qsTr("Step 1 of 2") : qsTr("Step 2 of 2")) + ":  " + qsTr("play for %1 minutes on %2, then quit.").arg(abBox.t.minutes)
                          .arg(abBox.nm(abBox.t[abBox.t.step])) + (abBox.t.short ? "  " + qsTr("(The last go was too short.)") : "")
                    color: theme.onSurface; font.pixelSize: 13
                }
                KButton { theme: detail.tint; primary: true; text: qsTr("Play"); iconName: "play"; onClicked: { app.uiSound("desk:select"); app.play(win.selectedKey) } }
                KButton { theme: detail.tint; text: qsTr("Stop the test"); iconName: "x"; onClicked: app.abStop(win.selectedKey) }
            }
            // Done: the two side by side, and the verdict.
            GridLayout {
                visible: abBox.t.step === "done"
                columns: 5; columnSpacing: 22; rowSpacing: 4
                Repeater {
                    model: abBox.t.step === "done" ? ["", qsTr("FPS"), qsTr("1% low"), qsTr("Stutters"), qsTr("Start-up")]
                           .concat(["a", "b"].flatMap(k => { const r = abBox.t.results[k] || {}
                               return [(abBox.t.verdict.winner === k ? "★ " : "") + abBox.nm(abBox.t[k]), String(Math.round(r.avgFps || 0)),
                                       String(Math.round(r.low1 || 0)), String(r.stutters || 0), r.load ? r.load + " s" : "–"] })) : []
                    Text { required property string modelData; required property int index
                           text: modelData; font.pixelSize: 13; font.weight: index < 5 || index % 5 === 0 ? Font.DemiBold : Font.Normal
                           color: index < 5 ? theme.outline : modelData.indexOf("★") === 0 ? theme.primary : theme.onSurface }
                }
            }
            Text {
                visible: abBox.t.step === "done"
                Layout.fillWidth: true; wrapMode: Text.WordWrap
                text: abBox.t.verdict ? (abBox.t.verdict.same ? qsTr("They ran about the same: keeping yours is fine.")
                                                              : qsTr("Keep %1: ").arg(abBox.nm(abBox.t.verdict.keep)) + (abBox.t.verdict.reasons || []).join("; ") + ".") : ""
                color: theme.onSurfaceVariant; font.pixelSize: 13
            }
            RowLayout {
                visible: abBox.t.step === "done"
                spacing: 10
                KButton { theme: detail.tint; primary: true; visible: !!abBox.t.verdict && !abBox.t.verdict.same
                          text: qsTr("Keep %1").arg(abBox.nm((abBox.t.verdict || {}).keep)); iconName: "check"
                          onClicked: app.abKeep(win.selectedKey, abBox.t.verdict.keep) }
                KButton { theme: detail.tint; text: qsTr("Done"); onClicked: app.abStop(win.selectedKey) }
            }
        }
    }
    // How it ran: the sessions MangoHud recorded, and Proton versions side by side.
    ColumnLayout {
        visible: (detail.ran.runs || []).length > 0
        Layout.fillWidth: true
        spacing: 10
        Heading { face: detail.face; text: qsTr("How it ran") }
        // The coach: what the sessions say, each with one button (coach.py)
        Repeater {
            model: detail.tips
            Rectangle {
                id: tipCard
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: tipRow.implicitHeight + 24
                radius: 8
                color: Qt.alpha(theme.primary, 0.08)
                border.width: 1; border.color: Qt.alpha(theme.primary, 0.3)
                RowLayout {
                    id: tipRow
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
                    spacing: 12
                    Icon { name: ({ slower: "history", hot: "zap", uneven: "gauge", proton: "sparkles", abtest: "refresh-cw", load: "download" })[tipCard.modelData.id] || "info"
                           size: 18; color: theme.onSurfaceVariant; Layout.alignment: Qt.AlignTop }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text { Layout.fillWidth: true; text: tipCard.modelData.title; color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold; wrapMode: Text.WordWrap }
                        Text { Layout.fillWidth: true; text: tipCard.modelData.detail; color: theme.onSurfaceVariant; font.pixelSize: 12; wrapMode: Text.WordWrap }
                    }
                    KButton {
                        visible: !!tipCard.modelData.action
                        theme: detail.tint
                        text: tipCard.modelData.action ? tipCard.modelData.action.label : ""
                        onClicked: {
                            const a = tipCard.modelData.action
                            if (a.kind === "storage") win.need(win.parts.storageLoader).show()
                            else if (a.kind === "changes") win.need(win.parts.changesBoxLoader).show(win.selectedKey, (app.game(win.selectedKey) || {}).title || "", a.since || 0)
                            else app.applyTip(win.selectedKey, a)
                            if (a.kind !== "changes")  // a list to look at: the tip stays until it runs well again
                                detail.tips = app.perfTips(win.selectedKey).filter(t => t.id !== tipCard.modelData.id)
                        }
                    }
                }
            }
        }
        Flow {
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: detail.ran.runs || []
                Rectangle {
                    required property var modelData
                    width: 168; height: 84; radius: 8
                    color: theme.surfaceContainerHigh
                    Column {
                        x: 12; y: 10; spacing: 2
                        Row {
                            spacing: 6
                            Text { text: Math.round(modelData.avgFps) + " fps"; color: theme.onSurface; font.pixelSize: 18; font.weight: Font.Bold }
                            Text { anchors.baseline: parent.children[0].baseline; text: qsTr("1% low ") + Math.round(modelData.low1)
                                   color: theme.onSurfaceVariant; font.pixelSize: 11 }
                        }
                        Text { text: modelData.when + "  \u00B7  " + modelData.minutes + qsTr(" min  \u00B7  ") + modelData.proton
                               color: theme.outline; font.pixelSize: 11; width: 150; elide: Text.ElideRight }
                        Text { text: (modelData.stutters ? modelData.stutters + qsTr(" stutters") : qsTr("smooth"))
                                     + (modelData.gpuTemp ? qsTr("  \u00B7  GPU ") + modelData.gpuTemp + "\u00B0" : "")
                                     + (modelData.cpuTemp ? qsTr("  \u00B7  CPU ") + modelData.cpuTemp + "\u00B0" : "")
                               color: modelData.stutters > 20 ? "#ffcc66" : theme.onSurfaceVariant; font.pixelSize: 11 }
                    }
                }
            }
        }
        // Two or more Proton versions: which ran it better.
        Column {
            visible: (detail.ran.compare || []).length > 1
            spacing: 4
            Text { text: qsTr("By Proton version"); color: theme.outline; font.pixelSize: 12 }
            Repeater {
                model: detail.ran.compare || []
                Text {
                    required property var modelData
                    required property int index
                    text: (index === 0 ? "\u2605 " : "   ") + modelData.proton + "  \u2014  " + Math.round(modelData.avgFps) + qsTr(" fps, 1% low ")
                          + Math.round(modelData.low1) + ", " + modelData.stutters + qsTr(" stutters a session") + "  (" + modelData.sessions + ")"
                    color: index === 0 ? theme.primary : theme.onSurfaceVariant; font.pixelSize: 12
                }
            }
        }
    }
    // Patch notes and news, from the developer's announcements on Steam: the newest four,
    // marked when posted since you last played; one opens in full at a time.
    ColumnLayout {
        id: detailNotes
        visible: detail.notes.length > 0
        Layout.fillWidth: true
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            Heading {
                face: detail.face
                readonly property int fresh: detail.notes.filter(n => n.new).length
                text: qsTr("Patch notes and news") + (fresh ? "  \u00B7  " + qsTr("%1 new since you last played").arg(fresh) : "")
                Layout.fillWidth: true; elide: Text.ElideRight
            }
            Text {
                text: qsTr("All news") + "  \u2197"
                color: allNewsHover.hovered ? theme.primary : theme.outline; font.pixelSize: 13
                HoverHandler { id: allNewsHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: app.openUrl(detail.notes[0].url.replace(/\/view\/.*$/, "")) }
            }
        }
        Repeater {
            model: detail.notes.slice(0, 4)
            Rectangle {
                id: noteBox
                required property var modelData
                required property int index
                readonly property bool open: detail.noteOpen === index
                Layout.fillWidth: true
                implicitHeight: noteCol.implicitHeight + 24
                radius: 8
                color: noteHover.hovered ? theme.surfaceContainerHigh : theme.surfaceContainer
                border.width: modelData.new ? 1 : 0
                border.color: theme.primary
                HoverHandler { id: noteHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: detail.noteOpen = noteBox.open ? -1 : noteBox.index }
                ColumnLayout {
                    id: noteCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                    spacing: 6
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Rectangle {
                            visible: noteBox.modelData.new
                            radius: 6; implicitHeight: 20; implicitWidth: newNote.implicitWidth + 12
                            color: theme.primary
                            Text { id: newNote; anchors.centerIn: parent; text: qsTr("NEW"); color: theme.onPrimary; font.pixelSize: 11; font.weight: Font.Bold }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: noteBox.modelData.title
                            color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            text: (noteBox.modelData.patch ? qsTr("Patch notes") + "  \u00B7  " : "") + noteBox.modelData.when
                            color: theme.outline; font.pixelSize: 12
                        }
                        Icon { name: noteBox.open ? "chevron-up" : "chevron-down"; size: 14; color: theme.outline }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: text !== ""
                        text: noteBox.modelData.text
                        color: theme.onSurfaceVariant; font.pixelSize: 13; lineHeight: 1.15
                        wrapMode: Text.WordWrap
                        maximumLineCount: noteBox.open ? 400 : 3
                        elide: Text.ElideRight
                    }
                    Text {
                        visible: noteBox.open
                        text: qsTr("Read it on Steam") + "  \u2197"
                        color: steamNoteHover.hovered ? theme.primary : theme.onSurfaceVariant
                        font.pixelSize: 13; font.weight: Font.DemiBold
                        HoverHandler { id: steamNoteHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: app.openUrl(noteBox.modelData.url) }
                    }
                }
            }
        }
    }
    // Steam bundles with this game, cheapest for you first (what you own comes off).
    ColumnLayout {
        visible: (detail.bundles.rows || []).length > 0
        Layout.fillWidth: true
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            Heading { face: detail.face; text: qsTr("Bundles with this game on Steam") + "  \u00B7  " + (detail.bundles.total || 0); Layout.fillWidth: true }
            Text {
                text: qsTr("All on Steam") + "  \u2197"
                color: allBHover.hovered ? theme.primary : theme.outline; font.pixelSize: 13
                HoverHandler { id: allBHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: app.openUrl(detail.bundles.url) }
            }
        }
        Repeater {
            model: detail.bundles.rows || []
            Rectangle {
                id: bRow
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 58
                radius: 8
                color: bHover.hovered ? theme.surfaceContainerHigh : theme.surfaceContainer
                HoverHandler { id: bHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: app.openUrl(bRow.modelData.url) }
                RowLayout {
                    anchors { fill: parent; leftMargin: 8; rightMargin: 12 }
                    spacing: 12
                    RoundedArt {
                        Layout.preferredWidth: 86; Layout.preferredHeight: 42; radius: 6
                        ArtImage { anchors.fill: parent; sources: bRow.modelData.image ? [bRow.modelData.image] : []; sourceSize.width: 172 }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text { Layout.fillWidth: true; text: bRow.modelData.name; color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
                        Text { Layout.fillWidth: true; text: qsTr("Adds ") + bRow.modelData.adds.join(", "); color: theme.outline; font.pixelSize: 12; elide: Text.ElideRight }
                    }
                    ColumnLayout {
                        spacing: 2
                        Text { Layout.alignment: Qt.AlignRight; text: qsTr("%1 for you").arg(bRow.modelData.forYou); color: theme.primary; font.pixelSize: 13; font.weight: Font.DemiBold }
                        Text { Layout.alignment: Qt.AlignRight; visible: bRow.modelData.saving > 0
                               text: qsTr("%1 separately").arg(bRow.modelData.alone); color: theme.outline; font.pixelSize: 11; font.strikeout: true }
                    }
                }
            }
        }
    }
    // More like this in your library (shared genres, the same developer).
    ColumnLayout {
        id: detailSimilar
        visible: detail.similar.length > 0
        Layout.fillWidth: true
        spacing: 10
        Heading { face: detail.face; text: qsTr("More like this in your library") }
        ListView {
            Layout.fillWidth: true
            Layout.preferredHeight: 196
            orientation: ListView.Horizontal
            spacing: 12
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: detail.similar
            delegate: Item {
                required property var modelData
                width: 124; height: 196
                RoundedArt {
                    width: 124; height: 172; radius: 8
                    opacity: modelData.installed ? 1 : 0.7
                    ArtImage { anchors.fill: parent; sources: modelData.covers || []; sourceSize.width: 248 }
                }
                Text { y: 176; width: parent.width; text: modelData.title; color: theme.onSurfaceVariant; font.pixelSize: 11; elide: Text.ElideRight }
                Rectangle { visible: modelData.unplayed; x: 6; y: 6; height: 20; radius: 6; width: newT.implicitWidth + 14; color: "#cc000000"
                            Text { id: newT; anchors.centerIn: parent; text: qsTr("Not played"); color: "white"; font.pixelSize: 11 } }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: win.select(modelData.key) }
            }
        }
    }
    Item { Layout.preferredHeight: 20 }
    }
    }
    // The trailer with sound (TrailerPlayer.qml), built the first time it is asked for
    Loader { id: trailerLoader; active: false; source: "TrailerPlayer.qml"; onLoaded: item.theme = Qt.binding(() => detail.tint) }
}
