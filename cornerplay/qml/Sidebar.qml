import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs
import "protondb.js" as ProtonDB

// The sidebar: the stores, the library's views and shelves, and the tools at the bottom.
Rectangle {
    id: sidebar
    Layout.fillHeight: true
    Layout.preferredWidth: win.rail ? 68 : 236
    Behavior on Layout.preferredWidth { enabled: !app.still; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
    clip: true
    color: theme.surfaceContainerLow

    PanelLight { lamp: win.lamp; radius: 0 }
    // Every store, shelf and list there is, for the rail's one button (Settings can hide each).
    readonly property var places: {
        const out = [], plain = !library.showHidden && !win.smartActive, shelf = library.shelf
        const to = (store, shelfId) => () => { if (win.storePage) win.storePage.close()
            library.showHidden = false; library.installedOnly = false; library.storeFilter = store; library.shelf = shelfId }
        for (const s of win.orderedStores) if (win.storeShown(s) && win.sideOn(s.id))
            out.push({ id: s.id, group: qsTr("STORES"), name: s.name, icon: "", store: s.id, count: s.count, run: to(s.id, ""),
                       active: plain && !win.storeOpen && shelf === "" && library.storeFilter === s.id })
        for (const [id, name, icon] of [["playing", qsTr("Recently played"), "history"], ["added", qsTr("Recently added"), "sparkles"], ["together", qsTr("Play together"), "gamepad-2"]])
            if (win.sideOn(id)) out.push({ id: id, group: qsTr("SHELVES"), name: name, icon: icon, store: "", count: 0, run: to("", id), active: plain && !win.storeOpen && shelf === id })
        if (win.sideOn("friends"))
            out.push({ id: "friends", group: qsTr("SHELVES"), name: qsTr("Play with friends"), icon: "users", store: "", count: 0, active: false, run: () => win.need(friendsPageLoader).show() })
        const mine = qsTr("YOUR LISTS")
        for (const f of app.smartLists)
            out.push({ id: "smart:" + f.name, group: mine, name: f.name, icon: "filter", store: "", count: f.count, run: () => win.applySmart(f),
                       active: !!win.smartActive && win.smartActive.name === f.name })
        for (const l of app.sidebarShelves) if (l.id !== "fav" || l.count > 0)
            out.push({ id: l.id, group: mine, name: l.name, icon: l.id === "fav" ? "star" : "bookmark", store: "", count: l.count, run: to("", l.id), active: plain && !win.storeOpen && shelf === l.id })
        for (const l of app.sidebarStatuses)
            out.push({ id: l.id, group: mine, name: l.name, icon: ({ "s:playing": "gamepad-2", "s:want": "clock", "s:finished": "check", "s:dropped": "x" })[l.id] || "bookmark",
                       store: "", count: l.count, run: to("", l.id), active: plain && !win.storeOpen && shelf === l.id })
        return out
    }
    readonly property int gap: win.rail ? (win.height < 1100 ? 6 : 12) : 4   // between any two buttons, above and below; closer in a short window

    // Always in view: TV mode and the tools, below the scrolling lists.
    ColumnLayout {
        id: sideBottom
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 14}
        spacing: sidebar.gap
        // What is running, or else downloading, at the sidebar's foot.
        Rectangle {
            id: footCard
            readonly property var playing: (app.nowPlaying || [])[0] || null
            readonly property var dl: (app.downloads || []).find(d => d.state === "running") || (app.downloads || [])[0] || null
            readonly property var item: playing || dl
            readonly property var g: item ? app.game(item.key) : ({})
            visible: !win.rail && !!item && !!g.key  // always: what runs or downloads is worth a glance
            Layout.fillWidth: true
            Layout.bottomMargin: 6
            implicitHeight: 64; radius: 8
            color: Qt.alpha(theme.surfaceContainerHigh, 0.85)
            border.width: 1; border.color: Qt.alpha(theme.onSurface, 0.07)
            RoundedArt {
                x: 8; y: 8; width: 34; height: 48; radius: 7
                ArtImage { anchors.fill: parent; sources: footCard.g.covers || []; sourceSize.width: 80 }
            }
            Column {
                anchors { left: parent.left; leftMargin: 52; right: footRing.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                spacing: 2
                Text { width: parent.width; text: footCard.playing ? qsTr("Playing") : qsTr("Downloading"); color: theme.primary; font.pixelSize: 11; font.weight: Font.DemiBold }
                Text { width: parent.width; text: footCard.g.title || ""; elide: Text.ElideRight; color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold }
            }
            // How far the download is, as a ring (a dot while a game runs).
            Item {
                id: footRing
                anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                width: 28; height: 28
                readonly property real pct: footCard.playing ? -1 : footCard.dl && footCard.dl.progress >= 0 ? footCard.dl.progress / 100 : 0
                Canvas {
                    anchors.fill: parent
                    property real p: footRing.pct
                    property color c: theme.primary
                    onPChanged: requestPaint()
                    onPaint: {
                        const x = getContext("2d"); x.reset(); x.lineWidth = 3; x.lineCap = "round"
                        x.strokeStyle = Qt.alpha(theme.onSurface, 0.15); x.beginPath(); x.arc(14, 14, 11, 0, Math.PI * 2); x.stroke()
                        if (p > 0) { x.strokeStyle = c; x.beginPath(); x.arc(14, 14, 11, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * p); x.stroke() }
                    }
                }
                Rectangle { visible: footCard.playing; anchors.centerIn: parent; width: 10; height: 10; radius: 5; color: theme.good
                            SequentialAnimation on opacity { running: footCard.visible && !!footCard.playing && !app.still; loops: Animation.Infinite
                                NumberAnimation { to: 0.35; duration: 900 } NumberAnimation { to: 1; duration: 900 } } }
            }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: footCard.playing ? win.select(footCard.g.key) : win.need(downloadsBoxLoader).open() }
        }
        // Downloads in the rail (or under a game that is running): the cover of what downloads
        // inside a ring that fills as it goes; a count when more wait. Opens Downloads.
        Item {
            id: dlRail
            readonly property var list: app.downloads || []
            readonly property var running: list.find(d => d.state === "running") || null
            readonly property var shown: running || list[0] || null
            readonly property real pct: running && running.progress >= 0 ? running.progress / 100 : 0
            visible: list.length > 0 && (win.rail || !footCard.visible || !!footCard.playing)
            Layout.alignment: Qt.AlignHCenter
            Layout.bottomMargin: running && running.progress >= 0 ? 20 : 6   // room for the percentage under it
            implicitWidth: 40; implicitHeight: 40
            Rectangle { anchors.fill: parent; radius: 8; color: dlRailHover.hovered ? theme.surfaceContainerHigh : "transparent" }
            Canvas {
                anchors.fill: parent
                property real p: dlRail.pct
                property color c: theme.primary
                property color t: Qt.alpha(theme.onSurface, 0.15)
                onPChanged: requestPaint(); onCChanged: requestPaint(); onTChanged: requestPaint()
                onPaint: {
                    const x = getContext("2d"); x.reset(); x.lineWidth = 3; x.lineCap = "round"
                    x.strokeStyle = t; x.beginPath(); x.arc(20, 20, 17, 0, Math.PI * 2); x.stroke()
                    if (p > 0) { x.strokeStyle = c; x.beginPath(); x.arc(20, 20, 17, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * p); x.stroke() }
                }
            }
            RoundedArt {
                id: dlRailArt
                anchors.centerIn: parent
                width: 18; height: 24; radius: 4
                visible: dlRailImg.status === Image.Ready
                ArtImage { id: dlRailImg; anchors.fill: parent; sources: dlRail.shown ? (dlRail.shown.covers || []) : []; sourceSize.width: 48 }
            }
            Icon { anchors.centerIn: parent; visible: !dlRailArt.visible; name: "download"; size: 16; color: theme.onSurfaceVariant }
            // A download arrow on the ring, so the cover never reads as a profile picture
            Rectangle {
                visible: dlRailArt.visible
                anchors { right: parent.right; bottom: parent.bottom; rightMargin: -3; bottomMargin: -3 }
                width: 16; height: 16; radius: 8
                color: theme.primary
                border.width: 2; border.color: theme.surfaceContainerLow
                Icon { anchors.centerIn: parent; name: "download"; size: 9; color: theme.onPrimary }
            }
            // How far it is, under the ring
            Text {
                visible: dlRail.running && dlRail.running.progress >= 0
                anchors { top: parent.bottom; topMargin: 3; horizontalCenter: parent.horizontalCenter }
                text: dlRail.running ? Math.floor(dlRail.running.progress) + "%" : ""
                color: theme.onSurfaceVariant; font.pixelSize: 11; font.weight: Font.DemiBold
            }
            Rectangle {
                visible: dlRail.list.length > 1
                anchors { right: parent.right; top: parent.top; rightMargin: -2; topMargin: -2 }
                width: Math.max(16, dlRailCount.implicitWidth + 8); height: 16; radius: 8
                color: theme.primary
                Text { id: dlRailCount; anchors.centerIn: parent; text: dlRail.list.length; color: theme.onPrimary
                       font.pixelSize: 11; font.weight: Font.Bold }
            }
            HoverHandler { id: dlRailHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: win.need(downloadsBoxLoader).open() }
            ToolTip.visible: dlRailHover.hovered; ToolTip.delay: 300
            ToolTip.text: qsTr("Downloads") + (dlRail.shown && dlRail.shown.title ? " · " + dlRail.shown.title : "")
                          + (dlRail.running && dlRail.running.progress >= 0 ? " · " + Math.floor(dlRail.running.progress) + "%" : "")
        }
        // More above or below: a small arrow in the rail, a line under the names.
        Item {
            readonly property bool more: sideFlick.contentHeight > sideFlick.height + 1
            Layout.fillWidth: true; implicitHeight: win.rail && more ? 12 : 1
            Rectangle { visible: !win.rail && parent.more; width: parent.width; height: 1; color: theme.outlineVariant }
            Icon { visible: win.rail && parent.more; anchors.centerIn: parent; name: sideFlick.atYEnd ? "chevron-up" : "chevron-down"; size: 14; color: theme.outline }
        }
        NavItem { Layout.fillWidth: true; label: qsTr("TV mode"); icon: "tv"; count: "F11"; onPicked: win.tv = true }
        // The tools (a labelled menu) and Settings; with the names shown also Accounts and the fold.
        GridLayout {
            Layout.fillWidth: !win.rail
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: win.rail ? 0 : 6
            columns: win.rail ? 1 : 5
            columnSpacing: 2; rowSpacing: win.rail ? sidebar.gap : 2
            Rectangle {
                id: toolsButton
                implicitHeight: 40; radius: 8
                implicitWidth: win.rail ? 40 : toolsRow.implicitWidth + 20
                Layout.alignment: Qt.AlignHCenter
                color: toolsMenu.visible ? theme.primaryContainer : toolsHover.hovered ? (theme.surfaceContainerHighest) : theme.surfaceContainerHigh
                PanelLight { lamp: win.lamp; radius: 8 }
                Row {
                    id: toolsRow
                    anchors.centerIn: parent
                    spacing: 7
                    Item {  // the icon on a coloured tile (behind the icon only, also with the names shown)
                        anchors.verticalCenter: parent.verticalCenter
                        width: 16; height: width
                        Icon { anchors.centerIn: parent; name: "layout-grid"; size: 17
                               color: toolsMenu.visible ? theme.onPrimaryContainer : theme.onSurfaceVariant}
                    }
                    Text { visible: !win.rail; anchors.verticalCenter: parent.verticalCenter; text: qsTr("Tools")
                           color: toolsMenu.visible ? theme.onPrimaryContainer : theme.onSurfaceVariant; font.pixelSize: 13 }
                }
                Rectangle { visible: healthBox.bad > 0; width: 8; height: 8; radius: 4; color: theme.error
                            anchors { right: parent.right; top: parent.top; margins: 4 } }
                HoverHandler { id: toolsHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: toolsMenu.visible ? toolsMenu.close() : toolsMenu.open() }
                ToolTip.visible: win.rail && toolsHover.hovered; ToolTip.text: qsTr("Tools"); ToolTip.delay: 300
                Popup {
                    id: toolsMenu
                    onVisibleChanged: win.notePopup(toolsMenu, visible)
                    focus: true   // Escape closes it
                    x: win.rail ? parent.width + 8 : 0
                    y: -height - 8
                    width: 270
                    padding: 6
                    background: Rectangle { radius: 8; color: theme.surfaceContainerHigh; border.width: 1; border.color: theme.outlineVariant }
                    contentItem: Column {
                        spacing: 0
                        Repeater {
                            model: [
                                { i: "gamepad-2", t: qsTr("What should I play?"), k: "Ctrl+P", run: () => win.need(pickerLoader).show() },
                                { i: "trophy", t: qsTr("Stats and journal"), k: "Ctrl+I", run: () => win.need(statsBoxLoader).show() },
                                { i: "images", t: qsTr("Screenshots"), k: "Ctrl+Shift+S", run: () => win.need(shotsPageLoader).show() },
                                { i: "users", t: qsTr("Play with friends"), k: "", run: () => win.need(friendsPageLoader).show() },
                                { i: "folder-open", t: qsTr("Storage"), k: "", run: () => win.need(storageLoader).show() },
                                { i: "tv", t: qsTr("Play on another screen"), k: "", run: () => win.need(streamBoxLoader).show() },
                                { i: "check", t: qsTr("Health check"), k: "", alert: true, run: () => healthBox.show() },
                                { i: "eye-off", t: qsTr("Hidden games"), k: "", hidden: true,
                                  run: () => { library.installedOnly = false; library.storeFilter = ""; library.shelf = ""; library.showHidden = !library.showHidden } },
                                { i: "keyboard", t: qsTr("Keyboard shortcuts"), k: "F1", run: () => win.need(keysBoxLoader).open() }
                            ].concat(win.rail ? [{ i: "user-round", t: qsTr("Accounts"), k: "", run: () => accounts.open() }] : [],
                                     win.rail && win.width >= 1080 ? [{ i: "panel-left-open", t: qsTr("Show names in the side bar"), k: "", run: () => app.setSetting("side_names", true) }] : [],
                                     app.pluginActions.map(a => ({ i: "puzzle", t: a.label, k: "", run: () => app.runPluginAction(a.id) })))
                            Rectangle {
                                id: tm
                                required property var modelData
                                visible: !modelData.hidden || app.hiddenCount > 0 || library.showHidden
                                width: toolsMenu.availableWidth; height: visible ? 38 : 0; radius: 8
                                color: tmHover.hovered ? theme.surfaceContainerHighest : "transparent"
                                Icon { x: 10; anchors.verticalCenter: parent.verticalCenter; name: tm.modelData.i; size: 16
                                       color: tm.modelData.hidden && library.showHidden ? theme.primary : theme.onSurfaceVariant }
                                Text { x: 38; anchors.verticalCenter: parent.verticalCenter; color: theme.onSurface; font.pixelSize: 13
                                       text: tm.modelData.t + (tm.modelData.hidden ? "  (" + app.hiddenCount + ")" : "") }
                                Text { visible: !!tm.modelData.k; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                       text: tm.modelData.k || ""; color: theme.outline; font.pixelSize: 11 }
                                Rectangle { visible: !!tm.modelData.alert && healthBox.bad > 0
                                            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                            height: 18; width: badText.implicitWidth + 12; radius: 6; color: theme.error
                                            Text { id: badText; anchors.centerIn: parent; text: healthBox.bad + qsTr(" to fix"); color: "white"; font.pixelSize: 11; font.weight: Font.Bold } }
                                HoverHandler { id: tmHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: { toolsMenu.close(); tm.modelData.run() } }
                            }
                        }
                    }
                }
            }
            Item { visible: !win.rail; Layout.fillWidth: true }
            // The sidebar keeps to icons: show or hide the names (a narrow window always folds it)
            ToolIcon { visible: !win.rail
                       icon: win.rail ? "panel-left-open" : "panel-left-close"
                       tip: win.rail ? qsTr("Show names") : qsTr("Icons only")
                       onPicked: app.setSetting("side_names", win.rail) }
            ToolIcon { visible: !win.rail; icon: "user-round"; tip: qsTr("Accounts"); onPicked: accounts.open() }
            ToolIcon { icon: "sliders-horizontal"; tip: qsTr("Settings (Ctrl+,)"); onPicked: win.needPrefs().open() }
        }
    }

    // Scrolls when the list is taller than the window (a short screen, many collections);
    // otherwise the bottom items sit at the bottom as before.
    Flickable {
        id: sideFlick
        anchors { left: parent.left; right: parent.right; top: parent.top
                  leftMargin: 14; rightMargin: 14; topMargin: 20}
        // The rail ends after a whole button, never half-way through one.
        readonly property int step: 40 + sidebar.gap
        readonly property real room: sideBottom.y - y - sidebar.gap
        height: win.rail && sideCol.implicitHeight > room ? Math.max(1, Math.floor((room + sidebar.gap) / step)) * step - sidebar.gap : room
        onMovementEnded: if (win.rail) contentY = Math.max(0, Math.min(contentHeight - height, Math.round(contentY / step) * step))
        contentHeight: sideCol.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height + 1
        ScrollBar.vertical: KScrollBar { atEdge: true; visible: sideFlick.contentHeight > sideFlick.height + 1 && !(win.rail) }
    ColumnLayout {
        id: sideCol
        width: sideFlick.width
        height: Math.max(sideFlick.height, implicitHeight)
        spacing: sidebar.gap

        RowLayout {
            Layout.margins: win.rail ? 0 : 8
            Layout.bottomMargin: win.rail ? 0 : 16
            spacing: 10
            WordMark { size: 20; visible: !win.rail }
            BrandMark { size: 40; visible: win.rail; Layout.leftMargin: 0}
        }
        // Who is playing: only shown once there is more than one person.
        Flow {
            visible: app.profiles.length > 1 && !win.rail
            Layout.fillWidth: true
            Layout.leftMargin: 8; Layout.bottomMargin: 10
            spacing: 6
            Repeater {
                model: app.profiles
                Rectangle {
                    required property string modelData
                    readonly property bool on: modelData === app.profile
                    height: 28; radius: 6
                    width: whoText.implicitWidth + 24
                    color: on ? theme.primary : "transparent"
                    border.width: on ? 0 : 1; border.color: theme.outlineVariant
                    Text { id: whoText; anchors.centerIn: parent; text: parent.modelData; font.pixelSize: 12; font.weight: Font.DemiBold
                           color: parent.on ? theme.onPrimary : theme.onSurfaceVariant }
                    TapHandler { onTapped: app.switchProfile(parent.modelData) }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
            }
        }

        component NavItem: Rectangle {
            id: nav
            readonly property var theme: app.theme
            property string label
            property string dot: ""
            property string store: ""
            property string icon: ""
            property string glyph: ""           // an icon on a coloured tile, like a store's (the Store)
            property color tint: "transparent"
            // Plain icons sit on a tile too, so they match the stores'.
            readonly property string tileGlyph: glyph !== "" ? glyph : dot === "" ? icon : ""
            property string count: ""
            property bool active: false
            property bool dim: false
            property bool removable: false
            signal picked()
            signal remove()
            Layout.fillWidth: true
            height: 40
            radius: 8
            PanelLight { lamp: win.lamp; radius: nav.radius }
            // Selected: a soft wash of the accent and the bar on its edge.
            property color sel: win.heroAccent || theme.primary
            Behavior on sel { ColorAnimation { duration: 450 } }
            color: (active ? win.tileOn : navHover.hovered ? theme.surfaceContainerHighest : win.rail ? theme.surfaceContainerHigh : "transparent")
            border.width: 0; border.color: Qt.alpha(sel, 0.45)
            Behavior on color { enabled: !app.still; ColorAnimation { duration: 120 } }
            StoreTile {
                visible: nav.dot !== "" || nav.tileGlyph !== ""
                glyph: nav.tileGlyph
                tint: nav.glyph === "" && nav.tileGlyph !== "" ? win.tile : nav.tint
                plain: true; ink: nav.active ? "white" : theme.outline   // one quiet ink for every store
                border.width: 0; border.color: theme.primary  // the page you are on
                x: win.rail ? Math.round((parent.width - size) / 2) : 10; anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: navHover.hovered && !app.light ? -1 : 0
                size: 22
                store: nav.store
                opacity: nav.dim ? 0.35 : 1
                scale: navHover.hovered && !app.still ? 1.12 : 1
                Behavior on scale { enabled: !app.still; NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                Behavior on anchors.verticalCenterOffset { enabled: !app.still; NumberAnimation { duration: 120 } }
            }
            Icon {
                visible: nav.dot === "" && nav.tileGlyph === "" && nav.icon !== ""
                x: win.rail ? Math.round((parent.width - size) / 2) : 13; anchors.verticalCenter: parent.verticalCenter
                name: nav.icon; size: 17
                color: nav.active ? theme.primary : theme.onSurfaceVariant
            }
            Text {
                visible: !win.rail
                x: nav.dot !== "" || nav.icon !== "" || nav.glyph !== "" ? 38 : 14
                anchors.verticalCenter: parent.verticalCenter
                text: nav.label
                color: theme.onSurface
                opacity: nav.dim ? 0.6 : 1
                font.pixelSize: 14
                font.weight: nav.active ? Font.DemiBold : Font.Normal
            }
            Text {
                anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                visible: !win.rail && !(nav.removable && navHover.hovered) && nav.count !== "0"
                         && (navHover.hovered || nav.active || nav.count === "…" || nav.count === "!")
                text: nav.count
                color: nav.active ? theme.primary : theme.onSurfaceVariant
                font.pixelSize: 12
            }
            HoverHandler { id: navHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: nav.picked() }
            // Screen readers: a button (checked for the page being shown); it is named even
            // when the narrow rail hides its text.
            Accessible.role: Accessible.Button
            Accessible.name: nav.label + (nav.count !== "" && nav.count !== "0" ? ", " + nav.count : "")
            Accessible.checkable: true
            Accessible.checked: nav.active
            Accessible.focusable: true
            Accessible.onPressAction: nav.picked()
            ToolTip.visible: win.rail && navHover.hovered
            // "Steam · 42 games"; a shortcut (TV mode's F11) as it is
            ToolTip.text: nav.label + (nav.count === "" || nav.count === "0" ? ""
                          : "  \u00B7  " + (/^\d+$/.test(nav.count) ? (nav.count === "1" ? qsTr("1 game") : qsTr("%1 games").arg(nav.count)) : nav.count))
            ToolTip.delay: 250
            // Remove (collections): an x where the count was, while pointed at.
            Rectangle {
                visible: nav.removable && navHover.hovered && !win.rail
                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                width: 24; height: 24; radius: 6
                color: removeHover.hovered ? theme.errorContainer || theme.surfaceContainerHighest : "transparent"
                Icon { anchors.centerIn: parent; name: "x"; size: 14; color: removeHover.hovered ? theme.error : theme.onSurfaceVariant }
                HoverHandler { id: removeHover }
                TapHandler { onTapped: nav.remove() }
            }
        }

        NavItem {
            label: qsTr("All games")
            icon: "library"
            count: app.totalCount
            active: library.storeFilter === "" && !library.installedOnly && !library.showHidden && library.shelf === "" && !win.smartActive && !win.storeOpen
            onPicked: { if (win.storePage) win.storePage.close(); library.showHidden = false; library.installedOnly = false; library.storeFilter = ""; library.shelf = "" }
        }
        // Installed: the games on this PC, from every store (the same filter as "Installed only" in the View menu).
        NavItem {
            visible: win.sideOn("installed")
            label: qsTr("Installed")
            icon: "hard-drive"
            count: app.installedCount
            active: library.installedOnly && library.storeFilter === "" && !library.showHidden && library.shelf === "" && !win.smartActive && !win.storeOpen
            onPicked: { if (win.storePage) win.storePage.close(); library.showHidden = false; library.installedOnly = true; library.storeFilter = ""; library.shelf = "" }
        }
        // The Store: free games, wishlist sales and bundles from every store on one page.
        NavItem {
            visible: win.sideOn("store")
            label: qsTr("Store")
            glyph: "gift"
            tint: win.tile
            active: win.storeOpen
            onPicked: win.storeOpen ? win.storePage.close() : win.openStore()
        }
        Repeater {
            model: win.orderedStores
            NavItem {
                required property var modelData
                // Prism Launcher shows as soon as it is on the PC, even before its first instance.
                // Humble Bundle shows only with games of yours: its Choice and bundles are in the Store.
                visible: win.storeShown(modelData) && win.sideOn(modelData.id) && win.inSide(modelData.id)
                label: modelData.name
                dot: modelData.color
                store: modelData.id
                dim: !modelData.loggedIn && modelData.count === 0
                count: modelData.refreshing ? "…" : modelData.count
                active: library.storeFilter === modelData.id && !library.showHidden && library.shelf === "" && !win.smartActive
                onPicked: { library.showHidden = false; library.installedOnly = false; library.shelf = ""; library.storeFilter = modelData.id }
            }
        }

        // Shelves: ready-made views of the library, always there (the sidebar was empty without lists).
        Text {  // hidden with every shelf under it (Settings can hide each one)
            visible: !win.rail && ["playing", "added", "together", "friends"].some(id => win.sideOn(id))
            Layout.fillWidth: true
            Layout.topMargin: 14; Layout.leftMargin: 14; Layout.bottomMargin: 2
            text: qsTr("SHELVES"); color: theme.outline; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.2
        }
        Repeater {
            model: [{ id: "playing", label: qsTr("Recently played"), icon: "history" },
                    { id: "added", label: qsTr("Recently added"), icon: "sparkles" },
                    { id: "together", label: qsTr("Play together"), icon: "gamepad-2" }]
            NavItem {
                required property var modelData
                visible: win.sideOn(modelData.id) && win.inSide(modelData.id)
                label: modelData.label
                icon: modelData.icon
                active: library.shelf === modelData.id && !library.showHidden && !win.smartActive
                onPicked: { if (win.storePage) win.storePage.close(); library.showHidden = false; library.installedOnly = false; library.storeFilter = ""; library.shelf = modelData.id }
            }
        }
        NavItem {
            visible: win.sideOn("friends") && win.inSide("friends")
            label: qsTr("Play with friends")
            icon: "users"
            onPicked: win.need(friendsPageLoader).show()
        }

        // Your lists: favourites, collections, and backlog statuses that have games.
        RowLayout {
            // Shown once there is a list (make the first one from a game's More > Add to a collection).
            visible: !win.rail && (app.sidebarShelves.some(x => x.count > 0 || x.id !== "fav") || app.sidebarStatuses.length > 0 || app.smartLists.length > 0)
            Layout.fillWidth: true
            Layout.topMargin: 14; Layout.leftMargin: 14; Layout.rightMargin: 6; Layout.bottomMargin: 2
            Text { Layout.fillWidth: true; text: qsTr("YOUR LISTS"); color: theme.outline; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.2 }
            Rectangle {
                width: 24; height: 24; radius: 6
                color: addHover.hovered ? theme.surfaceContainerHigh : "transparent"
                Icon { anchors.centerIn: parent; name: "plus"; size: 15; color: theme.onSurfaceVariant }
                HoverHandler { id: addHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: win.need(newCollLoader).ask("") }
                ToolTip.visible: addHover.hovered; ToolTip.text: qsTr("New collection"); ToolTip.delay: 400
            }
        }
        // Smart lists: saved filters, with how many games they find right now.
        Repeater {
            model: app.smartLists
            NavItem {
                required property var modelData
                visible: win.inSide("smart:" + modelData.name)
                label: modelData.name
                icon: "filter"
                count: modelData.count
                removable: true
                active: win.smartActive && win.smartActive.name === modelData.name
                onPicked: win.applySmart(modelData)
                onRemove: app.removeSmartList(modelData.name)
            }
        }
        Repeater {
            model: app.sidebarShelves
            NavItem {
                required property var modelData
                // An empty Favourites stays out of the way until something is starred.
                visible: win.inSide(modelData.id) && (modelData.id !== "fav" || modelData.count > 0 || active)
                label: modelData.name
                icon: modelData.id === "fav" ? "star" : "bookmark"
                count: modelData.count
                removable: modelData.id !== "fav"
                active: library.shelf === modelData.id && !library.showHidden
                onPicked: { library.showHidden = false; library.installedOnly = false; library.storeFilter = ""; library.shelf = modelData.id }
                onRemove: { removeColl.name = modelData.name; removeColl.open() }
            }
        }
        Repeater {
            model: app.sidebarStatuses
            NavItem {
                required property var modelData
                visible: win.inSide(modelData.id)
                label: modelData.name
                icon: ({ "s:playing": "gamepad-2", "s:want": "clock", "s:finished": "check", "s:dropped": "x" })[modelData.id] || "bookmark"
                count: modelData.count
                active: library.shelf === modelData.id && !library.showHidden
                onPicked: { library.showHidden = false; library.installedOnly = false; library.storeFilter = ""; library.shelf = modelData.id }
            }
        }

        // The rail: every store, shelf and list behind one button. It shows the one you are looking at.
        NavItem {
            id: placesButton
            visible: win.rail
            readonly property var here: sidebar.places.find(p => p.active && win.sidePinned.indexOf(p.id) === -1) || null
            label: here ? here.name : qsTr("Stores and lists")
            icon: here ? here.store ? "" : here.icon : "list"
            dot: here && here.store ? "white" : ""
            store: here ? here.store : ""
            active: !!here || placesMenu.visible
            onPicked: placesMenu.visible ? placesMenu.close() : placesMenu.open()
            Popup {
                id: placesMenu
                objectName: "placesMenu"
                onVisibleChanged: win.notePopup(placesMenu, visible)
                focus: true   // Escape closes it
                x: parent.width + 8; y: 0
                margins: 14; width: 280; padding: 6
                background: Rectangle { radius: 8; color: theme.surfaceContainerHigh; border.width: 1; border.color: theme.outlineVariant }
                contentItem: Flickable {
                    id: placesFlick
                    implicitHeight: Math.min(placesCol.height, win.height - 60)
                    contentHeight: placesCol.height
                    clip: true; boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: placesCol
                        width: placesFlick.width
                        Repeater {
                            model: placesMenu.visible ? sidebar.places : []
                            Column {
                                id: place
                                required property var modelData
                                required property int index
                                readonly property bool pinned: win.sidePinned.indexOf(modelData.id) !== -1
                                width: placesCol.width
                                Text {
                                    visible: place.index === 0 || sidebar.places[place.index - 1].group !== place.modelData.group
                                    leftPadding: 12; topPadding: place.index === 0 ? 8 : 14; bottomPadding: 6
                                    text: place.modelData.group; color: theme.outline; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.2
                                }
                                Rectangle {
                                    width: parent.width; height: 38; radius: 8
                                    color: place.modelData.active ? win.tileOn : placeHover.hovered ? theme.surfaceContainerHighest : "transparent"
                                    Accessible.role: Accessible.MenuItem; Accessible.name: place.modelData.name; Accessible.focusable: true
                                    Accessible.onPressAction: placeTap.go()
                                    StoreTile { x: 9; anchors.verticalCenter: parent.verticalCenter; size: 22; plain: true
                                                store: place.modelData.store; glyph: place.modelData.icon
                                                ink: place.modelData.active ? "white" : theme.onSurfaceVariant }
                                    Text { anchors { left: parent.left; leftMargin: 40; right: placeCount.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                           text: place.modelData.name; elide: Text.ElideRight; color: theme.onSurface; font.pixelSize: 13 }
                                    Text { id: placeCount; anchors { right: parent.right; rightMargin: 42; verticalCenter: parent.verticalCenter }
                                           text: place.modelData.count > 0 ? place.modelData.count : ""; color: theme.outline; font.pixelSize: 12 }
                                    HoverHandler { id: placeHover; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { id: placeTap; enabled: !pinHover.hovered; onTapped: go()
                                                 function go() { const run = place.modelData.run; placesMenu.close(); run() } }
                                    Rectangle {  // the pin: a button of its own in the rail
                                        visible: place.pinned || placeHover.hovered
                                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                        width: 28; height: 28; radius: 6
                                        color: pinHover.hovered ? Qt.alpha(theme.onSurface, 0.10) : "transparent"
                                        Icon { anchors.centerIn: parent; name: "pin"; size: 14; color: place.pinned ? "white" : theme.outline }
                                        HoverHandler { id: pinHover; cursorShape: Qt.PointingHandCursor }
                                        TapHandler { onTapped: win.togglePin(place.modelData.id) }
                                        Accessible.role: Accessible.Button; Accessible.focusable: true
                                        Accessible.name: (place.pinned ? qsTr("Unpin from the side bar") : qsTr("Pin to the side bar")) + ": " + place.modelData.name
                                        Accessible.onPressAction: win.togglePin(place.modelData.id)
                                        ToolTip.visible: pinHover.hovered; ToolTip.delay: 400
                                        ToolTip.text: place.pinned ? qsTr("Unpin from the side bar") : qsTr("Pin to the side bar")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        Item { Layout.fillHeight: true }
        // Tools: one row of icons (their names show on hover).
        component ToolIcon: Rectangle {
            id: ti
            property string icon
            property string tip
            property bool alert: false
            property bool on: false
            signal picked()
            // Screen readers: a button named by its tooltip.
            Accessible.role: Accessible.Button
            Accessible.name: tip !== "" ? tip : icon.replace(/-/g, " ")
            Accessible.focusable: true
            Accessible.onPressAction: picked()
            implicitWidth: 40; implicitHeight: 40; radius: 8
            PanelLight { lamp: win.lamp; radius: 8 }
            Layout.alignment: Qt.AlignHCenter
            color: (on ? win.tileOn : tiHover.hovered ? theme.surfaceContainerHighest : theme.surfaceContainerHigh)
            Icon { anchors.centerIn: parent; name: ti.icon; size: 17
                   color: theme.outline}
            Rectangle { visible: ti.alert; width: 8; height: 8; radius: 4; color: theme.error; anchors { right: parent.right; top: parent.top; margins: 4 } }
            HoverHandler { id: tiHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: ti.picked() }
            ToolTip.visible: tiHover.hovered; ToolTip.text: ti.tip; ToolTip.delay: 300
        }

    }
    }
}
