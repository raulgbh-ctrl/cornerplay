import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs
import "protondb.js" as ProtonDB

// The library: the toolbar, the banner game, Continue playing, and the grid, list or shelves.
ColumnLayout {
    id: la
    // Main.qml reaches these through its own grid, search and welcome.
    readonly property Item gridView: grid
    readonly property Item searchField: search
    readonly property Item welcomeCard: welcome
    Layout.fillWidth: true
    Layout.fillHeight: true
    spacing: 0


    // The window's light on the page itself.
    Item {
        Layout.fillWidth: true
        Layout.preferredHeight: 0
        z: -1
        ShaderEffect {
            id: roomLight
            width: parent.width; height: win.height
            visible: !win.tv && win.lit
            property real lit: win.lamp.strength
            property real reach: 300 + 700 * win.lamp.surge
            property size size: Qt.size(width, height)
            property point light: { const p = roomLight.mapToItem(null, 0, 0); return Qt.point(win.lamp.x - p.x, win.lamp.y - p.y) }
            property color glow: win.lamp.glow
            fragmentShader: "shaders/room.frag.qsb"
        }
    }

    // Where the last cover ends: the toolbar, the filters and the banner end there too.
    readonly property real edge: grid.visible ? Math.max(20, width - 15 - grid.columns * grid.cellWidth - grid.azRoom + 9) : 24
    RowLayout {
        Layout.margins: 24
        Layout.rightMargin: la.edge
        Layout.topMargin: 18
        Layout.bottomMargin: 18
        spacing: 10
        KField {
            id: search
            theme: win.theme
            implicitHeight: 40
            Layout.fillWidth: true
            Layout.maximumWidth: 440
            iconName: ""
            leftPadding: 16
            font.pixelSize: 14
            fill: win.panel
            corner: 8
            placeholderText: qsTr("Search your games")
            onTextChanged: library.search = text
            Keys.onDownPressed: grid.forceActiveFocus()
            Keys.onEscapePressed: { text = ""; grid.forceActiveFocus() }
            PanelLight { lamp: win.lamp; radius: search.corner }
        }
        // How many games, when it tells you something (a search, a filter, a store or a list).
        Text {
            // Never "0 games": the empty page below says what happened and how to get back.
            visible: (!!library.search || ((library && library.tags) || []).length > 0 || library.installedOnly || !!library.storeFilter || !!library.shelf)
                     && grid.count > 0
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
                focus: true   // Escape closes it
                y: parent.height + 6
                x: parent.width - width
                width: 270
                padding: 14
                background: Rectangle { radius: 8; color: theme.surfaceContainerHigh; border.width: 1; border.color: theme.outlineVariant }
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
            readonly property bool bare: win.topLabels
            implicitWidth: bare ? Math.max(92, rfRow.implicitWidth + 32) : rfLabel.visible ? rfRow.implicitWidth + 22 : 40
            width: implicitWidth; height: 40; radius: 8
            color: rfHover.hovered ? theme.surfaceContainerHigh : win.panel
            PanelLight { lamp: win.lamp; radius: rfButton.radius }
            Row {
                id: rfRow
                anchors.centerIn: parent
                spacing: 8
                Item {
                    visible: !rfButton.bare
                    width: 24; height: 24; anchors.verticalCenter: parent.verticalCenter
                    Icon {
                        id: rfIcon
                        anchors.centerIn: parent; name: "refresh-cw"; size: 17; color: theme.onSurfaceVariant
                        RotationAnimation on rotation { running: app.refreshing && !app.still; from: 0; to: 360; duration: 1100; loops: Animation.Infinite
                                                        onRunningChanged: if (!running) rfIcon.rotation = 0 }
                    }
                }
                Text { id: rfLabel; visible: win.topLabels; anchors.verticalCenter: parent.verticalCenter
                       text: app.refreshing ? qsTr("Refreshing…") : qsTr("Refresh"); color: rfButton.bare ? "#d8d0d0" : theme.onSurface; font.pixelSize: 14}
            }
            HoverHandler { id: rfHover; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) rfButton.hoveredAt = Date.now() }
            TapHandler { enabled: !app.refreshing; onTapped: app.refresh("", true) }
            ToolTip.visible: rfHover.hovered; ToolTip.delay: 300
            ToolTip.text: app.refreshing ? qsTr("Refreshing every store…")
                          : qsTr("Refresh every store (Ctrl+R)") + (ago ? "\n" + qsTr("Last refreshed %1").arg(ago) : "")
        }
    }

    // A hairline under the toolbar once the library has scrolled.
    Rectangle {
        Layout.fillWidth: true
        Layout.leftMargin: 24; Layout.rightMargin: la.edge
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
        Layout.leftMargin: 24; Layout.rightMargin: la.edge; Layout.bottomMargin: 14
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
            Chip2 { required property var modelData; label: modelData.l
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
            height: 52; radius: 8
            color: theme.surfaceContainerHigh
            border.width: 1; border.color: theme.primary
            property int now: Date.now() / 1000
            Timer { interval: 15000; running: true; repeat: true; onTriggered: parent.now = Date.now() / 1000 }
            RowLayout {
                anchors { fill: parent; leftMargin: 16; rightMargin: 8 }
                spacing: 10
                Icon { name: "play"; size: 16; color: theme.onSurfaceVariant }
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
        height: 52; radius: 8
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
        height: 52; radius: 8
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
                    font.family: Qt.application.font.family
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
            anchors.leftMargin: 15
            anchors.rightMargin: 12  // KScrollBar widens this once for its lane (an assignment: no binding here)
            clip: true
            focus: true
            model: library
            readonly property real azRoom: azStrip.room ? 24 : 0  // the A to Z strip's lane, inside the grid
            readonly property int columns: Math.max(2,
                                                    Math.floor((width - azRoom) / ((app.settingsMap.card_size + (20)) * (cardStyle === "logo" ? 1.8 : 1))))
            property int hoverIndex: -1
            onHoverIndexChanged: win.stageHover(hoverIndex)
            // Only show the keyboard selection once the keys (or a controller) are used.
            property bool keyed: false
            Keys.onPressed: (event) => { keyed = true; event.accepted = false }
            cellWidth: Math.floor((width - azRoom) / columns)
            readonly property bool bare: cardStyle === "cover"
            readonly property int gap: 9
            cellHeight: bare ? Math.round((cellWidth - 2 * gap) * 1.5) + 2 * gap + 40 : cardStyle === "logo" ? Math.round(cellWidth * 0.52) : Math.round(cellWidth * 1.46) + (cardStyle === "box" ? 18 : 0)
                        + (cardStyle === "cover" ? 46 : 0)
            cacheBuffer: app.light ? 0 : cellHeight * 2
            // The hover card belongs to the cover under the pointer: it goes when the grid
            // scrolls, is searched or filtered, or the view changes.
            function dropPreview() { previewTimer.stop(); preview.visible = false }
            onCountChanged: { dropPreview(); Qt.callLater(relay) }
            // With the transitions below, GridView (Qt 6.12) does not lay out again when covers leave or
            // come: a hidden game kept its place, empty, until something else moved the grid.
            function relay() { grid.forceLayout() }
            Connections { target: library; function onFilterChanged() { Qt.callLater(grid.relay) } }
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
                readonly property Item banner: hero
                Column {
                    width: grid.width
                    readonly property bool shown: grid.count > 0 && !library.search
                                                  && !library.storeFilter && !library.showHidden && !library.shelf
                    visible: shown
                    height: shown ? implicitHeight : 0
                    // The banner fills in after the grid; stay at the top instead of keeping game 1 in place.
                    onHeightChanged: if (grid.currentIndex <= 0) Qt.callLater(grid.positionViewAtBeginning)
                    topPadding: 0
                    bottomPadding: 0
                    spacing: 26

                    // The banner folded away: one slim line to bring it back.
                    RowLayout {
                        visible: win.homeFolded("banner") && !!win.heroInfo.key
                        x: 8; width: parent.width - 16
                        Text { text: win.heroInfo.title || ""; color: theme.onSurfaceVariant; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                        Icon { name: "chevron-down"; size: 16; color: theme.onSurfaceVariant
                               TapHandler { onTapped: win.toggleHome("banner") }
                               HoverHandler { cursorShape: Qt.PointingHandCursor } }
                    }
                    Item {
                        id: hero
                        visible: !win.homeFolded("banner") && !!win.heroInfo.key   // nothing played or opened yet: no banner, the heading stays
                        readonly property var info: win.heroInfo
                        property var game: info
                        onInfoChanged: game = info
                        Connections {
                            target: app
                            function onGameChanged(key) { if (!key || key === hero.info.key) hero.game = app.game(hero.info.key) }
                        }
                        x: 9
                        width: grid.columns * grid.cellWidth + grid.azRoom - 2 * x
                        // A short window (a laptop) keeps the banner low, so the library still shows under it.
                        // About a quarter of the window, so a full row of covers shows under it.
                        height: Math.round(Math.max(300, Math.min(440, win.height * 0.42)))
                        Behavior on height { enabled: !app.still; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

                        LiveStage {
                            id: liveHero
                            anchors.fill: parent
                            clip: true
                            readonly property bool inView: grid.contentY - grid.originY < 700 && !win.tv
                            sources: hero.visible && !win.tv ? (hero.info.heroes || []) : []
                            title: hero.info.title || ""
                            onShownChanged: if (shown) win.heroShown = shown   // a game's page starts from this picture
                            warmth: win.lamp.night
                            alive: !app.still; moving: !win.tv && !(win.detail && win.detail.visible)
                            look: { if (!inView) return Qt.point(0, 0)
                                    const p = hero.mapToItem(null, 0, 0); return win.lamp.over(p.x, p.y, width, height) }
                        }
                        Rectangle {  // fold the banner away
                            z: 2  // above the cover, which starts close to this corner
                            anchors { left: parent.left; top: parent.top; margins: 12 }
                            width: 28; height: 28; radius: 6
                            color: Qt.alpha(win.tile, foldHover.hovered ? 1 : 0.7)
                            opacity: heroHover.hovered ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: 150 } }
                            Icon { anchors.centerIn: parent; name: "chevron-up"; size: 16; color: "white" }
                            HoverHandler { id: foldHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: win.toggleHome("banner") }
                        }
                        HoverHandler { id: heroHover }

                        MouseArea {  // the picture opens the game's page
                            anchors.fill: parent; z: -1
                            enabled: win.cardsLive
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (win.pointerOk()) win.select(hero.info.key)
                        }
                        StageWords {
                            id: heroWords
                            anchors.fill: parent
                            stage: liveHero; grown: 0
                            game: hero.game
                            status: win.justPlayed.key && win.justPlayed.key === hero.info.key ? win.justPlayed.text
                                    : [hero.game.update ? qsTr("Update ready") : "", app.playedText(hero.game.playtime || 0, hero.game.lastPlayed || 0) || qsTr("Not played yet")].filter(t => t).join("  ·  ")
                            onPlay: {
                                if (!win.pointerOk()) return
                                if (hero.game.installed) win.activate(hero.info.key)
                                else { app.preferCopy(hero.info.key); win.install(hero.info.key) }
                            }
                            onCancel: app.cancel(hero.info.key)
                        }
                    }

                    Text {
                        x: 9
                        bottomPadding: 11
                        textFormat: Text.StyledText
                        text: (library.shelf === "" ? (win.smartActive ? win.smartActive.name : qsTr("Library")) + qsTr("  <font color='") + ("#cfc6c6") + "'>\u00B7  " + grid.count + qsTr(" games</font>")
                              : library.shelf === "fav" ? qsTr("Favourites")
                              : library.shelf === "playing" ? qsTr("Recently played")
                              : library.shelf === "added" ? qsTr("Recently added")
                              : library.shelf === "together" ? qsTr("Play together")
                              : library.shelf.startsWith("s:") ? ((app.statusNames.find(s => "s:" + s.id === library.shelf) || {}).name || "")
                              : library.shelf.replace(/^c:/, ""))
                        color: "#cfc6c6"
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                        font.capitalization: Font.AllUppercase
                        font.letterSpacing: 2
                        font.family: app.titleFamily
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
                cornerRadius: 6
                ink: win.lamp.glow
                showBadge: app.settingsMap.show_badges
                showProtonDb: app.settingsMap.show_protondb
                dim: app.settingsMap.dim_uninstalled
                gap: grid.gap
                style: grid.cardStyle
                caption: grid.cardStyle === "cover"
                captionSub: caption ? app.playedText(app.game(key).playtime || 0, 0) : ""
                welcome: win.welcomeKey === key
                Component.onCompleted: if (wantsAnim) win.askAnim(key)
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

        CoverLight {
            anchors.fill: grid
            view: grid; lamp: win.lamp
            radius: 6
            gap: grid.gap
            foot: grid.bare ? gap + 40 : grid.cardStyle === "box" ? gap + 18 : grid.cardStyle === "cover" ? gap + 46 : gap
        }

        // Several games picked (Ctrl / Shift + click, Ctrl+A): one action for all of them.
        Rectangle {
            id: pickBar
            readonly property bool roomy: parent.width > 900
            visible: win.pickCount > 0 && grid.visible
            z: 20
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 18 }
            width: Math.min(parent.width - 32, pickRow.implicitWidth + 28)
            height: 58; radius: 8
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

        // Shelves: rows like TV mode's (Continue playing, your lists, Play together, your
        // biggest genres), on the desktop. A row's name opens it as covers.
        ListView {
            id: shelvesView
            visible: win.libView === "shelves"
            anchors.fill: parent
            anchors.leftMargin: 24; anchors.rightMargin: 24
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
                        color: rowHead.hovered ? "white" : "#cfc6c6"; font.pixelSize: 17; font.weight: Font.DemiBold; font.family: app.titleFamily
                        font.capitalization: Font.AllUppercase; font.letterSpacing: 2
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
                            radius: 6
                            y: shelfHover.hovered && !app.light ? -4 : 0
                            Behavior on y { NumberAnimation { duration: 120 } }
                            Rectangle { anchors.fill: parent; color: theme.surfaceContainerHigh }
                            ArtImage { anchors.fill: parent; sources: shelfCard.modelData.covers || []; sourceSize.width: 300
                                       opacity: shelfCard.modelData.installed || !app.settingsMap.dim_uninstalled ? 1 : 0.78 }
                        }
                        Rectangle { anchors.fill: shelfArt; anchors.topMargin: shelfArt.y; radius: 6
                                    color: "transparent"; border.width: shelfHover.hovered ? 2 : 0; border.color: theme.primary }
                        Text { y: 216; width: parent.width; text: shelfCard.modelData.title; color: theme.onSurfaceVariant
                               font.family: app.titleFamily; font.pixelSize: 12; elide: Text.ElideRight }
                        HoverHandler {
                            id: shelfHover; cursorShape: Qt.PointingHandCursor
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
                radius: 8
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
                            height: 30; radius: 6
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
                    radius: 6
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
