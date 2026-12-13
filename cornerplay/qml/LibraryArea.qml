import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs
import "protondb.js" as ProtonDB

// The library: the toolbar, the banner game, Continue playing, and the grid, list or shelves.
ColumnLayout {
    // Main.qml reaches these through its own grid, search and welcome.
    readonly property Item gridView: grid
    readonly property Item searchField: search
    readonly property Item welcomeCard: welcome
    Layout.fillWidth: true
    Layout.fillHeight: true
    spacing: 0

    // Ambient light: the banner game's art, blurred and faint, behind the top of the page.
    // A zero-height item drawn first, so it sits under the toolbar and the grid.
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: 0
        z: -1
        // Slate keeps the page a flat near-black: no warm haze from the game's art.
        visible: !app.light && !win.slate && GraphicsInfo.api !== GraphicsInfo.Software && !!win.heroInfo.key
        Rectangle {  // over the wallpaper backdrop, the art fades out by transparency
            id: ambientFade
            width: parent.width; height: 620
            visible: false
            layer.enabled: true
            gradient: Gradient {
                GradientStop { position: 0.0; color: "white" }
                GradientStop { position: 0.55; color: Qt.alpha("white", 0.6) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
        Item {
            width: parent.width
            height: 620
            clip: true  // the blur spreads past its box, under the fade that hides the bottom
            layer.enabled: win.backdropOn
            layer.effect: MultiEffect { maskEnabled: true; maskSource: ambientFade; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
            ArtImage {
                id: ambientArt
                anchors.fill: parent
                sources: win.heroInfo.heroes || win.heroInfo.covers || []
                sourceSize.width: 480
                visible: false
            }
            MultiEffect {
                anchors.fill: parent
                source: ambientArt
                blurEnabled: true; blur: 1.0; blurMax: 64
                saturation: 0.3
                opacity: ambientArt.status === Image.Ready ? 0.32 : 0
                Behavior on opacity { NumberAnimation { duration: 800 } }
            }
            Rectangle {
                anchors.fill: parent
                // Over the wallpaper backdrop it fades out instead of to the solid background.
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.alpha(theme.background, 0.25) }
                    GradientStop { position: 1.0; color: win.backdropOn ? "transparent" : theme.background }
                }
            }
        }
    }

    RowLayout {
        Layout.margins: 20
        Layout.bottomMargin: win.lkSearch ? 4 : 8
        spacing: 12
        Item { visible: win.lkSearch; Layout.fillWidth: true }  // Look > Floating search: the pill sits in the middle
        KField {
            id: search
            theme: win.theme
            pill: win.lkSearch
            implicitHeight: win.lkSearch ? 44 : 38
            Layout.fillWidth: true
            Layout.maximumWidth: win.lkSearch ? 600 : 460
            iconName: "search"
            placeholderText: qsTr("Search your games  (Ctrl+F)")
            onTextChanged: library.search = text
            Keys.onDownPressed: grid.forceActiveFocus()
            Keys.onEscapePressed: { text = ""; grid.forceActiveFocus() }
        }
        // How many games, when it tells you something (a search, a filter, a store or a list).
        Text {
            // (Not "0 games" on the Humble page, where the shop window is what there is to see.)
            visible: (!!library.search || ((library && library.tags) || []).length > 0 || library.installedOnly || !!library.storeFilter || !!library.shelf)
                     && !(grid.count === 0 && library.storeFilter === "humble" && !library.search)
            text: grid.count + (grid.count === 1 ? qsTr(" game") : qsTr(" games"))
            color: theme.onSurfaceVariant
            font.pixelSize: 13
        }
        Item { Layout.fillWidth: true }
        // Filters: the chip row shows while this is on, or while a filter is set.
        TopButton {
            icon: "filter"; tip: qsTr("Filters")
            label: win.topLabels ? qsTr("Filters") : ""
            badge: ((library && library.tags) || []).length
            on: win.showFilters || ((library && library.tags) || []).length > 0
            onPicked: win.showFilters = !win.showFilters
        }
        // View: covers or list, sort, cover size.
        TopButton {
            id: viewButton
            icon: ({ list: "list", logos: "tv", boxes: "library", shelves: "bookmark" })[app.settingsMap.view] || "layout-grid"; tip: qsTr("View")
            label: win.topLabels ? qsTr("View") : ""
            onPicked: viewMenu.opened ? viewMenu.close() : viewMenu.open()
            Popup {
                id: viewMenu
                onVisibleChanged: win.notePopup(viewMenu, visible)
                y: parent.height + 6
                x: parent.width - width
                width: 270
                padding: 14
                background: Rectangle { radius: 14; color: theme.surfaceContainerHigh; border.width: 1; border.color: theme.outlineVariant }
                contentItem: ColumnLayout {
                    spacing: 10
                    Text { text: qsTr("Show as"); color: theme.outline; font.pixelSize: 11; font.weight: Font.DemiBold }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: [{ v: "grid", i: "layout-grid", t: qsTr("Covers") }, { v: "logos", i: "tv", t: qsTr("Logos") },
                                    { v: "boxes", i: "library", t: qsTr("Boxes") }, { v: "shelves", i: "bookmark", t: qsTr("Shelves") },
                                    { v: "list", i: "list", t: qsTr("List") }]
                            Chip2 { required property var modelData; label: modelData.t; icon: modelData.i
                                    on: (app.settingsMap.view || "grid") === modelData.v; onPicked: app.setSetting("view", modelData.v) }
                        }
                    }
                    Text { text: qsTr("Sort by"); color: theme.outline; font.pixelSize: 11; font.weight: Font.DemiBold }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: [{ v: "name", t: qsTr("Name") }, { v: "recent", t: qsTr("Recently played") }, { v: "playtime", t: qsTr("Most played") },
                                    { v: "rating", t: qsTr("My rating") }, { v: "size", t: qsTr("Size") }]
                            Chip2 { required property var modelData; label: modelData.t
                                    on: library.sortMode === modelData.v; onPicked: library.sortMode = modelData.v }
                        }
                    }
                    Text { visible: ["list", "shelves"].indexOf(app.settingsMap.view || "grid") === -1; text: qsTr("Cover size"); color: theme.outline; font.pixelSize: 11; font.weight: Font.DemiBold }
                    KSlider { visible: ["list", "shelves"].indexOf(app.settingsMap.view || "grid") === -1; theme: win.theme; Layout.fillWidth: true; unit: " px"
                              from: 130; to: 320; stepSize: 2; value: app.settingsMap.card_size
                              onMoved: app.setSetting("card_size", value) }
                }
            }
        }
        TopButton { icon: "plus"; tip: qsTr("Add a game"); label: win.topLabels ? qsTr("Add") : ""; onPicked: win.need(addBoxLoader).show() }
        // Refresh: Cornerplay refreshes on its own at start and when you come back to it.
        // Labelled like the buttons beside it, and its tooltip says how long ago it last refreshed.
        Rectangle {
            id: rfButton
            property real hoveredAt: 0  // the time the pointer arrived, for "2 min ago" (a tooltip doesn't tick)
            readonly property string ago: {
                const t = app.refreshedAt
                if (!t || !hoveredAt) return ""
                const m = Math.floor((hoveredAt - t) / 60000)
                return m < 1 ? qsTr("just now") : m < 60 ? qsTr("%1 min ago").arg(m) : qsTr("%1 h ago").arg(Math.floor(m / 60))
            }
            implicitWidth: rfLabel.visible ? rfRow.implicitWidth + 22 : 38
            width: implicitWidth; height: 38; radius: 19
            color: rfHover.hovered ? theme.surfaceContainerHigh : "transparent"
            Row {
                id: rfRow
                anchors.centerIn: parent
                spacing: 8
                Item {
                    width: 24; height: 24; anchors.verticalCenter: parent.verticalCenter
                    Rectangle { visible: win.slate; anchors.fill: parent; radius: 7; color: win.navColour("refresh-cw") }
                    Icon {
                        id: rfIcon
                        anchors.centerIn: parent; name: "refresh-cw"; size: win.slate ? 14 : 17; color: win.slate ? "white" : theme.onSurfaceVariant
                        RotationAnimation on rotation { running: app.refreshing && !app.still; from: 0; to: 360; duration: 1100; loops: Animation.Infinite
                                                        onRunningChanged: if (!running) rfIcon.rotation = 0 }
                    }
                }
                Text { id: rfLabel; visible: win.topLabels; anchors.verticalCenter: parent.verticalCenter
                       text: app.refreshing ? qsTr("Refreshing…") : qsTr("Refresh"); color: theme.onSurface; font.pixelSize: 13 }
            }
            HoverHandler { id: rfHover; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) rfButton.hoveredAt = Date.now() }
            TapHandler { enabled: !app.refreshing; onTapped: app.refresh("", true) }
            ToolTip.visible: rfHover.hovered; ToolTip.delay: 300
            ToolTip.text: app.refreshing ? qsTr("Refreshing every store…")
                          : qsTr("Refresh every store (Ctrl+R)") + (ago ? "\n" + qsTr("Last refreshed %1").arg(ago) : "")
        }
    }

    // Look > Floating search: quick filters under the pill, one tap each.
    Flow {
        visible: win.lkSearch
        Layout.alignment: Qt.AlignHCenter
        Layout.bottomMargin: 10
        spacing: 8
        Repeater {
            model: [
                { t: qsTr("Favourites"), i: "star", on: library.shelf === "fav", run: () => { library.installedOnly = false; library.shelf = library.shelf === "fav" ? "" : "fav" } },
                { t: qsTr("Not played yet"), i: "sparkles", tag: "unplayed" },
                { t: qsTr("Play together"), i: "users", tag: "couch" },
                { t: qsTr("Controller"), i: "gamepad-2", tag: "controller" }
            ]
            Rectangle {
                id: qchip
                required property var modelData
                readonly property var tags: (library && library.tags) || []
                readonly property bool on: modelData.tag ? tags.indexOf(modelData.tag) !== -1 : !!modelData.on
                height: 32; radius: 16
                width: qrow.implicitWidth + 26
                color: on ? Qt.alpha(theme.primary, 0.22) : qHover.hovered ? Qt.alpha(theme.surfaceContainerHigh, 0.95) : Qt.alpha(theme.surfaceContainerHigh, 0.6)
                border.width: 1; border.color: on ? theme.primary : Qt.alpha(theme.onSurface, 0.08)
                Behavior on color { ColorAnimation { duration: 120 } }
                Row { id: qrow; anchors.centerIn: parent; spacing: 6
                      Icon { anchors.verticalCenter: parent.verticalCenter; name: qchip.modelData.i; size: 14; color: qchip.on ? theme.primary : theme.onSurfaceVariant }
                      Text { anchors.verticalCenter: parent.verticalCenter; text: qchip.modelData.t; color: theme.onSurface; font.pixelSize: 12; font.weight: Font.DemiBold } }
                HoverHandler { id: qHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: {
                    if (qchip.modelData.run) { qchip.modelData.run(); return }
                    const t = qchip.tags.slice(), i = t.indexOf(qchip.modelData.tag)
                    if (i === -1) t.push(qchip.modelData.tag); else t.splice(i, 1)
                    library.tags = t
                } }
            }
        }
    }
    // A hairline under the toolbar once the library has scrolled.
    Rectangle {
        Layout.fillWidth: true
        Layout.leftMargin: 20; Layout.rightMargin: 20
        Layout.preferredHeight: 1
        color: theme.outlineVariant
        opacity: grid.contentY > grid.originY + 4 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
    }

    // Filter chips: pick several; a genre from the details fetched so far.
    Flow {
        id: chips
        visible: win.showFilters || ((library && library.tags) || []).length > 0
        Layout.fillWidth: true
        Layout.leftMargin: 20; Layout.rightMargin: 20; Layout.bottomMargin: 8
        spacing: 6
        property var genres: []
        Connections { target: app; function onDetailsGrew() { chips.genres = app.genreList().slice(0, 14) } }
        Component.onCompleted: genres = app.genreList().slice(0, 14)
        function toggle(tag) {
            const t = ((library && library.tags) || []).slice()
            const i = t.indexOf(tag)
            if (i === -1) t.push(tag); else t.splice(i, 1)
            library.tags = t
        }
        Repeater {
            model: [{ t: "unplayed", l: qsTr("Never played"), i: "sparkles" }, { t: "linux", l: qsTr("Linux version"), i: "" },
                    { t: "controller", l: qsTr("Full controller support"), i: "gamepad-2" }, { t: "couch", l: qsTr("Play together (same screen)"), i: "user-round" }, { t: "protondb", l: qsTr("Runs well (ProtonDB Gold+)"), i: "check" },
                    { t: "dupes", l: qsTr("Owned on 2+ stores"), i: "copy" }, { t: "dlc", l: qsTr("Has DLC to get"), i: "puzzle" }]
            Chip2 { required property var modelData; label: modelData.l; icon: modelData.i
                    on: ((library && library.tags) || []).indexOf(modelData.t) !== -1; onPicked: chips.toggle(modelData.t) }
        }
        Repeater {
            model: chips.genres
            Chip2 { required property string modelData; label: modelData
                    on: ((library && library.tags) || []).indexOf("genre:" + modelData) !== -1; onPicked: chips.toggle("genre:" + modelData) }
        }
        Chip2 { visible: ((library && library.tags) || []).length > 0; label: qsTr("Clear filters"); icon: "x"; onPicked: library.tags = [] }
        Chip2 { visible: ((library && library.tags) || []).length > 0 && !win.smartActive; label: qsTr("Save as a list"); icon: "bookmark"
                onPicked: win.need(smartNameLoader).ask() }
    }
    Text {
        Layout.leftMargin: 22; Layout.bottomMargin: 6
        readonly property var free: library.search ? app.epicFreeAll.filter(g => g.title.toLowerCase().indexOf(library.search) !== -1) : []
        visible: free.length > 0
        text: qsTr("Also free on Epic right now: ") + free.map(g => g.title).join(", ")
        color: theme.primary; font.pixelSize: 12
    }

    // A game started from Cornerplay is running: how long, and a way out when it hangs.
    Repeater {
        model: app.nowPlaying
        Rectangle {
            required property var modelData
            Layout.fillWidth: true
            Layout.leftMargin: 20; Layout.rightMargin: 20; Layout.bottomMargin: 8
            height: 52; radius: 14
            color: theme.surfaceContainerHigh
            border.width: 1; border.color: theme.primary
            property int now: Date.now() / 1000
            Timer { interval: 15000; running: true; repeat: true; onTriggered: parent.now = Date.now() / 1000 }
            RowLayout {
                anchors { fill: parent; leftMargin: 16; rightMargin: 8 }
                spacing: 10
                Icon { name: "play"; size: 16; color: theme.primary }
                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    readonly property int mins: Math.max(0, Math.floor((parent.parent.now - modelData.since) / 60))
                    text: qsTr("Playing ") + modelData.title + "  ·  " + (mins >= 60 ? Math.floor(mins / 60) + " h " + (mins % 60) + qsTr(" min") : mins + qsTr(" min"))
                    color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold
                }
                KButton { theme: win.theme; text: qsTr("Quit game"); iconName: "x"; onClicked: app.quitGame(modelData.key, false) }
                KButton { theme: win.theme; danger: true; text: qsTr("Force close"); onClicked: app.quitGame(modelData.key, true) }
            }
        }
    }

    // The Flatpak's first start on a PC where the regular install was used: offer to bring
    // its library, settings and sign-ins over (the sandbox cannot see them by itself).
    Rectangle {
        Layout.fillWidth: true
        Layout.leftMargin: 20; Layout.rightMargin: 20; Layout.bottomMargin: 8
        visible: !!app.hostImport.offer || !!app.hostImport.busy
        height: 52; radius: 14
        color: theme.primaryContainer
        RowLayout {
            anchors { fill: parent; leftMargin: 16; rightMargin: 8 }
            spacing: 10
            Icon { name: "download"; size: 18; color: theme.onPrimaryContainer }
            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: app.hostImport.busy ? qsTr("Bringing over your library…")
                      : qsTr("Cornerplay is also installed outside Flatpak. Bring over its library, settings and sign-ins?")
                color: theme.onPrimaryContainer; font.pixelSize: 14; font.weight: Font.DemiBold
            }
            KButton { theme: win.theme; primary: true; visible: !app.hostImport.busy; text: qsTr("Bring over")
                      iconName: "download"; onClicked: app.importFromHost() }
            KButton { theme: win.theme; visible: !app.hostImport.busy; text: qsTr("Not now"); onClicked: app.dismissHostImport() }
        }
    }

    // A newer Cornerplay is out (installed copies only; checked once a day).
    Rectangle {
        Layout.fillWidth: true
        Layout.leftMargin: 20; Layout.rightMargin: 20; Layout.bottomMargin: 8
        visible: !!app.appUpdate.version
        height: 52; radius: 14
        color: theme.primaryContainer
        RowLayout {
            anchors { fill: parent; leftMargin: 16; rightMargin: 8 }
            spacing: 10
            Icon { name: app.appUpdate.installed ? "check" : "gift"; size: 18; color: theme.onPrimaryContainer }
            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: app.appUpdate.installed ? qsTr("Cornerplay ") + app.appUpdate.version + qsTr(" is installed. Restart to use it.")
                      : app.appUpdate.busy ? qsTr("Updating to Cornerplay %1…").arg(app.appUpdate.version)
                      : app.appUpdate.kind === "git" ? qsTr("Cornerplay %1 has %2 new change(s) on GitHub.").arg(app.appUpdate.version).arg(app.appUpdate.behind)
                      : qsTr("Cornerplay %1 is out.").arg(app.appUpdate.version)
                color: theme.onPrimaryContainer; font.pixelSize: 14; font.weight: Font.DemiBold
            }
            KButton { theme: win.theme; visible: !app.appUpdate.installed && !app.appUpdate.busy; text: qsTr("What's new"); onClicked: app.openUrl(app.appUpdate.url) }
            KButton { theme: win.theme; primary: true; visible: !app.appUpdate.busy
                      text: app.appUpdate.installed ? qsTr("Restart") : qsTr("Update")
                      iconName: app.appUpdate.installed ? "refresh-cw" : "download"
                      onClicked: app.appUpdate.installed ? app.restartApp() : app.installUpdate() }
            KButton { theme: win.theme; visible: !app.appUpdate.busy; iconName: "x"; text: ""; onClicked: app.dismissUpdate() }
        }
    }

    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true

        // A soft glow in the colour of the game under the pointer.
        Rectangle {
            id: glowRect
            anchors.fill: parent
            visible: !app.light
            property color glow: win.hoverAccent || "transparent"
            Behavior on glow { ColorAnimation { duration: 500 } }
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.alpha(glowRect.glow, 0.10) }
                GradientStop { position: 0.6; color: Qt.alpha(glowRect.glow, 0.03) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
        // Changing store or list: the covers slide in and fade, rather than snapping.
        Connections {
            target: library
            function onFilterChanged() { if (!app.light && !library.search) gridSwap.restart() }
        }
        ParallelAnimation {
            id: gridSwap
            NumberAnimation { target: grid; property: "opacity"; from: 0.2; to: 1; duration: 260; easing.type: Easing.OutCubic }
            NumberAnimation { target: gridSlide; property: "y"; from: 22; to: 0; duration: 300; easing.type: Easing.OutCubic }
        }
        // A to Z down the right side, for a big library sorted by name (as TV mode has):
        // only letters that have games, the one you are at lit, a click scrolls there.
        Column {
            id: azStrip
            objectName: "azStrip"
            z: 5
            // available: room is kept for it (steady, so the covers never reflow while scrolling);
            // shown only once the covers fill the view (Home's banner and rows scroll above them)
            readonly property bool available: grid.visible && library.sortMode === "name" && grid.count > win.azMin && !library.search && letters.length > 2
            // The lane the covers leave it, set a moment after available: reading grid.count can build
            // covers on the spot, their width reads the lane, and a lane read straight from
            // available looped ("Binding loop detected for property available").
            property bool room: false
            onAvailableChanged: Qt.callLater(() => { azStrip.room = azStrip.available })
            property bool inGames: false
            visible: available
            opacity: inGames ? 1 : 0
            enabled: inGames
            Behavior on opacity { NumberAnimation { duration: 160 } }
            anchors { right: grid.right; rightMargin: 3; verticalCenter: parent.verticalCenter }
            property var letters: []
            property string at: ""
            readonly property real step: Math.min(22, Math.max(12, (parent.height - 40) / Math.max(1, letters.length)))
            function initial(i) { const t = (app.game(library.keyAt(i)).title || "").trim().toUpperCase(); return /^[A-Z]/.test(t) ? t[0] : "#" }
            function scan() {
                const seen = []
                for (let i = 0; i < grid.count; i++) { const l = initial(i); if (seen[seen.length - 1] !== l) seen.push(l) }
                letters = seen
                follow()
            }
            function follow() {
                if (!available) return
                const i = grid.indexAt(grid.width / 2, grid.contentY + grid.height / 3)
                inGames = i >= 0
                if (i >= 0) at = initial(i)
            }
            function jump(letter) {
                for (let i = 0; i < grid.count; i++) if (initial(i) === letter) {
                    grid.positionViewAtIndex(i, GridView.Beginning); grid.currentIndex = i; at = letter; return }
            }
            Timer { id: azScan; interval: 300; onTriggered: azStrip.scan() }
            Connections { target: library; function onFilterChanged() { azScan.restart() } }
            Connections { target: grid; function onCountChanged() { azScan.restart() } function onContentYChanged() { azStrip.follow() } }
            Component.onCompleted: { azScan.restart(); room = available }
            Repeater {
                model: azStrip.letters
                Text {
                    required property string modelData
                    readonly property bool on: azStrip.at === modelData
                    width: 18; height: azStrip.step
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    text: modelData
                    color: on ? theme.primary : azHover.hovered ? theme.onSurface : theme.onSurfaceVariant
                    opacity: on || azHover.hovered ? 1 : 0.6
                    font.family: win.slate ? app.titleFamily : Qt.application.font.family
                    font.pixelSize: Math.min(on ? 14 : 12, azStrip.step * 0.8)
                    font.weight: on ? Font.Bold : Font.DemiBold
                    HoverHandler { id: azHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: azStrip.jump(parent.modelData) }
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Jump to %1").arg(modelData)
                }
            }
        }
        GridView {
            id: grid
            objectName: "libraryGrid"
            transform: Translate { id: gridSlide }
            visible: ["grid", "logos", "boxes"].indexOf(win.libView) !== -1
            readonly property string cardStyle: ({ logos: "logo", boxes: "box" })[win.libView] || "cover"
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12  // KScrollBar widens this once for its lane (an assignment: no binding here)
            clip: true
            focus: true
            model: library
            readonly property real azRoom: azStrip.room ? 24 : 0  // the A to Z strip's lane, inside the grid
            readonly property int columns: Math.max(2,
                                                    Math.floor((width - azRoom) / (app.settingsMap.card_size * (cardStyle === "logo" ? 1.8 : 1))))
            property int hoverIndex: -1
            // Only show the keyboard selection once the keys (or a controller) are used.
            property bool keyed: false
            Keys.onPressed: (event) => { keyed = true; event.accepted = false }
            cellWidth: Math.floor((width - azRoom) / columns)
            cellHeight: cardStyle === "logo" ? Math.round(cellWidth * 0.52) : Math.round(cellWidth * 1.46) + (cardStyle === "box" ? 18 : 0)
                        + (win.richCovers && cardStyle === "cover" ? 46 : 0)
            // Look > Motion: covers made in this window come in one after another (the first
            // load, a new store or list); covers scrolled into view later just appear.
            property double waveUntil: 0
            function wave() { if (win.motion) waveUntil = Date.now() + 900 }
            Connections { target: library; function onFilterChanged() { grid.wave(); if (win.motion) libGlide.restart() } }
            Component.onCompleted: wave()
            ParallelAnimation {
                id: libGlide
                NumberAnimation { target: grid; property: "opacity"; from: 0.25; to: 1; duration: 320; easing.type: Easing.OutCubic }
            }
            cacheBuffer: app.light ? 0 : cellHeight * 2
            // The hover card belongs to the cover under the pointer: it goes when the grid
            // scrolls, is searched or filtered, or the view changes.
            function dropPreview() { previewTimer.stop(); preview.visible = false; expandCard.hide() }
            onCountChanged: dropPreview()
            // Only a real scroll: the banner or the rows above growing or shrinking also move
            // contentY (and originY with it), and took the card away as soon as it showed.
            property real scrolledTo: 0
            onContentYChanged: {
                const at = contentY - originY
                if (preview.visible && Math.abs(at - scrolledTo) > 2) dropPreview()
                scrolledTo = at
            }
            onVisibleChanged: dropPreview()
            keyNavigationEnabled: true
            // Follow the selection only when it moves (keys, controller). Following it always made
            // a short window open scrolled past the banner to keep the first card in view.
            highlightFollowsCurrentItem: false
            onCurrentIndexChanged: {
                if (!activeFocus) return
                keyed = true
                if (currentIndex <= 0) positionViewAtBeginning()
                else positionViewAtIndex(currentIndex, GridView.Contain)
            }
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: KScrollBar { }
            // No populate transition: GridView never moves covers that are still in it, so a
            // window resized right after it opens (tiling compositors do that) kept the first
            // covers at their old places, overlapping the rest. Covers that arrive later still
            // fade in through add.
            // Filters and searches: covers fade in and slide to their new places.
            add: Transition {
                enabled: !app.light
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 220 }
                NumberAnimation { property: "scale"; from: 0.92; to: 1; duration: 220; easing.type: Easing.OutCubic }
            }
            displaced: Transition {
                enabled: !app.light
                NumberAnimation { properties: "x,y"; duration: 240; easing.type: Easing.OutCubic }
            }
            // Hero banner for the last game you played, then the rest of "Continue playing".
            // Part of the grid's header, so it scrolls away with the library.
            // Home (the last game you played, then the rest of "Continue playing") and, on the
            // Humble Bundle page, Humble's shop window: part of the header, so they scroll away.
            header: Column {
                width: grid.width
                // Look > Big titles: a greeting for the time of day. Look > Welcome back: the
                // greeting, then the game you were last in, when and how far (its banner below has Resume).
                readonly property bool homeTop: !library.search && !library.storeFilter && !library.shelf && !library.showHidden
                readonly property var lastGame: app.settingsMap.look_welcome && homeTop && app.recentGames.length
                                                ? app.game(app.recentGames[0].key) : ({})
                readonly property string hello: { const h = new Date().getHours(); return h < 5 ? qsTr("Good night") : h < 12 ? qsTr("Good morning") : h < 18 ? qsTr("Good afternoon") : qsTr("Good evening") }
                Text {
                    visible: win.bigTitles && parent.homeTop && !parent.lastGame.key
                    x: 10; bottomPadding: 14; topPadding: 6
                    text: parent.hello
                    color: theme.onSurface
                    font.pixelSize: 34; font.weight: Font.Bold; font.family: app.titleFamily
                }
                RowLayout {
                    id: welcome
                    readonly property var g: parent.lastGame
                    visible: !!g.key
                    x: 10; width: parent.width - 20
                    spacing: 18
                    Column {
                        Layout.fillWidth: true
                        topPadding: 6; bottomPadding: 16; spacing: 4
                        Text {
                            text: qsTr("%1, welcome back").arg(welcome.parent.hello)
                            color: theme.onSurface
                            font.pixelSize: win.bigTitles ? 34 : 26; font.weight: Font.Bold; font.family: app.titleFamily
                        }
                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            textFormat: Text.StyledText
                            color: theme.onSurfaceVariant; font.pixelSize: 15
                            linkColor: theme.primary
                            onLinkActivated: link => { if (link === "dl") win.need(downloadsBoxLoader).open() }
                            HoverHandler { cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
                            text: {
                                const g = welcome.g
                                if (!g.key) return ""
                                const esc = t => (t || "").replace(/&/g, "&amp;").replace(/</g, "&lt;")
                                // What's new comes first (the banner under this already says where you were):
                                // what's downloading, and the updates waiting.
                                const news = []
                                const dls = app.downloads || []
                                const run = dls.find(d => d.state === "running")
                                if (run) news.push("<a href='dl'>" + (run.kind === "update" ? qsTr("Updating <b>%1</b>") : qsTr("Downloading <b>%1</b>")).arg(esc(run.title))
                                                   + (run.progress >= 0 ? " " + Math.floor(run.progress) + "%" : "") + "</a>"
                                                   + (dls.length > 1 ? " " + qsTr("(+%1 waiting)").arg(dls.length - 1) : ""))
                                if (app.updateCount > 0) news.push((app.updateCount === 1 ? qsTr("1 update ready") : qsTr("%1 updates ready").arg(app.updateCount)))
                                if (news.length) return news.join(" · ")
                                const parts = [qsTr("You were in <b>%1</b>").arg(esc(g.title))]
                                const when = app.playedText(0, g.lastPlayed || 0)
                                if (when) parts.push(when.replace(/^Last played /i, ""))
                                if (g.achieved > 0) parts.push(qsTr("%1% of achievements").arg(Math.round(g.achieved * 100)))
                                return parts.join(" · ")
                            }
                        }
                    }
                }
                Column {
                    width: grid.width
                    readonly property bool shown: app.recentGames.length > 0 && !library.search
                                                  && !library.storeFilter && !library.showHidden && !library.shelf
                    visible: shown
                    height: shown ? implicitHeight : 0
                    // The banner fills in after the grid; stay at the top instead of keeping game 1 in place.
                    onHeightChanged: if (grid.currentIndex <= 0) Qt.callLater(grid.positionViewAtBeginning)
                    topPadding: 4
                    bottomPadding: 20
                    spacing: 24

                    // The banner folded away: one slim line to bring it back.
                    RowLayout {
                        visible: win.homeFolded("banner")
                        x: 8; width: parent.width - 16
                        Text { text: qsTr("Back in your corner: ") + (win.heroInfo.title || ""); color: theme.onSurfaceVariant; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                        Icon { name: "chevron-down"; size: 16; color: theme.onSurfaceVariant
                               TapHandler { onTapped: win.toggleHome("banner") }
                               HoverHandler { cursorShape: Qt.PointingHandCursor } }
                    }
                    Item {
                        id: hero
                        visible: !win.homeFolded("banner")
                        property var info: win.heroInfo
                        property var game: info.key ? app.game(info.key) : ({})
                        property string accent: info.key ? app.gameColour(info.key) : ""
                        readonly property var tint: win.slate && !app.settingsMap.slate_game_accent ? win.theme : win.tinted(accent)  // Slate: one accent everywhere, unless asked
                        onInfoChanged: { accent = info.key ? app.gameColour(info.key) : ""; heroFade.restart() }
                        // Cross-fade to the next game.
                        ParallelAnimation {
                            id: heroFade
                            NumberAnimation { target: heroArt; property: "opacity"; from: app.still ? 1 : 0.15; to: 1; duration: 600; easing.type: Easing.OutCubic }
                            NumberAnimation { target: heroContent; property: "opacity"; from: app.still ? 1 : 0; to: 1; duration: 450; easing.type: Easing.OutCubic }
                        }
                        HoverHandler { onHoveredChanged: win.heroPaused = hovered }
                        Connections {
                            target: app
                            function onGameChanged(key) { if (!key || key === hero.info.key) hero.game = app.game(hero.info.key) }
                            function onGameColourReady(key, colour) { if (key === hero.info.key) hero.accent = colour }
                        }
                        x: 8
                        width: parent.width - 16
                        // A short window (a laptop) keeps the banner low, so the library still shows under it.
                        // About a quarter of the window, so a full row of covers shows under it.
                        height: win.showcase || win.slate ? Math.round(Math.max(240, Math.min(win.slate ? 360 : 420, width * 0.30, win.height * 0.40)))
                                             : Math.round(Math.max(180, Math.min(290, width * 0.22, win.height * 0.27)))
                        Behavior on height { enabled: !app.still; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

                        Item {
                            id: heroArt
                            anchors.fill: parent
                            layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
                            layer.effect: MultiEffect { maskEnabled: true; maskSource: heroMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }

                            Rectangle { anchors.fill: parent; color: theme.surfaceContainerHigh }
                            // No wide art: the cover, blurred, fills the banner.
                            ArtImage {
                                id: heroCover
                                anchors.fill: parent
                                sources: heroWide.status === Image.Ready ? [] : (hero.info.covers || [])
                                sourceSize.width: 320
                                visible: app.light && status === Image.Ready
                                opacity: 0.45
                            }
                            MultiEffect {
                                anchors.fill: parent
                                source: heroCover
                                visible: !app.light && heroCover.status === Image.Ready && heroWide.status !== Image.Ready
                                blurEnabled: true; blur: 1.0; blurMax: 64
                                saturation: 0.2
                                opacity: 0.7
                            }
                            ArtImage {
                                id: heroWide
                                anchors.fill: parent
                                sources: hero.info.heroes || []
                                horizontalAlignment: Image.AlignRight
                                sourceSize.width: Math.min(3840, Math.max(640, Math.ceil(width * app.dpr / 40) * 40))
                                opacity: status === Image.Ready ? 1 : 0
                                Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 350 } }
                                // Showcase: the art drifts and slowly comes closer, then back (Ken Burns).
                                transformOrigin: Item.Right
                                SequentialAnimation on scale {
                                    running: win.showcase && !app.still && !win.tv && win.active
                                    loops: Animation.Infinite
                                    NumberAnimation { from: 1.0; to: 1.09; duration: 22000; easing.type: Easing.InOutSine }
                                    NumberAnimation { from: 1.09; to: 1.0; duration: 22000; easing.type: Easing.InOutSine }
                                }
                            }
                            // Shade the left side so the text always reads, whatever the art.
                            Rectangle {
                                anchors.fill: parent
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0.0; color: Qt.alpha(theme.background, 0.94) }
                                    GradientStop { position: 0.45; color: Qt.alpha(theme.background, 0.72) }
                                    GradientStop { position: 0.8; color: Qt.alpha(theme.background, 0.08) }
                                }
                            }
                            Rectangle {
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                height: parent.height * 0.4
                                gradient: Gradient {
                                    GradientStop { position: 0; color: "transparent" }
                                    GradientStop { position: 1; color: Qt.alpha(theme.background, 0.55) }
                                }
                            }
                        }
                        Rectangle { id: heroMask; anchors.fill: parent; radius: win.slate ? 8 : 18; layer.enabled: true; visible: false }
                        Rectangle {  // fold the banner away
                            z: 2  // above the cover, which starts close to this corner
                            anchors { left: parent.left; top: parent.top; margins: 12 }
                            width: 28; height: 28; radius: 14
                            color: Qt.alpha("black", foldHover.hovered ? 0.6 : 0.35)
                            opacity: heroHover.hovered ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: 150 } }
                            Icon { anchors.centerIn: parent; name: "chevron-up"; size: 16; color: "white" }
                            HoverHandler { id: foldHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: win.toggleHome("banner") }
                        }
                        HoverHandler { id: heroHover }
                        Rectangle {
                            anchors.fill: parent; radius: win.slate ? 8 : 18; color: "transparent"
                            border.width: 1; border.color: theme.dark === false ? Qt.alpha("black", 0.08) : Qt.alpha("white", 0.07)
                        }
                        // Dots: which of the recent games is showing; click one to jump to it.
                        Row {
                            visible: win.heroCount > 1
                            anchors { right: parent.right; bottom: parent.bottom; rightMargin: 60; bottomMargin: 18 }
                            spacing: 6
                            Repeater {
                                model: win.heroCount
                                Rectangle {
                                    required property int index
                                    readonly property bool on: index === win.heroAt % win.heroCount
                                    width: on ? 22 : 8; height: 8; radius: 4
                                    color: on ? hero.tint.primary : Qt.alpha("white", 0.45)
                                    Behavior on width { enabled: !app.still; NumberAnimation { duration: 200 } }
                                    TapHandler { enabled: win.cardsLive; onTapped: win.heroAt = parent.index }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                }
                            }
                        }

                        Row {
                            id: heroContent
                            anchors { left: parent.left; leftMargin: 28; verticalCenter: parent.verticalCenter }
                            spacing: 26
                            Item {
                                id: heroThumbBox
                                width: heroThumb.width; height: heroThumb.height
                                visible: false  // the art behind already shows the game; one picture is enough
                                RectangularShadow {
                                    anchors.fill: parent
                                    visible: !app.light
                                    radius: heroThumb.radius
                                    blur: 28; offset.y: 12
                                    color: Qt.alpha("black", 0.55)
                                }
                            Rectangle {
                                id: heroThumb
                                width: Math.round(hero.height * 0.62); height: Math.round(width * 1.46)
                                radius: 12
                                color: theme.surfaceContainerHighest
                                border.width: 1; border.color: Qt.alpha("white", 0.12)
                                anchors.verticalCenter: parent.verticalCenter
                                RoundedArt {
                                    anchors.fill: parent; anchors.margins: 1
                                    radius: heroThumb.radius - 1
                                    ArtImage {
                                        anchors.fill: parent
                                        sources: hero.info.covers || []
                                        sourceSize.width: Math.min(300, Math.max(120, Math.ceil(width * app.dpr / 40) * 40))
                                    }
                                }
                                Rectangle {  // the frame, over the cover's edge
                                    anchors.fill: parent; radius: heroThumb.radius; color: "transparent"
                                    border.width: 1; border.color: Qt.alpha("white", 0.12)
                                }
                            }
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(560, hero.width - (heroThumbBox.visible ? heroThumb.width + 26 : 0) - 56)
                                spacing: 10
                                LogoTitle {
                                    logos: hero.info.logos || []
                                    title: hero.info.title || ""
                                    color: theme.onSurface
                                    pixelSize: hero.height > 290 ? 38 : 32
                                    logoHeight: Math.round(hero.height * 0.3)
                                    maxWidth: parent.width
                                }
                                Row {
                                    spacing: 8
                                    Rectangle {
                                        height: 24; radius: 12
                                        width: heroStore.implicitWidth + 37
                                        color: Qt.alpha(theme.surfaceContainerHighest, 0.85)
                                        StoreIcon { x: 8; anchors.verticalCenter: parent.verticalCenter; size: 14; store: hero.info.store || ""; color: hero.info.storeColor || "gray" }
                                        Text { id: heroStore; x: 27; anchors.verticalCenter: parent.verticalCenter; text: hero.info.storeName || ""; color: theme.onSurface; font.pixelSize: 12 }
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: app.playedText(hero.game.playtime, hero.game.lastPlayed)
                                        color: theme.onSurfaceVariant
                                        font.pixelSize: 13
                                    }
                                }
                                // Showcase: the facts, as chips.
                                Row {
                                    visible: win.showcase
                                    spacing: 8
                                    Repeater {
                                        model: {
                                            const g = hero.game, out = []
                                            if (g.achieved > 0) out.push({ i: "trophy", t: qsTr("%1% of achievements").arg(Math.round(g.achieved * 100)) })
                                            if (g.protondb) out.push({ i: "check", t: "ProtonDB " + g.protondb.charAt(0).toUpperCase() + g.protondb.slice(1) })
                                            if (g.sizeText) out.push({ i: "hard-drive", t: g.sizeText })
                                            return out
                                        }
                                        Rectangle {
                                            required property var modelData
                                            height: 26; radius: 13
                                            width: chipRow.implicitWidth + 22
                                            color: Qt.alpha(hero.tint.primary, 0.16)
                                            border.width: 1; border.color: Qt.alpha(hero.tint.primary, 0.35)
                                            Row {
                                                id: chipRow
                                                anchors.centerIn: parent
                                                spacing: 6
                                                Icon { anchors.verticalCenter: parent.verticalCenter; name: parent.parent.modelData.i; size: 13; color: hero.tint.primary }
                                                Text { anchors.verticalCenter: parent.verticalCenter; text: parent.parent.modelData.t; color: theme.onSurface; font.pixelSize: 12 }
                                            }
                                        }
                                    }
                                }
                                Item { width: 1; height: 6 }
                                Row {
                                    spacing: 10
                                    KButton {
                                        theme: hero.tint
                                        primary: true
                                        visible: !hero.game.job
                                        // Played on another PC (or uninstalled since): install it from here.
                                        text: hero.game.installed ? qsTr("Resume") : qsTr("Install")
                                        iconName: hero.game.installed ? "play" : "download"
                                        onClicked: {
                                            if (!win.pointerOk()) return
                                            if (hero.game.installed) win.activate(hero.info.key)
                                            else { app.preferCopy(hero.info.key); win.install(hero.info.key) }
                                        }
                                    }
                                    // One strong action; the update and the details stay quiet beside it.
                                    KButton {
                                        theme: hero.tint
                                        quiet: true; ink: "#3fb27f"   // an update's green, as on the cards
                                        visible: !hero.game.job && !!hero.game.update
                                        text: qsTr("Update ready")
                                        iconName: "arrow-up"
                                        onClicked: if (win.pointerOk()) app.update(hero.info.key)
                                    }
                                    Text {
                                        visible: !!hero.game.job
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: hero.game.job === "update" ? qsTr("Updating ") + Math.max(0, Math.floor(hero.game.progress)) + "%" : qsTr("Working…")
                                        color: theme.primary
                                        font.pixelSize: 14; font.weight: Font.DemiBold
                                    }
                                    KButton {
                                        theme: hero.tint
                                        quiet: true
                                        text: qsTr("Details")
                                        onClicked: if (win.pointerOk()) win.select(hero.info.key)
                                    }
                                }
                            }
                        }
                    }

                    // Continue playing (free games, sales and bundles are on the Store page).
                    Column {
                        visible: app.recentGames.length > 1
                        x: 8
                        width: parent.width - 16
                        spacing: 10
                        SectionHead { sid: "continue"; title: qsTr("Continue playing"); folded: qsTr("%1 games").arg(app.recentGames.length - 1) }
                        ListView {
                            id: recentRow
                            visible: !win.homeFolded("continue")
                            width: parent.width
                            height: win.lkWide ? 200 : win.slate ? 96 : 132  // Slate: a slim row, more library in view
                            orientation: ListView.Horizontal
                            spacing: 14
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: app.recentGames.slice(1)
                        delegate: Rectangle {
                            id: recentTile
                            required property var modelData
                            // The tiles share the row: few games get wider tiles, not an empty half-row.
                            readonly property int minW: win.lkWide ? 400 : win.slate ? 230 : 270
                            readonly property int coverW: win.lkWide ? 134 : win.slate ? 64 : 88  // keeps the cover's shape in the slim Slate row
                            readonly property int fits: Math.max(1, Math.floor((recentRow.width + recentRow.spacing) / (minW + recentRow.spacing)))
                            width: Math.max(minW, (recentRow.width - recentRow.spacing * (Math.min(fits, recentRow.count) - 1)) / Math.min(fits, recentRow.count))
                            height: recentRow.height
                            radius: win.lkWide ? 18 : win.slate ? 8 : 14
                            color: theme.surfaceContainerHigh
                            readonly property var g: app.game(modelData.key)
                            scale: recentHover.hovered && !app.still ? 1.02 : 1
                            Behavior on scale { enabled: !app.still; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            // The cover takes the tile's left corners; the border is drawn over it.
                            RoundedArt {
                                anchors.fill: parent
                                radius: recentTile.radius
                                // The game's wide art, faded in behind the text.
                                ArtImage {
                                    id: recentWide
                                    visible: !app.light
                                    anchors.fill: parent
                                    sources: recentTile.modelData.heroes || []
                                    horizontalAlignment: Image.AlignRight
                                    sourceSize.width: 600
                                    opacity: status === Image.Ready ? (win.lkWide ? (recentHover.hovered ? 0.95 : 0.8) : recentHover.hovered ? 0.55 : 0.4) : 0
                                    Behavior on opacity { NumberAnimation { duration: 220 } }
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    visible: recentWide.visible && recentWide.status === Image.Ready
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: win.lkWide ? 0.18 : 0.25; color: win.lkWide ? Qt.alpha(theme.surfaceContainerHigh, 0.92) : theme.surfaceContainerHigh }
                                        GradientStop { position: 0.75; color: Qt.alpha(theme.surfaceContainerHigh, win.lkWide ? 0.25 : 0.55) }
                                        GradientStop { position: 1.0; color: Qt.alpha(theme.surfaceContainerHigh, win.lkWide ? 0.0 : 0.15) }
                                    }
                                }
                                ArtImage {
                                    id: recentCover
                                    width: recentTile.coverW; height: parent.height
                                    sources: recentTile.modelData.covers || []
                                    sourceSize.width: 268
                                }
                            }
                            // How far you are (achievements), as a thin line along the bottom.
                            Rectangle {
                                visible: !win.lkWide && (recentTile.g.achieved || 0) > 0
                                z: 2
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: recentTile.coverW + 16; rightMargin: 14; bottomMargin: 10 }
                                height: 3; radius: 2
                                color: Qt.alpha(theme.onSurface, 0.12)
                                Rectangle { width: parent.width * Math.min(1, recentTile.g.achieved || 0); height: parent.height; radius: 2
                                            color: (recentTile.g.achieved || 0) >= 1 ? "#f2c230" : theme.primary }
                            }
                            Rectangle {
                                anchors.fill: parent; radius: recentTile.radius; color: "transparent"; z: 1
                                border.width: recentHover.hovered ? 2 : 1
                                border.color: recentHover.hovered ? theme.primary
                                              : theme.dark === false ? Qt.alpha("black", 0.08) : Qt.alpha("white", 0.07)
                            }
                            // The tile's empty right side: the hours played and, while pointed at, Play.
                            Item {
                                id: recentSide
                                readonly property real hours: (recentTile.g.playtime || 0) / 3600
                                visible: !win.lkWide && recentTile.width >= 330
                                z: 2
                                anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
                                width: 64; height: 44
                                Column {
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    opacity: recentHover.hovered ? 0 : 1
                                    Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 140 } }
                                    visible: recentSide.hours > 0
                                    Text { anchors.right: parent.right
                                           text: recentSide.hours >= 10 ? Math.round(recentSide.hours) + " h"
                                                 : recentSide.hours >= 1 ? recentSide.hours.toFixed(1).replace(/\.0$/, "") + " h"
                                                 : Math.max(1, Math.round(recentSide.hours * 60)) + " min"
                                           color: theme.onSurface; font.family: app.titleFamily; font.pixelSize: 20; font.weight: Font.Bold }
                                    Text { anchors.right: parent.right; text: qsTr("played"); color: theme.outline; font.pixelSize: 11 }
                                }
                                Rectangle {
                                    id: recentPlay
                                    readonly property bool can: !!recentTile.g.installed && !recentTile.g.job
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    width: 40; height: 40; radius: 20
                                    visible: opacity > 0
                                    opacity: recentHover.hovered && can ? 1 : 0
                                    scale: recentPlayHover.hovered ? 1.08 : 1
                                    Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 140 } }
                                    Behavior on scale { enabled: !app.still; NumberAnimation { duration: 120 } }
                                    color: theme.primary
                                    Accessible.role: Accessible.Button; Accessible.name: qsTr("Play %1").arg(recentTile.modelData.title)
                                    Icon { anchors.centerIn: parent; anchors.horizontalCenterOffset: 1; name: "play"; size: 18; color: theme.onPrimary }
                                    HoverHandler { id: recentPlayHover; cursorShape: Qt.PointingHandCursor }
                                    TapHandler {  // takes the click, so the tile under it doesn't open the game too
                                        enabled: recentPlay.visible
                                        gesturePolicy: TapHandler.WithinBounds
                                        grabPermissions: PointerHandler.CanTakeOverFromAnything
                                        onTapped: if (win.pointerOk()) win.playOrUpdate(recentTile.modelData.key)
                                    }
                                    ToolTip.visible: recentPlayHover.hovered; ToolTip.delay: 400; ToolTip.text: qsTr("Play")
                                }
                            }
                            Column {
                                anchors { left: parent.left; leftMargin: recentTile.coverW + 16; right: parent.right
                                          rightMargin: recentSide.visible ? recentSide.width + 24 : 14; verticalCenter: parent.verticalCenter }
                                spacing: win.lkWide ? 8 : 6
                                Text {
                                    width: parent.width
                                    text: recentTile.modelData.title
                                    font.family: app.titleFamily
                                    color: theme.onSurface
                                    font.pixelSize: 15; font.weight: Font.DemiBold
                                    wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                                }
                                Row {
                                    spacing: 6
                                    StoreTile { size: 16; store: recentTile.modelData.store; anchors.verticalCenter: parent.verticalCenter }
                                    Text { text: recentTile.modelData.storeName; color: theme.onSurfaceVariant; font.pixelSize: 12 }
                                }
                                Text {
                                    width: parent.width
                                    text: {
                                        const s = app.playedText(0, recentTile.modelData.lastPlayed).replace("Last played ", "")
                                        return s.charAt(0).toUpperCase() + s.slice(1)
                                    }
                                    color: theme.outline
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                                // Look > Big cards: the hours, and how far the achievements are.
                                Text {
                                    visible: win.lkWide && (recentTile.g.playtime || 0) > 0
                                    text: qsTr("%1 h played").arg(Math.max(1, Math.round((recentTile.g.playtime || 0) / 3600)))
                                    color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold
                                }
                                Item {
                                    visible: win.lkWide && (recentTile.g.achieved || 0) > 0
                                    width: parent.width; height: 18
                                    Rectangle { id: achTrack; width: parent.width - 52; height: 5; radius: 3; anchors.verticalCenter: parent.verticalCenter
                                                color: Qt.alpha(theme.onSurface, 0.14)
                                                Rectangle { width: parent.width * Math.min(1, recentTile.g.achieved || 0); height: parent.height; radius: 3
                                                            color: (recentTile.g.achieved || 0) >= 1 ? "#f2c230" : theme.primary } }
                                    Text { anchors { left: achTrack.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
                                           text: Math.round((recentTile.g.achieved || 0) * 100) + "%"; color: theme.onSurfaceVariant; font.pixelSize: 11 }
                                }
                            }
                            HoverHandler { id: recentHover; enabled: win.cardsLive; cursorShape: Qt.PointingHandCursor }
                            TapHandler {
                                enabled: win.cardsLive
                                onSingleTapped: if (win.pointerOk()) { flyer.from(recentTile.modelData.key, recentCover, 0, recentTile); win.select(recentTile.modelData.key) }
                                onDoubleTapped: if (win.pointerOk()) win.activate(recentTile.modelData.key)
                                onLongPressed: if (win.pointerOk()) gameMenu.showFor(recentTile.modelData.key, recentTile, point.position)
                            }
                            TapHandler {
                                enabled: win.cardsLive
                                acceptedButtons: Qt.RightButton
                                onTapped: (eventPoint, button) => gameMenu.showFor(recentTile.modelData.key, recentTile, eventPoint.position)
                            }
                        }
                        }
                    }


                    Text {
                        x: 8
                        textFormat: Text.StyledText
                        text: (library.shelf === "" ? (win.smartActive ? win.smartActive.name : qsTr("Library")) + qsTr("  <font color='") + theme.outline + "'>\u00B7  " + grid.count + qsTr(" games</font>")
                              : library.shelf === "fav" ? qsTr("Favourites")
                              : library.shelf === "playing" ? qsTr("Recently played")
                              : library.shelf === "added" ? qsTr("Recently added")
                              : library.shelf === "together" ? qsTr("Play together")
                              : library.shelf.startsWith("s:") ? ((app.statusNames.find(s => "s:" + s.id === library.shelf) || {}).name || "")
                              : library.shelf.replace(/^c:/, ""))
                        color: theme.onSurface
                        font.pixelSize: win.slate ? 14 : win.bigTitles ? 22 : 15
                        font.weight: win.slate ? Font.DemiBold : win.bigTitles ? Font.Bold : Font.DemiBold
                        font.capitalization: win.slate ? Font.AllUppercase : Font.MixedCase
                        font.letterSpacing: win.slate ? 2 : 0
                        font.family: win.slate || win.bigTitles ? app.titleFamily : Qt.application.font.family
                    }
                }
                HumbleShop {
                    width: grid.width
                    shown: library.storeFilter === "humble" && !library.search && !library.showHidden && !library.shelf
                    theme: win.theme
                    // It fills in after the page opens: start at its top, not part-way down.
                    // (With no games in the grid, positionViewAtBeginning has nothing to go to.)
                    onHeightChanged: if (grid.currentIndex <= 0) Qt.callLater(() => {
                        if (grid.count === 0) grid.contentY = grid.originY - grid.topMargin
                        else grid.positionViewAtBeginning()
                    })
                }
            }
            delegate: GameCard {
                id: gridCard
                width: grid.cellWidth
                height: grid.cellHeight
                theme: win.theme
                cornerRadius: app.settingsMap.card_radius
                showBadge: app.settingsMap.show_badges
                showProtonDb: app.settingsMap.show_protondb
                showTitle: app.settingsMap.show_titles
                dim: app.settingsMap.dim_uninstalled
                gap: ({ compact: 4, roomy: 14 })[app.settingsMap.density] || 8
                style: grid.cardStyle
                caption: win.richCovers && grid.cardStyle === "cover"
                captionSub: caption ? app.playedText(app.game(key).playtime || 0, app.game(key).lastPlayed || 0) : ""
                greyWhenOff: win.richCovers && !win.slate  // Slate keeps every cover in colour
                shimmer: win.lkSkeleton
                playRing: win.lkPlayring
                glow: win.ambientOn || win.deskSkin === "arcade"
                glowOnFocus: !!app.settingsMap.look_coverglow
                Component.onCompleted: {
                    if (wantsAnim) win.askAnim(key)
                    if (Date.now() > grid.waveUntil) return
                    const col = index % grid.columns, row = Math.floor(index / grid.columns)
                    enterAnim.delay = Math.min(450, (col + row) * 40)
                    enterAnim.start()
                }
                SequentialAnimation {
                    id: enterAnim
                    property int delay: 0
                    ScriptAction { script: { gridCard.opacity = 0; gridCard.enterY = 26 } }
                    PauseAnimation { duration: enterAnim.delay }
                    ParallelAnimation {
                        NumberAnimation { target: gridCard; property: "opacity"; to: 1; duration: 380; easing.type: Easing.OutCubic }
                        NumberAnimation { target: gridCard; property: "enterY"; to: 0; duration: 460; easing.type: Easing.OutCubic }
                    }
                }
                // One highlight at a time: while the pointer is over a card, the keyboard
                // selection steps back.
                interactive: win.cardsLive
                current: GridView.isCurrentItem && grid.activeFocus && grid.keyed && grid.hoverIndex < 0
                trailer: win.trailerKey === key ? win.trailerUrl : ""
                sheet: win.animOk ? (win.animSheets[key] || null) : null
                readonly property bool wantsAnim: win.animOk
                // Only covers inside the view move; those made ready above and below it stay still.
                readonly property bool onScreen: y + height > grid.contentY && y < grid.contentY + grid.height
                animTick: onScreen && sheet ? win.animTick : 0
                onWantsAnimChanged: if (wantsAnim) win.askAnim(key)
                onHoveredChanged: {
                    grid.hoverIndex = hovered ? index : (grid.hoverIndex === index ? -1 : grid.hoverIndex)
                    if (hovered) { win.hoverKey = key; win.hoverAccent = app.gameColour(key); previewTimer.restart() }
                    else if (win.hoverKey === key) { previewTimer.stop(); preview.visible = false
                                                     trailerWait.stop(); win.trailerKey = ""; win.trailerUrl = "" }
                }
                onOpened: { if (!win.pointerOk()) return; grid.currentIndex = index; flyer.from(key, gridCard); win.select(key) }
                onActivated: { if (!win.pointerOk()) return; grid.currentIndex = index; win.activate(key) }
                onInstallRequested: { if (!win.pointerOk()) return; grid.currentIndex = index; win.install(key) }
                onMenuRequested: at => { if (!win.pointerOk()) return; grid.currentIndex = index; gameMenu.showFor(key, gridCard, at) }
                picked: !!win.picked[key]
                picking: win.pickCount > 0
                onPickRequested: range => win.pick(index, range)
                required property int index
            }
            Keys.onReturnPressed: {
                const key = library.keyAt(currentIndex)
                if (key) win.activate(key)
            }
            Keys.onSpacePressed: { const key = library.keyAt(currentIndex); if (key) win.select(key) }
        }

        // Several games picked (Ctrl / Shift + click, Ctrl+A): one action for all of them.
        Rectangle {
            id: pickBar
            readonly property bool roomy: parent.width > 900
            visible: win.pickCount > 0 && grid.visible
            z: 20
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 18 }
            width: Math.min(parent.width - 32, pickRow.implicitWidth + 28)
            height: 58; radius: 29
            color: theme.surfaceContainerHigh
            border.width: 1; border.color: Qt.alpha(theme.primary, 0.45)
            layer.enabled: !app.light
            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "black"; shadowOpacity: 0.45; shadowBlur: 0.8; shadowVerticalOffset: 6 }
            Flickable {
                anchors.fill: parent; anchors.margins: 10
                contentWidth: pickRow.implicitWidth; clip: true
                boundsBehavior: Flickable.StopAtBounds
                Row {
                    id: pickRow
                    height: parent.height
                    spacing: 6
                    Text { anchors.verticalCenter: parent.verticalCenter; leftPadding: 8; rightPadding: 6
                           text: qsTr("%1 picked").arg(win.pickCount); color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold }
                    KButton { anchors.verticalCenter: parent.verticalCenter; theme: win.theme; implicitHeight: 36; iconName: "star"; text: pickBar.roomy ? qsTr("Favourite") : ""; ToolTip.visible: !pickBar.roomy && hovered; ToolTip.text: qsTr("Favourite")
                              onClicked: win.pickDo("fav") }
                    KButton { anchors.verticalCenter: parent.verticalCenter; theme: win.theme; implicitHeight: 36; iconName: "bookmark"; text: pickBar.roomy ? qsTr("Collection") : ""; ToolTip.visible: !pickBar.roomy && hovered; ToolTip.text: qsTr("Collection")
                              onClicked: pickMenu.showFor("collection", this) }
                    KButton { anchors.verticalCenter: parent.verticalCenter; theme: win.theme; implicitHeight: 36; iconName: "tag"; text: pickBar.roomy ? qsTr("Status") : ""; ToolTip.visible: !pickBar.roomy && hovered; ToolTip.text: qsTr("Status")
                              onClicked: pickMenu.showFor("status", this) }
                    KButton { anchors.verticalCenter: parent.verticalCenter; theme: win.theme; implicitHeight: 36; iconName: "download"; text: pickBar.roomy ? qsTr("Install") : ""; ToolTip.visible: !pickBar.roomy && hovered; ToolTip.text: qsTr("Install")
                              onClicked: win.pickDo("install") }
                    KButton { anchors.verticalCenter: parent.verticalCenter; theme: win.theme; implicitHeight: 36; iconName: "arrow-up"; text: pickBar.roomy ? qsTr("Update") : ""; ToolTip.visible: !pickBar.roomy && hovered; ToolTip.text: qsTr("Update")
                              onClicked: win.pickDo("update") }
                    KButton { anchors.verticalCenter: parent.verticalCenter; theme: win.theme; implicitHeight: 36; iconName: "eye-off"; text: pickBar.roomy ? qsTr("Hide") : ""; ToolTip.visible: !pickBar.roomy && hovered; ToolTip.text: qsTr("Hide")
                              onClicked: win.pickDo("hide") }
                    KButton { anchors.verticalCenter: parent.verticalCenter; theme: win.theme; implicitHeight: 36; iconName: "x"; text: ""
                              ToolTip.visible: hovered; ToolTip.text: qsTr("Clear (Esc)"); onClicked: win.picked = ({}) }
                }
            }
        }

        // Home layout (Settings > Appearance): DeskHome.qml.
        DeskHome {
            visible: win.libView === "home"
            anchors.fill: parent
            theme: win.theme
            mode: app.settingsMap.home_layout || "bento"
            onPlay: key => { if (win.pointerOk()) win.activate(key) }
            onOpen: key => { if (win.pointerOk()) win.select(key) }
            onInstall: key => { if (win.pointerOk()) win.install(key) }
        }

        // Shelves: rows like TV mode's (Continue playing, your lists, Play together, your
        // biggest genres), on the desktop. A row's name opens it as covers.
        ListView {
            id: shelvesView
            visible: win.libView === "shelves"
            anchors.fill: parent
            anchors.leftMargin: 20; anchors.rightMargin: 8
            clip: true
            spacing: 22
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: KScrollBar { }
            property var rows: []
            function load() { if (visible) rows = app.shelfRows() }
            onVisibleChanged: load()
            Connections { target: app; function onStoresChanged() { shelfReload.restart() } function onCollectionsChanged() { shelfReload.restart() }
                          function onSettingsChanged() { if (shelvesView.visible) shelfReload.restart() } }
            Timer { id: shelfReload; interval: 400; onTriggered: shelvesView.load() }
            model: rows
            header: Item { width: 1; height: 14 }
            delegate: Column {
                id: shelfRow
                required property var modelData
                width: shelvesView.width - 12
                spacing: 10
                Row {
                    spacing: 10
                    Text {
                        text: shelfRow.modelData.name
                        color: theme.onSurface; font.pixelSize: 16; font.weight: Font.DemiBold
                        HoverHandler { id: rowHead; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            onTapped: {
                                if (shelfRow.modelData.tag) { library.shelf = ""; library.tags = [shelfRow.modelData.tag] }
                                else { library.tags = []; library.installedOnly = false; library.storeFilter = ""; library.shelf = shelfRow.modelData.id }
                                app.setSetting("view", "grid")
                            }
                        }
                        font.underline: rowHead.hovered
                    }
                    Text { anchors.baseline: parent.children[0].baseline; text: shelfRow.modelData.count; color: theme.outline; font.pixelSize: 13 }
                    Icon { anchors.verticalCenter: parent.children[0].verticalCenter; name: "chevron-right"; size: 15; color: theme.onSurfaceVariant }
                }
                ListView {
                    width: parent.width
                    height: 236
                    orientation: ListView.Horizontal
                    spacing: 14
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: shelfRow.modelData.games
                    delegate: Item {
                        id: shelfCard
                        required property var modelData
                        width: 150; height: 236
                        RoundedArt {
                            id: shelfArt
                            width: 150; height: 210
                            radius: app.settingsMap.card_radius
                            y: shelfHover.hovered && !app.light ? -4 : 0
                            Behavior on y { NumberAnimation { duration: 120 } }
                            Rectangle { anchors.fill: parent; color: theme.surfaceContainerHigh }
                            ArtImage { anchors.fill: parent; sources: shelfCard.modelData.covers || []; sourceSize.width: 300
                                       opacity: shelfCard.modelData.installed || !app.settingsMap.dim_uninstalled ? 1 : 0.78 }
                        }
                        Rectangle { anchors.fill: shelfArt; anchors.topMargin: shelfArt.y; radius: app.settingsMap.card_radius
                                    color: "transparent"; border.width: shelfHover.hovered ? 2 : 0; border.color: theme.primary }
                        Text { y: 216; width: parent.width; text: shelfCard.modelData.title; color: theme.onSurfaceVariant
                               font.family: app.titleFamily; font.pixelSize: 12; elide: Text.ElideRight }
                        HoverHandler {
                            id: shelfHover; cursorShape: Qt.PointingHandCursor
                            onHoveredChanged: if (hovered && win.lkExpand) shelfRest.restart(); else shelfRest.stop()
                        }
                        // Look > Covers open up, as in the grid: resting on a cover grows it into the wide card.
                        Timer {
                            id: shelfRest
                            interval: 1200
                            onTriggered: if (shelfHover.hovered && win.cardsLive && !win.popupOpen)
                                             expandCard.showOver(shelfArt, shelfCard.modelData.key)
                        }
                        TapHandler { enabled: win.cardsLive; onTapped: if (win.pointerOk()) win.select(shelfCard.modelData.key) }
                        TapHandler { enabled: win.cardsLive; acceptedButtons: Qt.LeftButton; onDoubleTapped: if (win.pointerOk()) win.activate(shelfCard.modelData.key) }
                    }
                }
            }
        }

        // The library as a table: click a column to sort by it.
        ListView {
            id: table
            visible: (app.settingsMap.view || "grid") === "list"
            anchors.fill: parent
            anchors.leftMargin: 20; anchors.rightMargin: 20
            clip: true
            model: visible ? library : null
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: KScrollBar { }
            readonly property var cols: [{ t: qsTr("Game"), s: "name", w: 0 }, { t: qsTr("Store"), s: "", w: 140 }, { t: qsTr("Status"), s: "", w: 120 },
                                         { t: qsTr("Rating"), s: "rating", w: 96 }, { t: qsTr("Played"), s: "playtime", w: 90 },
                                         { t: qsTr("Last played"), s: "recent", w: 110 }, { t: qsTr("Size"), s: "size", w: 84 }]
            // A narrow window drops the least needed columns first, so the title keeps room.
            readonly property var dropOrder: [6, 3, 5, 2]          // Size, Rating, Last played, Status
            readonly property int dropped: width >= 920 ? 0 : width >= 820 ? 1 : width >= 720 ? 2 : width >= 620 ? 3 : 4
            function colOn(i) { return dropOrder.indexOf(i) === -1 || dropOrder.indexOf(i) >= dropped }
            readonly property int fixedW: cols.reduce((sum, c, i) => sum + (i > 0 && colOn(i) ? c.w : 0), 0)
            readonly property int titleW: Math.max(180, width - fixedW)
            headerPositioning: ListView.OverlayHeader
            header: Rectangle {
                width: table.width; height: 38; z: 2
                color: theme.background
                Row {
                    anchors.fill: parent
                    Repeater {
                        model: table.cols
                        Item {
                            required property var modelData
                            required property int index
                            visible: table.colOn(index)
                            width: index === 0 ? table.titleW : modelData.w
                            height: 38
                            Text {
                                anchors { left: parent.left; leftMargin: index === 0 ? 56 : 0; verticalCenter: parent.verticalCenter }
                                text: modelData.t + (modelData.s && library.sortMode === modelData.s ? qsTr("  \u25BE") : "")
                                color: modelData.s && library.sortMode === modelData.s ? theme.primary : theme.outline
                                font.pixelSize: 12; font.weight: Font.DemiBold
                            }
                            HoverHandler { enabled: !!modelData.s; cursorShape: Qt.PointingHandCursor }
                            TapHandler { enabled: !!modelData.s; onTapped: library.sortMode = modelData.s }
                        }
                    }
                }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.outlineVariant }
            }
            delegate: Rectangle {
                id: trow
                required property int index
                required property string key
                required property string title
                required property string storeName
                required property string store
                required property string storeColor
                required property var covers
                required property bool installed
                required property string status
                required property int rating
                required property real playtime
                required property real lastPlayed
                required property real sizeBytes
                required property string job
                width: table.width; height: 56
                radius: 10
                color: rowHover.hovered ? theme.surfaceContainerHigh : index % 2 ? Qt.alpha(theme.surfaceContainerLow, 0.6) : "transparent"
                opacity: installed || !app.settingsMap.dim_uninstalled ? 1 : 0.65
                Row {
                    anchors.fill: parent
                    Item {
                        width: table.titleW; height: parent.height
                        RoundedArt { x: 8; anchors.verticalCenter: parent.verticalCenter; width: 30; height: 44; radius: 5
                                     ArtImage { anchors.fill: parent; sources: trow.covers || []; sourceSize.width: 60 } }
                        Text { x: 56; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 64 - (rowPlay.visible ? rowPlay.width + 12 : 0)
                               text: trow.title; color: theme.onSurface; font.pixelSize: 14; elide: Text.ElideRight }
                        // Play / Install at the end of the title while the row is pointed at (as in Lutris).
                        Rectangle {
                            id: rowPlay
                            visible: rowHover.hovered && trow.job === ""
                            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                            height: 30; radius: 15
                            width: rowPlayRow.implicitWidth + 24
                            color: rowPlayHover.hovered ? Qt.lighter(theme.primary, 1.08) : theme.primary
                            Row {
                                id: rowPlayRow
                                anchors.centerIn: parent; spacing: 6
                                Icon { anchors.verticalCenter: parent.verticalCenter; name: trow.installed ? "play" : "download"; size: 14; color: theme.onPrimary }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: trow.installed ? qsTr("Play") : qsTr("Install")
                                       color: theme.onPrimary; font.pixelSize: 12; font.weight: Font.DemiBold }
                            }
                            HoverHandler { id: rowPlayHover; enabled: win.cardsLive; cursorShape: Qt.PointingHandCursor }
                            TapHandler {
                                enabled: win.cardsLive
                                gesturePolicy: TapHandler.WithinBounds
                                grabPermissions: PointerHandler.CanTakeOverFromAnything
                                onTapped: if (win.pointerOk()) { trow.installed ? win.activate(trow.key) : win.install(trow.key) }
                            }
                        }
                    }
                    Row {
                        width: 140; height: parent.height; spacing: 6
                        StoreTile { anchors.verticalCenter: parent.verticalCenter; size: 18; store: trow.store }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: trow.storeName; color: theme.onSurfaceVariant; font.pixelSize: 12 }
                    }
                    Text { visible: table.colOn(2); width: 120; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 12; color: theme.onSurfaceVariant
                           text: ({ playing: qsTr("Playing"), want: qsTr("Want to play"), finished: qsTr("Finished"), dropped: qsTr("Dropped") })[trow.status] || (trow.installed ? qsTr("Installed") : "") }
                    Text { visible: table.colOn(3); width: 96; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 13; color: "#ffd166"
                           text: trow.rating ? "\u2605".repeat(trow.rating) : "" }
                    Text { width: 90; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 12; color: theme.onSurfaceVariant
                           text: trow.playtime >= 3600 ? Math.round(trow.playtime / 360) / 10 + " h" : trow.playtime > 0 ? Math.round(trow.playtime / 60) + qsTr(" min") : "" }
                    Text { visible: table.colOn(5); width: 110; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 12; color: theme.onSurfaceVariant
                           text: trow.lastPlayed > 0 ? new Date(trow.lastPlayed * 1000).toLocaleDateString(Qt.locale(app.uiLocale), "d MMM yyyy") : "" }
                    Text { visible: table.colOn(6); width: 84; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 12; color: theme.onSurfaceVariant
                           text: trow.sizeBytes > 0 ? (trow.sizeBytes / 1073741824).toFixed(1) + qsTr(" GB") : "" }
                }
                HoverHandler { id: rowHover; enabled: win.cardsLive; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    enabled: win.cardsLive
                    onSingleTapped: if (win.pointerOk() && !rowPlayHover.hovered) win.select(trow.key)
                    onDoubleTapped: if (win.pointerOk() && !rowPlayHover.hovered) win.activate(trow.key)
                    onLongPressed: if (win.pointerOk()) gameMenu.showFor(trow.key, trow, point.position)
                }
                TapHandler {
                    enabled: win.cardsLive
                    acceptedButtons: Qt.RightButton
                    onTapped: (eventPoint, button) => { if (win.pointerOk()) gameMenu.showFor(trow.key, trow, eventPoint.position) }
                }
            }
        }

        // The first load (nothing yet): a wall of placeholder covers, the library's own shape.
        Flow {
            visible: grid.count === 0 && app.refreshing && app.totalCount === 0
            anchors { fill: parent; margins: 18; topMargin: 24 }
            spacing: 22
            clip: true
            Repeater {
                model: 18
                Skeleton {
                    required property int index
                    theme: win.theme
                    width: Math.max(130, app.settingsMap.card_size || 170)
                    height: Math.round(width * 1.5)
                    radius: app.settingsMap.card_radius || 12
                }
            }
        }
        // Empty state: says why, and offers the way back. (Not over Humble's shop window: the
        // Humble page has something to show even with no DRM-free games in the library.)
        Column {
            visible: grid.count === 0 && !(app.refreshing && app.totalCount === 0) && !(library.storeFilter === "humble" && !library.search
                                           && ((app.humbleShop.games || []).length || (app.humbleShop.bundles || []).length))
            anchors.centerIn: parent
            spacing: 14
            width: Math.min(parent.width - 60, 460)
            EmptyScene {  // a little scene for the reason, in the theme's colours
                visible: !app.refreshing
                anchors.horizontalCenter: parent.horizontalCenter
                width: 240; height: 160
                theme: win.theme
                kind: app.totalCount === 0 ? "library"
                      : library.shelf && !library.search && !((library && library.tags) || []).length ? "list" : "search"
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                color: theme.onSurface
                font.pixelSize: 20
                font.weight: Font.DemiBold
                text: library.showHidden ? qsTr("No hidden games")
                      : app.refreshing ? qsTr("Loading your libraries…")
                      : app.totalCount === 0 ? qsTr("Your corner is empty") : qsTr("Nothing matches")
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                color: theme.onSurfaceVariant
                font.pixelSize: 14
                visible: !app.refreshing && !library.showHidden
                text: app.totalCount === 0
                      ? qsTr("Connect your stores in Accounts and every game you own settles in here.")
                      : library.search ? qsTr("No game called \u201c") + library.search + "\u201d" + (((library && library.tags) || []).length || library.installedOnly || library.storeFilter || library.shelf ? qsTr(" with these filters.") : ".")
                      : library.shelf && !((library && library.tags) || []).length && !library.installedOnly ? qsTr("This list is empty. Add games to it from a game's page.")
                      : qsTr("No games match these filters.")
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8
                visible: !app.refreshing && !library.showHidden
                KButton { theme: win.theme; primary: true; visible: app.totalCount === 0; text: qsTr("Connect stores"); onClicked: accounts.open() }
                KButton { theme: win.theme; visible: app.totalCount === 0; text: qsTr("Add a game"); iconName: "plus"; onClicked: win.need(addBoxLoader).show() }
                KButton { theme: win.theme; visible: !!library.search; text: qsTr("Clear search"); iconName: "x"; onClicked: search.text = "" }
                KButton { theme: win.theme; visible: ((library && library.tags) || []).length > 0; text: qsTr("Clear filters"); onClicked: library.tags = [] }
                KButton { theme: win.theme; visible: library.installedOnly; text: qsTr("Show all games"); onClicked: library.installedOnly = false }
                KButton { theme: win.theme; visible: !!library.storeFilter || !!library.shelf; text: qsTr("All games"); iconName: "library"
                          onClicked: { library.storeFilter = ""; library.shelf = "" } }
            }
        }
    }
}
