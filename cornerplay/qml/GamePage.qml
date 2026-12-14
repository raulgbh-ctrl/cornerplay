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
    readonly property alias coverBox: detailCoverBox
    theme: win.theme
    heading: ""
    // The panel takes on the game's own colour (from its cover).
    property string accent: ""
    readonly property var tint: win.tinted(accent)
    Connections {
        target: app
        function onGameColourReady(key, colour) { if (key === win.selectedKey) detail.accent = colour }
        function onDetailsReady(key, d) { if (key === win.selectedKey) detail.info = d }
        function onScreenshotsReady(key, rows) { if (key === win.selectedKey) detail.shots = rows }
        function onAchievementsReady(key, d) { if (key === win.selectedKey) detail.ach = d }
        function onDlcsReady(key, rows, note) { if (key === win.selectedKey) detail.dlcCount = rows.filter(r => r.primary !== false).length }
        function onPatchNotesReady(key, rows) { if (key === win.selectedKey) detail.notes = rows }
        function onGameBundlesReady(key, data) { if (key === win.selectedKey) detail.bundles = data }
        function onModsReady(key, view) { if (key === win.selectedKey) detail.modInfo = app.modSupport(key) }
    }
    // Description, genres, developer and year (see details.py); filled in when they arrive.
    property var info: ({})
    property var shots: []      // your own screenshots of it (screenshots.py)
    property var ach: ({})      // achievements (Steam, GOG, Xbox): {done, total}, Xbox adds score
    property int dlcCount: -1   // -1 until known
    property var notes: []      // patch notes and news from the developer (patchnotes.py)
    property var modInfo: ({})  // {gid, name, source, installed, enabled} when it can be modded
    property var bundles: ({})  // Steam bundles with this game, priced for you (steambundles.py)
    property int noteOpen: -1   // the one shown in full
    onOpened: {
        accent = app.gameColour(win.selectedKey); info = app.gameDetails(win.selectedKey)
        ach = app.achievements(win.selectedKey)
        noteField.text = win.selected.note || ""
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
        detailFlick.contentY = 0
    }
    // A full page over the library (the sidebar stays): Back or Esc returns to where you were.
    y: 0
    height: win.height
    rise: 0
    Overlay.modal: Item { }
    padding: Math.max(28, Math.round((width - 1100) / 2))
    // The game's wide art runs across the top; the cover and title start inside its faded lower part.
    // Look > Game page: a taller banner that drifts, washed in the game's colour.
    readonly property bool rich: !!app.settingsMap.look_page && !app.light
    readonly property int bannerH: rich ? Math.round(Math.min(height * 0.66, width * 0.5)) : Math.round(Math.min(height * 0.5, width * 0.4))
    // The whole page scrolls, art and all: the cover and title start bannerH - 150 down the
    // page (pageTop), inside the art's faded lower part; the art drifts up at half speed.
    topPadding: 0
    readonly property real pageTop: bannerH - 150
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
    // Opening grows out of the middle, like the cover it came from.
    enter: Transition {
        enabled: !app.light
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 200; easing.type: Easing.OutCubic }
        NumberAnimation { property: "scale"; from: 0.97; to: 1; duration: 260; easing.type: Easing.OutCubic }
    }
    exit: Transition {
        enabled: !app.light
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 140 }
    }
    onClosed: { win.selectedKey = ""; confirmRemove.armed = false }
    background: Rectangle {
        radius: 0
        color: theme.surfaceContainer
        clip: true  // the art drifts up out of the page as it scrolls
        Item {
            id: detailBanner
            clip: true  // the cropped art never paints past its edge (it left a 1 px stripe by the sidebar)
            anchors { left: parent.left; right: parent.right; margins: 1 }
            y: 1 - Math.round(Math.min(detailFlick.contentY, detail.bannerH * 2) * 0.5)
            height: detail.bannerH
            layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
            layer.effect: MultiEffect { maskEnabled: true; maskSource: detailMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
            Rectangle { anchors.fill: parent; color: Qt.darker(win.selected.storeColor || theme.surfaceContainerHigh, 2.6) }
            ArtImage {
                anchors.fill: parent
                sources: detail.visible ? (win.selected.heroes || []) : []
                sourceSize.width: Math.min(3840, Math.max(640, Math.ceil(width * app.dpr / 40) * 40))
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 250 } }
                SequentialAnimation on scale {
                    running: detail.rich && detail.visible && !app.still
                    loops: Animation.Infinite
                    NumberAnimation { from: 1.0; to: 1.08; duration: 24000; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 1.08; to: 1.0; duration: 24000; easing.type: Easing.InOutSine }
                }
            }
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.alpha(theme.surfaceContainer, 0.0) }
                    GradientStop { position: 0.5; color: Qt.alpha(theme.surfaceContainer, 0.35) }
                    GradientStop { position: 1.0; color: theme.surfaceContainer }
                }
            }
        }
        Rectangle { id: detailMask; anchors.fill: detailBanner; radius: 0; layer.enabled: true; visible: false }
        // The game's colour, washed down the page from under the banner.
        Rectangle {
            visible: detail.rich && detail.accent !== ""
            anchors { left: parent.left; right: parent.right; top: detailBanner.bottom; topMargin: -detail.bannerH * 0.4 }
            height: parent.height * 0.6
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.3; color: Qt.alpha(detail.accent || "black", 0.14) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
        // Once the page has scrolled up to the top, a band behind the Library button (and the
        // slim bar) keeps them clear of the text going by underneath.
        Rectangle {
            parent: detailFlick.parent
            z: 29
            anchors { left: parent ? parent.left : undefined; right: parent ? parent.right : undefined; top: parent ? parent.top : undefined }
            height: stickyBar.shown ? 150 : 72
            radius: 0
            opacity: detailFlick.contentY > detail.pageTop - 60 ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
            gradient: Gradient {
                GradientStop { position: 0.0; color: theme.surfaceContainer }
                GradientStop { position: 0.85; color: theme.surfaceContainer }
                GradientStop { position: 1.0; color: Qt.alpha(theme.surfaceContainer, 0.0) }
            }
        }
        Rectangle {  // Back to the library (Esc too)
            parent: detailFlick.parent
            z: 31
            anchors { left: parent ? parent.left : undefined; top: parent ? parent.top : undefined; margins: 18 }
            width: backRow.implicitWidth + 28; height: 36; radius: win.slate ? 6 : 18
            color: closeHover.hovered ? Qt.alpha("black", 0.7) : Qt.alpha("black", 0.45)
            Row { id: backRow; anchors.centerIn: parent; spacing: 6
                  Icon { anchors.verticalCenter: parent.verticalCenter; name: "arrow-left"; size: 16; color: "white" }
                  Text { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Library"); color: "white"; font.pixelSize: 14; font.weight: Font.DemiBold } }
            HoverHandler { id: closeHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: detail.close() }
        }
        // Look > Game page tabs: a slim bar that stays at the top once the big header scrolls
        // away: the cover, the name, achievements as a ring, the sections, and Play.
        Rectangle {
            id: stickyBar
            parent: detailFlick.parent
            z: 30
            x: detail.leftPadding
            y: 62   // under the Library button, over the art (the page scrolls below it)
            width: detail.availableWidth
            height: 64
            readonly property bool shown: win.lkTabs && detailFlick.contentY > detail.pageTop + 240
            visible: opacity > 0
            opacity: shown ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
            radius: win.slate ? 8 : 16
            color: Qt.alpha(theme.surfaceContainerHigh, 0.94)
            border.width: 1; border.color: Qt.alpha(detail.accent || theme.primary, 0.3)
            RowLayout {
                anchors { fill: parent; leftMargin: 10; rightMargin: 12 }
                spacing: 12
                RoundedArt {
                    Layout.preferredWidth: 32; Layout.preferredHeight: 46; radius: 7
                    ArtImage { anchors.fill: parent; sources: win.selected.covers || []; sourceSize.width: 80 }
                }
                Text { text: win.selected.title || ""; color: theme.onSurface; font.pixelSize: 16; font.weight: Font.Bold
                       font.family: app.titleFamily; elide: Text.ElideRight; Layout.maximumWidth: 260 }
                AchRing { visible: (detail.ach.total || 0) > 0; done: detail.ach.done || 0; total: detail.ach.total || 0; size: 36 }
                Item { Layout.fillWidth: true }
                Repeater {
                    model: [{ t: qsTr("Overview"), to: null }, { t: qsTr("Will it run"), to: fitCard }, { t: qsTr("Your sessions"), to: detailPlays },
                            { t: qsTr("News"), to: detailNotes }, { t: qsTr("More like this"), to: detailSimilar }].filter(x => !x.to || x.to.visible)
                    Rectangle {
                        id: tabPill
                        required property var modelData
                        height: 32; radius: win.slate ? 6 : 16; width: tabText.implicitWidth + 24
                        color: tabHov.hovered ? Qt.alpha(theme.onSurface, 0.1) : "transparent"
                        Text { id: tabText; anchors.centerIn: parent; text: tabPill.modelData.t; color: theme.onSurfaceVariant; font.pixelSize: 13; font.weight: Font.DemiBold }
                        HoverHandler { id: tabHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: { if (tabPill.modelData.to) detailFlick.jumpTo(tabPill.modelData.to); else { jumpAnim.to = 0; jumpAnim.restart() } } }
                    }
                }
                // A big Play, in the game's colour.
                Rectangle {
                    Layout.preferredWidth: playTxt.implicitWidth + 58; Layout.preferredHeight: 42; radius: 21
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: detail.tint.primary }
                        GradientStop { position: 1; color: Qt.lighter(detail.tint.primary, 1.25) }
                    }
                    Row { anchors.centerIn: parent; spacing: 8
                          Icon { anchors.verticalCenter: parent.verticalCenter; name: win.selected.installed ? "play" : "download"; size: 18; color: detail.tint.onPrimary }
                          Text { id: playTxt; anchors.verticalCenter: parent.verticalCenter; text: win.selected.installed ? qsTr("Play") : qsTr("Install")
                                 color: detail.tint.onPrimary; font.pixelSize: 15; font.weight: Font.Bold } }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: win.selected.installed ? win.activate(win.selectedKey) : win.install(win.selectedKey) }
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
            const to = Math.max(0, Math.min(detailPage.y + item.y - 144, contentHeight - height))  // just under the slim bar
            jumpAnim.to = to; jumpAnim.restart()
        }
        NumberAnimation { id: jumpAnim; target: detailFlick; property: "contentY"; duration: app.still ? 0 : 320; easing.type: Easing.OutCubic }
    ColumnLayout {
        id: detailPage
        y: detail.pageTop
        width: detailFlick.width
        spacing: 28
    RowLayout {
        Layout.fillWidth: true
        spacing: 26
      ColumnLayout {
        Layout.alignment: Qt.AlignTop
        Layout.preferredWidth: 220
        spacing: 16
        Item {
            id: detailCoverBox
            Layout.preferredWidth: 220
            Layout.preferredHeight: 320
            RectangularShadow {
                anchors.fill: parent
                visible: !app.light
                radius: win.slate ? 8 : 14; blur: detail.rich ? 48 : 34; offset.y: 14
                color: detail.rich && detail.accent ? Qt.alpha(detail.accent, 0.6) : Qt.alpha("black", 0.55)
            }
            RoundedArt {
            anchors.fill: parent
            radius: win.slate ? 8 : 14
            Rectangle { anchors.fill: parent; color: theme.surfaceContainerHigh }
            Text {
                anchors.centerIn: parent
                width: parent.width - 24
                text: win.selected.title || ""
                color: theme.onSurfaceVariant
                font.family: app.titleFamily
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                visible: detailArt.status !== Image.Ready
            }
            ArtImage {
                id: detailArt
                anchors.fill: parent
                sources: win.selected.covers || []
                sourceSize.width: Math.min(400, Math.max(160, Math.ceil(width * app.dpr / 40) * 40))
            }
            }
            Rectangle {
                anchors.fill: parent; radius: win.slate ? 8 : 14; color: "transparent"
                border.width: 1; border.color: Qt.alpha("white", 0.12)
            }
        }
        // At a glance, under the cover (as Heroic's game page has it): time played, last
        // played, size on disk and the folder, which opens on a click.
        Rectangle {
            id: glance
            readonly property real secs: win.selected.playtime || 0
            readonly property real last: win.selected.lastPlayed || 0
            readonly property real size: win.selected.sizeBytes || 0
            readonly property string folder: win.selected.installed ? (win.selected.installPath || "") : ""
            Layout.fillWidth: true
            implicitHeight: glanceCol.implicitHeight + 28
            radius: win.slate ? 8 : 14
            color: Qt.alpha(theme.surfaceContainer, 0.75)
            border.width: 1; border.color: theme.dark === false ? Qt.alpha("black", 0.08) : Qt.alpha("white", 0.06)
            component GlanceRow: ColumnLayout {
                readonly property var theme: app.theme
                property string label
                property string value
                property bool link: false
                property bool wrap: false
                signal picked()
                // Screen readers: a label and its value; a link can be pressed.
                Accessible.role: link ? Accessible.Link : Accessible.StaticText
                Accessible.name: label + ": " + value
                Accessible.onPressAction: if (link) picked()
                Layout.fillWidth: true
                spacing: 2
                Text { text: label; color: theme.outline; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.4 }
                Text {
                    Layout.fillWidth: true
                    text: value; color: link && linkHover.hovered ? theme.primary : theme.onSurface
                    font.pixelSize: 13; elide: wrap ? Text.ElideNone : Text.ElideMiddle
                    wrapMode: wrap ? Text.WordWrap : Text.NoWrap
                    font.underline: link && linkHover.hovered
                    HoverHandler { id: linkHover; enabled: link; cursorShape: Qt.PointingHandCursor }
                    TapHandler { enabled: link; onTapped: picked() }
                    ToolTip.visible: link && linkHover.hovered; ToolTip.delay: 500; ToolTip.text: value
                }
            }
            ColumnLayout {
                id: glanceCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                spacing: 12
                GlanceRow {
                    label: qsTr("TIME PLAYED")
                    value: glance.secs >= 3600 ? qsTr("%1 h").arg((glance.secs / 3600).toFixed(1).replace(/\.0$/, ""))
                           : glance.secs >= 60 ? qsTr("%1 min").arg(Math.round(glance.secs / 60)) : qsTr("Not yet")
                }
                GlanceRow {
                    label: qsTr("LAST PLAYED")
                    value: glance.last > 0 ? new Date(glance.last * 1000).toLocaleDateString(Qt.locale(app.uiLocale), "d MMMM yyyy") : qsTr("Never")
                }
                GlanceRow {
                    // The newest recorded session (perf.py): average and 1 % low, as the coach sees them
                    readonly property var run: detail.visible && win.selected.key ? ((app.perfHistory(win.selected.key).runs || [])[0] || null) : null
                    visible: !!run
                    label: qsTr("HOW IT RAN")
                    value: run ? qsTr("%1 fps, lows of %2 (%3)").arg(Math.round(run.avgFps)).arg(Math.round(run.low1 || 0)).arg(run.when || "") : ""
                }
                GlanceRow {
                    visible: glance.size > 0
                    label: qsTr("SIZE ON DISK")
                    value: glance.size >= 1073741824 ? (glance.size / 1073741824).toFixed(1) + qsTr(" GB") : Math.max(1, Math.round(glance.size / 1048576)) + " MB"
                }
                GlanceRow {
                    // Where the game came from (your account, this PC, a giveaway, a family member)
                    readonly property string why: detail.visible && win.selected.key ? app.whyHere(win.selected.key) : ""
                    visible: why !== ""
                    label: qsTr("WHY IT'S HERE")
                    value: why
                    wrap: true
                }
                GlanceRow {
                    visible: glance.folder !== ""
                    label: qsTr("FOLDER")
                    value: glance.folder.replace(/^\/home\/[^\/]+/, "~")
                    link: true
                    onPicked: app.openFolder(glance.folder)
                }
            }
        }
      }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10
            Item { Layout.preferredHeight: 34 }
            LogoTitle {
                Layout.fillWidth: true
                logos: detail.visible ? (win.selected.logos || []) : []
                title: win.selected.title || ""
                color: theme.onSurface
                pixelSize: 30
                logoHeight: 84
                maxWidth: Math.min(width, 440)
            }
            Flow {
                Layout.fillWidth: true
                spacing: 8
                Pill { store: win.selected.store || ""; dot: win.selected.storeColor || ""; label: win.selected.storeName || "" }
                Pill {
                    label: !win.selected.installed ? qsTr("Not installed") : win.selected.update ? qsTr("↑  Update available") : qsTr("Installed")
                    accent: !!win.selected.update
                }
                Pill {
                    readonly property string played: app.playedText(win.selected.playtime, win.selected.lastPlayed)
                    visible: played !== ""
                    label: played
                }
            }
            // What you came for: Play / Install and friends, right under the title.
            // Job progress.
            ColumnLayout {
                visible: !!win.selected.job
                Layout.fillWidth: true
                spacing: 6
                Text {
                    color: theme.onSurface
                    font.pixelSize: 13
                    text: win.selected.job === "uninstall" ? qsTr("Removing…")
                          : win.selected.progress < 0 ? qsTr("Starting…")
                          : (win.selected.job === "update" ? qsTr("Updating  ") : win.selected.job === "dlc" ? qsTr("Installing DLC  ") : qsTr("Installing  "))
                            + (win.selected.progress || 0).toFixed(1) + "%"
                            + (win.selected.jobDetail ? "   \u00B7   " + win.selected.jobDetail : "")
                }
                Rectangle {
                    Layout.fillWidth: true
                    height: 6; radius: 3
                    color: theme.surfaceContainerHighest
                    Rectangle {
                        height: parent.height; radius: 3
                        color: theme.primary
                        width: parent.width * Math.max(0.02, (win.selected.progress || 0) / 100)
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                visible: win.selected.store === "battlenet" && win.selected.key === "battlenet:battlenet-app"
                wrapMode: Text.WordWrap
                color: theme.onSurfaceVariant
                font.pixelSize: 12
                text: win.selected.installed
                      ? qsTr("Sign in and install Blizzard games inside this app; installed games then show up here as their own tiles.")
                      : qsTr("Installs Blizzard's launcher under Proton. Its own setup window opens; the first run also downloads Proton.")
            }

            Flow {
                Layout.fillWidth: true
                spacing: 10
                KButton {
                    theme: detail.tint
                    primary: true
                    visible: !win.selected.job
                    text: win.selected.installed ? qsTr("Play") : qsTr("Install")
                    iconName: win.selected.installed ? "play" : "download"
                    onClicked: {
                        app.preferCopy(win.selectedKey)
                        win.selected.installed ? (app.uiSound("desk:select"), win.playOrUpdate(win.selectedKey)) : win.install(win.selectedKey)
                    }
                }
                // Play anywhere: installed on the gaming PC, so it plays now, streamed from there.
                KButton {
                    theme: detail.tint
                    visible: !win.selected.job && !win.selected.installed && !!win.selected.streamFrom
                    text: qsTr("Stream from %1").replace("%1", win.selected.streamFrom || "")
                    iconName: "tv"
                    onClicked: app.streamGame(win.selectedKey)
                }
                // Play on TV (Sunshine here, Moonlight there): the dialog below walks through it.
                KButton {
                    theme: detail.tint
                    visible: !win.selected.job && !!win.selected.installed
                    text: qsTr("Play on TV")
                    iconName: "tv"
                    onClicked: { app.playOnTv(win.selectedKey); win.need(win.parts.tvPlayBoxLoader).open() }
                }
                KButton {
                    theme: detail.tint
                    visible: !win.selected.job && !!win.selected.update
                    text: qsTr("Update")
                    iconName: "arrow-up"
                    onClicked: app.update(win.selectedKey)
                }
                KButton {
                    theme: detail.tint
                    visible: !!win.selected.job
                    text: qsTr("Cancel")
                    iconName: "x"
                    onClicked: app.cancel(win.selectedKey)
                }
                KButton {
                    theme: detail.tint
                    visible: !!win.selected.hasDlc && detail.dlcCount !== 0
                    text: detail.dlcCount > 0 ? qsTr("DLC · ") + detail.dlcCount : qsTr("DLC")
                    iconName: "puzzle"
                    onClicked: win.need(win.parts.dlcLoader).show(win.selectedKey, win.selected.title)
                }
                // Mods, for the games Cornerplay can mod (mods.py): how many are switched on.
                KButton {
                    theme: detail.tint
                    visible: detail.modInfo.gid !== undefined
                    readonly property int n: (detail.modInfo.enabled || 0) + (detail.modInfo.workshop || 0)
                    text: n ? qsTr("Mods \u00B7 ") + n : qsTr("Mods")
                    iconName: "sparkles"
                    onClicked: win.need(win.parts.modsPageLoader).show(win.selectedKey)
                }
                KButton {
                    theme: detail.tint
                    text: win.selected.favourite ? qsTr("Favourited") : qsTr("Favourite")
                    iconName: win.selected.favourite ? "star-filled" : "star"
                    onClicked: app.toggleFavourite(win.selectedKey)
                }
                // Everything else, one click away.
                KButton {
                    id: moreBtn
                    theme: detail.tint
                    text: qsTr("More")
                    iconName: "ellipsis"
                    onClicked: moreMenu.opened ? moreMenu.close() : moreMenu.open()
                    Popup {
                        id: moreMenu
                        onVisibleChanged: win.notePopup(moreMenu, visible)
                        y: -height - 8
                        width: 240
                        padding: 6
                        onClosed: confirmRemove.armed = false
                        background: Rectangle { radius: win.slate ? 8 : 12; color: theme.surfaceContainerHigh; border.width: 1; border.color: theme.outlineVariant }
                        contentItem: Column {
                            spacing: 2
                            MenuRow { icon: "bookmark"; text: (win.selected.collections || []).length ? qsTr("Collections · ") + win.selected.collections.length : qsTr("Add to a collection")
                                      onPicked: { moreMenu.close(); win.need(win.parts.collPickLoader).show(win.selectedKey, win.selected.title) } }
                            MenuRow { icon: "settings-2"; text: qsTr("Options"); onPicked: { moreMenu.close(); win.need(win.parts.gameOptsLoader).show(win.selectedKey) } }
                            MenuRow { icon: "cloud"; text: qsTr("Save backups"); onPicked: { moreMenu.close(); win.need(win.parts.savesBoxLoader).show(win.selectedKey, win.selected.title) } }
                            MenuRow { icon: win.selected.hidden ? "eye" : "eye-off"; text: win.selected.hidden ? qsTr("Unhide") : qsTr("Hide")
                                      onPicked: { moreMenu.close(); app.setHidden(win.selectedKey, !win.selected.hidden); detail.close() } }
                            MenuRow {
                                id: confirmRemove
                                property bool armed: false
                                visible: !!win.selected.installed && !win.selected.job && win.selectedKey !== "battlenet:battlenet-app"  // its games go through Blizzard's uninstaller
                                icon: "trash-2"; danger: true
                                text: armed ? qsTr("Really uninstall?") : qsTr("Uninstall")
                                onPicked: { if (!armed) { armed = true; return } armed = false; moreMenu.close(); app.uninstall(win.selectedKey) }
                            }
                        }
                    }
                }
            }
            // Your take on the game: backlog status, stars, a note.
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                KCombo {
                    id: statusBox
                    theme: detail.tint
                    Layout.preferredWidth: 190
                    model: [{ label: qsTr("No status"), value: "" }].concat(app.statusNames.map(x => ({ label: x.name, value: x.id })))
                    Component.onCompleted: select(win.selected.status || "")
                    Connections { target: win; function onSelectedChanged() { statusBox.select(win.selected.status || "") } }
                    onActivated: app.setStatus(win.selectedKey, currentValue)
                }
                Row {
                    spacing: 2
                    Repeater {
                        model: 5
                        Icon {
                            required property int index
                            readonly property bool lit: index < (starHover.hovered ? starHover.at : (win.selected.rating || 0))
                            name: lit ? "star-filled" : "star"
                            size: 20
                            color: lit ? "#ffd166" : theme.outline
                            TapHandler { onTapped: app.setRating(win.selectedKey, (win.selected.rating || 0) === parent.index + 1 ? 0 : parent.index + 1) }
                            HoverHandler { onHoveredChanged: if (hovered) starHover.at = parent.index + 1 }
                        }
                    }
                    HoverHandler { id: starHover; property int at: 0; cursorShape: Qt.PointingHandCursor }
                }
                Item { Layout.preferredWidth: 6 }
                KField {
                    id: noteField
                    theme: win.theme
                    Layout.fillWidth: true
                    iconName: "bookmark"
                    placeholderText: qsTr("Your note (where you got to, what to try next)")
                    text: win.selected.note || ""
                    onEditingFinished: app.setNote(win.selectedKey, text)
                }
            }
            Text {
                Layout.fillWidth: true
                visible: !!win.selected.installPath
                text: win.selected.installPath || ""
                color: theme.outline
                font.pixelSize: 12
                elide: Text.ElideMiddle
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: app.openFolder(win.selected.installPath) }
            }

            // Genres, developer · year, and a short description.
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: 4
                spacing: 6
                visible: (detail.info.genres || []).length > 0
                Repeater {
                    model: detail.info.genres || []
                    Rectangle {
                        required property string modelData
                        height: 24; radius: win.slate ? 6 : 12
                        width: genreText.implicitWidth + 20
                        color: "transparent"
                        border.width: 1
                        border.color: detail.tint.primary
                        Text { id: genreText; anchors.centerIn: parent; text: modelData; color: detail.tint.primary; font.pixelSize: 11; font.weight: Font.DemiBold }
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                visible: text !== ""
                text: [detail.info.developer || "", detail.info.year || ""].filter(x => x).join("  ·  ")
                color: theme.outline
                font.pixelSize: 12
            }
            // How long to beat (IGDB, when a key is set in Settings > Library)
            RowLayout {
                Layout.fillWidth: true
                visible: !!detail.info.ttbLabel
                spacing: 6
                Icon { name: "clock"; size: 13; color: theme.outline }
                Text {
                    Layout.fillWidth: true
                    text: detail.info.ttbLabel || ""
                    color: theme.outline
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
            }
            Text {
                id: detailAbout
                Layout.fillWidth: true
                visible: text !== ""
                text: detail.info.description || ""; textFormat: Text.PlainText
                color: theme.onSurfaceVariant
                font.pixelSize: 13
                lineHeight: 1.25
                wrapMode: Text.WordWrap
                maximumLineCount: 5
                elide: Text.ElideRight
                opacity: text ? 1 : 0
                Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 250 } }
            }
            // About how it runs: Linux version, controller, achievements, ProtonDB.
            Flow {
                Layout.fillWidth: true
                spacing: 8
                Pill {
                    visible: win.selected.store === "gog" && (win.selected.platform === "linux" || (!win.selected.installed && !!win.selected.linuxVersion))
                    label: win.selected.platform === "linux" ? qsTr("\u{1F427}  Linux version") : qsTr("\u{1F427}  Has a Linux version")
                }
                // Controller support (Steam's store data); not full: Steam Input can map one.
                Pill {
                    visible: detail.info.controller !== undefined && !!win.selected.steamAppId
                    label: (detail.info.controller === "full" ? qsTr("\u{1F3AE}  Full controller support")
                           : detail.info.controller === "partial" ? qsTr("\u{1F3AE}  Partial controller support")
                           : qsTr("\u2328  Mouse and keyboard"))
                           + (win.selected.store === "steam" && detail.info.controller !== "full" ? qsTr("  \u00B7  set up \u2197") : "")
                    accent: false
                    HoverHandler { cursorShape: win.selected.store === "steam" && detail.info.controller !== "full" ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    TapHandler {
                        enabled: win.selected.store === "steam" && detail.info.controller !== "full"
                        onTapped: app.openUrl("steam://controllerconfig/" + win.selected.steamAppId)
                    }
                }
                // Achievements: the count; a click lists them one by one (AchievementsDialog.qml).
                Pill {
                    visible: !!detail.ach.total || (!!detail.ach.partial && !!detail.ach.done)
                    label: "\u{1F3C6}  " + (detail.ach.partial ? (detail.ach.done || 0) + qsTr(" achievements unlocked")
                                           : (detail.ach.done || 0) + " / " + (detail.ach.total || 0) + qsTr(" achievements"))
                           + (detail.ach.scoreTotal ? "  ·  " + (detail.ach.score || 0) + " / " + detail.ach.scoreTotal + " G" : "")
                           + qsTr("  ·  see all")
                    accent: !!detail.ach.total && detail.ach.done === detail.ach.total
                    Accessible.role: Accessible.Button
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: win.need(win.parts.achBoxLoader).show(win.selectedKey, win.selected.title) }
                }
                // What others think (Steam's reviews, Metacritic) and Valve's Steam Deck rating (details.py)
                Pill {
                    readonly property var r: detail.info.reviews || {}
                    visible: !!r.total && !!win.selected.steamAppId
                    dot: r.percent >= 70 ? "#66c0f4" : r.percent >= 40 ? "#b9a074" : "#a34c25"
                    label: (r.label || qsTr("Steam reviews")) + "  ·  " + r.percent + "%  ·  "
                           + (r.total >= 1000 ? Math.round(r.total / 1000) + "k" : r.total) + qsTr(" reviews")
                    accent: false
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: app.openUrl("https://store.steampowered.com/app/" + win.selected.steamAppId + "#app_reviews_hash") }
                }
                Pill {
                    readonly property var m: detail.info.metacritic || {}
                    visible: !!m.score
                    dot: m.score >= 75 ? "#66cc33" : m.score >= 50 ? "#ffcc33" : "#ff0000"
                    label: qsTr("Metacritic ") + m.score
                    accent: false
                    HoverHandler { cursorShape: parent.m.url ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    TapHandler { enabled: !!parent.m.url; onTapped: app.openUrl(parent.m.url) }
                }
                Pill {
                    readonly property string d: detail.info.deck || ""
                    visible: d !== "" && !!win.selected.steamAppId
                    dot: d === "verified" ? "#59bf40" : d === "playable" ? "#ffc82c" : "#808080"
                    label: d === "verified" ? qsTr("Steam Deck Verified") : d === "playable" ? qsTr("Steam Deck Playable") : qsTr("Not supported on Steam Deck")
                    accent: false
                }
                Pill {
                    visible: !!detail.info.trailer && typeof canPlayVideo !== "undefined" && canPlayVideo
                    label: qsTr("▶  Watch trailer")
                    accent: true
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { trailerLoader.active = true; trailerLoader.item.play(detail.info.trailer, win.selected.title) } }
                }
                Pill {
                    visible: !!win.selected.protondb
                    store: "protondb"
                    dot: ProtonDB.color(win.selected.protondb)
                    label: qsTr("ProtonDB: ") + ProtonDB.label(win.selected.protondb)
                           + (win.selected.protondbTrending && win.selected.protondbTrending !== win.selected.protondb
                              ? " (trending " + ProtonDB.label(win.selected.protondbTrending) + ")" : "")
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: app.openUrl("https://www.protondb.com/app/" + win.selected.steamAppId) }
                }
            }
            // Your screenshots of it: Steam's (F12), and any taken while it ran. Click for full size.
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 8
                visible: detail.shots.length > 0
                Text { text: qsTr("Your screenshots  ·  ") + detail.shots.length; color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold }
            }
            ListView {
                Layout.fillWidth: true
                Layout.preferredHeight: 107
                visible: detail.shots.length > 0
                orientation: ListView.Horizontal
                spacing: 8
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: detail.shots
                delegate: Item {
                    required property var modelData
                    required property int index
                    width: 176; height: 99
                    RoundedArt {
                        anchors.fill: parent
                        radius: win.slate ? 6 : 10
                        Rectangle { anchors.fill: parent; color: theme.surfaceContainerHigh }
                        Image {
                            anchors.fill: parent
                            source: modelData.thumb
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize.width: 352
                        }
                    }
                    Rectangle {
                        anchors.fill: parent; radius: 10; color: "transparent"
                        border.width: ownShotHover.hovered ? 2 : 1
                        border.color: ownShotHover.hovered ? detail.tint.primary : Qt.alpha("white", 0.1)
                    }
                    HoverHandler { id: ownShotHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: win.parts.viewer.show(detail.shots, index) }
                }
            }
            Text {
                Layout.fillWidth: true
                visible: detail.shots.length > 0 && (detail.info.screenshots || []).length > 0
                text: qsTr("From the store"); color: theme.onSurfaceVariant; font.pixelSize: 13; font.weight: Font.DemiBold
            }
            // Screenshots: click one to see it full size.
            ListView {
                Layout.fillWidth: true
                Layout.preferredHeight: 107
                Layout.topMargin: 4
                visible: count > 0
                orientation: ListView.Horizontal
                spacing: 8
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: detail.info.screenshots || []
                delegate: Item {
                    required property var modelData
                    required property int index
                    width: 176; height: 99
                    scale: shotHover.hovered && !app.still ? 1.04 : 1
                    z: shotHover.hovered ? 1 : 0
                    Behavior on scale { enabled: !app.still; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    RoundedArt {
                    anchors.fill: parent
                    radius: win.slate ? 6 : 10
                    Rectangle { anchors.fill: parent; color: theme.surfaceContainerHigh }
                    Image {
                        anchors.fill: parent
                        source: modelData.thumb
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize.width: 300
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 200 } }
                    }
                    }
                    Rectangle {
                        anchors.fill: parent; radius: 10; color: "transparent"
                        border.width: shotHover.hovered ? 2 : 1
                        border.color: shotHover.hovered ? detail.tint.primary : Qt.alpha("white", 0.1)
                    }
                    HoverHandler { id: shotHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: win.parts.viewer.show(detail.info.screenshots, index) }
                }
            }

            // The same game owned on several stores: choose which copy to use.
            ColumnLayout {
                visible: (win.selected.copies || []).length > 1
                Layout.fillWidth: true
                Layout.topMargin: 6
                spacing: 8
                Text {
                    text: qsTr("You own this on ") + (win.selected.copies || []).length + qsTr(" stores. Launcher to use:")
                    color: theme.onSurfaceVariant
                    font.pixelSize: 12
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 8
                    Repeater {
                        model: win.selected.copies || []
                        Chip {
                            required property var modelData
                            label: modelData.storeName + (modelData.installed ? qsTr(" · installed") : "")
                            dot: modelData.storeColor
                            store: modelData.key.split(":")[0]
                            active: modelData.key === win.selectedKey
                            onPicked: {
                                const k = modelData.key
                                app.preferCopy(k)
                                win.selectedKey = k
                                win.selected = app.game(k)
                            }
                        }
                    }
                }
            }

            Item { Layout.fillHeight: true }

        }
    }
    // Known fixes from PCGamingWiki: Linux ones first; a command-line fix can be added (or copied, for Steam).
    Rectangle {
        visible: (detail.known.fixes || []).length > 0
        Layout.fillWidth: true
        implicitHeight: knownCol.implicitHeight + 32
        radius: win.slate ? 8 : 16
        color: theme.surfaceContainerHigh
        ColumnLayout {
            id: knownCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
            spacing: 10
            RowLayout {
                Layout.fillWidth: true
                Icon { name: "info"; size: 16; color: theme.primary }
                Text { Layout.fillWidth: true; text: qsTr("Known fixes"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold }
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
                        implicitWidth: lxText.implicitWidth + 12; implicitHeight: 20; radius: win.slate ? 4 : 10
                        color: theme.primaryContainer
                        Text { id: lxText; anchors.centerIn: parent; text: "Linux"; color: theme.onPrimaryContainer; font.pixelSize: 10; font.weight: Font.DemiBold }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text { Layout.fillWidth: true; text: modelData.title; color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
                        Text { Layout.fillWidth: true; text: modelData.summary; color: theme.onSurfaceVariant; font.pixelSize: 12; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight }
                    }
                    KButton {
                        theme: win.theme; implicitHeight: 32
                        visible: !!modelData.args
                        text: win.selected.store === "steam" ? qsTr("Copy %1").arg(modelData.args) : qsTr("Add %1").arg(modelData.args)
                        iconName: win.selected.store === "steam" ? "copy" : "plus"
                        onClicked: win.selected.store === "steam" ? (app.copyText(modelData.args + " %command%"), app.toast(qsTr("Copied: paste it into the game's launch options in Steam")))
                                                                  : app.addLaunchArgs(win.selectedKey, modelData.args)
                    }
                    KButton { theme: win.theme; implicitHeight: 32; quiet: true; iconName: "external-link"; onClicked: app.openUrl(modelData.url) }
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
        radius: win.slate ? 8 : 16
        readonly property color tone: ({ great: "#7bd88f", ok: "#7bd88f", borderline: "#ffcc66", low: "#ff7a6b", no: "#ff7a6b" })[detail.fit.level] || theme.outline
        color: Qt.alpha(tone, 0.08)
        border.width: 1; border.color: Qt.alpha(tone, 0.35)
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
                    color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold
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
                    radius: win.slate ? 8 : 12
                    color: Qt.alpha(theme.onSurface, 0.05)
                    ColumnLayout {
                        id: peerCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                        spacing: 4
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Rectangle { width: 8; height: 8; radius: 4; color: peer.modelData.perf ? "#7bd88f" : "#ffcc66" }
                            Text { text: peer.modelData.gpu; color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight
                                   Layout.maximumWidth: 260 }
                            Text { text: (peer.modelData.match === "same" ? qsTr("your graphics card") : qsTr("a similar card"))
                                         + "  \u00B7  " + peer.modelData.when
                                   color: theme.outline; font.pixelSize: 11; Layout.fillWidth: true; elide: Text.ElideRight }
                            KButton {
                                visible: peer.hasSettings
                                theme: win.theme; implicitHeight: 30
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
                color: theme.outline; font.pixelSize: 10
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
                KButton { theme: win.theme; implicitHeight: 30; text: qsTr("Install in Steam"); iconName: "download"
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
                           color: ({ great: "#7bd88f", ok: "#7bd88f", borderline: "#ffcc66", low: "#ff7a6b" })[modelData.level]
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
                           color: ({ great: "#7bd88f", ok: "#7bd88f", borderline: "#ffcc66", low: "#ff7a6b" })[modelData.level]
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
                        height: 32; radius: win.slate ? 6 : 16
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
            Text { text: qsTr("Your sessions"); color: theme.onSurfaceVariant; font.pixelSize: 14; font.weight: Font.DemiBold }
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
                    width: 132; height: 64; radius: win.slate ? 8 : 12
                    color: theme.surfaceContainerHigh
                    Column {
                        x: 12; y: 10; spacing: 2
                        Text { text: modelData.minutes >= 60 ? Math.floor(modelData.minutes / 60) + " h " + (modelData.minutes % 60 ? modelData.minutes % 60 + " min" : "") : modelData.minutes + " min"
                               color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold }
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
        radius: win.slate ? 8 : 14
        color: theme.surfaceContainerHigh
        ColumnLayout {
            id: abCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 10
            RowLayout {
                spacing: 8
                Icon { name: "gauge"; size: 16; color: theme.primary }
                Text { text: qsTr("Which Proton runs it best?"); color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold; Layout.fillWidth: true }
            }
            // Not testing: pick the other version and how long.
            RowLayout {
                visible: !abBox.t.step
                spacing: 10
                Text { text: qsTr("Compare yours with"); color: theme.onSurfaceVariant; font.pixelSize: 13 }
                KCombo { id: abOther; theme: win.theme; Layout.fillWidth: true; Layout.minimumWidth: 220
                         model: (app.protonVersions || []).filter(v => v.value !== (app.gameOptions(win.selectedKey).proton || app.settingsMap.proton || "")) }
                Text { text: qsTr("for"); color: theme.onSurfaceVariant; font.pixelSize: 13 }
                KCombo { id: abMin; theme: win.theme; Layout.preferredWidth: 110
                         model: [{ label: qsTr("5 min"), value: 5 }, { label: qsTr("10 min"), value: 10 }, { label: qsTr("15 min"), value: 15 }]
                         Component.onCompleted: select(10) }
                KButton { theme: win.theme; primary: true; text: qsTr("Start test"); iconName: "play"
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
                KButton { theme: win.theme; primary: true; text: qsTr("Play"); iconName: "play"; onClicked: { app.uiSound("desk:select"); app.play(win.selectedKey) } }
                KButton { theme: win.theme; text: qsTr("Stop the test"); iconName: "x"; onClicked: app.abStop(win.selectedKey) }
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
                KButton { theme: win.theme; primary: true; visible: !!abBox.t.verdict && !abBox.t.verdict.same
                          text: qsTr("Keep %1").arg(abBox.nm((abBox.t.verdict || {}).keep)); iconName: "check"
                          onClicked: app.abKeep(win.selectedKey, abBox.t.verdict.keep) }
                KButton { theme: win.theme; text: qsTr("Done"); onClicked: app.abStop(win.selectedKey) }
            }
        }
    }
    // How it ran: the sessions MangoHud recorded, and Proton versions side by side.
    ColumnLayout {
        visible: (detail.ran.runs || []).length > 0
        Layout.fillWidth: true
        spacing: 10
        Text { text: qsTr("How it ran"); color: theme.onSurfaceVariant; font.pixelSize: 14; font.weight: Font.DemiBold }
        // The coach: what the sessions say, each with one button (coach.py)
        Repeater {
            model: detail.tips
            Rectangle {
                id: tipCard
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: tipRow.implicitHeight + 24
                radius: 12
                color: Qt.alpha(theme.primary, 0.08)
                border.width: 1; border.color: Qt.alpha(theme.primary, 0.3)
                RowLayout {
                    id: tipRow
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
                    spacing: 12
                    Icon { name: ({ slower: "history", hot: "zap", uneven: "gauge", proton: "sparkles", abtest: "refresh-cw", load: "download" })[tipCard.modelData.id] || "info"
                           size: 18; color: theme.primary; Layout.alignment: Qt.AlignTop }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Text { Layout.fillWidth: true; text: tipCard.modelData.title; color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold; wrapMode: Text.WordWrap }
                        Text { Layout.fillWidth: true; text: tipCard.modelData.detail; color: theme.onSurfaceVariant; font.pixelSize: 12; wrapMode: Text.WordWrap }
                    }
                    KButton {
                        visible: !!tipCard.modelData.action
                        theme: win.theme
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
                    width: 168; height: 84; radius: 12
                    color: theme.surfaceContainerHigh
                    Column {
                        x: 12; y: 10; spacing: 2
                        Row {
                            spacing: 6
                            Text { text: Math.round(modelData.avgFps) + " fps"; color: theme.onSurface; font.pixelSize: 17; font.weight: Font.Bold }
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
            Text {
                readonly property int fresh: detail.notes.filter(n => n.new).length
                text: qsTr("Patch notes and news") + (fresh ? "  \u00B7  " + qsTr("%1 new since you last played").arg(fresh) : "")
                color: theme.onSurfaceVariant; font.pixelSize: 14; font.weight: Font.DemiBold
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
                radius: 12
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
                            Text { id: newNote; anchors.centerIn: parent; text: qsTr("NEW"); color: theme.onPrimary; font.pixelSize: 10; font.weight: Font.Bold }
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
            Text { text: qsTr("Bundles with this game on Steam") + "  \u00B7  " + (detail.bundles.total || 0)
                   color: theme.onSurfaceVariant; font.pixelSize: 14; font.weight: Font.DemiBold; Layout.fillWidth: true }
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
                radius: 10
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
        Text { text: qsTr("More like this in your library"); color: theme.onSurfaceVariant; font.pixelSize: 14; font.weight: Font.DemiBold }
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
                    width: 124; height: 172; radius: 10
                    opacity: modelData.installed ? 1 : 0.7
                    ArtImage { anchors.fill: parent; sources: modelData.covers || []; sourceSize.width: 248 }
                }
                Text { y: 176; width: parent.width; text: modelData.title; color: theme.onSurfaceVariant; font.pixelSize: 11; elide: Text.ElideRight }
                Rectangle { visible: modelData.unplayed; x: 6; y: 6; height: 20; radius: 10; width: newT.implicitWidth + 14; color: "#cc000000"
                            Text { id: newT; anchors.centerIn: parent; text: qsTr("Not played"); color: "white"; font.pixelSize: 10 } }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: { win.select(modelData.key); detail.opened() } }
            }
        }
    }
    Item { Layout.preferredHeight: 20 }
    }
    }
    // The trailer with sound (TrailerPlayer.qml), built the first time it is asked for
    Loader { id: trailerLoader; active: false; source: "TrailerPlayer.qml"; onLoaded: item.theme = Qt.binding(() => win.theme) }
}
