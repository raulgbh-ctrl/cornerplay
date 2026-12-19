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
    Behavior on Layout.preferredWidth { enabled: !app.still; NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    clip: true
    color: win.glass || win.fullart ? Qt.alpha(theme.surfaceContainerLow, win.fullart ? 0.55 : 0.38) : win.backdropOn ? Qt.alpha(theme.surfaceContainerLow, 0.55) : theme.surfaceContainerLow
    Rectangle {  // glass: a fine light edge where the sidebar meets the library
        visible: win.glass
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        width: 1; color: Qt.alpha("white", 0.09)
    }
    // Lamplight: a warm glow pooling in the sidebar's bottom corner, like the icon.
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: parent.height * 0.45
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.alpha(theme.primary, 0.10) }
        }
    }

    // Always in view: TV mode and the tools, below the scrolling lists.
    ColumnLayout {
        id: sideBottom
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: win.rail ? 6 : 14 }
        spacing: 4
        // Look > Sidebar: what is running, or else downloading, at the sidebar's foot.
        Rectangle {
            id: footCard
            readonly property var playing: (app.nowPlaying || [])[0] || null
            readonly property var dl: (app.downloads || []).find(d => d.state === "running") || (app.downloads || [])[0] || null
            readonly property var item: playing || dl
            readonly property var g: item ? app.game(item.key) : ({})
            visible: !win.rail && !!item && !!g.key  // always: what runs or downloads is worth a glance
            Layout.fillWidth: true
            Layout.bottomMargin: 6
            implicitHeight: 64; radius: 14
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
                Rectangle { visible: footCard.playing; anchors.centerIn: parent; width: 10; height: 10; radius: 5; color: "#6dc04b"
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
            Rectangle { anchors.fill: parent; radius: 12; color: dlRailHover.hovered ? theme.surfaceContainerHigh : "transparent" }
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
            Icon { anchors.centerIn: parent; visible: !dlRailArt.visible; name: "download"; size: 16; color: theme.primary }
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
                color: theme.onSurfaceVariant; font.pixelSize: 10; font.weight: Font.DemiBold
            }
            Rectangle {
                visible: dlRail.list.length > 1
                anchors { right: parent.right; top: parent.top; rightMargin: -2; topMargin: -2 }
                width: Math.max(16, dlRailCount.implicitWidth + 8); height: 16; radius: 8
                color: theme.primary
                Text { id: dlRailCount; anchors.centerIn: parent; text: dlRail.list.length; color: theme.onPrimary
                       font.pixelSize: 10; font.weight: Font.Bold }
            }
            HoverHandler { id: dlRailHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: win.need(downloadsBoxLoader).open() }
            ToolTip.visible: dlRailHover.hovered; ToolTip.delay: 300
            ToolTip.text: qsTr("Downloads") + (dlRail.shown && dlRail.shown.title ? " · " + dlRail.shown.title : "")
                          + (dlRail.running && dlRail.running.progress >= 0 ? " · " + Math.floor(dlRail.running.progress) + "%" : "")
        }
        Rectangle { Layout.fillWidth: true; height: 1; color: theme.outlineVariant; opacity: sideFlick.contentHeight > sideFlick.height + 1 ? 1 : 0 }
        NavItem { Layout.fillWidth: true; label: qsTr("TV mode"); icon: "tv"; count: "F11"; onPicked: win.tv = true }
        // Three things only: the tools (a labelled menu), Accounts and Settings.
        GridLayout {
            Layout.fillWidth: !win.rail
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: win.rail ? 0 : 6
            columns: win.rail ? 1 : 5
            columnSpacing: 2; rowSpacing: win.rail ? 9 : 2  // the rail: the same gap as above, under TV mode
            Rectangle {
                id: toolsButton
                implicitHeight: 32; radius: 9
                implicitWidth: win.rail ? 28 : toolsRow.implicitWidth + 20
                Layout.alignment: Qt.AlignHCenter
                color: toolsMenu.visible ? theme.primaryContainer : toolsHover.hovered ? theme.surfaceContainerHigh : "transparent"
                Row {
                    id: toolsRow
                    anchors.centerIn: parent
                    spacing: 7
                    Item {  // Slate: the icon on a coloured tile (behind the icon only, also with the names shown)
                        anchors.verticalCenter: parent.verticalCenter
                        width: win.slate ? 24 : 16; height: width
                        Rectangle { visible: win.slate; anchors.fill: parent; radius: 7; color: win.navColour("layout-grid") }
                        Icon { anchors.centerIn: parent; name: "layout-grid"; size: win.slate ? 14 : 16
                               color: win.slate ? "white" : toolsMenu.visible ? theme.onPrimaryContainer : theme.onSurfaceVariant }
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
                    x: win.rail ? parent.width + 8 : 0
                    y: -height - 8
                    width: 270
                    padding: 6
                    background: Rectangle { radius: 14; color: theme.surfaceContainerHigh; border.width: 1; border.color: theme.outlineVariant }
                    contentItem: Column {
                        spacing: 0
                        Repeater {
                            model: [
                                { i: "gamepad-2", t: qsTr("What should I play?"), k: "Ctrl+P", run: () => win.need(pickerLoader).show() },
                                { i: "trophy", t: qsTr("Stats and journal"), k: "Ctrl+I", run: () => win.need(statsBoxLoader).show() },
                                { i: "images", t: qsTr("Screenshots"), k: "Ctrl+Shift+S", run: () => win.need(shotsPageLoader).show() },
                                { i: "user-round", t: qsTr("Play with friends"), k: "", run: () => win.need(friendsPageLoader).show() },
                                { i: "folder-open", t: qsTr("Storage"), k: "", run: () => win.need(storageLoader).show() },
                                { i: "tv", t: qsTr("Play on another screen"), k: "", run: () => win.need(streamBoxLoader).show() },
                                { i: "check", t: qsTr("Health check"), k: "", alert: true, run: () => healthBox.show() },
                                { i: "eye-off", t: qsTr("Hidden games"), k: "", hidden: true,
                                  run: () => { library.installedOnly = false; library.storeFilter = ""; library.shelf = ""; library.showHidden = !library.showHidden } },
                                { i: "keyboard", t: qsTr("Keyboard shortcuts"), k: "F1", run: () => win.need(keysBoxLoader).open() }
                            ].concat(app.pluginActions.map(a => ({ i: "puzzle", t: a.label, k: "", run: () => app.runPluginAction(a.id) })))
                            Rectangle {
                                id: tm
                                required property var modelData
                                visible: !modelData.hidden || app.hiddenCount > 0 || library.showHidden
                                width: toolsMenu.availableWidth; height: visible ? 38 : 0; radius: 9
                                color: tmHover.hovered ? theme.surfaceContainerHighest : "transparent"
                                Icon { x: 10; anchors.verticalCenter: parent.verticalCenter; name: tm.modelData.i; size: 16
                                       color: tm.modelData.hidden && library.showHidden ? theme.primary : theme.onSurfaceVariant }
                                Text { x: 38; anchors.verticalCenter: parent.verticalCenter; color: theme.onSurface; font.pixelSize: 13
                                       text: tm.modelData.t + (tm.modelData.hidden ? "  (" + app.hiddenCount + ")" : "") }
                                Text { visible: !!tm.modelData.k; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                       text: tm.modelData.k || ""; color: theme.outline; font.pixelSize: 11 }
                                Rectangle { visible: !!tm.modelData.alert && healthBox.bad > 0
                                            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                            height: 18; width: badText.implicitWidth + 12; radius: 9; color: theme.error
                                            Text { id: badText; anchors.centerIn: parent; text: healthBox.bad + qsTr(" to fix"); color: "white"; font.pixelSize: 10; font.weight: Font.Bold } }
                                HoverHandler { id: tmHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: { toolsMenu.close(); tm.modelData.run() } }
                            }
                        }
                    }
                }
            }
            Item { visible: !win.rail; Layout.fillWidth: true }
            // Slate keeps the sidebar to icons: show or hide the names (a narrow window always folds it)
            ToolIcon { visible: win.slate && win.width >= 1080
                       icon: win.rail ? "panel-left-open" : "panel-left-close"
                       tip: win.rail ? qsTr("Show names") : qsTr("Icons only")
                       onPicked: app.setSetting("side_names", win.rail) }
            ToolIcon { icon: "user-round"; tip: qsTr("Accounts"); onPicked: accounts.open() }
            ToolIcon { icon: "sliders-horizontal"; tip: qsTr("Settings (Ctrl+,)"); onPicked: win.needPrefs().open() }
        }
    }

    // Scrolls when the list is taller than the window (a short screen, many collections);
    // otherwise the bottom items sit at the bottom as before.
    Flickable {
        id: sideFlick
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: sideBottom.top
                  leftMargin: win.rail ? 6 : 14; rightMargin: win.rail ? 6 : 14; topMargin: 14 }
        contentHeight: sideCol.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height + 1
        ScrollBar.vertical: KScrollBar { visible: sideFlick.contentHeight > sideFlick.height + 1 }
    ColumnLayout {
        id: sideCol
        width: sideFlick.width
        height: Math.max(sideFlick.height, implicitHeight)
        spacing: 4

        RowLayout {
            Layout.margins: 8
            Layout.bottomMargin: 16
            spacing: 10
            WordMark { size: 20; visible: !win.rail }
            BrandMark { size: 34; visible: win.rail; Layout.leftMargin: -2 }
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
                    height: 28; radius: 14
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
            // Slate puts plain icons on a tile too, so they match the stores'.
            readonly property string tileGlyph: glyph !== "" ? glyph : win.slate && dot === "" ? icon : ""
            property string count: ""
            property bool active: false
            property bool dim: false
            property bool removable: false
            signal picked()
            signal remove()
            Layout.fillWidth: true
            height: 40
            radius: 12
            // Selected: a soft wash of the accent and the bar on its edge.
            property color sel: win.lkSidebar && win.ambientColour ? win.ambientColour : theme.primary
            Behavior on sel { ColorAnimation { duration: 500 } }
            color: active ? Qt.alpha(sel, win.lkSidebar ? 0.24 : 0.14) : navHover.hovered ? Qt.alpha(theme.surfaceContainerHigh, 0.9) : "transparent"
            border.width: active && win.lkSidebar ? 1 : 0; border.color: Qt.alpha(sel, 0.45)
            Behavior on color { enabled: !app.still; ColorAnimation { duration: 120 } }
            // Accent bar on the selected item.
            Rectangle {
                visible: nav.active && !win.lkSidebar
                x: 0; anchors.verticalCenter: parent.verticalCenter
                width: 4; height: 20; radius: 2
                color: theme.primary
            }
            StoreTile {
                visible: nav.dot !== "" || nav.tileGlyph !== ""
                glyph: nav.tileGlyph
                tint: nav.glyph === "" && nav.tileGlyph !== "" ? win.navColour(nav.icon) : nav.tint
                border.width: win.slate && nav.active ? 2 : 0; border.color: theme.primary  // Slate: the page you are on
                x: win.rail ? Math.round((parent.width - size) / 2) : 10; anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: navHover.hovered && !app.light ? -1 : 0
                size: 22
                store: nav.store
                opacity: nav.dim ? 0.35 : 1
                scale: navHover.hovered && !app.still ? 1.12 : 1
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }
                Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: 140 } }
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
                width: 24; height: 24; radius: 12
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
            tint: "#a32020"  // Humble's red: the Store took over its place
            active: win.storeOpen
            onPicked: win.storeOpen ? win.storePage.close() : win.openStore()
        }
        Repeater {
            model: win.orderedStores
            NavItem {
                required property var modelData
                // Prism Launcher shows as soon as it is on the PC, even before its first instance.
                // Humble Bundle shows only with games of yours: its Choice and bundles are in the Store.
                visible: win.storeShown(modelData) && win.sideOn(modelData.id)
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
                visible: win.sideOn(modelData.id)
                label: modelData.label
                icon: modelData.icon
                active: library.shelf === modelData.id && !library.showHidden && !win.smartActive
                onPicked: { if (win.storePage) win.storePage.close(); library.showHidden = false; library.installedOnly = false; library.storeFilter = ""; library.shelf = modelData.id }
            }
        }
        NavItem {
            visible: win.sideOn("friends")
            label: qsTr("Play with friends")
            icon: "user-round"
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
                width: 24; height: 24; radius: 12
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
                visible: modelData.id !== "fav" || modelData.count > 0 || active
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
                label: modelData.name
                icon: ({ "s:playing": "gamepad-2", "s:want": "clock", "s:finished": "check", "s:dropped": "x" })[modelData.id] || "bookmark"
                count: modelData.count
                active: library.shelf === modelData.id && !library.showHidden
                onPicked: { library.showHidden = false; library.installedOnly = false; library.storeFilter = ""; library.shelf = modelData.id }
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
            implicitWidth: 28; implicitHeight: 32; radius: 9
            Layout.alignment: Qt.AlignHCenter
            color: on ? theme.primaryContainer : tiHover.hovered ? theme.surfaceContainerHigh : "transparent"
            // Slate: on a coloured tile, like the sidebar's other icons
            Rectangle { visible: win.slate; anchors.centerIn: parent; width: 24; height: 24; radius: 7; color: win.navColour(ti.icon) }
            Icon { anchors.centerIn: parent; name: ti.icon; size: win.slate ? 14 : 17
                   color: win.slate ? "white" : ti.on ? theme.onPrimaryContainer : theme.onSurfaceVariant }
            Rectangle { visible: ti.alert; width: 8; height: 8; radius: 4; color: theme.error; anchors { right: parent.right; top: parent.top; margins: 4 } }
            HoverHandler { id: tiHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: ti.picked() }
            ToolTip.visible: tiHover.hovered; ToolTip.text: ti.tip; ToolTip.delay: 300
        }

    }
    }
}
