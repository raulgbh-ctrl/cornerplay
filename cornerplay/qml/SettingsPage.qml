import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Settings: Appearance, TV & sound, Games, People, Library and Advanced, with a search over every row.
// Built the first time it is opened (Main.qml, needPrefs), then kept. win is the main window.
KDialog {
    id: prefs
    objectName: "prefs"
    required property var win  // the main window: its look, the people, the dialogs Settings opens (win.parts)
    readonly property alias find: prefsFind  // Ctrl+F (Main.qml)
    theme: win.theme
    heading: qsTr("Settings")
    headingIcon: "sliders-horizontal"
    width: Math.min(win.width - 60, 800)  // the six tabs on one line; they wrap when they must (Romanian)
    property int tab: 0
    onTabChanged: { prefsScroll.contentY = 0; if (!app.light) tabSwap.restart() }
    ParallelAnimation {
        id: tabSwap
        NumberAnimation { target: prefsScroll; property: "opacity"; from: 0; to: 1; duration: 220; easing.type: Easing.OutCubic }
        NumberAnimation { target: prefsSlide; property: "y"; from: 18; to: 0; duration: 260; easing.type: Easing.OutCubic }
    }
    // Search: matching options light up; the first page with a match opens; tabs show counts.
    property string query: ""
    property var counts: []
    function hitsIn(item) {
        let n = 0
        for (const c of item.children || []) {
            if (c.hit === true) n++
            n += hitsIn(c)
        }
        return n
    }
    function firstHit(item) {
        for (const c of item.children || []) {
            if (c.hit === true) return c
            const d = firstHit(c)
            if (d) return d
        }
        return null
    }
    onQueryChanged: Qt.callLater(function() {
        const stack = prefsStack.item
        if (!stack) return
        counts = query ? [...Array(stack.children.length).keys()].map(i => hitsIn(stack.children[i])) : []
        if (query && counts.length && !counts[tab]) {
            const i = counts.findIndex(n => n > 0)
            if (i >= 0) tab = i
        }
        Qt.callLater(function() {
            const hit = query ? firstHit(stack.children[tab]) : null
            if (hit) prefsScroll.contentY = Math.max(0, hit.mapToItem(stack, 0, 0).y - 20)
        })
    })
    onClosed: { query = ""; prefsFind.text = "" }
    property bool wasOpened: false
    onAboutToShow: { wasOpened = true; app.refreshSunshine() }
    onOpened: prefsFind.forceActiveFocus()  // type right away to find a setting

    contentItem: ColumnLayout {
        spacing: 18
        // Ctrl+Tab / Ctrl+PgDn: next tab; Ctrl+Shift+Tab / Ctrl+PgUp: previous.
        Shortcut { sequences: ["Ctrl+Tab", "Ctrl+PgDown"]; enabled: prefs.visible; onActivated: prefs.tab = (prefs.tab + 1) % 6 }
        Shortcut { sequences: ["Ctrl+Shift+Tab", "Ctrl+Backtab", "Ctrl+PgUp"]; enabled: prefs.visible; onActivated: prefs.tab = (prefs.tab + 5) % 6 }
        KField {
            id: prefsFind
            theme: win.theme
            Layout.fillWidth: true
            iconName: "search"
            placeholderText: app.onWindows ? qsTr("Find a setting (e.g. cover, sync)") : qsTr("Find a setting (e.g. proton, cover, sync)")
            onTextChanged: prefs.query = text.trim().toLowerCase()
        }
        Flow {  // wraps when the tab names are long (translations)
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: [{ name: qsTr("Appearance"), icon: "eye" }, { name: qsTr("TV & sound"), icon: "tv" },
                        { name: app.onWindows ? qsTr("Games") : qsTr("Games & Proton"), icon: "gamepad-2" },
                        { name: qsTr("People & sync"), icon: "user-round" }, { name: qsTr("Library"), icon: "library" },
                        { name: qsTr("Advanced"), icon: "sliders-horizontal" }]
                Chip {
                    required property var modelData
                    required property int index
                    label: modelData.name + (prefs.query && prefs.counts.length ? "  " + (prefs.counts[index] || 0) : "")
                    opacity: prefs.query && prefs.counts.length && !prefs.counts[index] ? 0.45 : 1
                    icon: modelData.icon
                    active: prefs.tab === index
                    onPicked: prefs.tab = index
                }
            }
        }

        // Appearance: the library as these settings draw it, pinned while the page scrolls under it.
        LookPreview {
            id: lookPreview
            theme: win.theme
            Layout.fillWidth: true
            visible: prefs.tab === 0 && !prefs.query && win.height > 640
        }
        // The pages scroll when they are taller than the window.
        Flickable {
            id: prefsScroll
            transform: Translate { id: prefsSlide }
            Layout.fillWidth: true
            // A StackLayout is as tall as its tallest page, so the scroll range is the current page's own
            // height: a short tab (Advanced) must end where its content ends, not scroll on into blank.
            readonly property real pageHeight: {
                const stack = prefsStack.item
                return stack && stack.children.length > prefs.tab ? stack.children[prefs.tab].implicitHeight : prefsStack.implicitHeight
            }
            Layout.preferredHeight: Math.min(pageHeight, win.height - 220 - (lookPreview.visible ? lookPreview.height + 18 : 0))
            contentHeight: pageHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: KScrollBar { }
            // The pages are built the first time Settings opens.
            Loader {
                id: prefsStack
                active: prefs.wasOpened
                width: prefsScroll.width - 20  // leaves the scrollbar its lane
                sourceComponent: StackLayout {
                    currentIndex: prefs.tab

                    // ---- Appearance
                    ColumnLayout {
                        spacing: 16
                        KButton {
                            theme: win.theme
                            iconName: "eye"
                            text: qsTr("Try them one by one")
                            onClicked: { prefs.close(); win.parts.lookTour.start("settings") }
                        }
                        Text { text: qsTr("Theme"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold }
                        Row2 {
                            label: qsTr("Theme pack")
                            hint: qsTr("Colours, title font, corners, spacing and the little touches in one pick. TV mode takes the look too. Anything below can still be changed after.")
                            Flow {
                                Layout.fillWidth: true
                                spacing: 10
                                Repeater {
                                    model: app.themePacks
                                    Rectangle {
                                        id: packTile
                                        required property var modelData
                                        readonly property bool on: app.settingsMap.theme_pack === modelData.name
                                        width: 132; height: 84
                                        radius: Math.max(4, Math.min(18, modelData.settings.card_radius))
                                        color: modelData.colours[0]
                                        border.width: on ? 3 : 1
                                        border.color: on ? theme.primary : theme.outlineVariant
                                        Rectangle {  // the accent, as a little Play button
                                            x: 12; y: 12; width: 34; height: 14
                                            radius: Math.min(7, packTile.modelData.settings.card_radius / 2)
                                            color: packTile.modelData.colours[1]
                                        }
                                        // a glimpse of the layout: the icon rail (Slate) and three covers with
                                        // the pack's own corners; the first one lit the way the pack lights it
                                        readonly property bool railed: modelData.settings.desk_skin === "slate"
                                        readonly property color shade: Qt.tint(modelData.colours[0], Qt.alpha(modelData.ink, 0.16))
                                        Rectangle {
                                            visible: packTile.railed
                                            x: 3; y: 3; width: 5; height: parent.height - 6
                                            radius: 2
                                            color: packTile.shade
                                        }
                                        Row {
                                            anchors { right: parent.right; top: parent.top; margins: 10 }
                                            spacing: 4
                                            Repeater {
                                                model: 3
                                                Rectangle {
                                                    required property int index
                                                    width: 15; height: 21
                                                    radius: Math.max(1, Math.min(5, packTile.modelData.settings.card_radius / 4))
                                                    color: index === 0 ? Qt.tint(packTile.shade, Qt.alpha(packTile.modelData.colours[1], 0.35)) : packTile.shade
                                                    border.width: index === 0 && packTile.railed ? 1.5 : 0
                                                    border.color: packTile.modelData.colours[1]
                                                }
                                            }
                                        }
                                        Text {
                                            x: 12; anchors.bottom: parent.bottom; anchors.bottomMargin: 10
                                            text: ({ Cozy: qsTr("Cozy"), Console: qsTr("Console"), Retro: qsTr("Retro"),
                                                     Gallery: qsTr("Gallery") })[packTile.modelData.name] || packTile.modelData.name
                                            font.family: packTile.modelData.font; font.pixelSize: 17; font.weight: Font.Bold
                                            color: packTile.modelData.ink
                                        }
                                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                                        TapHandler { onTapped: { app.uiSound("desk:select"); app.applyPack(packTile.modelData.name) } }
                                        Accessible.role: Accessible.Button
                                        Accessible.name: packTile.modelData.name
                                    }
                                }
                                Chip {  // back to how it looked before the first pack pick
                                    visible: Object.keys(app.settingsMap.pack_undo || {}).length > 0
                                    label: qsTr("Undo pack")
                                    icon: "history"
                                    onPicked: app.undoPack()
                                }
                                // your whole look in one file: to keep, or to give to someone
                                Chip { label: qsTr("Save look…"); icon: "download"; onPicked: win.parts.lookSave.open() }
                                Chip { label: qsTr("Load look…"); icon: "folder-open"; onPicked: win.parts.lookLoad.open() }
                            }
                        }
                        Row2 {
                            label: qsTr("Theme")
                            hint: qsTr("Follow wallpaper picks Cornerplay's colours from your desktop wallpaper and changes with it. Works with Ryoku, GNOME, KDE, Xfce, Cinnamon, MATE, Hyprland (hyprpaper, swww) and Sway.")
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Chip {
                                    label: qsTr("Follow wallpaper")
                                    active: app.settingsMap.theme_mode === "ryoku"
                                    onPicked: app.setSetting("theme_mode", "ryoku")
                                }
                                Repeater {
                                    model: app.themePresets
                                    Chip {
                                        required property string modelData
                                        label: win.themeName(modelData)
                                        active: app.settingsMap.theme_mode === modelData
                                        onPicked: app.setSetting("theme_mode", modelData)
                                    }
                                }
                                Chip {
                                    label: qsTr("Custom")
                                    active: app.settingsMap.theme_mode === "custom"
                                    onPicked: app.setCustomColor("theme_accent", win.theme.primary)
                                }
                            }
                        }
                        Row2 {
                            label: qsTr("Light and dark")
                            hint: app.settingsMap.theme_auto === "system" ? qsTr("Switches when your desktop switches between light and dark.")
                                  : app.settingsMap.theme_auto === "sunset" ? qsTr("Dark from 7 in the evening to 7 in the morning.")
                                  : qsTr("Keep the theme above, or switch between a light and a dark one with your desktop or the time of day.")
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Chip { label: qsTr("As chosen above"); active: !app.settingsMap.theme_auto; onPicked: app.setSetting("theme_auto", "") }
                                Chip { label: qsTr("Follow the desktop"); active: app.settingsMap.theme_auto === "system"; onPicked: app.setSetting("theme_auto", "system") }
                                Chip { label: qsTr("Dark after sunset"); active: app.settingsMap.theme_auto === "sunset"; onPicked: app.setSetting("theme_auto", "sunset") }
                            }
                            RowLayout {
                                visible: !!app.settingsMap.theme_auto
                                spacing: 10
                                Text { text: qsTr("Light"); color: theme.onSurfaceVariant; font.pixelSize: 13 }
                                KCombo {
                                    theme: win.theme; Layout.preferredWidth: 150
                                    model: app.lightPresets.map(n => ({ label: win.themeName(n), value: n }))
                                    Component.onCompleted: select(app.settingsMap.theme_light)
                                    onActivated: app.setSetting("theme_light", currentValue)
                                }
                                Text { text: qsTr("Dark"); color: theme.onSurfaceVariant; font.pixelSize: 13 }
                                KCombo {
                                    theme: win.theme; Layout.preferredWidth: 150
                                    model: app.darkPresets.map(n => ({ label: win.themeName(n), value: n }))
                                    Component.onCompleted: select(app.settingsMap.theme_dark)
                                    onActivated: app.setSetting("theme_dark", currentValue)
                                }
                            }
                        }
                        // Look > Complete themes: colours, corners and the title font, set together.
                        Row2 {
                            label: qsTr("Complete themes")
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Repeater {
                                    model: [
                                        { name: qsTr("Midnight"), theme: "Midnight", radius: 18, font: "geometric", bg: "#141218", fg: "#d2bcfd" },
                                        { name: qsTr("Paper"), theme: "Paper", radius: 10, font: "serif", bg: "#f6f3ee", fg: "#6750a4" },
                                        { name: qsTr("Neon"), theme: "Neon", radius: 6, font: "grotesk", bg: "#0a0a12", fg: "#3dffa8" },
                                        { name: "Nord", theme: "Nord", radius: 12, font: "geometric", bg: "#2e3440", fg: "#88c0d0" },
                                        { name: "Catppuccin", theme: "Catppuccin", radius: 20, font: "", bg: "#1e1e2e", fg: "#cba6f7" }
                                    ]
                                    Rectangle {
                                        id: pack
                                        required property var modelData
                                        readonly property bool on: app.settingsMap.theme_mode === modelData.theme && app.settingsMap.card_radius === modelData.radius
                                                                   && (app.settingsMap.title_font || "") === modelData.font
                                        width: packRow.implicitWidth + 24; height: 40; radius: Math.min(20, modelData.radius + 6)
                                        color: modelData.bg
                                        border.width: on ? 2 : 1; border.color: on ? modelData.fg : Qt.alpha(modelData.fg, 0.35)
                                        Row {
                                            id: packRow
                                            anchors.centerIn: parent
                                            spacing: 8
                                            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 14; height: 14; radius: 7; color: pack.modelData.fg }
                                            Text { anchors.verticalCenter: parent.verticalCenter; text: pack.modelData.name; color: pack.modelData.fg
                                                   font.pixelSize: 14; font.weight: Font.DemiBold
                                                   font.family: ({ geometric: "Outfit", grotesk: "Space Grotesk", serif: "Lora" })[pack.modelData.font] || "Nunito" }
                                        }
                                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                                        TapHandler { onTapped: {
                                            app.setSetting("card_radius", pack.modelData.radius)
                                            app.setSetting("title_font", pack.modelData.font)
                                            app.setSetting("theme_mode", pack.modelData.theme)
                                        } }
                                    }
                                }
                            }
                        }
                        Row2 {
                            label: qsTr("Desktop skin")
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Repeater {
                                    model: [{ id: "", name: qsTr("None") },
                                            { id: "phosphor", name: qsTr("Phosphor"), theme: "Phosphor", font: "pixel", radius: 2 },
                                            { id: "gallery", name: qsTr("Gallery"), theme: "Gallery", font: "serif", radius: 4 },
                                            { id: "arcade", name: qsTr("Arcade Night"), theme: "Arcade", font: "condensed", radius: 8 },
                                            { id: "slate", name: qsTr("Slate"), theme: "Slate", font: "condensed", radius: 8 }]
                                    Chip { required property var modelData; label: modelData.name
                                           active: (app.settingsMap.desk_skin || "") === modelData.id
                                           onPicked: {
                                               app.setSetting("desk_skin", modelData.id)
                                               if (modelData.theme) {
                                                   app.setSetting("card_radius", modelData.radius)
                                                   app.setSetting("title_font", modelData.font)
                                                   app.pickTheme(modelData.theme)  // also the dark/light choice when those follow the desktop
                                               }
                                           } }
                                }
                            }
                        }
                        Toggle {
                            visible: (app.settingsMap.desk_skin || "") === "slate"
                            label: qsTr("Slate: each game's own colour on Home's banner and in TV mode (off: your wallpaper's accent everywhere)")
                            settingKey: "slate_game_accent"
                        }
                        Text { text: qsTr("Style"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Row2 {
                            id: styleRow
                            label: qsTr("How much the library does")
                            // the style whose touches all match the settings now, or "" (your own mix)
                            readonly property string current: {
                                const m = app.settingsMap
                                for (const s of app.lookStyles)
                                    if (Object.keys(s.settings).every(k => !!m[k] === s.settings[k])) return s.name
                                return ""
                            }
                            hint: qsTr("Calm keeps it quiet. Rich adds titles, big Continue cards and the game's colour. Showcase adds the moving banner, rows, aurora and frosted glass. Colours stay as they are; every touch below can still be changed one by one.")
                                  + (styleRow.current ? "" : "  " + qsTr("Now: your own mix."))
                            Flow {
                                Layout.fillWidth: true
                                spacing: 10
                                Repeater {
                                    model: app.lookStyles
                                    Rectangle {
                                        id: styleTile
                                        required property var modelData
                                        readonly property var on_: modelData.settings
                                        readonly property bool picked: styleRow.current === modelData.name
                                        width: 150; height: 92
                                        radius: 12
                                        color: theme.surfaceContainerHigh
                                        border.width: picked ? 3 : 1
                                        border.color: picked ? theme.primary : theme.outlineVariant
                                        clip: true
                                        Rectangle {  // the game's colour, for the richer styles
                                            visible: styleTile.on_.look_ambient || styleTile.on_.look_aurora
                                            anchors.fill: parent; radius: parent.radius
                                            gradient: Gradient {
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0; color: Qt.alpha(theme.primary, styleTile.on_.look_aurora ? 0.3 : 0.16) }
                                                GradientStop { position: 1; color: "transparent" }
                                            }
                                        }
                                        Rectangle {  // the banner: taller with Showcase
                                            x: 10; y: 10; width: parent.width - 20
                                            height: styleTile.on_.look_showcase ? 22 : 12
                                            radius: 4
                                            color: Qt.alpha(theme.onSurfaceVariant, 0.25)
                                        }
                                        Row {
                                            x: 10; y: styleTile.on_.look_showcase ? 38 : 28
                                            spacing: 5
                                            Repeater {
                                                model: 5
                                                Column {
                                                    required property int index
                                                    spacing: 2
                                                    Rectangle {
                                                        width: 18; height: 24; radius: 3
                                                        color: Qt.alpha(theme.onSurfaceVariant, 0.35)
                                                        border.width: index === 0 && styleTile.on_.look_coverglow ? 1.5 : 0
                                                        border.color: theme.primary
                                                    }
                                                    Rectangle { visible: !!styleTile.on_.look_rich; width: 16; height: 3; radius: 1.5; color: Qt.alpha(theme.onSurfaceVariant, 0.4) }
                                                }
                                            }
                                        }
                                        Text {
                                            x: 10; anchors.bottom: parent.bottom; anchors.bottomMargin: 7
                                            text: ({ Calm: qsTr("Calm"), Rich: qsTr("Rich"), Showcase: qsTr("Showcase") })[styleTile.modelData.name] || styleTile.modelData.name
                                            color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold
                                        }
                                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                                        TapHandler { onTapped: { app.uiSound("desk:select"); app.applyStyle(styleTile.modelData.name) } }
                                        Accessible.role: Accessible.Button
                                        Accessible.name: styleTile.modelData.name
                                    }
                                }
                                Chip {
                                    visible: Object.keys(app.settingsMap.style_undo || {}).length > 0
                                    label: qsTr("Undo style")
                                    icon: "history"
                                    onPicked: app.undoStyle()
                                }
                            }
                        }
                        Text { text: qsTr("Colours and background"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Row2 {
                            label: qsTr("Accent colour")
                            Swatches {
                                theme: win.theme
                                Layout.fillWidth: true
                                choices: app.accentChoices
                                value: win.theme.primary
                                onPicked: colour => app.setCustomColor("theme_accent", colour)
                            }
                        }
                        Row2 {
                            label: qsTr("Background colour")
                            hint: qsTr("Picking a colour switches to a custom theme; text and panel shades are worked out from these two.")
                            Swatches {
                                theme: win.theme
                                Layout.fillWidth: true
                                choices: app.backgroundChoices
                                value: win.theme.background
                                onPicked: colour => app.setCustomColor("theme_bg", colour)
                            }
                        }
                        Row2 {
                            label: qsTr("Background")
                            hint: qsTr("Behind the library. A collection can have its own picture too (the \u00D7 next to it in the sidebar).")
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Chip { label: qsTr("Plain"); active: !app.settingsMap.bg_mode; onPicked: app.setSetting("bg_mode", "") }
                                Chip { label: qsTr("Moving gradient"); active: app.settingsMap.bg_mode === "gradient"; onPicked: app.setSetting("bg_mode", "gradient") }
                                Chip { label: qsTr("Last played game"); active: app.settingsMap.bg_mode === "game"; onPicked: app.setSetting("bg_mode", "game") }
                                Chip { label: qsTr("Picture…"); active: app.settingsMap.bg_mode === "picture"; onPicked: win.parts.bgFile.open() }
                            }
                        }
                        Toggle { visible: app.settingsMap.theme_mode === "ryoku"; label: qsTr("Show the wallpaper behind Cornerplay (blurred)"); settingKey: "wallpaper_backdrop" }
                        Toggle { label: qsTr("Warmer colours in the evening and at night"); settingKey: "evening_warmth" }
                        Toggle { label: qsTr("Seasonal touches: snow in winter, leaves in autumn and Halloween, petals in spring, and the accent leaning toward the season"); settingKey: "seasonal" }
                        Toggle { label: qsTr("The game's colour: a soft glow behind the library and coloured shadows under covers"); settingKey: "look_ambient" }
                        Toggle { label: qsTr("Aurora: three colours from the game's cover drift behind the library"); settingKey: "look_aurora" }
                        Toggle { label: qsTr("Frosted glass: the sidebar over the last game's art"); settingKey: "look_glass" }
                        Toggle { label: qsTr("The window as art: the game under the pointer fills the whole window"); settingKey: "look_fullart" }
                        Text { text: qsTr("Layout"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Row2 {
                            label: qsTr("Home layout")
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Repeater {
                                    model: [{ id: "", name: qsTr("Covers") }, { id: "bento", name: qsTr("Bento") }, { id: "console", name: qsTr("Console") },
                                            { id: "magazine", name: qsTr("Magazine") }, { id: "coverflow", name: qsTr("Cover Flow") }]
                                    Chip { required property var modelData; label: modelData.name
                                           active: (app.settingsMap.home_layout || "") === modelData.id
                                           onPicked: app.setSetting("home_layout", modelData.id) }
                                }
                            }
                        }
                        Row2 {
                            label: qsTr("Sidebar")
                            hint: qsTr("Put the stores in your own order with the arrows, and hide what you do not use with the eye. All games always stays.")
                            Repeater {
                                model: [{ id: "installed", name: qsTr("Installed"), icon: "hard-drive" },
                                        { id: "store", name: qsTr("Store"), icon: "gift" }]
                                        .concat(win.orderedStores.filter(win.storeShown).map(x => ({ id: x.id, name: x.name, store: x.id, movable: true })))
                                        .concat([{ id: "playing", name: qsTr("Recently played"), icon: "history" },
                                                 { id: "added", name: qsTr("Recently added"), icon: "sparkles" },
                                                 { id: "together", name: qsTr("Play together"), icon: "gamepad-2" },
                                                 { id: "friends", name: qsTr("Play with friends"), icon: "user-round" }])
                                RowLayout {
                                    id: sideRow
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 10
                                    readonly property bool shown: win.sideOn(modelData.id)
                                    StoreTile { size: 22; store: sideRow.modelData.store || ""; glyph: sideRow.modelData.icon || ""
                                                tint: sideRow.modelData.icon ? win.navColour(sideRow.modelData.icon) : "transparent"
                                                opacity: sideRow.shown ? 1 : 0.35 }
                                    Text { Layout.fillWidth: true; text: sideRow.modelData.name; color: theme.onSurface; opacity: sideRow.shown ? 1 : 0.5; font.pixelSize: 13 }
                                    Repeater {
                                        model: sideRow.modelData.movable ? [{ i: "chevron-up", d: -1, t: qsTr("Up") }, { i: "chevron-down", d: 1, t: qsTr("Down") }] : []
                                        Rectangle {
                                            required property var modelData
                                            width: 28; height: 28; radius: 7
                                            color: arrowHover.hovered ? theme.surfaceContainerHighest : "transparent"
                                            Icon { anchors.centerIn: parent; name: parent.modelData.i; size: 15; color: theme.onSurfaceVariant }
                                            HoverHandler { id: arrowHover; cursorShape: Qt.PointingHandCursor }
                                            TapHandler { onTapped: win.moveStore(sideRow.modelData.id, parent.modelData.d) }
                                            Accessible.role: Accessible.Button; Accessible.name: parent.modelData.t + " " + sideRow.modelData.name
                                        }
                                    }
                                    Rectangle {
                                        width: 28; height: 28; radius: 7
                                        color: eyeHover.hovered ? theme.surfaceContainerHighest : "transparent"
                                        Icon { anchors.centerIn: parent; name: sideRow.shown ? "eye" : "eye-off"; size: 15; color: sideRow.shown ? theme.onSurfaceVariant : theme.outline }
                                        HoverHandler { id: eyeHover; cursorShape: Qt.PointingHandCursor }
                                        TapHandler { onTapped: win.toggleSide(sideRow.modelData.id) }
                                        Accessible.role: Accessible.Button; Accessible.name: (sideRow.shown ? qsTr("Hide ") : qsTr("Show ")) + sideRow.modelData.name
                                    }
                                }
                            }
                        }
                        Toggle { label: qsTr("Sidebar in the game's colour"); settingKey: "look_sidebar" }
                        Toggle { visible: (app.settingsMap.desk_skin || "") === "slate"
                                 label: qsTr("Show the sidebar's names, not just its icons"); settingKey: "side_names" }
                        Row2 {
                            label: qsTr("Spacing")
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Repeater {
                                    model: [{ id: "compact", name: qsTr("Compact") }, { id: "comfortable", name: qsTr("Comfortable") }, { id: "roomy", name: qsTr("Roomy") }]
                                    Chip { required property var modelData; label: modelData.name
                                           active: (app.settingsMap.density || "comfortable") === modelData.id
                                           onPicked: app.setSetting("density", modelData.id) }
                                }
                            }
                        }
                        Toggle { label: qsTr("Floating search with quick filters"); settingKey: "look_search" }
                        Toggle { label: qsTr("Cornerplay draws its own title bar, in its colours (the same on every desktop)"); settingKey: "own_titlebar" }
                        Toggle { label: qsTr("Island: a pill at the top for the download, the game running, or the time"); settingKey: "look_island" }
                        Text { text: qsTr("Home"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Toggle { label: qsTr("Welcome back: Home says which game you were in, when and how far"); settingKey: "look_welcome" }
                        Toggle { label: qsTr("Big titles and a greeting"); settingKey: "look_titles" }
                        Toggle { label: qsTr("Showcase banner: taller, drifting, turns between your last three games"); settingKey: "look_showcase" }
                        Toggle { label: qsTr("Home as rows: Continue, Ready to play, Recently added, Not played yet"); settingKey: "look_shelves" }
                        Toggle { label: qsTr("Big Continue playing cards, with hours and achievements"); settingKey: "look_wide" }
                        Text { text: qsTr("Covers"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Row2 {
                            label: qsTr("Cover size")
                            KSlider {
                                theme: win.theme; Layout.fillWidth: true; unit: " px"
                                from: 130; to: 320; stepSize: 2
                                value: app.settingsMap.card_size
                                onMoved: app.setSetting("card_size", value)
                            }
                        }
                        KButton {
                            theme: win.theme
                            text: app.settingsMap.card_size >= 250 ? qsTr("Back to normal tiles") : qsTr("Large tiles (touchscreens)")
                            iconName: "layout-grid"
                            onClicked: app.setSetting("card_size", app.settingsMap.card_size >= 250 ? 196 : 270)
                        }
                        Row2 {
                            label: qsTr("Corner roundness")
                            KSlider {
                                theme: win.theme; Layout.fillWidth: true; unit: " px"
                                from: 0; to: 28; stepSize: 1
                                value: app.settingsMap.card_radius
                                onMoved: app.setSetting("card_radius", value)
                            }
                        }
                        Row2 {
                            label: qsTr("Cover shadows")
                            KCombo {
                                theme: win.theme; Layout.fillWidth: true
                                model: [{ label: qsTr("None (flat)"), value: "none" }, { label: qsTr("Soft"), value: "soft" }, { label: qsTr("Deep"), value: "deep" }]
                                Component.onCompleted: select(app.settingsMap.card_shadow || "none")
                                onActivated: app.setSetting("card_shadow", currentValue)
                            }
                        }
                        Toggle { label: qsTr("Always show game titles"); settingKey: "show_titles" }
                        Toggle { label: qsTr("Rich covers: title and time played under them, grey until pointed at when not installed"); settingKey: "look_rich" }
                        Toggle { label: qsTr("Show the store on a cover when pointed at"); settingKey: "show_badges" }
                        Toggle { label: qsTr("Show the ProtonDB rating on a cover when pointed at"); settingKey: "show_protondb" }
                        Toggle { label: qsTr("Dim games that are not installed"); settingKey: "dim_uninstalled" }
                        Toggle { label: qsTr("A card with the game's details when the pointer rests on a cover"); settingKey: "hover_preview" }
                        Toggle { label: qsTr("Covers open up into a wide card with art, trailer and Play"); settingKey: "look_expand" }
                        Toggle { label: qsTr("Covers tilt toward the pointer"); settingKey: "card_tilt" }
                        Toggle { label: qsTr("Cover glow: the cover you point at glows in its own colours"); settingKey: "look_coverglow" }
                        Toggle { label: qsTr("Play a game's trailer inside its cover while pointed at"); settingKey: "hover_trailers" }
                        Toggle { label: qsTr("Animated covers: the covers on screen move, when SteamGridDB has animated art for them (needs its key, under Advanced)"); settingKey: "desk_animated" }
                        Toggle { label: qsTr("Covers shimmer while their art loads"); settingKey: "look_skeleton" }
                        Toggle { label: qsTr("Motion: covers come in one after another"); settingKey: "look_motion" }
                        Text { text: qsTr("Game page"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Toggle { label: qsTr("Game page: tall drifting art in the game's colour"); settingKey: "look_page" }
                        Toggle { label: qsTr("Game page: section tabs, a header that stays, achievements as a ring"); settingKey: "look_pagetabs" }
                        Toggle { label: qsTr("Play turns into a ring while the game starts"); settingKey: "look_playring" }
                        Text { text: qsTr("Text and size"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Row2 {
                            label: qsTr("Font for game titles")
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Repeater {
                                    model: [{ id: "", name: qsTr("Rounded"), family: "Nunito" }, { id: "condensed", name: qsTr("Condensed"), family: "Barlow Condensed" },
                                            { id: "serif", name: qsTr("Serif"), family: "Lora" }, { id: "pixel", name: qsTr("Pixel"), family: "Silkscreen" },
                                            { id: "geometric", name: qsTr("Geometric"), family: "Outfit" }, { id: "grotesk", name: qsTr("Grotesk"), family: "Space Grotesk" }]
                                    Rectangle {  // each choice shown in its own font
                                        required property var modelData
                                        readonly property bool on: (app.settingsMap.title_font || "") === modelData.id
                                        width: fontName.implicitWidth + 28; height: 34; radius: 17
                                        color: on ? theme.primaryContainer : fontHover.hovered ? theme.surfaceContainerHighest : theme.surfaceContainerHigh
                                        border.width: 1; border.color: on ? theme.primary : theme.outlineVariant
                                        Text { id: fontName; anchors.centerIn: parent; text: modelData.name; font.family: modelData.family
                                               font.pixelSize: 14; font.weight: Font.DemiBold
                                               color: parent.on ? theme.onPrimaryContainer : theme.onSurface }
                                        HoverHandler { id: fontHover; cursorShape: Qt.PointingHandCursor }
                                        TapHandler { onTapped: app.setSetting("title_font", modelData.id) }
                                    }
                                }
                            }
                        }
                        RowLayout {
                            spacing: 10
                            Row2 {
                                label: qsTr("Interface size (text and buttons)")
                                hint: qsTr("Applies after a restart.")
                                KCombo {
                                    theme: win.theme; Layout.fillWidth: true
                                    model: [{ label: qsTr("Automatic (bigger on large unscaled screens)"), value: 0.0 },
                                            { label: qsTr("Normal (100%)"), value: 1.0 }, { label: qsTr("Larger (115%)"), value: 1.15 },
                                            { label: qsTr("Larger still (130%)"), value: 1.3 }, { label: "150%", value: 1.5 },
                                            { label: qsTr("200% (4K at 100%)"), value: 2.0 }]
                                    Component.onCompleted: select(app.settingsMap.ui_scale || 0.0)
                                    onActivated: app.setSetting("ui_scale", currentValue)
                                }
                            }
                            KButton { theme: win.theme; Layout.alignment: Qt.AlignBottom; text: qsTr("Restart now"); iconName: "refresh-cw"; onClicked: app.restartApp() }
                        }
                        Row2 {
                            label: qsTr("Language")
                            hint: qsTr("Applies after a restart.")
                            KCombo {
                                theme: win.theme; Layout.fillWidth: true
                                model: [{ label: qsTr("Automatic (the system's)"), value: "" }].concat(app.languages)
                                Component.onCompleted: select(app.settingsMap.language || "")
                                onActivated: app.setSetting("language", currentValue)
                            }
                        }
                        Row2 {
                            label: qsTr("Accessibility")
                            hint: qsTr("Interface size above makes text and buttons bigger. Read aloud uses your system's voice (speech-dispatcher or espeak-ng), or one Cornerplay downloads for you.")
                            Toggle { label: qsTr("High contrast: text, outlines and edges toward black and white"); settingKey: "a11y_contrast" }
                            Toggle { label: qsTr("Reduce motion: no sliding, zooming, drifting art or trailers"); settingKey: "a11y_motion" }
                            RowLayout {
                                spacing: 10
                                Toggle { Layout.fillWidth: true; label: qsTr("Read aloud in TV mode: what is selected, as you move"); settingKey: "a11y_speak" }
                                KButton { theme: win.theme; visible: !app.speechAvailable && app.canGetVoice; text: qsTr("Get a voice (10 MB)"); iconName: "download"
                                          onClicked: app.getVoice() }
                            }
                            RowLayout {
                                spacing: 10
                                Text { text: qsTr("Colour-blind friendly colours"); color: theme.onSurface; font.pixelSize: 13; Layout.fillWidth: true }
                                KCombo { theme: win.theme; Layout.preferredWidth: 200
                                         model: [{ label: qsTr("Off"), value: "" }, { label: qsTr("Red-green (most common)"), value: "redgreen" },
                                                 { label: qsTr("Blue-yellow"), value: "blueyellow" }]
                                         Component.onCompleted: select(app.settingsMap.a11y_colours || "")
                                         onActivated: app.setSetting("a11y_colours", currentValue) }
                            }
                        }
                    }

                    // ---- TV & sound
                    ColumnLayout {
                        spacing: 16
                        Text { text: qsTr("TV mode"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold }
                        Row2 {
                            label: qsTr("TV mode's look")
                            hint: qsTr("Phosphor: an old screen's scanlines and pixel titles. Gallery: calm and flat, bigger covers, no moving art. Arcade Night: a dark room with a neon glow around the game in focus. Slate: condensed titles and a crisp outline in your accent around the game in focus.")
                            KCombo {
                                theme: win.theme; Layout.fillWidth: true
                                model: [{ label: qsTr("Cornerplay"), value: "" }, { label: qsTr("Phosphor"), value: "phosphor" },
                                        { label: qsTr("Gallery"), value: "gallery" }, { label: qsTr("Arcade Night"), value: "arcade" },
                                        { label: qsTr("Slate"), value: "slate" }]
                                Component.onCompleted: select(app.settingsMap.tv_skin || "")
                                onActivated: app.setSetting("tv_skin", currentValue)
                            }
                        }
                        // Which screen TV mode opens on (tvscreen.py): the TV when one is plugged in.
                        Row2 {
                            label: qsTr("Screen for TV mode")
                            hint: qsTr("Automatic: a TV or monitor plugged in next to this PC's own screen, at its best resolution and refresh rate on Hyprland; everything goes back when you leave TV mode.")
                            KCombo {
                                theme: win.theme
                                Layout.preferredWidth: 340
                                model: [{ label: qsTr("Automatic (a TV when one is plugged in)"), value: "auto" },
                                        { label: qsTr("The screen the window is on"), value: "" }]
                                       .concat(Qt.application.screens.map(x => ({ label: x.name + (x.model ? "  ·  " + x.model : ""), value: x.name })))
                                Component.onCompleted: select(app.settingsMap.tv_screen === undefined ? "auto" : app.settingsMap.tv_screen)
                                onActivated: app.setSetting("tv_screen", currentValue)
                            }
                        }
                        Row2 {
                            label: qsTr("TV mode screensaver")
                            hint: qsTr("Your recently played games' art drifts by with the clock after a few quiet minutes. Any button wakes it.")
                            KCombo {
                                id: saverPick
                                theme: win.theme
                                Layout.preferredWidth: 200
                                model: [{ label: qsTr("After 3 minutes"), value: 3 }, { label: qsTr("After 5 minutes"), value: 5 },
                                        { label: qsTr("After 10 minutes"), value: 10 }, { label: qsTr("After 20 minutes"), value: 20 },
                                        { label: qsTr("Never"), value: 0 }]
                                Component.onCompleted: select(app.settingsMap.tv_screensaver)
                                onActivated: app.setSetting("tv_screensaver", currentValue)
                            }
                        }
                        Toggle { label: qsTr("TV mode: ask \"Who's playing?\" at start (when several people use this PC)"); settingKey: "tv_who" }
                        Toggle { label: qsTr("TV mode: start-up animation and chime"); settingKey: "tv_intro" }
                        Toggle { label: qsTr("TV mode: covers reflected on the shelf"); settingKey: "tv_reflection" }
                        Toggle { visible: typeof canPlayVideo !== "undefined" && canPlayVideo; label: qsTr("TV mode: play the focused game's trailer (muted)"); settingKey: "tv_trailers" }
                        Toggle { label: qsTr("TV mode: animated covers and banners (SteamGridDB key needed; only when plugged in)"); settingKey: "tv_animated" }
                        Toggle { label: qsTr("TV mode: the controller buzzes lightly when moving and choosing"); settingKey: "tv_rumble" }
                        // A login session (loginsession.py): one password to add or remove.
                        Text { visible: app.sessionPackaged; Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 12
                               text: qsTr("\"Cornerplay (TV)\" is at the login screen (it came with Cornerplay): straight into TV mode, like a console.") }
                        Toggle { visible: !app.sessionPackaged && (app.sessionAvailable || app.sessionInstalled)
                                 label: qsTr("\"Cornerplay (TV)\" at the login screen: straight into TV mode, like a console (asks for your password)")
                                 state: app.sessionInstalled
                                 act: on => app.setLoginSession(on) }
                        RowLayout {
                            visible: app.sessionOutdated
                            Layout.fillWidth: true
                            spacing: 10
                            Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 12
                                   text: qsTr("The TV session was added by an older Cornerplay. The new one starts Cornerplay again after a crash instead of going back to the login screen.") }
                            KButton { theme: win.theme; primary: true; iconName: "refresh-cw"; text: qsTr("Update the session"); onClicked: app.setLoginSession(true) }
                        }
                        // Boot straight into it (loginsession.set_autologin: a file of its own in the login screen's settings)
                        Toggle { visible: !app.onWindows && (app.sessionPackaged || app.sessionInstalled)
                                 enabled: app.sessionAutologin.on || !app.sessionAutologin.why
                                 label: qsTr("Start in Cornerplay (TV) when the PC turns on, without the login screen (asks for your password)")
                                 state: !!app.sessionAutologin.on
                                 act: on => app.setSessionAutologin(on) }
                        Text { visible: !app.onWindows && (app.sessionPackaged || app.sessionInstalled) && !!app.sessionAutologin.why && !app.sessionAutologin.on
                               Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.outline; font.pixelSize: 12
                               text: app.sessionAutologin.why }
                        Text { text: qsTr("Sound"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Toggle { label: qsTr("Soft sounds when opening a game and pressing Play"); settingKey: "desk_sounds" }
                        Row2 {
                            visible: typeof canPlayVideo !== "undefined" && canPlayVideo
                            label: qsTr("Background sound")
                            hint: qsTr("Quietly, while you browse. It fades out when a game starts or Cornerplay goes to the background.")
                            KCombo {
                                theme: win.theme; Layout.fillWidth: true
                                model: [{ label: qsTr("None"), value: "" }, { label: qsTr("Rain on the window"), value: "rain" },
                                        { label: qsTr("A crackling fire"), value: "fire" }, { label: qsTr("Calm music"), value: "music" }]
                                Component.onCompleted: select(app.settingsMap.desk_ambience || "")
                                onActivated: app.setSetting("desk_ambience", currentValue)
                            }
                        }
                        Toggle { label: qsTr("TV mode: soft sounds when moving and choosing"); settingKey: "tv_sounds" }
                        Toggle { visible: typeof canPlayVideo !== "undefined" && canPlayVideo; label: qsTr("TV mode: calm background music (quiet during trailers and games)"); settingKey: "tv_music" }
                        Text { text: qsTr("Room lights"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Row2 {
                            label: qsTr("Room lights in the game's colour")
                            hint: qsTr("Follows the game in focus in TV mode and the game you play. OpenRGB: turn on its SDK server (OpenRGB's SDK Server tab). Philips Hue: type the bridge's address, press its round button, then Pair.")
                            KCombo {
                                theme: win.theme; Layout.fillWidth: true
                                model: [{ label: qsTr("Off"), value: "" }, { label: "OpenRGB", value: "openrgb" }, { label: "Philips Hue", value: "hue" }]
                                Component.onCompleted: select(app.settingsMap.lights || "")
                                onActivated: app.setSetting("lights", currentValue)
                            }
                        }
                        RowLayout {
                            visible: app.settingsMap.lights === "hue"
                            Layout.fillWidth: true
                            spacing: 8
                            KField { id: hueIp; theme: win.theme; Layout.fillWidth: true; placeholderText: qsTr("Hue bridge address (e.g. 192.168.0.20)")
                                     text: app.settingsMap.hue_bridge || "" }
                            KField { theme: win.theme; Layout.preferredWidth: 110; placeholderText: qsTr("Room id (0: all)")
                                     text: app.settingsMap.hue_group || "0"; onEditingFinished: app.setSetting("hue_group", text.trim() || "0") }
                            KButton { theme: win.theme; text: app.settingsMap.hue_user ? qsTr("Paired · Pair again") : qsTr("Pair"); iconName: "link"
                                      enabled: hueIp.text.trim() !== ""; onClicked: app.pairHue(hueIp.text) }
                        }
                        Text { text: qsTr("Phone remote"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Toggle { label: qsTr("Phone remote and web library on your home network (a code keeps others out)"); settingKey: "phone_remote" }
                        Text {
                            visible: !!app.remoteInfo.on || !!app.remoteInfo.error
                            Layout.fillWidth: true; wrapMode: Text.WordWrap; font.pixelSize: 12
                            color: app.remoteInfo.error ? theme.error : theme.onSurfaceVariant
                            text: app.remoteInfo.error || qsTr("On a phone or another PC: %1  ·  code %2  (the web library is at %1web)").arg(app.remoteInfo.url).arg(app.remoteInfo.code)
                        }
                        // Phones that typed the code once stay paired (remote.py): forget them all here
                        KButton { visible: !!app.remoteInfo.on && app.remoteInfo.phones > 0
                                  theme: win.theme; iconName: "trash-2"
                                  text: qsTr("Forget %n paired phone(s)", "", app.remoteInfo.phones || 0)
                                  onClicked: app.forgetPhones() }
                    }

                    // ---- Games & Proton
                    ColumnLayout {
                        spacing: 16
                        Text { text: qsTr("Proton"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold }
                        Row2 {
                            linuxOnly: true
                            label: qsTr("Default Proton version")
                            hint: qsTr("Used for Epic, GOG, Amazon and Battle.net games; each game can pick its own under Options. Steam games use the version set inside Steam.")
                            KCombo {
                                id: protonBox
                                theme: win.theme; Layout.fillWidth: true
                                model: app.protonVersions
                                onModelChanged: select(app.settingsMap.proton)
                                Component.onCompleted: select(app.settingsMap.proton)
                                onActivated: app.setSetting("proton", currentValue)
                            }
                        }
                        // Proton-CachyOS: tuned builds from CachyOS (faster v3 build on newer CPUs).
                        Rectangle {
                            Layout.fillWidth: true
                            visible: !app.onWindows
                            implicitHeight: cachyRow.implicitHeight + 28
                            radius: 12
                            color: theme.surfaceContainerHigh
                            Component.onCompleted: if (!app.onWindows) app.checkCachy()
                            ColumnLayout {
                                id: cachyRow
                                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                                spacing: 8
                                RowLayout {
                                    spacing: 10
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Proton-CachyOS"); color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold }
                                        Text {
                                            Layout.fillWidth: true
                                            wrapMode: Text.WordWrap
                                            font.pixelSize: 12
                                            color: app.cachyStatus.error ? theme.error : theme.onSurfaceVariant
                                            text: app.cachyStatus.error ? app.cachyStatus.error
                                                  : app.cachyStatus.busy ? qsTr("Downloading ") + Math.floor(app.cachyStatus.progress) + qsTr("%  (about 400 MB)")
                                                  : (app.cachyStatus.installed ? qsTr("Installed: ") + app.cachyStatus.installed.replace("proton-cachyos-", "") : qsTr("Performance-tuned Proton from CachyOS; often faster. Not downloaded yet"))
                                                    + (app.cachyStatus.latest ? (app.cachyStatus.upToDate ? qsTr("  ·  up to date") : qsTr("  ·  newest: ") + app.cachyStatus.latest) : "")
                                        }
                                    }
                                    KButton {
                                        theme: win.theme
                                        primary: !app.cachyStatus.upToDate
                                        enabled: !app.cachyStatus.busy
                                        text: app.cachyStatus.upToDate ? qsTr("Check again") : qsTr("Download latest")
                                        onClicked: app.cachyStatus.upToDate ? app.checkCachy() : app.downloadCachy()
                                    }
                                }
                                Rectangle {
                                    visible: !!app.cachyStatus.busy
                                    Layout.fillWidth: true
                                    height: 5; radius: 3
                                    color: theme.surfaceContainerHighest
                                    Rectangle { height: parent.height; radius: 3; color: theme.primary; width: parent.width * (app.cachyStatus.progress || 0) / 100 }
                                }
                            }
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            visible: !app.onWindows
                            implicitHeight: geCol.implicitHeight + 28
                            radius: 12
                            color: theme.surfaceContainerHigh
                            Component.onCompleted: if (!app.onWindows) app.checkGe()
                            ColumnLayout {
                                id: geCol
                                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                                spacing: 8
                                RowLayout {
                                    spacing: 10
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("GE-Proton"); color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold }
                                        Text {
                                            Layout.fillWidth: true
                                            wrapMode: Text.WordWrap
                                            font.pixelSize: 12
                                            color: app.geStatus.error ? theme.error : theme.onSurfaceVariant
                                            text: app.geStatus.error ? app.geStatus.error
                                                  : app.geStatus.busy ? qsTr("Downloading ") + Math.floor(app.geStatus.progress) + qsTr("%  (about 570 MB)")
                                                  : (app.geStatus.installed ? qsTr("Installed: ") + app.geStatus.installed.replace("-x86_64", "") : qsTr("Not downloaded yet"))
                                                    + (app.geStatus.latest ? (app.geStatus.upToDate ? qsTr("  ·  up to date") : qsTr("  ·  newest: ") + app.geStatus.latest) : "")
                                        }
                                    }
                                    KButton {
                                        theme: win.theme
                                        primary: !app.geStatus.upToDate
                                        enabled: !app.geStatus.busy
                                        text: app.geStatus.upToDate ? qsTr("Check again") : qsTr("Download latest")
                                        onClicked: app.geStatus.upToDate ? app.checkGe() : app.downloadGe()
                                    }
                                }
                                Rectangle {
                                    visible: !!app.geStatus.busy
                                    Layout.fillWidth: true
                                    height: 5; radius: 3
                                    color: theme.surfaceContainerHighest
                                    Rectangle { height: parent.height; radius: 3; color: theme.primary; width: parent.width * (app.geStatus.progress || 0) / 100 }
                                }
                                Rectangle { Layout.fillWidth: true; height: 1; color: theme.outlineVariant }
                                RowLayout {
                                    spacing: 10
                                    Text {
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                        font.pixelSize: 12
                                        color: theme.onSurfaceVariant
                                        text: qsTr("Steam's own Proton builds (Proton Experimental, Proton 10…) are listed above once Steam has downloaded them.")
                                    }
                                    KButton { theme: win.theme; text: qsTr("Get from Steam"); onClicked: app.getSteamProton() }
                                    KButton { theme: win.theme; text: qsTr("Rescan"); onClicked: app.rescanProtons() }
                                }
                            }
                        }
                        // Linux extras: NTSYNC, the graphics card on two-card PCs, safety copies on btrfs.
                        Toggle { visible: app.ntsyncAvailable; label: qsTr("NTSYNC for Proton games (smoother; the kernel has it)"); settingKey: "ntsync" }
                        Text { text: qsTr("Starting games"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        // Store apps out of sight (launcherhide.py): Hyprland moves their windows away, Windows hides them.
                        Toggle { visible: app.hyprland || app.onWindows
                                 label: app.onWindows ? qsTr("Keep store apps hidden while their games start: Steam, Battle.net, Prism (they show when they need you)")
                                                      : qsTr("Keep store apps hidden while their games start: Steam, Battle.net, Nexus, Prism (they show when they need you)")
                                 settingKey: "launchers_hide" }
                        Toggle { label: qsTr("Keep store sign-ins fresh in the background (Epic, GOG, Amazon, Steam), so a game never stops to ask"); settingKey: "keep_signed_in" }
                        Toggle { visible: app.hyprland; label: qsTr("Battle.net: ready in the background, so its games start in seconds (uses some memory)"); settingKey: "battlenet_warm" }
                        Toggle { label: qsTr("GOG: install the Linux version when a game has one (no Proton needed)"); settingKey: "gog_native" }
                        Toggle { linuxOnly: true
                                 label: qsTr("GOG: achievements and stats without GOG Galaxy (comet, the open-source stand-in Heroic uses, runs beside each game)")
                                 settingKey: "gog_comet" }
                        Toggle { label: qsTr("Checks before a game (low battery, a download running, a full drive)"); settingKey: "prelaunch_checks" }
                        Toggle { visible: app.canCompress; label: qsTr("A free safety copy before a game updates (btrfs), to undo a bad update for a week"); settingKey: "update_safety" }
                        Text { text: qsTr("While you play"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Toggle { label: qsTr("Do not disturb (on Ryoku: its Game Mode)"); settingKey: "focus_dnd" }
                        Toggle { label: qsTr("Keep the screen on and the PC awake"); settingKey: "focus_awake" }
                        Toggle { label: qsTr("Performance power mode, back to yours after"); settingKey: "focus_power" }
                        // sched-ext LAVD (scx.py): turning it on asks for the administrator's password once.
                        Toggle { visible: app.schedulerAvailable; linuxOnly: true
                                 label: qsTr("Gaming CPU scheduler (LAVD), back to yours after — asks for your password once")
                                 state: !!app.settingsMap.focus_scheduler
                                 act: on => app.setGamingScheduler(on) }
                        Toggle { label: qsTr("Pause downloads, carry on after"); settingKey: "focus_downloads" }
                        Toggle { label: qsTr("Tell me of each achievement I unlock while playing (GOG, Epic and Xbox; Steam shows its own), and list them after the game"); settingKey: "ach_watch" }
                        Toggle { visible: app.hyprland; label: qsTr("Low-latency mode: full-screen games may tear, variable refresh on (Ryoku: its Game Mode)"); settingKey: "focus_lowlat" }
                        Toggle { visible: app.hyprland; label: qsTr("Games open on an empty workspace; back to yours when they close"); settingKey: "game_workspace" }
                        Toggle { label: qsTr("Installs, updates and compression at low priority, so the game you play never stutters"); settingKey: "jobs_low_priority" }
                        Toggle { label: qsTr("Clips: keep the last 30 seconds of a game, saved from quick access (Guide + A)"); settingKey: "clips"
                                 enabled: app.clipsAvailable }
                        Text { visible: !app.clipsAvailable; text: qsTr("Clips need gpu-screen-recorder (install it from your distribution's packages).")
                               color: theme.outline; font.pixelSize: 12; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                        Text { text: qsTr("Controllers"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Toggle { linuxOnly: true
                                 label: qsTr("Stand-in controller: games Cornerplay starts see a controller at once, and yours joins it when it wakes (rumble too)")
                                 settingKey: "pad_standin" }
                        Toggle { linuxOnly: true
                                 label: app.settingsMap.pad_standin
                                        ? qsTr("Wait for a sleeping controller in Steam's games: Play holds the game (15 s at most) until you wake the pad")
                                        : qsTr("Wait for a sleeping controller: Play holds the game (15 s at most) until you wake the pad, so the game sees it")
                                 settingKey: "wait_for_pad" }
                        Toggle { linuxOnly: true
                                 label: qsTr("Keep Steam off the Guide button on the desktop, so it never opens Big Picture (Steam's games still get the controller)")
                                 settingKey: "pad_from_steam" }
                        Toggle { label: qsTr("Tell me when a wireless controller's battery is low"); settingKey: "pad_battery_alerts" }
                        Row2 {
                            label: qsTr("Controller layout for every game")
                            hint: qsTr("Swaps buttons for games that read the controller through SDL (most Proton and native games). Each game can choose its own under Options. Steam games use Steam Input.")
                            KCombo {
                                theme: win.theme; Layout.fillWidth: true
                                model: [{ label: qsTr("Standard"), value: "" }, { label: qsTr("Swap A and B"), value: "swap_ab" },
                                        { label: qsTr("Nintendo (A/B and X/Y swapped)"), value: "nintendo" }, { label: qsTr("Southpaw (sticks swapped)"), value: "southpaw" },
                                        { label: qsTr("Bumpers and triggers swapped"), value: "shoulders" }]
                                Component.onCompleted: select(app.settingsMap.pad_layout || "")
                                onActivated: app.setSetting("pad_layout", currentValue)
                            }
                        }
                        Text {
                            Layout.fillWidth: true; wrapMode: Text.WordWrap
                            color: theme.outline; font.pixelSize: 12
                            text: qsTr("Steam games: Steam Input steers the controller. Turn it on or off for one game under its Options.")
                        }
                        Text { text: qsTr("Performance"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Toggle { label: qsTr("Record how games run (FPS, stutters, temperatures; needs MangoHud). A game's page shows it, by Proton version too"); settingKey: "perf_log" }
                        Toggle { label: qsTr("MangoHud overlay"); settingKey: "mangohud" }
                        Toggle { label: qsTr("Feral GameMode"); settingKey: "gamemode" }
                        Toggle { label: qsTr("FPS counter in games"); settingKey: "show_fps" }
                        Toggle { label: qsTr("Performance overlay levels in quick access (off / FPS / basic / full, while playing)"); settingKey: "hud_levels" }
                        Row2 {
                            linuxOnly: true
                            label: qsTr("Performance profile for every game")
                            hint: qsTr("Battery saver caps at 30 fps and Balanced at 60, both with FSR upscaling. Each game can choose its own under Options. Steam games use Steam's settings.")
                            KCombo {
                                theme: win.theme; Layout.fillWidth: true
                                model: [{ label: qsTr("No change"), value: "" }, { label: qsTr("Battery saver (30 fps)"), value: "battery" },
                                        { label: qsTr("Balanced (60 fps)"), value: "balanced" }, { label: qsTr("Max quality (no cap)"), value: "quality" }]
                                Component.onCompleted: select(app.settingsMap.perf || "")
                                onActivated: app.setSetting("perf", currentValue)
                            }
                        }
                        Row2 {
                            linuxOnly: true
                            label: qsTr("Frame cap for every game")
                            hint: qsTr("Steadier and cooler, and longer on battery. Each game can choose its own under Options. Works through DXVK, VKD3D-Proton and MangoHud.")
                            KCombo {
                                theme: win.theme; Layout.fillWidth: true
                                model: [{ label: qsTr("No cap"), value: 0 }, { label: "30 fps", value: 30 }, { label: "40 fps", value: 40 }, { label: "45 fps", value: 45 },
                                        { label: "60 fps", value: 60 }, { label: "90 fps", value: 90 }, { label: "120 fps", value: 120 }]
                                Component.onCompleted: select(app.settingsMap.fps_cap || 0)
                                onActivated: app.setSetting("fps_cap", currentValue)
                            }
                        }
                        Row2 {
                            visible: app.tdpAvailable
                            label: qsTr("Power limit for every game (TDP)")
                            hint: qsTr("AMD handhelds and laptops, through ryzenadj (it needs root once: the first game tells you how). Each game can choose its own under Options; it goes back when the game closes.")
                            KCombo {
                                theme: win.theme; Layout.fillWidth: true
                                model: [{ label: qsTr("Leave it to the PC"), value: 0 }, { label: "5 W", value: 5 }, { label: "8 W", value: 8 }, { label: "10 W", value: 10 },
                                        { label: "12 W", value: 12 }, { label: "15 W", value: 15 }, { label: "18 W", value: 18 }, { label: "20 W", value: 20 },
                                        { label: "25 W", value: 25 }, { label: "30 W", value: 30 }]
                                Component.onCompleted: select(app.settingsMap.tdp || 0)
                                onActivated: app.setSetting("tdp", currentValue)
                            }
                        }
                        Row2 {
                            linuxOnly: true
                            label: qsTr("Gamescope for every game")
                            hint: app.hasGamescope
                                  ? qsTr("Runs Epic, GOG, Amazon and added games inside Valve's gamescope: a clean full-screen window at your screen's resolution, or drawn smaller and upscaled with FSR for more frames. Each game can choose its own under Options. Steam games: use Steam's launch options.")
                                  : qsTr("gamescope is not installed (%1). Until it is, games start without it.").arg(app.installHint("gamescope"))
                            KCombo {
                                theme: win.theme; Layout.fillWidth: true
                                model: [{ label: qsTr("Off"), value: "" }, { label: qsTr("Full screen at screen resolution"), value: "fullscreen" },
                                        { label: qsTr("FSR upscaling (draws at 2/3 size)"), value: "fsr" }]
                                Component.onCompleted: select(app.settingsMap.gamescope || "")
                                onActivated: app.setSetting("gamescope", currentValue)
                            }
                        }
                        Toggle { label: qsTr("HDR in gamescope (HDR screen and compositor needed)"); settingKey: "gamescope_hdr"; visible: app.hasGamescope }
                        Row2 {
                            id: gpuRow
                            readonly property var choices: app.gpuChoices()
                            visible: choices.length > 0
                            label: qsTr("Graphics card for games")
                            hint: qsTr("This PC has two. Each game can choose its own under Options. Steam games: Steam picks.")
                            KCombo { theme: win.theme; Layout.fillWidth: true; model: gpuRow.choices
                                     Component.onCompleted: select(app.settingsMap.gpu || "auto")
                                     onActivated: app.setSetting("gpu", currentValue) }
                        }
                        Toggle { visible: app.fastCores !== ""; label: qsTr("Games on the fast cores (%1); other programs keep the rest").replace("%1", app.fastCores); settingKey: "fast_cores" }
                    }

                    // ---- People & sync
                    ColumnLayout {
                        spacing: 16
                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            color: theme.onSurfaceVariant; font.pixelSize: 13
                            text: qsTr("Each person gets their own favourites, collections, statuses, stars, notes and play stats. Games, sign-ins and settings are shared. Switch from the name at the top of the sidebar.")
                        }
                        Repeater {
                            model: app.profiles
                            Rectangle {
                                required property string modelData
                                Layout.fillWidth: true
                                height: 48; radius: 12
                                color: theme.surfaceContainerHigh
                                Rectangle {
                                    x: 12; anchors.verticalCenter: parent.verticalCenter
                                    width: 28; height: 28; radius: 14
                                    color: modelData === app.profile ? theme.primary : theme.surfaceContainerHighest
                                    Text { anchors.centerIn: parent; text: modelData.charAt(0).toUpperCase(); font.pixelSize: 13; font.weight: Font.Bold
                                           color: modelData === app.profile ? theme.onPrimary : theme.onSurface }
                                }
                                Text { x: 52; anchors.verticalCenter: parent.verticalCenter; text: modelData + (modelData === app.profile ? qsTr("  (now)") : "")
                                       color: theme.onSurface; font.pixelSize: 14 }
                                Row {
                                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                    spacing: 6
                                    KButton { theme: win.theme; visible: modelData !== app.profile; text: qsTr("Switch"); onClicked: app.switchProfile(modelData) }
                                    KButton { theme: win.theme; visible: app.profiles.length > 1; danger: true; iconName: "trash-2"; text: ""
                                              onClicked: app.removeProfile(modelData) }
                                }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            KField { id: newPerson; theme: win.theme; Layout.fillWidth: true; placeholderText: qsTr("Add a person (name)")
                                     Keys.onReturnPressed: { if (app.addProfile(text)) text = "" } }
                            KButton { theme: win.theme; text: qsTr("Add"); iconName: "plus"; enabled: newPerson.text.trim() !== ""
                                      onClicked: { if (app.addProfile(newPerson.text)) newPerson.text = "" } }
                        }
                        // Family limits: a daily time, a bedtime and the games allowed, per person.
                        Rectangle { Layout.fillWidth: true; height: 1; color: theme.outlineVariant }
                        Text { text: qsTr("Family limits"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold }
                        Text {
                            Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 13
                            text: qsTr("For a family PC or the TV: Cornerplay will not start games past a person's daily time or bedtime, closes them when time is up (with a warning five minutes before), and shows only the games in their allowed collection. With a PIN, leaving that person or changing these takes the PIN. A gentle limit, not a lock.")
                        }
                        Repeater {
                            model: (app.familyInfo.people || [])
                            RowLayout {
                                id: famRow
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 8
                                Text { Layout.preferredWidth: 110; text: modelData.name; color: theme.onSurface; font.pixelSize: 14; elide: Text.ElideRight }
                                KCombo {
                                    theme: win.theme; Layout.fillWidth: true
                                    model: [0, 30, 60, 90, 120, 180, 240].map(v => ({ label: v ? qsTr("%1 a day").arg(v < 60 ? v + " min" : (v / 60) + " h") : qsTr("No daily limit"), value: v }))
                                    Component.onCompleted: select(famRow.modelData.limit)
                                    onActivated: app.setFamily(famRow.modelData.name, currentValue, famRow.modelData.bedtime, famRow.modelData.only)
                                }
                                KCombo {
                                    theme: win.theme; Layout.fillWidth: true
                                    model: ["", "19:00", "19:30", "20:00", "20:30", "21:00", "21:30", "22:00", "23:00"].map(v => ({ label: v ? qsTr("Bedtime %1").arg(v) : qsTr("No bedtime"), value: v }))
                                    Component.onCompleted: select(famRow.modelData.bedtime)
                                    onActivated: app.setFamily(famRow.modelData.name, famRow.modelData.limit, currentValue, famRow.modelData.only)
                                }
                                KCombo {
                                    theme: win.theme; Layout.fillWidth: true
                                    model: [{ label: qsTr("Every game"), value: "" }].concat(app.collections.map(c => ({ label: qsTr("Only: %1").arg(c), value: c })))
                                    Component.onCompleted: select(famRow.modelData.only)
                                    onActivated: app.setFamily(famRow.modelData.name, famRow.modelData.limit, famRow.modelData.bedtime, currentValue)
                                }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            KField { id: newPin; theme: win.theme; Layout.fillWidth: true; echoMode: TextInput.Password; inputMethodHints: Qt.ImhDigitsOnly
                                     placeholderText: app.familyInfo.hasPin ? qsTr("New PIN (empty: remove it)") : qsTr("Set a PIN (4 or more digits)") }
                            KButton { theme: win.theme; text: app.familyInfo.hasPin ? qsTr("Change PIN") : qsTr("Set PIN"); iconName: "lock"
                                      onClicked: { if (app.setFamilyPin(newPin.text)) newPin.text = "" } }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: theme.outlineVariant }
                        Row2 {
                            label: qsTr("Sync with your other PCs")
                            hint: qsTr("Pick a folder that Syncthing, Nextcloud, Dropbox or similar already keeps in step between your PCs (and the Steam Deck). Cornerplay keeps everyone's favourites, collections, statuses, notes and playtime in a Cornerplay folder inside it, merged game by game. Your games themselves are not copied.")
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                KField { id: syncField; theme: win.theme; Layout.fillWidth: true; placeholderText: qsTr("Not syncing")
                                         text: app.syncState.dir || ""
                                         onEditingFinished: if (text.trim() !== (app.syncState.dir || "")) app.setSyncDir(text.trim()) }
                                KButton { theme: win.theme; text: qsTr("Choose…"); iconName: "folder-open"; onClicked: win.parts.syncDest.open() }
                            }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: theme.outlineVariant }
                        Row2 {
                            label: qsTr("Back up Cornerplay")
                            hint: qsTr("One file with your settings, people, favourites, collections, notes and playtime: for a new PC, or before trying things. Store sign-ins are not in it (sign in again on the new PC).")
                            RowLayout {
                                spacing: 8
                                KButton { theme: win.theme; text: qsTr("Save a backup…"); iconName: "download"; onClicked: win.parts.backupDest.open() }
                                KButton { theme: win.theme; text: qsTr("Restore…"); iconName: "refresh-cw"; onClicked: win.parts.restoreFile.open() }
                                // made by itself before every update of Cornerplay (the last 5 are kept)
                                KButton {
                                    id: undoUpdate
                                    readonly property string file: app.updateBackup()
                                    visible: file !== ""
                                    theme: win.theme; text: qsTr("Undo the last update's settings"); iconName: "history"
                                    onClicked: app.restoreBackup(file)
                                    ToolTip.visible: hovered; ToolTip.delay: 400
                                    ToolTip.text: qsTr("Puts back your settings as they were before Cornerplay last updated itself. Cornerplay restarts.")
                                }
                            }
                        }
                        RowLayout {
                            visible: !!app.syncState.dir
                            spacing: 10
                            KButton { theme: win.theme; text: app.syncState.busy ? qsTr("Syncing…") : qsTr("Sync now"); iconName: "refresh-cw"
                                      enabled: !app.syncState.busy; onClicked: app.syncPersonal() }
                            KButton { theme: win.theme; text: qsTr("Stop syncing"); onClicked: app.setSyncDir("") }
                            Text { text: app.syncState.error ? qsTr("Last sync failed: ") + app.syncState.error
                                         : app.syncState.when ? qsTr("Last synced ") + app.syncState.when : ""
                                   color: app.syncState.error ? theme.error : theme.onSurfaceVariant; font.pixelSize: 12 }
                        }
                        // Copy games from your other PCs (lancopy.py): share here, link the others by their code.
                        Rectangle { Layout.fillWidth: true; height: 1; color: theme.outlineVariant }
                        Toggle { label: qsTr("Let my other PCs copy games from this one (Epic, GOG, Amazon), instead of downloading them again"); settingKey: "lan_share" }
                        Text {
                            visible: app.lanInfo.sharing
                            Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 12
                            text: qsTr("This PC (%1) gives its code to your other PCs: %2. With a firewall, open port 47113 (TCP and UDP) on your home network.")
                                  .replace("%1", app.lanInfo.name).replace("%2", app.lanInfo.code)
                        }
                        Row2 {
                            label: qsTr("Copy games from my other PCs")
                            hint: app.lanInfo.peers.length ? qsTr("Linked: %1. A game they have shows Copy from in its menu.").replace("%1", app.lanInfo.peers.join(", "))
                                                           : qsTr("Find the PCs at home that share their games, then type the code each one shows.")
                            KButton { theme: win.theme; text: qsTr("Find my PCs"); iconName: "search"; onClicked: app.lanFind() }
                        }
                        Toggle { visible: app.lanInfo.peers.length > 0
                                 label: qsTr("Streaming a game one of them can share also copies it here, slowly while you play, so next time it runs on this PC")
                                 settingKey: "stream_copy" }
                        Repeater {
                            model: app.lanInfo.found
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 8
                                Text { text: modelData.name + "  ·  " + modelData.host; color: theme.onSurface; font.pixelSize: 13; Layout.fillWidth: true; elide: Text.ElideRight }
                                KField { id: lanCode; theme: win.theme; Layout.preferredWidth: 150; placeholderText: qsTr("Its code") }
                                KButton { theme: win.theme; text: qsTr("Link"); enabled: lanCode.text.trim().length >= 6
                                          onClicked: app.lanLink(modelData.name, modelData.host, modelData.port, lanCode.text) }
                            }
                        }
                        Repeater {
                            model: app.lanInfo.peers
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 8
                                Text { text: modelData; color: theme.onSurfaceVariant; font.pixelSize: 13; Layout.fillWidth: true }
                                KButton { theme: win.theme; text: qsTr("Unlink"); onClicked: app.lanUnlink(modelData) }
                            }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: theme.outlineVariant; visible: app.inFlatpak }
                        Row2 {
                            visible: app.inFlatpak
                            label: qsTr("Bring over from the regular install")
                            hint: qsTr("Copies the library, settings and store sign-ins of Cornerplay installed outside Flatpak on this PC (the .run installer or the AUR package). What the Flatpak has now is kept aside, and the other install is left as it is.")
                            KButton { theme: win.theme; text: app.hostImport.busy ? qsTr("Bringing over…") : qsTr("Bring over")
                                      iconName: "download"; enabled: !app.hostImport.busy; onClicked: app.importFromHost() }
                        }
                    }

                    // ---- Library
                    ColumnLayout {
                        spacing: 16
                        Text { text: qsTr("Downloads and installs"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold }
                        Row2 {
                            label: qsTr("Download speed limit")
                            hint: qsTr("For Epic, GOG and Amazon downloads, so a big game leaves room for everything else on your internet. Empty: as fast as it goes. Steam has its own limit in its Downloads settings.")
                            RowLayout {
                                spacing: 8
                                KField {
                                    theme: win.theme
                                    Layout.preferredWidth: 100
                                    placeholderText: qsTr("none")
                                    text: app.settingsMap.download_limit > 0 ? String(app.settingsMap.download_limit) : ""
                                    validator: DoubleValidator { bottom: 0; top: 10000; decimals: 1; notation: DoubleValidator.StandardNotation }
                                    onEditingFinished: app.setSetting("download_limit", parseFloat(text.replace(",", ".")) || 0)
                                }
                                Text { text: qsTr("MB/s"); color: theme.onSurfaceVariant; font.pixelSize: 13 }
                            }
                        }
                        Toggle { label: qsTr("Limit downloads in the daytime only: full speed in the overnight hours (%1:00 to %2:00)").arg(app.settingsMap.auto_update_from).arg(app.settingsMap.auto_update_to)
                                 settingKey: "download_limit_day_only"; visible: app.settingsMap.download_limit > 0 }
                        Row2 {
                            label: qsTr("Games folder")
                            hint: qsTr("Where Epic, GOG and Amazon games and all Proton prefixes are stored. Steam keeps using its own libraries.")
                            KField {
                                theme: win.theme; Layout.fillWidth: true
                                text: app.settingsMap.games_dir
                                onEditingFinished: app.setSetting("games_dir", text.trim())
                            }
                        }
                        Toggle { label: qsTr("Before installing from Epic, GOG or Amazon, ask where, which language and which DLCs"); settingKey: "install_window" }
                        Toggle { label: qsTr("Update Epic, GOG and Amazon games overnight (plugged in, not on a metered connection, while Cornerplay is open)"); settingKey: "auto_update" }
                        RowLayout {
                            visible: !!app.settingsMap.auto_update || app.nightQueue.length > 0
                            spacing: 10
                            Text { text: qsTr("Between"); color: theme.onSurfaceVariant; font.pixelSize: 13 }
                            KCombo { theme: win.theme; Layout.preferredWidth: 110
                                     model: [...Array(24).keys()].map(h => ({ label: (h < 10 ? "0" : "") + h + ":00", value: h }))
                                     Component.onCompleted: select(app.settingsMap.auto_update_from)
                                     onActivated: app.setSetting("auto_update_from", currentValue) }
                            Text { text: "and"; color: theme.onSurfaceVariant; font.pixelSize: 13 }
                            KCombo { theme: win.theme; Layout.preferredWidth: 110
                                     model: [...Array(24).keys()].map(h => ({ label: (h < 10 ? "0" : "") + h + ":00", value: h }))
                                     Component.onCompleted: select(app.settingsMap.auto_update_to)
                                     onActivated: app.setSetting("auto_update_to", currentValue) }
                        }
                        RowLayout {
                            spacing: 10
                            Text { text: qsTr("When overnight installs finish (a game's menu > Install tonight)"); color: theme.onSurfaceVariant; font.pixelSize: 13
                                   Layout.fillWidth: true; wrapMode: Text.WordWrap }
                            KCombo { theme: win.theme; Layout.preferredWidth: 170
                                     model: [{ label: qsTr("Stay on"), value: "" }, { label: qsTr("Sleep"), value: "suspend" }, { label: qsTr("Shut down"), value: "shutdown" }]
                                     Component.onCompleted: select(app.settingsMap.night_after || "")
                                     onActivated: app.setSetting("night_after", currentValue) }
                        }
                        Text { text: qsTr("Stores"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Toggle { label: qsTr("Show a game owned on several stores only once"); settingKey: "merge_duplicates" }
                        Toggle { label: qsTr("Xbox / Game Pass: the PC Game Pass games you have not installed, ready to install"); settingKey: "gamepass_catalog" }
                        Row2 {
                            label: qsTr("Which Game Pass do you have?")
                            hint: app.onWindows ? qsTr("Windows cannot tell Cornerplay, so its games only show once you pick yours.")
                                                : qsTr("Find out: Cornerplay asks Microsoft for your account and shows only the games in your tier.")
                            KCombo {
                                theme: win.theme; Layout.fillWidth: true
                                model: [{ label: app.onWindows ? qsTr("I'm not sure (hide them)") : qsTr("Find out for me"), value: "auto" },
                                        { label: qsTr("Ultimate or PC Game Pass (every PC game)"), value: "yes" },
                                        { label: qsTr("Premium"), value: "premium" },
                                        { label: qsTr("Essential"), value: "essential" },
                                        { label: qsTr("None"), value: "no" }]
                                Component.onCompleted: select(app.settingsMap.gamepass_member || "auto")
                                onActivated: app.setSetting("gamepass_member", currentValue)
                            }
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            visible: !app.onWindows  // Steam's Game Mode is SteamOS / Linux
                            implicitHeight: steamCol.implicitHeight + 28
                            radius: 12
                            color: theme.surfaceContainerHigh
                            readonly property var st: app.steamShortcut
                            ColumnLayout {
                                id: steamCol
                                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                                spacing: 8
                                RowLayout {
                                    spacing: 10
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text { text: qsTr("Your games in Steam & Game Mode"); color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold }
                                        Text {
                                            Layout.fillWidth: true
                                            wrapMode: Text.WordWrap
                                            font.pixelSize: 12
                                            color: theme.onSurfaceVariant
                                            readonly property var st: parent.parent.parent.parent.st
                                            text: st.busy ? qsTr("Working… ") + (st.progress || "")
                                                  : !st.steam ? qsTr("Steam isn't installed or hasn't been signed in to yet.")
                                                  : st.accounts === 0 ? qsTr("Sign in to Steam once, then come back here.")
                                                  : st.games === 0 ? qsTr("No installed Epic, GOG, Amazon or Battle.net games yet.")
                                                  : st.inSync ? qsTr("All ") + st.games + qsTr(" installed games are in Steam with cover, banner, background and logo.")
                                                  : st.gamesInSteam + " of " + st.games + qsTr(" installed games are in Steam. Adding them gives each its cover, banner, background and logo in Game Mode.")
                                                    + (st.gameMode ? qsTr(" Steam restarts to do this (about 20 seconds).")
                                                       : st.running ? qsTr(" Steam is closed and reopened to do this.") : "")
                                        }
                                    }
                                    KButton {
                                        theme: win.theme
                                        readonly property var st: parent.parent.parent.st
                                        primary: !st.inSync
                                        enabled: !st.busy && st.accounts > 0 && st.games > 0
                                        text: st.inSync ? qsTr("Refresh in Steam") : qsTr("Add games to Steam")
                                        onClicked: app.addGamesToSteam()
                                    }
                                }
                                Toggle { label: qsTr("Keep installed games in Steam automatically"); settingKey: "steam_games" }
                                Text {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    font.pixelSize: 11
                                    color: theme.outline
                                    text: qsTr("Automatic adds newly installed games and removes uninstalled or hidden ones whenever Steam is closed; it never closes Steam by itself (in Game Mode it tells you when new games are waiting). Games bought on Steam are already there.")
                                }
                                Rectangle { Layout.fillWidth: true; height: 1; color: theme.outlineVariant }
                                RowLayout {
                                    Text {
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                        font.pixelSize: 12
                                        color: theme.onSurfaceVariant
                                        text: qsTr("Also add Cornerplay itself, so the whole library opens in TV mode from Game Mode.")
                                    }
                                    KButton {
                                        theme: win.theme
                                        readonly property var st: parent.parent.parent.st
                                        enabled: !st.busy && st.accounts > 0 && !st.gameMode
                                        text: qsTr("Add Cornerplay")
                                        onClicked: app.addToSteam()
                                    }
                                }
                            }
                            Component.onCompleted: app.checkSteamShortcut()
                        }
                        Text { text: qsTr("Saves"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Toggle { label: qsTr("Back up a game's saves before it starts (keeps the last 5; a game's More > Save backups to restore)"); settingKey: "save_backups" }
                        Row2 {
                            label: ""
                            hint: qsTr("Epic and GOG saves are downloaded before you play and uploaded when the game closes. Steam and Battle.net sync saves in their own apps; Amazon has no cloud saves.")
                            Toggle { label: qsTr("Sync cloud saves"); settingKey: "cloud_saves" }
                        }
                        Text { text: qsTr("Shop and deals"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Row2 {
                            label: qsTr("Store prices in")
                            hint: qsTr("Every store's price on the Store page in one currency; ≈ marks a converted one (European Central Bank rates).")
                            KCombo {
                                theme: win.theme; Layout.fillWidth: true
                                model: [{ label: qsTr("Automatic (euros in Europe, else dollars)"), value: "auto" },
                                        { label: qsTr("Euros (€)"), value: "EUR" }, { label: qsTr("Dollars ($)"), value: "USD" }]
                                Component.onCompleted: select(app.settingsMap.store_currency || "auto")
                                onActivated: app.setSetting("store_currency", currentValue)
                            }
                        }
                        Toggle { label: qsTr("Show games from my Steam and GOG wishlists that are on sale"); settingKey: "wishlist_sales" }
                        Toggle { label: qsTr("Look for new DLC for my favourite, installed and recently played games once a day"); settingKey: "dlc_watch" }
                        Row2 {
                            visible: !!app.settingsMap.wishlist_sales
                            label: qsTr("Country for store prices")
                            hint: qsTr("Two letters, like AU or RO. Empty: your GOG account's country, else your system's.")
                            KField {
                                theme: win.theme; Layout.preferredWidth: 90
                                placeholderText: qsTr("Auto")
                                maximumLength: 2
                                text: app.settingsMap.store_country
                                onEditingFinished: { app.setSetting("store_country", text.trim().toUpperCase()); app.refresh() }
                            }
                        }
                        Row2 {
                            visible: !!app.settingsMap.wishlist_sales
                            label: qsTr("Best price on any store (IsThereAnyDeal)")
                            hint: qsTr("With a free IsThereAnyDeal API key, each wishlist game and each DLC you don't own shows its cheapest deal on any store (Steam, GOG, Epic, Humble, Fanatical and more) and Cornerplay tells you when one is at least as much off as you choose here, or at its lowest price ever. Get one free: sign in at isthereanydeal.com and register an app (the Get a key button).")
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                KField {
                                    theme: win.theme; Layout.fillWidth: true
                                    placeholderText: qsTr("API key")
                                    echoMode: TextInput.Password
                                    text: app.settingsMap.itad_key
                                    onEditingFinished: if (text.trim() !== app.settingsMap.itad_key) { app.setSetting("itad_key", text.trim()); app.refresh() }
                                }
                                KButton { theme: win.theme; text: qsTr("Get a key"); iconName: "external-link"
                                          onClicked: app.openUrl("https://isthereanydeal.com/apps/my/") }
                            }
                            RowLayout {
                                visible: !!app.settingsMap.itad_key
                                spacing: 8
                                Text { text: qsTr("Tell me at"); color: theme.onSurface; font.pixelSize: 13 }
                                KField {
                                    theme: win.theme; Layout.preferredWidth: 60
                                    text: String(app.settingsMap.deal_alert_cut)
                                    validator: IntValidator { bottom: 1; top: 100 }
                                    onEditingFinished: app.setSetting("deal_alert_cut", parseInt(text) || 50)
                                }
                                Text { text: qsTr("% off, or at the lowest price ever"); color: theme.onSurface; font.pixelSize: 13 }
                            }
                        }
                        Text { text: qsTr("Retro games"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Row2 {
                            label: qsTr("Retro games (ROM folders)")
                            hint: (app.settingsMap.rom_dirs || []).length
                                  ? (app.settingsMap.rom_dirs || []).join("  ·  ") + (app.retroProblem ? "  —  " + app.retroProblem : "")
                                  : qsTr("Add a folder with ROMs (a folder per system works best: snes, psx, gba ...). They play in RetroArch, with box art, playtime and TV mode.")
                            RowLayout {
                                spacing: 8
                                KButton { theme: win.theme; iconName: "folder-open"; text: qsTr("Add folder"); onClicked: win.parts.romDest.open() }
                                KButton { theme: win.theme; text: qsTr("Clear"); visible: (app.settingsMap.rom_dirs || []).length > 0
                                          onClicked: { app.setSetting("rom_dirs", []); app.refresh("retro") } }
                            }
                        }
                        Text { text: qsTr("Keys and artwork"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 10 }
                        Row2 {
                            label: qsTr("Steam Web API key (optional)")
                            hint: qsTr("Not needed when you sign in to Steam in Accounts. Without either, Cornerplay shows the Steam games installed on this PC. With a key it also lists everything you own. Get a key at <a href='https://steamcommunity.com/dev/apikey'>steamcommunity.com/dev/apikey</a>.")
                            KField {
                                theme: win.theme; Layout.fillWidth: true
                                echoMode: TextInput.PasswordEchoOnEdit
                                text: app.settingsMap.steam_api_key
                                onEditingFinished: { app.setSetting("steam_api_key", text.trim()); app.refresh("steam") }
                            }
                        }
                        Row2 {
                            label: qsTr("Artwork")
                            hint: qsTr("Covers follow the stores' current art: Steam's is checked every 2 days, GOG's every week, Epic's game data every week. This fetches everything again now.")
                            KButton {
                                theme: win.theme
                                iconName: "refresh-cw"
                                text: qsTr("Refresh artwork now")
                                enabled: !app.refreshing
                                onClicked: app.refreshArtwork()
                            }
                        }
                        Row2 {
                            label: qsTr("SteamGridDB API key (optional)")
                            hint: qsTr("Games without box art are matched by title against Steam's store. A SteamGridDB key also finds art for games Steam does not sell: <a href='https://www.steamgriddb.com/profile/preferences/api'>steamgriddb.com/profile/preferences/api</a>.")
                            KField {
                                theme: win.theme; Layout.fillWidth: true
                                echoMode: TextInput.PasswordEchoOnEdit
                                text: app.settingsMap.steamgriddb_key
                                onEditingFinished: { app.setSetting("steamgriddb_key", text.trim()); app.refresh() }
                            }
                        }
                        Row2 {
                            label: qsTr("IGDB time to beat (optional)")
                            hint: qsTr("Shows how long a game takes (main story, with extras, 100%) on its page. Make a free app at <a href='https://dev.twitch.tv/console/apps'>dev.twitch.tv/console/apps</a> (OAuth redirect: http://localhost, category: Application Integration, client type: Confidential) and paste its Client ID and a new secret.")
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                KField {
                                    theme: win.theme; Layout.fillWidth: true
                                    placeholderText: qsTr("Client ID")
                                    text: app.settingsMap.igdb_client_id
                                    onEditingFinished: app.setSetting("igdb_client_id", text.trim())
                                }
                                KField {
                                    theme: win.theme; Layout.fillWidth: true
                                    placeholderText: qsTr("Client secret")
                                    echoMode: TextInput.PasswordEchoOnEdit
                                    text: app.settingsMap.igdb_client_secret
                                    onEditingFinished: app.setSetting("igdb_client_secret", text.trim())
                                }
                            }
                        }
                    }

                    // ---- Advanced
                    ColumnLayout {
                        spacing: 16
                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            color: theme.onSurfaceVariant; font.pixelSize: 13
                            text: qsTr("Things most people never need to change.")
                        }
                        // Plugins: your own Python files that add rows, actions and game hooks (plugins.py).
                        Text { text: qsTr("Plugins"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold }
                        Text {
                            Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 12
                            text: qsTr("Small Python files in Cornerplay's plugins folder can add Home rows, menu actions and things to do when a game starts or stops. They run with your rights, like any program: switch on only plugins you wrote or trust.")
                        }
                        Repeater {
                            model: app.pluginList
                            ColumnLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 2
                                Toggle { label: modelData.title + (modelData.description ? "  ·  " + modelData.description : ""); state: modelData.on
                                         act: on => app.setPluginOn(modelData.name, on) }
                                Text { visible: !!modelData.error; Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.error; font.pixelSize: 12
                                       text: qsTr("Stopped: %1").arg(modelData.error) }
                            }
                        }
                        KButton { theme: win.theme; iconName: "folder-open"; text: qsTr("Open the plugins folder (with an example)"); onClicked: app.openPluginsFolder() }
                        // The plugin store (pluginstore.py): other people's plugins, checked against the index's sha256
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: qsTr("Plugin store"); color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold }
                                KButton { theme: win.theme; iconName: "refresh-cw"; text: app.pluginStore.loaded ? qsTr("Look again") : qsTr("Show plugins")
                                          onClicked: app.loadPluginStore() }
                            }
                            Text {
                                visible: !!app.pluginStore.error || (app.pluginStore.loaded && !app.pluginStore.plugins.length)
                                Layout.fillWidth: true; wrapMode: Text.WordWrap; font.pixelSize: 12
                                color: app.pluginStore.error ? theme.error : theme.onSurfaceVariant
                                text: app.pluginStore.error || qsTr("No plugins in the store yet.")
                            }
                            Repeater {
                                model: app.pluginStore.plugins || []
                                Rectangle {
                                    id: storeRow
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: storeCol.implicitHeight + 20
                                    radius: 10
                                    color: theme.surfaceContainerHigh
                                    RowLayout {
                                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
                                        spacing: 10
                                        ColumnLayout {
                                            id: storeCol
                                            Layout.fillWidth: true; spacing: 2
                                            Text { Layout.fillWidth: true; color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight
                                                   text: storeRow.modelData.title + (storeRow.modelData.version ? "  " + storeRow.modelData.version : "")
                                                         + (storeRow.modelData.author ? qsTr("  ·  by %1").arg(storeRow.modelData.author) : "") }
                                            Text { Layout.fillWidth: true; visible: !!storeRow.modelData.description; text: storeRow.modelData.description
                                                   color: theme.onSurfaceVariant; font.pixelSize: 12; wrapMode: Text.WordWrap }
                                        }
                                        KButton { theme: win.theme; visible: !!storeRow.modelData.homepage; iconName: "external-link"
                                                  onClicked: app.openUrl(storeRow.modelData.homepage) }
                                        KButton { theme: win.theme; primary: !storeRow.modelData.installed || storeRow.modelData.update
                                                  visible: !storeRow.modelData.installed || storeRow.modelData.update
                                                  text: storeRow.modelData.update ? qsTr("Update") : qsTr("Install"); iconName: "download"
                                                  onClicked: app.installPlugin(storeRow.modelData.name) }
                                        KButton { theme: win.theme; visible: storeRow.modelData.installed && storeRow.modelData.fromStore; danger: true
                                                  iconName: "trash-2"; onClicked: app.removePlugin(storeRow.modelData.name) }
                                    }
                                }
                            }
                            Text {
                                Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.outline; font.pixelSize: 11
                                text: qsTr("A plugin from the store is checked against the store's list before it is put in place, and starts switched off. Read its page first: it can do anything you can.")
                            }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: theme.outlineVariant }
                        Toggle { label: qsTr("Show what I play on Discord (Epic, GOG, Amazon and added games)"); settingKey: "discord_presence" }
                        Row2 {
                            visible: !!app.settingsMap.discord_presence
                            label: qsTr("Discord application ID")
                            hint: qsTr("Discord shows Steam games by itself. For the others, make a free application named Cornerplay at <a href='https://discord.com/developers/applications'>discord.com/developers/applications</a> and paste its Application ID. The desktop Discord app must be open; nothing is sent anywhere else.")
                            KField {
                                theme: win.theme; Layout.fillWidth: true
                                placeholderText: "e.g. 1234567890123456789"
                                text: app.settingsMap.discord_app_id
                                onEditingFinished: app.setSetting("discord_app_id", text.trim())
                            }
                        }
                        Row2 {
                            label: qsTr("Performance")
                            hint: qsTr("Light turns off rounded-cover effects, blur and animations so older PCs stay smooth. Automatic picks Light on PCs with 2 or fewer CPU cores, under 6 GB of memory, or no graphics acceleration.")
                            KCombo {
                                id: perfBox
                                theme: win.theme; Layout.fillWidth: true
                                model: [{ label: qsTr("Automatic (now: ") + (app.light ? qsTr("Light") : qsTr("Full")) + ")", value: "auto" },
                                        { label: qsTr("Full effects"), value: "full" }, { label: qsTr("Light, for older PCs"), value: "light" }]
                                Component.onCompleted: select(app.settingsMap.performance)
                                onActivated: app.setSetting("performance", currentValue)
                            }
                        }
                        Row2 {
                            linuxOnly: true
                            label: qsTr("Custom Proton folder")
                            hint: qsTr("A Proton you keep somewhere else, used instead of the default version (Games & Proton) by every game that has no version of its own.")
                            KField {
                                theme: win.theme; Layout.fillWidth: true
                                placeholderText: qsTr("/path/to/a/Proton/folder")
                                text: app.settingsMap.proton.startsWith("/") || app.settingsMap.proton.startsWith("~") ? app.settingsMap.proton : ""
                                onEditingFinished: if (text.trim() !== "") app.setSetting("proton", text.trim())
                            }
                        }
                        Toggle { label: qsTr("Keep each game's shader cache (less stutter after the first run)"); settingKey: "shader_cache" }
                        Toggle { label: qsTr("After a graphics driver update, get games' shaders ready again in the background (Steam's Fossilize; not for Steam games, Steam does it)")
                                 settingKey: "shader_warmup" }
                        Toggle { label: qsTr("On a game's page, what players with a PC like yours did to run it (ProtonDB's open data, about 70 MB once a month)")
                                 settingKey: "peer_reports" }
                        Row2 {
                            label: qsTr("Environment variables for every game")
                            hint: app.onWindows ? qsTr("Space separated, for example: SDL_HINT_JOYSTICK_RAWINPUT=0. Each game can override all of this from its Options button.") : qsTr("Space separated, for example: DXVK_HUD=fps PROTON_ENABLE_WAYLAND=1. Each game can override all of this from its Options button.")
                            KField {
                                theme: win.theme; Layout.fillWidth: true
                                placeholderText: qsTr("KEY=value KEY2=value")
                                text: app.settingsMap.env
                                onEditingFinished: app.setSetting("env", text.trim())
                            }
                        }
                        // Play on another screen: Sunshine here (this PC hosts) or Moonlight here (this PC is the screen).
                        Row2 {
                            id: sunRow
                            linuxOnly: true
                            readonly property var st: app.sunshine
                            label: qsTr("This PC is the gaming PC (Sunshine)")
                            hint: qsTr("Moonlight on the TV, a laptop or a Steam Deck then plays this PC's games: Cornerplay's TV mode, your favourites and your recently played games, with their covers.")
                            Text {
                                Layout.fillWidth: true; wrapMode: Text.WordWrap
                                color: theme.onSurface; font.pixelSize: 13
                                text: !sunRow.st.kind ? qsTr("Sunshine is not installed.")
                                      : !sunRow.st.running ? qsTr("Sunshine is installed but not running.")
                                      : sunRow.st.devices && sunRow.st.devices.length
                                        ? qsTr("Sunshine is running. These can stream from this PC:")
                                        : qsTr("Sunshine is running. No device is paired yet: open Moonlight on it, add this PC, then Pair a device here with the PIN it shows.")
                            }
                            RowLayout {
                                visible: !sunRow.st.kind && !!sunRow.st.installCmd
                                Layout.fillWidth: true; spacing: 8
                                KField { theme: win.theme; Layout.fillWidth: true; readOnly: true; text: sunRow.st.installCmd || "" }
                                KButton { theme: win.theme; text: qsTr("Copy"); iconName: "copy"; onClicked: { app.copyText(sunRow.st.installCmd); win.say(qsTr("Copied: paste it in a terminal")) } }
                                KButton { theme: win.theme; text: qsTr("Check again"); onClicked: app.refreshSunshine() }
                            }
                            Flow {
                                visible: !!sunRow.st.kind
                                Layout.fillWidth: true; spacing: 8
                                KButton { visible: !sunRow.st.running; theme: win.theme; primary: true; text: qsTr("Start Sunshine"); iconName: "play"; onClicked: app.startSunshine() }
                                KButton { theme: win.theme; primary: !!sunRow.st.running; text: qsTr("Add Cornerplay to Sunshine"); iconName: "tv"; onClicked: app.addToSunshine() }
                                KButton { visible: !!sunRow.st.login; theme: win.theme; text: qsTr("Pair a device"); iconName: "link"; onClicked: win.need(win.parts.pairBoxLoader).open() }
                                KButton { visible: !!sunRow.st.running; theme: win.theme; text: qsTr("Sunshine's page"); iconName: "external-link"; onClicked: app.openSunshinePage() }
                            }
                            // Paired devices, each with a way to send it away.
                            Repeater {
                                model: sunRow.st.devices || []
                                RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true; spacing: 8
                                    Icon { name: "tv"; size: 16; color: theme.onSurfaceVariant }
                                    Text { Layout.fillWidth: true; text: modelData.name; color: theme.onSurface; font.pixelSize: 13; elide: Text.ElideRight }
                                    KButton { theme: win.theme; danger: true; text: qsTr("Remove"); onClicked: app.unpairDevice(modelData.uuid, modelData.name) }
                                }
                            }
                            // Sunshine had a login before Cornerplay: ask for it once.
                            RowLayout {
                                visible: !!sunRow.st.needLogin
                                Layout.fillWidth: true; spacing: 8
                                KField { id: sunUser; theme: win.theme; Layout.preferredWidth: 160; placeholderText: qsTr("Sunshine username") }
                                KField { id: sunPass; theme: win.theme; Layout.fillWidth: true; placeholderText: qsTr("Sunshine password"); echoMode: TextInput.Password
                                         onAccepted: app.setSunshineLogin(sunUser.text, sunPass.text) }
                                KButton { theme: win.theme; text: qsTr("Sign in"); onClicked: app.setSunshineLogin(sunUser.text, sunPass.text) }
                            }
                            Text {
                                visible: !!sunRow.st.login
                                Layout.fillWidth: true; wrapMode: Text.WordWrap
                                color: theme.outline; font.pixelSize: 12
                                textFormat: Text.StyledText
                                linkColor: theme.primary
                                text: qsTr("Sunshine's page signs in as <b>%1</b>.").arg(sunRow.st.username || "") + " <a href=\"copy\">" + qsTr("Copy the password") + "</a>"
                                onLinkActivated: { app.copyText(app.sunshinePassword()); win.say(qsTr("Password copied")) }
                            }
                        }
                        Toggle {
                            visible: !!app.sunshine.kind
                            label: qsTr("While streaming, switch this PC's display to the stream's size (a laptop gets its 16:10, a TV its 4K); put back after")
                                   + (app.sunshine.backend ? "" : qsTr(" (works on Hyprland, Sway and KDE)"))
                            settingKey: "stream_fit"
                        }
                        Toggle {
                            visible: !!app.sunshine.kind && app.settingsMap.stream_fit !== false && ["hyprland", "sway"].includes(app.sunshine.backend)
                            label: qsTr("Use exactly the receiving screen's size, even one this display does not list, so the stream fills it with no black bars (if the display refuses it, the closest size it has)")
                            settingKey: "stream_exact"
                        }
                        Toggle {
                            visible: !!app.sunshine.kind
                            label: qsTr("While streaming, turn this PC's own screen dark (it lights up again when the stream ends)")
                            settingKey: "stream_screen_off"
                        }
                        Row2 {
                            id: moonRow
                            linuxOnly: true
                            label: qsTr("This PC is the screen (Moonlight)")
                            hint: qsTr("Plays the gaming PC's games here. It is woken first when its MAC address is set; TV mode's menu gets Play on it too.")
                            RowLayout {
                                visible: app.sunshine.moonlight === false
                                Layout.fillWidth: true; spacing: 8
                                Text { text: qsTr("Moonlight is not installed:"); color: theme.onSurface; font.pixelSize: 13 }
                                KField { theme: win.theme; Layout.fillWidth: true; readOnly: true; text: app.sunshine.moonlightCmd || "" }
                                KButton { theme: win.theme; text: qsTr("Copy"); iconName: "copy"; onClicked: { app.copyText(app.sunshine.moonlightCmd || ""); win.say(qsTr("Copied: paste it in a terminal")) } }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                KField { theme: win.theme; Layout.fillWidth: true; placeholderText: qsTr("Gaming PC (name or address)")
                                         text: app.settingsMap.stream_pc; onEditingFinished: app.setSetting("stream_pc", text.trim()) }
                                KField { theme: win.theme; Layout.preferredWidth: 190; placeholderText: qsTr("MAC address (to wake it)")
                                         text: app.settingsMap.stream_mac; onEditingFinished: app.setSetting("stream_mac", text.trim()) }
                            }
                            Flow {
                                visible: !!app.settingsMap.stream_pc
                                Layout.fillWidth: true; spacing: 8
                                KButton { theme: win.theme; primary: true; text: qsTr("Its games"); iconName: "gamepad-2"; onClicked: { prefs.close(); win.need(win.parts.streamBoxLoader).show() } }
                                KButton { visible: app.sunshine.moonlight !== false; theme: win.theme; text: qsTr("Pair with it"); iconName: "link"; onClicked: app.pairWithPc() }
                                KButton { theme: win.theme; visible: !!app.settingsMap.stream_mac; text: qsTr("Wake it"); onClicked: app.wakePc() }
                            }
                            // While Moonlight waits: the PIN to type on the gaming PC.
                            Rectangle {
                                visible: app.pairPin !== ""
                                Layout.fillWidth: true
                                implicitHeight: pinCol.implicitHeight + 24
                                radius: 10; color: Qt.alpha(theme.primary, 0.12); border.width: 1; border.color: Qt.alpha(theme.primary, 0.4)
                                ColumnLayout {
                                    id: pinCol
                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
                                    spacing: 4
                                    Text { text: app.pairPin; color: theme.primary; font.pixelSize: 30; font.weight: Font.Bold; font.letterSpacing: 6 }
                                    Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurface; font.pixelSize: 12
                                           text: qsTr("Type this PIN on %1: Cornerplay > Settings > Advanced > Pair a device, or Sunshine's page > PIN.").arg(app.settingsMap.stream_pc) }
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 8
                                Text { text: qsTr("Stream at"); color: theme.onSurface; font.pixelSize: 13 }
                                KCombo {
                                    theme: win.theme; Layout.fillWidth: true
                                    model: [{ label: qsTr("This screen's size and refresh rate"), value: "screen" }, { label: "1080p", value: "1080" },
                                            { label: "1440p", value: "1440" }, { label: "4K", value: "2160" },
                                            { label: qsTr("Moonlight's own setting"), value: "" }]
                                    Component.onCompleted: select(app.settingsMap.stream_size === undefined ? "screen" : app.settingsMap.stream_size)
                                    onActivated: app.setSetting("stream_size", currentValue)
                                }
                            }
                        }
                        Toggle { visible: app.updateMode !== "package"; label: qsTr("Check for new Cornerplay versions (once a day)"); settingKey: "update_check" }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10
                            Text {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                color: theme.onSurfaceVariant; font.pixelSize: 12
                                text: qsTr("Cornerplay %1").arg(app.appVersion) + "  \u00B7  "
                                      + (app.updateMode === "git" ? qsTr("runs from a git folder: updates come from GitHub with git pull")
                                         : app.updateMode === "package" ? qsTr("installed by your package manager, which updates it")
                                         : qsTr("updates come from GitHub's releases"))
                            }
                            KButton { theme: win.theme; text: qsTr("Check now"); iconName: "refresh-cw"; enabled: !app.appUpdate.busy
                                      onClicked: app.checkAppUpdate() }
                        }
                        Toggle { visible: app.trayAvailable; label: qsTr("Step aside into the tray while a game runs"); settingKey: "tray_while_playing" }
                        Toggle { visible: app.trayAvailable; label: qsTr("Keep running in the tray when the window is closed"); settingKey: "close_to_tray" }
                        Toggle { visible: app.trayAvailable; label: qsTr("Use less memory in the tray (the window takes a moment longer to open)"); settingKey: "light_background" }
                        Toggle { label: qsTr("Start with the PC (in the tray)"); settingKey: "start_with_pc"
                                 act: (on) => app.setStartWithPc(on) }
                    }

                }
            }
        }
    }
}
