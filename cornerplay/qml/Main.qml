import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs
import "protondb.js" as ProtonDB

ApplicationWindow {
    id: win
    // The one place that reads Screen.devicePixelRatio; everything else binds to app.dpr (see app.py).
    readonly property real screenDpr: Screen.devicePixelRatio
    Binding { target: app; property: "dpr"; value: win.screenDpr }
    // Settings that only mean something on Linux (Proton, MangoHud, GameMode, Steam's Game Mode,
    // Sunshine's display tricks...): their switches are hidden on Windows, where games run natively.
    readonly property var linuxOnlySettings: ({ focus_dnd: true, focus_power: true, gamemode: true, hud_levels: true,
        mangohud: true, show_fps: true, perf_log: true, gog_native: true, shader_cache: true, shader_warmup: true,
        peer_reports: true, show_protondb: true, steam_games: true, stream_fit: true, stream_screen_off: true,
        clips: true, ntsync: true, fast_cores: true, update_safety: true, gamescope_hdr: true, game_workspace: true,
        focus_lowlat: true, battlenet_warm: true, jobs_low_priority: true })
    width: 1320
    height: 840
    minimumWidth: 760
    minimumHeight: 480
    title: qsTr("Cornerplay")
    // With "Keep running in the tray" closing only hides the window; otherwise it quits (the
    // app no longer quits by itself when its last window closes: it may be sitting in the tray).
    onClosing: (close) => { if (app.keepInTray()) { close.accepted = false; win.hide() } else Qt.quit() }
    color: theme.background

    readonly property var theme: app.theme
    // Settings > Appearance: Cornerplay draws its own title bar (TitleBar.qml), the same on every
    // desktop and on Windows. Not in TV mode or full screen, where there is no frame at all.
    readonly property bool ownFrame: app.settingsMap.own_titlebar === true
    readonly property bool ownBar: ownFrame && !tv && visibility !== Window.FullScreen
    flags: ownFrame ? (Qt.Window | Qt.FramelessWindowHint) : Qt.Window
    header: TitleBar { visible: win.ownBar; theme: win.theme; window: win }
    // Without the desktop's frame its edges are gone too: thin strips hand resizing back to it.
    Item {
        parent: win.contentItem.parent
        anchors.fill: parent
        z: 100000
        visible: win.ownBar && win.visibility === Window.Windowed
        readonly property int edge: 6
        component Grip: MouseArea {
            property int edges
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton
            onPressed: win.startSystemResize(edges)
        }
        Grip { edges: Qt.LeftEdge; cursorShape: Qt.SizeHorCursor; anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.topMargin: parent.edge; anchors.bottomMargin: parent.edge; width: parent.edge }
        Grip { edges: Qt.RightEdge; cursorShape: Qt.SizeHorCursor; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.topMargin: parent.edge; anchors.bottomMargin: parent.edge; width: parent.edge }
        Grip { edges: Qt.TopEdge; cursorShape: Qt.SizeVerCursor; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.leftMargin: parent.edge; anchors.rightMargin: parent.edge; height: parent.edge }
        Grip { edges: Qt.BottomEdge; cursorShape: Qt.SizeVerCursor; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.leftMargin: parent.edge; anchors.rightMargin: parent.edge; height: parent.edge }
        Grip { edges: Qt.LeftEdge | Qt.TopEdge; cursorShape: Qt.SizeFDiagCursor; anchors.left: parent.left; anchors.top: parent.top; width: parent.edge; height: parent.edge }
        Grip { edges: Qt.RightEdge | Qt.TopEdge; cursorShape: Qt.SizeBDiagCursor; anchors.right: parent.right; anchors.top: parent.top; width: parent.edge; height: parent.edge }
        Grip { edges: Qt.LeftEdge | Qt.BottomEdge; cursorShape: Qt.SizeBDiagCursor; anchors.left: parent.left; anchors.bottom: parent.bottom; width: parent.edge; height: parent.edge }
        Grip { edges: Qt.RightEdge | Qt.BottomEdge; cursorShape: Qt.SizeFDiagCursor; anchors.right: parent.right; anchors.bottom: parent.bottom; width: parent.edge; height: parent.edge }
    }
    property bool tv: startTv
    property bool hiddenAtStart: startHidden  // started with the PC: in the tray until opened (tray.py)
    visibility: hiddenAtStart ? Window.Hidden : tv && tvPlaced ? Window.FullScreen : Window.Windowed
    // Leaving or entering TV mode counts as a pop-up closing: the click on Exit TV mode (or its
    // double) must not land on a cover of the library that fades in underneath.
    onTvChanged: { if (!tv && app.sessionMode) { Qt.quit(); return }  // a login session: leaving TV mode logs out
                   app.setTvActive(tv); if (tv) { tvUsed = true; placeForTv() } else { leaveTvScreen(); grid.forceActiveFocus() }
                   quietUntil = Date.now() + 500; justClosed = true; closeGuard.restart() }
    // TV mode on the TV (Settings > TV mode > Screen, tvscreen.py): the window moves to that screen
    // before it goes full screen, and comes back to where it was after.
    property bool tvPlaced: false
    property var screenBeforeTv: null
    function placeForTv() {
        const screens = Qt.application.screens
        const want = app.tvScreenFor(screens.map(x => x.name), win.screen ? win.screen.name : "")
        if (want) {
            const target = screens.find(x => x.name === want)
            if (target && target !== win.screen) { screenBeforeTv = win.screen; win.screen = target }
            app.tvScreenBest(want)
        }
        tvPlaced = true
    }
    function leaveTvScreen() {
        tvPlaced = false
        app.tvScreenRestore()
        if (screenBeforeTv && Qt.application.screens.indexOf(screenBeforeTv) !== -1) win.screen = screenBeforeTv
        screenBeforeTv = null
    }
    Component.onCompleted: if (tv) placeForTv()   // started straight in TV mode (--tv)
    property string selectedKey: ""
    // Dialogs built on first use (see their Loaders): null until then. win.need(loader) builds
    // one (synchronously) and returns it; reads elsewhere check for null first.
    function need(loader) { loader.active = true; return loader.item }
    property var gameOpts: null
    property var statsBox: null
    property var addBox: null
    property var downloadsBox: null
    property var problemBox: null
    property var shotsPage: null
    property var streamBox: null
    property var storage: null
    property var tvPlayBox: null
    property var picker: null
    property var logBox: null
    property var newColl: null
    property var collPick: null
    property var smartName: null
    property var keysBox: null
    property var savesBox: null
    property var changesBox: null
    property var keysEdit: null
    property var friendsPage: null
    property var dlc: null
    property var pairBox: null
    property var selected: ({})
    // Settings > Sound: a soft click opening a game's page, a softer one closing it.
    property string soundKey: ""
    onSelectedChanged: {
        const k = (selected && selected.key) || ""
        if (!win.tv && k !== soundKey && (k || soundKey)) app.uiSound(k ? "desk:move" : "desk:back")
        soundKey = k
    }

    // The theme with a game's own colour as its accent (see app.gameColour); unchanged for "".
    function tinted(accent) {
        if (!accent) return win.theme
        const c = Qt.darker(accent, 1.0)
        const lum = 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
        return Object.assign({}, win.theme, { primary: accent, onPrimary: lum > 0.55 ? "#1b1b1f" : "#ffffff",
                                              primaryContainer: Qt.tint(win.theme.surfaceContainerHigh, Qt.alpha(accent, 0.3)) })
    }

    // Slate: the sidebar's own icons sit on coloured tiles like the stores' logos, each a colour that
    // suits it and stays clear of the stores' own (all dark enough for a white glyph).
    readonly property var navTileColours: ({ "library": "#4b55c8", "hard-drive": "#4d6070", "history": "#b0741c",
                                             "sparkles": "#b8407e", "gamepad-2": "#c2502e", "user-round": "#2b8a6b", "sliders-horizontal": "#5b6878",
                                             "tv": "#556a8a", "eye-off": "#5f646b", "filter": "#4d6070",
                                             "plus": "#2f8f84", "refresh-cw": "#556a8a", "layout-grid": "#8455c4", "list": "#8455c4",
                                             "bookmark": "#8455c4" })
    readonly property var navTiles: ["#4f6bd8", "#2f8f84", "#b9503a", "#8455c4", "#b07a22", "#3483b8", "#b4456f", "#55803a"]
    function navColour(name) {
        if (navTileColours[name]) return navTileColours[name]
        let h = 0
        for (let i = 0; i < name.length; i++) h = (h * 31 + name.charCodeAt(i)) | 0
        return navTiles[Math.abs(h) % navTiles.length]
    }

    // Settings > Appearance > Sidebar: the stores in your order, and the entries you hid.
    readonly property var sideHidden: app.settingsMap.sidebar_hidden || []
    function sideOn(id) { return sideHidden.indexOf(id) === -1 }
    function storeShown(s) { return s.count > 0 || (s.loggedIn && s.id !== "humble" && (s.inAccounts || s.id === "prism")) }
    readonly property var orderedStores: {
        const o = app.settingsMap.sidebar_order || []
        const at = id => { const i = o.indexOf(id); return i < 0 ? 999 : i }
        const all = app.storesInfo || []
        // ties keep the usual order (Qt's sort is not stable)
        return all.map((x, i) => ({ x: x, i: i })).sort((a, b) => (at(a.x.id) - at(b.x.id)) || (a.i - b.i)).map(e => e.x)
    }
    function moveStore(id, delta) {
        const shown = win.orderedStores.filter(win.storeShown).map(x => x.id)
        const i = shown.indexOf(id), j = i + delta
        if (i < 0 || j < 0 || j >= shown.length) return
        shown.splice(i, 1); shown.splice(j, 0, id)
        app.setSetting("sidebar_order", shown.concat(win.orderedStores.map(x => x.id).filter(x => shown.indexOf(x) === -1)))
    }
    function toggleSide(id) {
        const h = win.sideHidden.slice(), i = h.indexOf(id)
        if (i < 0) h.push(id); else h.splice(i, 1)
        app.setSetting("sidebar_hidden", h)
    }

    // Theme presets are stored by their English name; this is what the interface shows.
    function themeName(n) {
        return ({ Midnight: qsTr("Midnight"), Graphite: qsTr("Graphite"), Forest: qsTr("Forest"), Ember: qsTr("Ember"),
                  Ocean: qsTr("Ocean"), Sakura: qsTr("Sakura"), Paper: qsTr("Paper"), Daylight: qsTr("Daylight"),
                  Linen: qsTr("Linen"), Mint: qsTr("Mint") })[n] || n
    }
    function select(key) {
        selectedKey = key
        selected = app.game(key)
        if (selected.key) detail.open()
    }
    // Play straight away when it is clear which copy to start; otherwise open the game's panel.
    // Install from a button: the Install window first when it applies (Epic, GOG, Amazon), else straight away.
    function install(key) {
        if (app.installAsks(key)) installBox.ask(key)
        else app.install(key)
    }
    function activate(key) {
        const target = app.launchTarget(key)
        if (target) { app.uiSound("desk:select"); app.play(target); return }
        select(key)
        const g = app.game(key)
        if (g.copies.filter(c => c.installed).length > 1)
            toasts.append({ message: qsTr("Installed from several stores: pick the launcher to use") })
    }
    // Home sections folded away or not (Settings key home_collapsed).
    function homeFolded(id) { return (app.settingsMap.home_collapsed || []).indexOf(id) !== -1 }
    function toggleHome(id) {
        const now = (app.settingsMap.home_collapsed || []).slice()
        const i = now.indexOf(id)
        if (i === -1) now.push(id); else now.splice(i, 1)
        app.setSetting("home_collapsed", now)
    }
    // The cover under the pointer: its colour tints the library; resting on it shows a preview.
    property bool showFilters: false
    property string hoverKey: ""
    property string hoverAccent: ""
    Connections { target: app; function onGameColourReady(key, colour) { if (key === win.hoverKey) win.hoverAccent = colour } }
    Timer {
        id: previewTimer
        interval: 1200  // only when you linger: passing over the grid shows nothing extra
        onTriggered: {
            const card = grid.itemAtIndex(grid.hoverIndex)
            if (!card || popupOpen || !win.cardsLive) return
            if (win.lkExpand) { expandCard.showOver(card, win.hoverKey); return }  // Look > Covers open up
            if (!app.settingsMap.hover_preview) return
            preview.g = app.game(win.hoverKey)
            const right = card.mapToItem(win.contentItem, card.width - 4, 18)
            const left = card.mapToItem(win.contentItem, 4, 18)
            const libLeft = grid.mapToItem(win.contentItem, 0, 0).x
            preview.x = right.x + preview.width < win.width - 8 ? right.x : Math.max(libLeft + 4, left.x - preview.width)
            preview.y = Math.max(12, Math.min(right.y, win.height - preview.height - 12))  // always inside the window
            preview.visible = true
        }
    }
    function storeInfo(id) {
        const all = app.storesInfo
        for (let i = 0; i < all.length; i++) if (all[i].id === id) return all[i]
        return {}
    }

    onActiveChanged: if (active) app.windowActivated()

    Connections {
        target: app
        function onGameChanged(key) {
            if (win.selectedKey && (key === "" || key === win.selectedKey)) {
                const g = app.game(win.selectedKey)
                if (g.key) win.selected = g
                else detail.close()
            }
        }
        function onToast(message) { toasts.append({ message: app.trToast(message) }) }
        function onLoginWeb(store, name, url) {
            if (store === "blizzard") {
                blizzardSync.active = true
                if (!blizzardLogin.item)
                    blizzardLogin.setSource("LoginWindow.qml", { keptProfile: blizzardSync.item.profile })
                blizzardLogin.item.begin(store, name, url)
                return
            }
            loginWindow.active = true
            loginWindow.item.begin(store, name, url)
        }
        function onXboxSignin() {
            if (xboxLogin.item) xboxLogin.item.begin()
            else xboxLogin.active = true  // onLoaded begins
        }
        function onBlizzardSync() {
            blizzardSync.active = true
            blizzardSync.item.start()
        }
        function onBlizzardForget() {
            blizzardSync.active = true
            app.blizzardClearCookies(blizzardSync.item.profile)
        }
        function onLoginReady(store, url, prompt) {
            login.store = store; login.url = url; login.prompt = prompt
            login.error = ""; login.busy = false
            code.text = ""
            login.open()
            app.openUrl(url)
        }
        function onLoginDone(store, ok, message) {
            if (store === "blizzard" || store === "steamweb") { if (ok) toasts.append({ message: message }); return }
            if (store === "xbox") { toasts.append({ message: message }); return }  // XboxLogin.qml closes itself
            login.busy = false
            if (ok) { login.close(); toasts.append({ message: message }) }
            else login.error = message
        }
    }

    // Colour-blind friendly ProtonDB colours follow the setting (protondb.js is shared by every view).
    Binding { target: win; property: "protonSafe"; value: !!app.theme.colourSafe }
    property bool protonSafe: false
    onProtonSafeChanged: ProtonDB.colourSafe = protonSafe
    // Ctrl+F: the library's search, or Settings' own while Settings is open (one shortcut: two on
    // the same keys cancel each other out).
    Shortcut { sequence: "Ctrl+F"; onActivated: prefs.visible ? prefsFind.forceActiveFocus() : search.forceActiveFocus() }
    Shortcut { sequence: "Ctrl+R"; onActivated: app.refresh("", true) }
    Shortcut { sequence: "F5"; onActivated: app.refresh("", true) }
    Shortcut { sequence: "F11"; onActivated: win.tv = !win.tv }
    Shortcut { sequence: "F10"; enabled: !win.tv; onActivated: win.tv = true }  // the controller's Guide button
    Shortcut { sequence: "Ctrl+Q"; onActivated: Qt.quit() }
    // Quick ways to the tools in the sidebar; F1 (or ?) lists every key.
    Shortcut { sequence: "Ctrl+,"; enabled: !win.tv; onActivated: prefs.open() }
    // --smoke-test (CI): open what start-up alone never builds, so its QML errors show too.
    // Every dialog turned into a Loader (win.need) is listed here, so a typo in one cannot hide.
    function smokeLazy() {
        return [
            { name: "keysBox", dialog: () => win.keysBox, open: k => win.need(keysBoxLoader).open() },
            { name: "keysEdit", dialog: () => win.keysEdit, open: k => win.need(keysEditLoader).show() },
            { name: "savesBox", dialog: () => win.savesBox, open: k => win.need(savesBoxLoader).show(k, "Smoke") },
            { name: "changesBox", dialog: () => win.changesBox, open: k => win.need(changesBoxLoader).show(k, "Smoke") },
            { name: "smartName", dialog: () => win.smartName, open: k => win.need(smartNameLoader).ask() },
            { name: "collPick", dialog: () => win.collPick, open: k => win.need(collPickLoader).show(k, "Smoke") },
            { name: "newColl", dialog: () => win.newColl, open: k => win.need(newCollLoader).ask(k) },
            // Storage, with a sample leftover folder so its rows are built too (the demo has none)
            { name: "storage", dialog: () => win.storage, open: k => { const s = win.need(storageLoader); s.show()
                  s.leftovers = [{ path: "/smoke/epic/Demo", name: "epic/Demo", bytes: 1024, size: "1 KB", saves: 2 }] } }
        ]
    }
    function smokeStep(step, key) {
        if (step < 5) { prefs.tab = step; if (!prefs.visible) prefs.open() }
        else if (step === 5) { prefs.close(); if (key) win.need(gameOptsLoader).show(key) }
        else if (step === 6) (win.gameOpts && win.gameOpts.close())
        else {  // then each dialog that is built only when first opened (win.need): one at a time
            for (const d of win.smokeLazy().map(l => l.dialog())) if (d && d.visible) d.close()
            const l = win.smokeLazy()[step - 7]
            if (l) l.open(key)
            return "lazy " + (l ? l.name + " " + !!(l.dialog() && l.dialog().visible) : "(done)")
        }
        return "settings " + (prefs.opened || prefs.visible) + " tab " + prefs.tab + ", options " + (!!win.gameOpts && (win.gameOpts.opened || win.gameOpts.visible)) + " " + (win.gameOpts ? win.gameOpts.key : "")
    }
    Shortcut { sequence: "Ctrl+P"; enabled: !win.tv; onActivated: win.need(pickerLoader).show() }
    Shortcut { sequence: "Ctrl+I"; enabled: !win.tv; onActivated: win.need(statsBoxLoader).show() }
    Shortcut { sequence: "Ctrl+N"; enabled: !win.tv; onActivated: win.need(addBoxLoader).show() }
    Shortcut { sequence: "F1"; enabled: !win.tv; onActivated: win.need(keysBoxLoader).open() }
    Shortcut { sequences: ["Ctrl+K", "Ctrl+G"]; enabled: !win.tv; onActivated: jump.show() }
    Shortcut { sequence: "Ctrl+Shift+S"; enabled: !win.tv; onActivated: win.need(shotsPageLoader).show() }
    // The in-game panel: Guide + Y on a controller, `cornerplay --overlay`, or Ctrl+Shift+G here.
    GamePanel {
        id: gamePanel
        theme: win.theme
        onOpenCornerplay: { win.show(); win.raise(); win.requestActivate() }
    }
    Connections { target: app; function onOverlayRequested() { gamePanel.toggle() } }
    Shortcut { sequence: "Ctrl+Shift+G"; onActivated: gamePanel.toggle() }
    // Quick access over a running game: Guide + A or Share on a controller, `cornerplay --quick`, Ctrl+Shift+A.
    GameQuickAccess {
        id: gameQuick
        theme: win.theme
        onOpenCornerplay: { win.show(); win.raise(); win.requestActivate() }
    }
    Connections { target: app; function onQuickAccessRequested() { gameQuick.toggle() } }
    Shortcut { sequence: "Ctrl+Shift+A"; onActivated: gameQuick.toggle() }
    Shortcut { sequence: "?"; enabled: !win.tv && !search.activeFocus && !win.popupOpen; onActivated: win.need(keysBoxLoader).open() }

    // The smart list whose filters the library shows right now, if any.
    readonly property var smartActive: {
        const t = ((library && library.tags) || []).slice().sort().join("|")
        if (!library || library.shelf !== "" || library.showHidden) return null
        for (const f of app.smartLists)
            if ((f.store || "") === library.storeFilter && !!f.installed === library.installedOnly
                    && (f.tags || []).slice().sort().join("|") === t)
                return f
        return null
    }
    function applySmart(f) {
        library.showHidden = false; library.shelf = ""
        library.storeFilter = f.store || ""; library.installedOnly = !!f.installed; library.tags = f.tags || []
        win.showFilters = true
    }

    // A narrow window folds the sidebar into a rail of icons (names show as tooltips).
    // The Slate skin always uses the narrow icon rail (labels are tooltips).
    readonly property bool slate: (app.settingsMap.desk_skin || "") === "slate" && !tv
    property int azMin: 60  // the A to Z strip shows from this many games (tests lower it)
    readonly property bool rail: width < 1080 || slate

    // TV mode is built the first time it is opened (it costs ~45 ms at start otherwise), then kept.
    property bool tvUsed: startTv

    // The banner shows one of the last few games played, turning to the next every 9 s.
    property int heroAt: 0
    // The banner shows the last game you played (still: the others are in Continue playing below).
    // Look > Showcase: the banner turns between the last three games.
    readonly property bool showcase: !!app.settingsMap.look_showcase
    readonly property bool bigTitles: !!app.settingsMap.look_titles
    readonly property bool richCovers: !!app.settingsMap.look_rich
    readonly property bool motion: !!app.settingsMap.look_motion && !app.still
    readonly property bool lkShelves: !!app.settingsMap.look_shelves
    readonly property bool lkWide: !!app.settingsMap.look_wide
    readonly property bool lkSearch: !!app.settingsMap.look_search
    readonly property bool lkSidebar: !!app.settingsMap.look_sidebar
    readonly property bool topLabels: win.width >= 1280   // room for words next to the top bar's icons
    readonly property bool lkExpand: !!app.settingsMap.look_expand && !app.light
    readonly property bool lkSkeleton: !!app.settingsMap.look_skeleton && !app.still
    readonly property bool lkPlayring: !!app.settingsMap.look_playring && !app.still
    readonly property bool lkAurora: !!app.settingsMap.look_aurora && !app.light && !win.tv && GraphicsInfo.api !== GraphicsInfo.Software
    readonly property bool lkTabs: !!app.settingsMap.look_pagetabs
    readonly property int heroCount: Math.min(showcase ? 3 : 1, app.recentGames.length)
    readonly property var heroInfo: heroCount ? app.recentGames[heroAt % heroCount] : ({})
    property bool heroPaused: false
    Timer {
        interval: 9000
        repeat: true
        running: win.heroCount > 1 && !win.heroPaused && win.active && !win.tv && !win.popupOpen
        onTriggered: win.heroAt = (win.heroAt + 1) % win.heroCount
    }

    // Any pop-up open over the library? Cards and tiles then ignore the pointer, and keep
    // ignoring it for a moment after the pop-up closes (the click that closed it must not
    // land on the game underneath).
    // Every dialog, menu and drop-down tells the window when it shows or hides (notePopup), so
    // new ones are covered without being listed here.
    property var openPopups: []
    function notePopup(p, shown) {
        const rest = openPopups.filter(x => x !== p)
        if (shown) rest.push(p)
        if (rest.length !== openPopups.length) openPopups = rest
    }
    readonly property bool popupOpen: openPopups.length > 0 || detail.visible || login.visible
    property bool justClosed: false
    // Until when a click on the library is still ignored (ms since the epoch): checked again when
    // a tap fires, because a single tap is only reported once the double-click time has passed.
    property double quietUntil: 0
    onPopupOpenChanged: {
        quietUntil = Date.now() + 450
        if (!popupOpen) { justClosed = true; closeGuard.restart() }
        else { trailerWait.stop(); trailerKey = ""; trailerUrl = "" }  // no trailer behind a pop-up
    }
    Timer { id: closeGuard; interval: 450; onTriggered: win.justClosed = false }
    readonly property bool cardsLive: !popupOpen && !justClosed
    // For a tap that is about to open or start a game: nothing over the library, now or a moment ago.
    function pointerOk() { return cardsLive && Date.now() >= quietUntil }
    Loader {
        id: tvLoader
        anchors.fill: parent
        z: 50
        active: win.tvUsed
        opacity: win.tv ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 280; easing.type: Easing.InOutQuad } }
        enabled: win.tv
        focus: win.tv
        sourceComponent: TvView {
            focus: true
            theme: win.theme
            shown: win.shown
            onExit: win.tv = false
        }
    }
    LaunchCard { theme: win.theme; blurSource: win.tv ? tvLoader.item : mainArea }  // the launch moment, over the library and TV mode alike

    // Follow wallpaper: the wallpaper itself, blurred and dimmed, behind the window, so Cornerplay
    // sits in the desktop like a pane of frosted glass. app.wallpaperPath is already a small,
    // blurred copy (made once, in the background), so this is a plain picture: no GPU effect.
    // The library's view (View menu). Shelves is a home page: while you search, filter or pick a
    // store or a list, the matching games show as covers, and the shelves come back after.
    readonly property string libView: {
        let v = app.settingsMap.view || "grid"
        // Home layout (Bento, Console, Magazine, Cover Flow): Home only, while nothing is searched,
        // filtered or picked; anything else shows the covers.
        if (app.settingsMap.home_layout && library.search === "" && !((library && library.tags) || []).length && library.storeFilter === ""
            && library.shelf === "" && !library.installedOnly && !library.showHidden) return "home"
        if (v === "grid" && win.lkShelves) v = "shelves"  // Look > Home as rows
        if (v === "shelves" && (library.search !== "" || ((library && library.tags) || []).length || library.storeFilter !== ""
                                || library.shelf !== "" || library.installedOnly || library.showHidden)) return "grid"
        return v
    }
    readonly property bool wallOn: app.settingsMap.theme_mode === "ryoku" && app.settingsMap.wallpaper_backdrop !== false
                                   && app.wallpaperPath !== ""
    // Your own background (Settings > Appearance, or a collection's own picture): a picture or
    // the last played game's art, loaded tiny and stretched (a blur for free), or a slow gradient.
    readonly property string bgMode: app.settingsMap.bg_mode || ""
    readonly property string shelfPicture: (app.settingsMap.shelf_backgrounds || {})[library.shelf] || ""
    readonly property string bgPicture: shelfPicture || (bgMode === "picture" ? (app.settingsMap.bg_picture || "")
                                                         : bgMode === "game" ? ((win.heroInfo.heroes || [])[0] || "") : "")
    // Look > Frosted glass: the last game's art behind everything, the sidebar and toolbar frosted over it.
    readonly property bool glass: !!app.settingsMap.look_glass && !app.light
    readonly property string glassPicture: glass && bgPicture === "" ? ((win.heroInfo.heroes || [])[0] || "") : ""  // over the wallpaper too
    // Look > The window as art: the art of the game under the pointer (or the banner's) fills the
    // whole window, sharp; the sidebar and panels are frosted over it.
    readonly property bool fullart: !!app.settingsMap.look_fullart && !app.light
    readonly property string fullartPicture: fullart ? (((win.hoverKey ? app.game(win.hoverKey).heroes : win.heroInfo.heroes) || [])[0] || "") : ""
    property string fullartShown: ""
    onFullartPictureChanged: if (fullartPicture) fullartShown = fullartPicture
    readonly property bool bgOn: bgPicture !== "" || bgMode === "gradient" || glassPicture !== "" || (fullart && fullartShown !== "")
    readonly property bool backdropOn: wallOn || bgOn
    function fileUrl(path) { return path.startsWith("http") || path.startsWith("file:") ? path : "file://" + path.split("/").map(encodeURIComponent).join("/") }
    Item {
        id: backdrop
        anchors.fill: parent
        visible: win.backdropOn && !win.tv
        Image {
            id: wallImage
            anchors.fill: parent
            source: win.wallOn && !win.bgOn ? win.fileUrl(app.wallpaperPath) : ""
            sourceSize.width: Math.ceil(Screen.width * app.dpr)  // a 6K wallpaper is held at the screen's size, not its own
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 400 } }
        }
        Image {
            id: bgImage
            anchors.fill: parent
            source: win.fullart && win.fullartShown ? win.fileUrl(win.fullartShown)
                    : win.bgPicture !== "" ? win.fileUrl(win.bgPicture) : win.glassPicture !== "" ? win.fileUrl(win.glassPicture) : ""
            sourceSize.width: win.fullart ? 1920 : 96   // tiny, then stretched smoothly: soft as a blur, at no cost (sharp for the window as art)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 600 } }
        }
        // The moving gradient: drawn once, small (160 x 100), in the theme's colours, then
        // stretched smoothly over the window; it drifts slowly.
        Canvas {
            id: bgCanvas
            width: 160; height: 100
            visible: false
            property color a: theme.primary
            property color b: theme.primaryContainer
            property color c: theme.background
            onAChanged: requestPaint()
            onBChanged: requestPaint()
            onCChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.fillStyle = c; ctx.fillRect(0, 0, 160, 100)
                const blob = (x, y, r, col, alpha) => {
                    const g = ctx.createRadialGradient(x, y, 0, x, y, r)
                    g.addColorStop(0, Qt.alpha(col, alpha)); g.addColorStop(1, Qt.alpha(col, 0))
                    ctx.fillStyle = g; ctx.fillRect(0, 0, 160, 100)
                }
                blob(40, 30, 70, a, 0.55); blob(125, 75, 65, b, 0.6); blob(95, 15, 45, a, 0.25)
            }
        }
        ShaderEffectSource {
            id: bgGradient
            visible: win.bgMode === "gradient" && win.bgPicture === "" && win.glassPicture === "" && !(win.fullart && win.fullartShown)
            sourceItem: visible ? bgCanvas : null
            width: parent.width * 1.4; height: parent.height * 1.4
            smooth: true
            live: true
            SequentialAnimation on x {
                running: bgGradient.visible && !app.still && !win.tv; loops: Animation.Infinite
                NumberAnimation { from: 0; to: -backdrop.width * 0.35; duration: 60000; easing.type: Easing.InOutSine }
                NumberAnimation { from: -backdrop.width * 0.35; to: 0; duration: 60000; easing.type: Easing.InOutSine }
            }
            SequentialAnimation on y {
                running: bgGradient.visible && !app.still && !win.tv; loops: Animation.Infinite
                NumberAnimation { from: 0; to: -backdrop.height * 0.3; duration: 47000; easing.type: Easing.InOutSine }
                NumberAnimation { from: -backdrop.height * 0.3; to: 0; duration: 47000; easing.type: Easing.InOutSine }
            }
        }
        Rectangle { anchors.fill: parent; color: Qt.alpha(theme.background, win.fullart && win.fullartShown ? 0.42 : win.bgOn ? (win.bgMode === "gradient" && win.bgPicture === "" && win.glassPicture === "" ? 0.35 : (win.glass ? 0.55 : 0.72)) : 0.78) }
    }

    // Look > The game's colour: two soft pools of light in the colour of the game under the pointer
    // (or the banner's), drifting over to the next one as you move around the library.
    readonly property bool ambientOn: !!app.settingsMap.look_ambient && !app.light && !win.tv && GraphicsInfo.api !== GraphicsInfo.Software
    readonly property string ambientColour: win.hoverAccent || win.heroAccent || theme.primary
    property string heroAccent: win.heroInfo.key ? app.gameColour(win.heroInfo.key) : ""
    Connections { target: app; function onGameColourReady(key, colour) { if (key === win.heroInfo.key) win.heroAccent = colour } }
    // Look > Aurora: three colours from the cover of the game under the pointer (or the banner's)
    // drift slowly behind the library, blending into each other.
    readonly property string auroraKey: win.hoverKey || win.heroInfo.key || ""
    property var auroraColours: []
    function loadAurora() { const p = auroraKey ? app.gamePalette(auroraKey) : []; if (p.length) auroraColours = p }
    onAuroraKeyChanged: if (lkAurora) loadAurora()
    onLkAuroraChanged: if (lkAurora) loadAurora()
    Connections { target: app; enabled: win.lkAurora
                  function onGamePaletteReady(key, cols) { if (key === win.auroraKey && cols.length) win.auroraColours = cols } }
    Item {
        id: aurora
        anchors.fill: parent
        visible: win.lkAurora
        readonly property var cols: win.auroraColours.length ? win.auroraColours : [theme.primary]
        property color c1: cols[0]
        property color c2: cols[1] || Qt.darker(cols[0], 1.4)
        property color c3: cols[2] || cols[0]
        Behavior on c1 { ColorAnimation { duration: 1200 } }
        Behavior on c2 { ColorAnimation { duration: 1200 } }
        Behavior on c3 { ColorAnimation { duration: 1200 } }
        component Blob: RectangularShadow {
            id: blob
            property real fx: 0.5
            property real fy: 0.5
            property real drift: 0.12
            property int period: 26000
            property real t: 0
            NumberAnimation on t { running: aurora.visible && !app.still && win.active; from: 0; to: Math.PI * 2; duration: blob.period; loops: Animation.Infinite }
            width: aurora.width * 0.55; height: aurora.height * 0.55
            x: aurora.width * (fx + Math.cos(t) * drift) - width / 2
            y: aurora.height * (fy + Math.sin(t * 1.3) * drift * 0.8) - height / 2
            radius: Math.min(width, height) / 2
            blur: Math.min(300, width * 0.35)
        }
        Blob { fx: 0.78; fy: 0.12; period: 31000; color: Qt.alpha(aurora.c1, 0.5) }
        Blob { fx: 0.22; fy: 0.72; period: 37000; drift: 0.15; color: Qt.alpha(aurora.c2, 0.42) }
        Blob { fx: 0.6; fy: 0.85; period: 43000; drift: 0.1; color: Qt.alpha(aurora.c3, 0.34) }
    }
    Item {
        id: ambientGlow
        anchors.fill: parent
        visible: win.ambientOn
        property color c: win.ambientColour
        Behavior on c { ColorAnimation { duration: 900; easing.type: Easing.InOutQuad } }
        RectangularShadow {
            width: parent.width * 0.55; height: width * 0.6
            x: parent.width * 0.55; y: -height * 0.25
            radius: height / 2; blur: Math.min(260, width * 0.3)
            color: Qt.alpha(ambientGlow.c, 0.55)
        }
        RectangularShadow {
            width: parent.width * 0.5; height: width * 0.55
            x: -width * 0.15; y: parent.height - height * 0.7
            radius: height / 2; blur: Math.min(260, width * 0.3)
            color: Qt.alpha(ambientGlow.c, 0.4)
        }
    }

    // Cozy touches behind the library: they hold still while the window is in the background or
    // a game is on, and are not made at all when switched off.
    readonly property bool cozyAwake: win.active && app.nowPlaying.length === 0
    Loader {  // Seasonal touches (Settings > Appearance): the season's snow, leaves or petals, faintly
        anchors.fill: parent
        active: !!app.settingsMap.seasonal && !app.light && !win.tv
        sourceComponent: Seasonal { theme: win.theme; count: 12; opacity: 0.45; awake: win.cozyAwake }
    }
    // Settings > Sound > Background sound: rain, a fire or the calm music while you browse;
    // fades out when a game starts or the window goes to the background.
    Loader {
        active: typeof canPlayVideo !== "undefined" && canPlayVideo && !win.tv
                && ["rain", "fire", "music"].indexOf(app.settingsMap.desk_ambience || "") >= 0
        source: "TvMusic.qml"
        onLoaded: {
            item.track = Qt.binding(() => app.settingsMap.desk_ambience === "music" ? "ambient" : app.settingsMap.desk_ambience)
            item.playing = Qt.binding(() => win.cozyAwake)
        }
    }

    // What pop-ups blur behind them (KDialog).
    readonly property Item blurTarget: mainArea
    RowLayout {
        id: mainArea
        anchors.fill: parent
        spacing: 0
        opacity: win.tv ? 0 : 1
        visible: opacity > 0 && win.contentShown
        Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 280; easing.type: Easing.InOutQuad } }
        enabled: !win.tv

        // ---------------------------------------------------------------- sidebar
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
                Rectangle { Layout.fillWidth: true; height: 1; color: theme.outlineVariant; opacity: sideFlick.contentHeight > sideFlick.height + 1 ? 1 : 0 }
                NavItem { Layout.fillWidth: true; label: qsTr("TV mode"); icon: "tv"; count: "F11"; onPicked: win.tv = true }
                // Three things only: the tools (a labelled menu), Accounts and Settings.
                GridLayout {
                    Layout.fillWidth: !win.rail
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: win.rail ? 0 : 6
                    columns: win.rail ? 1 : 4
                    columnSpacing: 2; rowSpacing: win.rail ? 9 : 2  // the rail: the same gap as above, under TV mode
                    Rectangle {
                        id: toolsButton
                        implicitHeight: 32; radius: 9
                        implicitWidth: win.rail ? 28 : toolsRow.implicitWidth + 20
                        Layout.alignment: Qt.AlignHCenter
                        color: toolsMenu.visible ? theme.primaryContainer : toolsHover.hovered ? theme.surfaceContainerHigh : "transparent"
                        // Slate (always the rail, so only the icon shows): on a coloured tile
                        Rectangle { visible: win.slate; anchors.centerIn: parent; width: 24; height: 24; radius: 7; color: win.navColour("layout-grid") }
                        Row {
                            id: toolsRow
                            anchors.centerIn: parent
                            spacing: 7
                            Icon { anchors.verticalCenter: parent.verticalCenter; name: "layout-grid"; size: win.slate ? 14 : 16
                                   color: win.slate ? "white" : toolsMenu.visible ? theme.onPrimaryContainer : theme.onSurfaceVariant }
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
                    ToolIcon { icon: "user-round"; tip: qsTr("Accounts"); onPicked: accounts.open() }
                    ToolIcon { icon: "sliders-horizontal"; tip: qsTr("Settings (Ctrl+,)"); onPicked: prefs.open() }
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
                    active: library.storeFilter === "" && !library.installedOnly && !library.showHidden && library.shelf === "" && !win.smartActive && !storePage.opened
                    onPicked: { storePage.close(); library.showHidden = false; library.installedOnly = false; library.storeFilter = ""; library.shelf = "" }
                }
                // Installed: the games on this PC, from every store (the same filter as "Installed only" in the View menu).
                NavItem {
                    visible: win.sideOn("installed")
                    label: qsTr("Installed")
                    icon: "hard-drive"
                    count: app.installedCount
                    active: library.installedOnly && library.storeFilter === "" && !library.showHidden && library.shelf === "" && !win.smartActive && !storePage.opened
                    onPicked: { storePage.close(); library.showHidden = false; library.installedOnly = true; library.storeFilter = ""; library.shelf = "" }
                }
                // The Store: free games, wishlist sales and bundles from every store on one page.
                NavItem {
                    visible: win.sideOn("store")
                    label: qsTr("Store")
                    glyph: "gift"
                    tint: "#a32020"  // Humble's red: the Store took over its place
                    active: storePage.opened
                    onPicked: storePage.opened ? storePage.close() : storePage.open()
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
                Text {
                    visible: !win.rail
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
                        onPicked: { storePage.close(); library.showHidden = false; library.installedOnly = false; library.storeFilter = ""; library.shelf = modelData.id }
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

        // ---------------------------------------------------------------- library
        ColumnLayout {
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
                // Downloads: only while something downloads, waits or is paused.
                // While one runs it shows how far it is, with a thin bar along the bottom (as Heroic does).
                Rectangle {
                    id: dlButton
                    visible: app.downloads.length > 0
                    readonly property var running: app.downloads.find(d => d.state === "running") || null
                    readonly property real pct: running && running.progress >= 0 ? running.progress : -1
                    width: pct >= 0 ? dlPct.implicitWidth + 52 : 38; height: 38; radius: 19
                    Behavior on width { enabled: !app.still; NumberAnimation { duration: 160 } }
                    color: dlHover.hovered || (!!win.downloadsBox && win.downloadsBox.opened) ? theme.surfaceContainerHigh
                           : dlButton.pct >= 0 ? Qt.alpha(theme.surfaceContainerHigh, 0.6) : "transparent"
                    clip: true
                    Icon { x: dlButton.pct >= 0 ? 12 : (parent.width - width) / 2; anchors.verticalCenter: parent.verticalCenter
                           visible: !dlCover.visible
                           name: "download"; size: 17; color: theme.primary }
                    // What is downloading: its cover, small, in place of the icon.
                    RoundedArt {
                        id: dlCover
                        visible: dlButton.pct >= 0 && dlCoverImg.status === Image.Ready
                        x: 10; anchors.verticalCenter: parent.verticalCenter
                        width: 18; height: 24; radius: 4
                        ArtImage { id: dlCoverImg; anchors.fill: parent; sources: dlButton.running ? (dlButton.running.covers || []) : []; sourceSize.width: 48 }
                    }
                    Text { id: dlPct; visible: dlButton.pct >= 0; x: 34; anchors.verticalCenter: parent.verticalCenter
                           text: Math.floor(dlButton.pct) + "%"; color: theme.onSurface; font.pixelSize: 12; font.weight: Font.DemiBold
                           font.features: { "tnum": 1 } }
                    Rectangle {
                        visible: dlButton.pct >= 0
                        anchors { left: parent.left; bottom: parent.bottom; leftMargin: 12; bottomMargin: 6 }
                        width: (parent.width - 24) * Math.max(0, dlButton.pct) / 100; height: 2; radius: 1
                        color: theme.primary
                        Behavior on width { enabled: !app.still; NumberAnimation { duration: 300 } }
                    }
                    Rectangle {
                        visible: dlButton.pct < 0
                        anchors { right: parent.right; top: parent.top; rightMargin: 2; topMargin: 2 }
                        width: Math.max(16, dlCount.implicitWidth + 8); height: 16; radius: 8
                        color: theme.primary
                        Text { id: dlCount; anchors.centerIn: parent; text: app.downloads.length; color: theme.onPrimary
                               font.pixelSize: 10; font.weight: Font.Bold }
                    }
                    HoverHandler { id: dlHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: win.need(downloadsBoxLoader).open() }
                    ToolTip.visible: dlHover.hovered; ToolTip.text: qsTr("Downloads"); ToolTip.delay: 300
                }
                // Refresh: Cornerplay refreshes on its own at start and when you come back to it.
                Rectangle {
                    width: 38; height: 38; radius: 19
                    color: rfHover.hovered ? theme.surfaceContainerHigh : "transparent"
                    Rectangle { visible: win.slate; anchors.centerIn: parent; width: 24; height: 24; radius: 7; color: win.navColour("refresh-cw") }
                    Icon {
                        id: rfIcon
                        anchors.centerIn: parent; name: "refresh-cw"; size: win.slate ? 14 : 17; color: win.slate ? "white" : theme.onSurfaceVariant
                        RotationAnimation on rotation { running: app.refreshing && !app.still; from: 0; to: 360; duration: 1100; loops: Animation.Infinite
                                                        onRunningChanged: if (!running) rfIcon.rotation = 0 }
                    }
                    HoverHandler { id: rfHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { enabled: !app.refreshing; onTapped: app.refresh("", true) }
                    ToolTip.visible: rfHover.hovered; ToolTip.text: app.refreshing ? qsTr("Refreshing…") : qsTr("Refresh (Ctrl+R)"); ToolTip.delay: 300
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
                                    text: {
                                        const g = welcome.g
                                        if (!g.key) return ""
                                        const parts = [qsTr("You were in <b>%1</b>").arg(g.title.replace(/&/g, "&amp;").replace(/</g, "&lt;"))]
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
                                    Column {
                                        anchors { left: parent.left; leftMargin: recentTile.coverW + 16; right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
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
    }

    // -------------------------------------------------------------------- game detail
    // Screenshots: every game's, newest game first (Steam's F12 ones, and any picture taken
    // while a game ran). A thumbnail opens the viewer on that game's screenshots.
    // Built the first time it is needed (win.need), then kept: most people never open it,
    // and every dialog built at start costs memory for the whole session.
    Loader {
        id: shotsPageLoader
        active: false
        onLoaded: win.shotsPage = item
        sourceComponent: Component {
            KDialog {
                id: shotsPage
                theme: win.theme
                heading: qsTr("Screenshots")
                headingIcon: "images"
                width: Math.min(win.width - 60, 1200)
                height: win.height - 60
                property var games: []
                property bool loading: false
                property var expanded: ({})   // titles shown in full ("Show all")
                function show() { loading = true; expanded = ({}); open(); app.loadAllScreenshots() }
                Connections { target: app; function onAllScreenshotsReady(list) { shotsPage.games = list; shotsPage.loading = false } }
                readonly property int total: games.reduce((n, g) => n + g.count, 0)
                contentItem: Item {
                    Text {
                        visible: shotsPage.games.length > 0
                        anchors { right: parent.right; top: parent.top; topMargin: -44; rightMargin: 40 }
                        text: shotsPage.total + qsTr(" screenshots of ") + shotsPage.games.length + qsTr(" games")
                        color: theme.outline; font.pixelSize: 12
                    }
                    Column {
                        visible: !shotsPage.loading && shotsPage.games.length === 0
                        anchors.centerIn: parent
                        width: Math.min(parent.width - 40, 460)
                        spacing: 12
                        EmptyScene { anchors.horizontalCenter: parent.horizontalCenter; width: 240; height: 160; theme: win.theme; kind: "lamp" }
                        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: qsTr("No screenshots yet")
                               color: theme.onSurface; font.pixelSize: 20; font.weight: Font.DemiBold }
                        Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                               color: theme.onSurfaceVariant; font.pixelSize: 13
                               text: qsTr("Take one in a game with F12 (Steam) or your desktop's screenshot key: pictures in ~/Pictures and ~/Pictures/Screenshots taken while a game ran show up here under that game.") }
                    }
                    BusyIndicator { anchors.centerIn: parent; running: shotsPage.loading; visible: running }
                    ListView {
                        id: shotsList
                        anchors.fill: parent
                        visible: shotsPage.games.length > 0
                        clip: true
                        spacing: 26
                        model: shotsPage.games
                        ScrollBar.vertical: KScrollBar { }
                        delegate: Column {
                            id: shotGame
                            required property var modelData
                            readonly property bool full: !!shotsPage.expanded[modelData.title]
                            readonly property int cols: Math.max(2, Math.floor((shotsList.width - 12) / 236))
                            readonly property int tileW: Math.floor((shotsList.width - 12 - (cols - 1) * 10) / cols)
                            width: shotsList.width - 12
                            spacing: 10
                            Row {
                                spacing: 10
                                Text { text: shotGame.modelData.title; color: theme.onSurface; font.pixelSize: 17; font.weight: Font.DemiBold
                                       font.family: app.titleFamily }
                                Text { anchors.baseline: parent.children[0].baseline; color: theme.outline; font.pixelSize: 12
                                       text: shotGame.modelData.count + "  \u00B7  " + shotGame.modelData.when }
                                Text {
                                    anchors.baseline: parent.children[0].baseline
                                    text: qsTr("Game page"); color: theme.primary; font.pixelSize: 12
                                    font.underline: gpHover.hovered
                                    HoverHandler { id: gpHover; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { onTapped: { shotsPage.close(); win.select(shotGame.modelData.key) } }
                                }
                            }
                            Flow {
                                width: parent.width
                                spacing: 10
                                Repeater {
                                    model: shotGame.full ? shotGame.modelData.shots : shotGame.modelData.shots.slice(0, shotGame.cols * 2)
                                    Item {
                                        id: shotTile
                                        required property var modelData
                                        required property int index
                                        width: shotGame.tileW; height: Math.round(width * 9 / 16)
                                        RoundedArt {
                                            anchors.fill: parent; radius: 10
                                            scale: tileHover.hovered && !app.still ? 1.03 : 1
                                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                            Rectangle { anchors.fill: parent; color: theme.surfaceContainerHigh }
                                            Image { anchors.fill: parent; source: shotTile.modelData.thumb; fillMode: Image.PreserveAspectCrop
                                                    asynchronous: true; sourceSize.width: 480 }
                                            Rectangle {
                                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                                height: 26; visible: tileHover.hovered
                                                gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: Qt.alpha("black", 0.7) } }
                                                Text { x: 10; anchors.verticalCenter: parent.verticalCenter; text: shotTile.modelData.when || ""; color: "white"; font.pixelSize: 11 }
                                            }
                                        }
                                        HoverHandler { id: tileHover; cursorShape: Qt.PointingHandCursor }
                                        TapHandler { onTapped: viewer.show(shotGame.modelData.shots, shotTile.index) }
                                    }
                                }
                            }
                            KButton {
                                visible: !shotGame.full && shotGame.modelData.shots.length > shotGame.cols * 2
                                theme: win.theme; implicitHeight: 32; iconName: "chevron-down"
                                text: qsTr("Show all ") + shotGame.modelData.count
                                onClicked: { const o = Object.assign({}, shotsPage.expanded); o[shotGame.modelData.title] = true; shotsPage.expanded = o }
                            }
                        }
                    }
                }
            }
        }
    }

    // Another PC played this game since: which save should it start with?
    KDialog {
        id: newerSave
        theme: win.theme
        heading: qsTr("A newer save on another PC")
        headingIcon: "cloud"
        width: Math.min(win.width - 60, 460)
        property string key: ""
        property var info: ({})
        Connections { target: app; function onSavesNewer(key, info) { newerSave.key = key; newerSave.info = info; newerSave.open() } }
        contentItem: ColumnLayout {
            spacing: 14
            Text {
                Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurface; font.pixelSize: 14
                text: qsTr("You played ") + (app.game(newerSave.key).title || "") + qsTr(" on ") + (newerSave.info.name || "") + " ("
                      + (newerSave.info.when || "") + qsTr("), after the saves on this PC.")
            }
            Text {
                Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 12
                text: qsTr("Using it keeps a backup of this PC's saves first (a game's More > Save backups brings them back).")
            }
            KButton { theme: win.theme; primary: true; Layout.fillWidth: true; iconName: "cloud"
                      text: qsTr("Use the save from ") + (newerSave.info.name || "") + qsTr(" and play")
                      onClicked: { newerSave.close(); app.useSharedSave(newerSave.key, newerSave.info.path) } }
            KButton { theme: win.theme; Layout.fillWidth: true; iconName: "play"; text: qsTr("Keep this PC's save and play")
                      onClicked: { newerSave.close(); app.keepLocalSave(newerSave.key) } }
        }
    }

    // What's new: once, after Cornerplay updated itself (cornerplay/CHANGELOG.md, whatsnew.py).
    KDialog {
        id: whatsNewBox
        objectName: "whatsNewBox"
        theme: win.theme
        heading: notes.length ? qsTr("What's new in Cornerplay %1").arg(notes[0].version) : ""
        headingIcon: "sparkles"
        width: Math.min(win.width - 60, 620)
        property var notes: []
        property bool checked: false
        function check() {
            if (checked) return
            checked = true
            notes = app.whatsNew()
            if (notes.length) open()
        }
        onClosed: if (notes.length) app.whatsNewSeen()  // however it is closed: shown once
        Connections { target: splash; function onVisibleChanged() { if (!splash.visible && !win.tv) whatsNewBox.check() } }
        contentItem: ColumnLayout {
            spacing: 14
            ScrollView {
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(notesText.implicitHeight, win.height * 0.6)
                contentWidth: availableWidth
                clip: true
                Text {
                    id: notesText
                    width: parent.width
                    wrapMode: Text.WordWrap
                    textFormat: Text.MarkdownText
                    color: theme.onSurface; font.pixelSize: 14
                    linkColor: theme.primary
                    // the newest first; older versions (an update that skipped some) under their number
                    text: whatsNewBox.notes.map((n, i) => (i ? "### " + n.version + "\n\n" : "") + n.notes).join("\n\n")
                    onLinkActivated: link => Qt.openUrlExternally(link)
                }
            }
            KButton { theme: win.theme; primary: true; Layout.fillWidth: true; text: qsTr("Got it"); onClicked: whatsNewBox.close() }
        }
    }

    // Family limits: the PIN, to leave a limited person or change the limits (TV mode asks its own way).
    KDialog {
        id: pinBox
        theme: win.theme
        heading: qsTr("Family PIN")
        headingIcon: "lock"
        width: Math.min(win.width - 60, 380)
        property string what: ""
        property string arg: ""
        Connections { target: app; enabled: !win.tv
                      function onPinNeeded(what, arg) { pinBox.what = what; pinBox.arg = arg; familyPinField.text = ""; pinBox.open(); familyPinField.forceActiveFocus() } }
        function go() { if (app.enterPin(familyPinField.text, what, arg)) close(); else familyPinField.text = "" }
        contentItem: ColumnLayout {
            spacing: 14
            Text {
                Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurface; font.pixelSize: 14
                text: pinBox.what === "switch" ? qsTr("%1 has family limits. Type the PIN to switch to %2.").arg(app.profile).arg(pinBox.arg)
                                               : qsTr("Type the PIN to change the family limits.")
            }
            KField { id: familyPinField; theme: win.theme; Layout.fillWidth: true; echoMode: TextInput.Password; placeholderText: qsTr("PIN")
                     inputMethodHints: Qt.ImhDigitsOnly; Keys.onReturnPressed: pinBox.go() }
            KButton { theme: win.theme; primary: true; Layout.fillWidth: true; iconName: "lock"; text: qsTr("Unlock"); onClicked: pinBox.go() }
        }
    }

    // Play with friends: Steam friends (online first), pick who is in, see the games you share.
    // Built the first time it is needed (win.need), then kept: most people never open it,
    // and every dialog built at start costs memory for the whole session.
    Loader {
        id: friendsPageLoader
        active: false
        onLoaded: win.friendsPage = item
        sourceComponent: Component {
            KDialog {
                id: friendsPage
                theme: win.theme
                heading: qsTr("Play with friends")
                headingIcon: "user-round"
                width: Math.min(win.width - 60, 1000)
                height: Math.min(win.height - 60, 720)
                property var list: []
                property string problem: ""
                property bool loading: false
                property var picked: ({})
                property var games: []
                property bool gamesLoading: false
                function show() { loading = true; problem = ""; picked = ({}); games = []; open(); app.loadFriends() }
                function toggle(id) {
                    const p = Object.assign({}, picked)
                    if (p[id]) delete p[id]; else p[id] = true
                    picked = p
                    gamesLoading = true
                    app.loadShared(Object.keys(p))
                }
                function nameOf(id) { const f = list.find(x => x.id === id); return f ? f.name : "" }
                Connections {
                    target: app
                    function onFriendsReady(list, problem) {
                        friendsPage.list = list; friendsPage.problem = problem; friendsPage.loading = false
                        const online = list.filter(f => f.state !== "offline").slice(0, 2)
                        if (online.length) { const p = {}; online.forEach(f => p[f.id] = true); friendsPage.picked = p; friendsPage.gamesLoading = true; app.loadShared(Object.keys(p)) }
                    }
                    function onSharedReady(rows) { friendsPage.games = rows; friendsPage.gamesLoading = false }
                }
                contentItem: RowLayout {
                    spacing: 18
                    // Friends
                    ColumnLayout {
                        Layout.preferredWidth: 250
                        Layout.maximumWidth: 250
                        Layout.fillWidth: false
                        Layout.fillHeight: true
                        spacing: 8
                        Text { text: qsTr("Who's in?"); color: theme.outline; font.pixelSize: 11; font.weight: Font.DemiBold
                               font.letterSpacing: 1.1; font.capitalization: Font.AllUppercase }
                        Text { visible: friendsPage.problem !== ""; Layout.fillWidth: true; wrapMode: Text.WordWrap
                               text: friendsPage.problem; color: theme.onSurfaceVariant; font.pixelSize: 13 }
                        BusyIndicator { visible: friendsPage.loading; running: visible; Layout.alignment: Qt.AlignHCenter }
                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 4
                            model: friendsPage.list
                            ScrollBar.vertical: KScrollBar { }
                            delegate: Rectangle {
                                id: fr
                                required property var modelData
                                readonly property bool on: !!friendsPage.picked[modelData.id]
                                width: ListView.view.width - 8; height: 52; radius: 12
                                color: on ? Qt.alpha(theme.primary, 0.16) : frHover.hovered ? theme.surfaceContainerHigh : "transparent"
                                border.width: on ? 1 : 0; border.color: Qt.alpha(theme.primary, 0.35)
                                Rectangle {
                                    id: av
                                    x: 8; anchors.verticalCenter: parent.verticalCenter
                                    width: 36; height: 36; radius: 18; clip: true
                                    color: theme.surfaceContainerHighest
                                    Text { anchors.centerIn: parent; text: (fr.modelData.name || "?").charAt(0).toUpperCase(); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.Bold }
                                    Image { anchors.fill: parent; source: fr.modelData.avatar || ""; visible: status === Image.Ready; fillMode: Image.PreserveAspectCrop; sourceSize.width: 72 }
                                }
                                Rectangle { x: av.x + av.width - 10; y: av.y + av.height - 10; width: 11; height: 11; radius: 6
                                            border.width: 2; border.color: theme.surfaceContainer
                                            color: fr.modelData.playing ? "#7bd88f" : fr.modelData.state === "online" ? "#57b5ff" : fr.modelData.state === "offline" ? theme.outline : "#ffcc66" }
                                Column {
                                    x: 54; width: parent.width - 54 - 34
                                    anchors.verticalCenter: parent.verticalCenter
                                    Text { width: parent.width; text: fr.modelData.name; color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                    Text { width: parent.width; elide: Text.ElideRight; font.pixelSize: 11
                                           text: fr.modelData.playing ? qsTr("Playing ") + fr.modelData.playing : qsTr(fr.modelData.state)
                                           color: fr.modelData.playing ? "#7bd88f" : theme.onSurfaceVariant }
                                }
                                Icon { anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                       name: fr.on ? "check" : "plus"; size: 15; color: fr.on ? theme.primary : theme.outline }
                                HoverHandler { id: frHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: friendsPage.toggle(fr.modelData.id) }
                            }
                        }
                    }
                    Rectangle { Layout.fillHeight: true; width: 1; color: theme.outlineVariant }
                    // Games you share
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 8
                        Text {
                            text: Object.keys(friendsPage.picked).length ? qsTr("Multiplayer games you share") : qsTr("Pick who's in to see the games you share")
                            color: theme.outline; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.1; font.capitalization: Font.AllUppercase
                        }
                        Text { visible: Object.keys(friendsPage.picked).length > 0 && !friendsPage.gamesLoading && friendsPage.games.length === 0
                               Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 13
                               text: qsTr("No multiplayer game you all own (or their game details are private on Steam).") }
                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 8
                            model: friendsPage.games
                            ScrollBar.vertical: KScrollBar { }
                            delegate: Rectangle {
                                id: sg
                                required property var modelData
                                width: ListView.view.width - 10; height: 84; radius: 14
                                color: theme.surfaceContainerHigh
                                RoundedArt {
                                    x: 10; anchors.verticalCenter: parent.verticalCenter
                                    width: 46; height: 66; radius: 7
                                    Rectangle { anchors.fill: parent; color: theme.surfaceContainerHighest }
                                    ArtImage { anchors.fill: parent; sources: sg.modelData.covers || []; sourceSize.width: 92 }
                                }
                                Column {
                                    x: 68; width: parent.width - 68 - sgButtons.width - 20
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 3
                                    Text { width: parent.width; text: sg.modelData.title; color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                    Text { width: parent.width; elide: Text.ElideRight; font.pixelSize: 12
                                           color: sg.modelData.all ? "#7bd88f" : theme.onSurfaceVariant
                                           text: (sg.modelData.all ? qsTr("Everyone has it") : qsTr("Has it: ") + sg.modelData.owners.map(friendsPage.nameOf).join(", "))
                                                 + "  \u00B7  " + Math.round(sg.modelData.hours) + qsTr(" h between them") }
                                    Text { text: sg.modelData.installed ? qsTr("Installed") : qsTr("Not installed"); color: theme.outline; font.pixelSize: 11 }
                                }
                                Row {
                                    id: sgButtons
                                    anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                                    spacing: 6
                                    KButton { theme: win.theme; implicitHeight: 34; iconName: "external-link"; text: qsTr("Copy invite")
                                              onClicked: app.copyInvite(sg.modelData.appid, sg.modelData.title) }
                                    KButton { theme: win.theme; implicitHeight: 34; primary: true; iconName: sg.modelData.installed ? "play" : "download"
                                              text: sg.modelData.installed ? qsTr("Play") : qsTr("Install"); enabled: !!sg.modelData.key
                                              onClicked: { const k = sg.modelData.key; friendsPage.close(); sg.modelData.installed ? win.activate(k) : win.install(k) } }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Before a Proton change on a Denuvo game: it may count as a new PC (a few a day are allowed).
    function protonChange(key, fn, undo) {
        if (app.usesDenuvo(key)) { denuvoAsk.run = fn; denuvoAsk.undo = undo || null; denuvoAsk.done = false; denuvoAsk.open() } else fn()
    }
    KDialog {
        id: denuvoAsk
        theme: win.theme
        heading: qsTr("Change Proton for a Denuvo game?")
        headingIcon: "shield-alert"
        width: Math.min(win.width - 60, 520)
        property var run: null
        property var undo: null
        property bool done: false
        onClosed: if (!done && undo) undo()  // kept: the menu shows the version in use again
        contentItem: ColumnLayout {
            spacing: 16
            Text {
                Layout.fillWidth: true; wrapMode: Text.WordWrap
                color: theme.onSurfaceVariant; font.pixelSize: 13
                text: qsTr("This game uses Denuvo. It can take a new Proton version for a new PC, and after a few changes in a day it locks the game until the next day. Change it only if the game does not run as it is.")
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 8
                KButton { theme: win.theme; text: qsTr("Keep it"); onClicked: denuvoAsk.close() }
                KButton { theme: win.theme; primary: true; text: qsTr("Change it"); iconName: "check"
                          onClicked: { const f = denuvoAsk.run; denuvoAsk.done = true; denuvoAsk.close(); if (f) f() } }
            }
        }
    }

    // Ctrl+K: type a few letters, jump to a game (Enter: its page, Shift+Enter: play) or an action.
    KDialog {
        id: jump
        theme: win.theme
        heading: ""
        topPadding: 18; padding: 14
        width: Math.min(win.width - 60, 640)
        y: Math.round(win.height * 0.12)
        property string q: ""
        readonly property var actions: [
            { t: qsTr("Settings"), i: "sliders-horizontal", k: "Ctrl+,", run: () => prefs.open() },
            { t: qsTr("Stats"), i: "trophy", k: "Ctrl+I", run: () => win.need(statsBoxLoader).show() },
            { t: qsTr("What should I play?"), i: "gamepad-2", k: "Ctrl+P", run: () => win.need(pickerLoader).show() },
            { t: qsTr("Add a game"), i: "plus", k: "Ctrl+N", run: () => win.need(addBoxLoader).show() },
            { t: qsTr("Storage"), i: "folder-open", k: "", run: () => win.need(storageLoader).show() },
            { t: qsTr("Screenshots"), i: "images", k: "Ctrl+Shift+S", run: () => win.need(shotsPageLoader).show() },
            { t: qsTr("Play with friends"), i: "user-round", k: "", run: () => win.need(friendsPageLoader).show() },
            { t: qsTr("Health check"), i: "check", k: "", run: () => healthBox.show() },
            { t: qsTr("Accounts"), i: "user-round", k: "", run: () => accounts.open() },
            { t: qsTr("TV mode"), i: "tv", k: "F11", run: () => { win.tv = true } },
            { t: qsTr("Refresh every store"), i: "refresh-cw", k: "Ctrl+R", run: () => app.refresh("", true) },
            { t: qsTr("Installed"), i: "hard-drive", k: "", run: () => { library.showHidden = false; library.storeFilter = ""; library.shelf = ""; library.installedOnly = true } },
            { t: qsTr("All games"), i: "library", k: "", run: () => { library.showHidden = false; library.installedOnly = false; library.storeFilter = ""; library.shelf = "" } },
            { t: qsTr("View: Covers"), i: "layout-grid", k: "", run: () => app.setSetting("view", "grid") },
            { t: qsTr("View: List"), i: "list", k: "", run: () => app.setSetting("view", "list") },
            { t: qsTr("View: Logos"), i: "tv", k: "", run: () => app.setSetting("view", "logos") },
            { t: qsTr("View: Shelves"), i: "bookmark", k: "", run: () => app.setSetting("view", "shelves") },
            { t: qsTr("Keyboard shortcuts"), i: "keyboard", k: "F1", run: () => win.need(keysBoxLoader).open() }
        ]
        // Actions whose words all start with what was typed ("set" -> Settings, "v li" -> View: List).
        function fold(t) { return t.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[^a-z0-9]+/g, " ").trim() }
        function actionHits(q) {
            const qw = fold(q).split(" ").filter(w => w)
            const stores = app.storesInfo.filter(x => x.count > 0).map(x => ({ t: qsTr("Show ") + x.name, store: x.id, color: x.color,
                run: () => { library.showHidden = false; library.installedOnly = false; library.shelf = ""; library.storeFilter = x.id } }))
            const smart = app.smartLists.map(f => ({ t: f.name, i: "filter", k: "", run: () => win.applySmart(f) }))
            const all = jump.actions.concat(stores, smart)
            if (!qw.length) return all.slice(0, 6)
            return all.filter(a => { const aw = fold(a.t).split(" "); return qw.every(w => aw.some(x => x.startsWith(w))) }).slice(0, 6)
        }
        readonly property var rows: {
            const games = q ? app.quickFind(q, 7)
                            : app.recentGames.slice(0, 5).map(g => ({ key: g.key, title: g.title, store: g.store, storeName: g.storeName, covers: g.covers, installed: true, recent: true }))
            return games.map(g => Object.assign({ kind: "game" }, g)).concat(actionHits(q).map(a => Object.assign({ kind: "action" }, a)))
        }
        function show() { q = ""; jumpField.text = ""; jumpList.currentIndex = 0; open(); jumpField.forceActiveFocus() }
        function run(row, play) {
            if (!row) return
            close()
            if (row.kind === "game") { if (play) win.activate(row.key); else win.select(row.key) }
            else row.run()
        }
        onRowsChanged: jumpList.currentIndex = 0
        contentItem: ColumnLayout {
            spacing: 10
            KField {
                id: jumpField
                theme: win.theme
                Layout.fillWidth: true
                implicitHeight: 46
                font.pixelSize: 16
                iconName: "search"
                placeholderText: qsTr("Jump to a game or an action\u2026")
                onTextChanged: jump.q = text
                Keys.onDownPressed: jumpList.currentIndex = Math.min(jumpList.count - 1, jumpList.currentIndex + 1)
                Keys.onUpPressed: jumpList.currentIndex = Math.max(0, jumpList.currentIndex - 1)
                Keys.onReturnPressed: (e) => jump.run(jump.rows[jumpList.currentIndex], e.modifiers & Qt.ShiftModifier)
                Keys.onEnterPressed: (e) => jump.run(jump.rows[jumpList.currentIndex], e.modifiers & Qt.ShiftModifier)
            }
            ListView {
                id: jumpList
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(contentHeight, win.height * 0.6)
                clip: true
                interactive: contentHeight > height
                model: jump.rows
                highlightMoveDuration: 0
                // The pointer picks a row only when it really moves: a mouse that happens to rest
                // over the palette must not steal the selection from what is being typed.
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.NoButton
                    hoverEnabled: true
                    property point last: Qt.point(-1, -1)
                    onPositionChanged: (m) => {
                        if (last.x >= 0 && (Math.abs(m.x - last.x) > 1 || Math.abs(m.y - last.y) > 1)) {
                            const i = jumpList.indexAt(m.x, m.y + jumpList.contentY)
                            if (i >= 0) jumpList.currentIndex = i
                        }
                        last = Qt.point(m.x, m.y)
                    }
                }
                section.property: "kind"
                section.delegate: Text {
                    required property string section
                    width: jumpList.width; height: 26
                    verticalAlignment: Text.AlignBottom; leftPadding: 10
                    text: section === "game" ? (jump.q ? qsTr("GAMES") : qsTr("RECENT")) : qsTr("ACTIONS")
                    color: theme.outline; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 1.2
                }
                delegate: Rectangle {
                    id: jr
                    required property var modelData
                    required property int index
                    readonly property bool cur: ListView.isCurrentItem
                    width: jumpList.width; height: modelData.kind === "game" ? 52 : 40
                    radius: 10
                    color: cur ? Qt.alpha(theme.primary, 0.16) : jrHover.hovered ? theme.surfaceContainerHigh : "transparent"
                    border.width: cur ? 1 : 0; border.color: Qt.alpha(theme.primary, 0.3)
                    RoundedArt {
                        visible: jr.modelData.kind === "game"
                        x: 10; anchors.verticalCenter: parent.verticalCenter
                        width: 28; height: 40; radius: 5
                        Rectangle { anchors.fill: parent; color: theme.surfaceContainerHighest }
                        ArtImage { anchors.fill: parent; sources: jr.modelData.covers || []; sourceSize.width: 56 }
                    }
                    StoreTile { visible: jr.modelData.kind === "action" && !!jr.modelData.store; x: 13; anchors.verticalCenter: parent.verticalCenter
                                size: 20; store: jr.modelData.store || "" }
                    Icon { visible: jr.modelData.kind === "action" && !jr.modelData.store; x: 15; anchors.verticalCenter: parent.verticalCenter
                           name: jr.modelData.i || ""; size: 17; color: jr.cur ? theme.primary : theme.onSurfaceVariant }
                    Column {
                        x: jr.modelData.kind === "game" ? 50 : 46
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x - 130
                        Text { width: parent.width; text: jr.modelData.title || jr.modelData.t; color: theme.onSurface; elide: Text.ElideRight
                               font.pixelSize: 14; font.weight: jr.cur ? Font.DemiBold : Font.Normal }
                        Text { visible: jr.modelData.kind === "game"; width: parent.width; elide: Text.ElideRight
                               text: (jr.modelData.storeName || "") + (jr.modelData.installed ? "" : qsTr(" \u00B7 not installed"))
                               color: theme.onSurfaceVariant; font.pixelSize: 12 }
                    }
                    Row {
                        anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                        spacing: 6
                        Text { visible: jr.cur && jr.modelData.kind === "game"; anchors.verticalCenter: parent.verticalCenter
                               text: qsTr("Enter page  \u00B7  Shift+Enter play"); color: theme.outline; font.pixelSize: 11 }
                        Rectangle {
                            visible: jr.modelData.kind === "action" && !!jr.modelData.k
                            height: 22; width: kText.implicitWidth + 12; radius: 6
                            color: theme.surfaceContainerHigh; border.width: 1; border.color: theme.outlineVariant
                            Text { id: kText; anchors.centerIn: parent; text: jr.modelData.k || ""; color: theme.onSurfaceVariant; font.pixelSize: 11 }
                        }
                    }
                    HoverHandler { id: jrHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: jump.run(jr.modelData, false) }
                    TapHandler { onDoubleTapped: jump.run(jr.modelData, true) }
                }
            }
            Text {
                visible: jump.rows.length === 0
                Layout.fillWidth: true; Layout.margins: 10
                text: qsTr("Nothing found for \u201c") + jump.q + "\u201d"
                color: theme.onSurfaceVariant; font.pixelSize: 13
            }
        }
    }

    // Every keyboard shortcut on one card: F1, ? or the keyboard icon in the sidebar.
    Loader {
        id: keysBoxLoader
        active: false
        onLoaded: win.keysBox = item
        sourceComponent: Component {
            KDialog {
                id: keysBox
                theme: win.theme
                heading: qsTr("Keyboard shortcuts")
                headingIcon: "keyboard"
                width: Math.min(win.width - 80, 760)
                readonly property var groups: [
                    { title: qsTr("Library"), keys: [
                        ["Ctrl+F", qsTr("Search (or just start typing)")],
                        ["Enter", qsTr("Play the selected game")],
                        ["\u2190 \u2191 \u2192 \u2193", qsTr("Move between covers")],
                        ["Ctrl+R / F5", qsTr("Refresh every store")],
                        ["Ctrl+N", qsTr("Add a game")],
                        ["Esc", qsTr("Close a page or pop-up")] ] },
                    { title: qsTr("Tools"), keys: [
                        ["Ctrl+K", qsTr("Jump to a game or an action")],
                        ["Ctrl+P", qsTr("What should I play?")],
                        ["Ctrl+I", qsTr("Stats")],
                        ["Ctrl+Shift+S", qsTr("Screenshots")],
                        ["Ctrl+,", qsTr("Settings")],
                        ["Ctrl+Tab", qsTr("Next tab in Settings")],
                        ["F1 / ?", qsTr("This list")],
                        ["Ctrl+Q", qsTr("Quit")] ] },
                    { title: qsTr("TV mode"), keys: [
                        ["F11", qsTr("Open or leave TV mode")],
                        ["F10", qsTr("Main menu (the Guide button)")],
                        ["F9", qsTr("Quick access")],
                        ["F2", qsTr("A game\u2019s options")],
                        ["Esc", qsTr("Back")] ] }
                ]
                contentItem: GridLayout {
                    columns: keysBox.width > 640 ? 2 : 1
                    columnSpacing: 36
                    rowSpacing: 18
                    Repeater {
                        model: keysBox.groups
                        ColumnLayout {
                            required property var modelData
                            Layout.alignment: Qt.AlignTop
                            Layout.fillWidth: true
                            spacing: 8
                            Text { text: modelData.title; color: theme.primary; font.pixelSize: 13; font.weight: Font.Bold
                                   font.letterSpacing: 1.2; font.capitalization: Font.AllUppercase }
                            Repeater {
                                model: modelData.keys
                                RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 12
                                    Text { Layout.fillWidth: true; text: modelData[1]; color: theme.onSurface; font.pixelSize: 14; elide: Text.ElideRight }
                                    Row {
                                        spacing: 4
                                        Repeater {
                                            model: modelData[0].split(" / ")
                                            Rectangle {
                                                required property string modelData
                                                height: 24; width: Math.max(24, keyText.implicitWidth + 14); radius: 6
                                                color: theme.surfaceContainerHigh
                                                border.width: 1; border.color: theme.outlineVariant
                                                Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                                            height: 2; radius: 6; color: Qt.alpha(theme.onSurface, 0.10) }
                                                Text { id: keyText; anchors.centerIn: parent; text: modelData; color: theme.onSurface
                                                       font.pixelSize: 12; font.weight: Font.DemiBold }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    KDialog {
        id: detail
        objectName: "detail"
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
        property var ach: ({})      // Steam achievements: {done, total}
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
            ab = app.abTest(win.selectedKey)
            notes = []; noteOpen = -1; app.loadPatchNotes(win.selectedKey)
            modInfo = app.modSupport(win.selectedKey)
            bundles = ({}); app.loadGameBundles(win.selectedKey)
            detailFlick.contentY = 0
        }
        // A full page over the library (the sidebar stays): Back or Esc returns to where you were.
        x: sidebar.width
        y: 0
        width: win.width - sidebar.width
        height: win.height
        rise: 0
        Overlay.modal: Item { }
        padding: Math.max(28, Math.round((width - 1100) / 2))
        // The game's wide art runs across the top; the cover and title start inside its faded lower part.
        // Look > Game page: a taller banner that drifts, washed in the game's colour.
        readonly property bool rich: !!app.settingsMap.look_page && !app.light
        readonly property int bannerH: rich ? Math.round(Math.min(height * 0.66, width * 0.5)) : Math.round(Math.min(height * 0.5, width * 0.4))
        topPadding: bannerH - 150
        bottomPadding: 0
        property var similar: []
        property var plays: ({})
        property var fit: ({})
        property var ran: ({})
        property var ab: ({})
        Connections { target: app; function onAbChanged(key) { if (key === win.selectedKey) { detail.ab = app.abTest(key); detail.ran = app.perfHistory(key) } } }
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
        onAboutToHide: flyer.back()
        onClosed: { win.selectedKey = ""; confirmRemove.armed = false }
        background: Rectangle {
            radius: 0
            color: theme.surfaceContainer
            Item {
                id: detailBanner
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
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
            Rectangle {  // Back to the library (Esc too)
                anchors { left: parent.left; top: parent.top; margins: 18 }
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
                z: 30
                x: detail.leftPadding
                y: 62   // under the Library button, over the art (the page scrolls below it)
                width: detail.availableWidth
                height: 64
                readonly property bool shown: win.lkTabs && detailFlick.contentY > 240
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
            contentHeight: detailPage.implicitHeight + 40
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: KScrollBar { }
            function jumpTo(item) {
                if (!item || !item.visible) return
                const to = Math.max(0, Math.min(item.y - 84, contentHeight - height))
                jumpAnim.to = to; jumpAnim.restart()
            }
            NumberAnimation { id: jumpAnim; target: detailFlick; property: "contentY"; duration: app.still ? 0 : 320; easing.type: Easing.OutCubic }
        ColumnLayout {
            id: detailPage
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
                            win.selected.installed ? (app.uiSound("desk:select"), app.play(win.selectedKey)) : win.install(win.selectedKey)
                        }
                    }
                    // Play on TV (Sunshine here, Moonlight there): the dialog below walks through it.
                    KButton {
                        theme: detail.tint
                        visible: !win.selected.job && !!win.selected.installed
                        text: qsTr("Play on TV")
                        iconName: "tv"
                        onClicked: { app.playOnTv(win.selectedKey); win.need(tvPlayBoxLoader).open() }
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
                        onClicked: win.need(dlcLoader).show(win.selectedKey, win.selected.title)
                    }
                    // Mods, for the games Cornerplay can mod (mods.py): how many are switched on.
                    KButton {
                        theme: detail.tint
                        visible: detail.modInfo.gid !== undefined
                        readonly property int n: (detail.modInfo.enabled || 0) + (detail.modInfo.workshop || 0)
                        text: n ? qsTr("Mods \u00B7 ") + n : qsTr("Mods")
                        iconName: "sparkles"
                        onClicked: modsPage.show(win.selectedKey)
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
                                          onPicked: { moreMenu.close(); win.need(collPickLoader).show(win.selectedKey, win.selected.title) } }
                                MenuRow { icon: "settings-2"; text: qsTr("Options"); onPicked: { moreMenu.close(); win.need(gameOptsLoader).show(win.selectedKey) } }
                                MenuRow { icon: "cloud"; text: qsTr("Save backups"); onPicked: { moreMenu.close(); win.need(savesBoxLoader).show(win.selectedKey, win.selected.title) } }
                                MenuRow { icon: win.selected.hidden ? "eye" : "eye-off"; text: win.selected.hidden ? qsTr("Unhide") : qsTr("Hide")
                                          onPicked: { moreMenu.close(); app.setHidden(win.selectedKey, !win.selected.hidden); detail.close() } }
                                MenuRow {
                                    id: confirmRemove
                                    property bool armed: false
                                    visible: !!win.selected.installed && !win.selected.job && win.selected.store !== "battlenet"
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
                }
                KField {
                    id: noteField
                    theme: win.theme
                    Layout.fillWidth: true
                    iconName: "bookmark"
                    placeholderText: qsTr("Your note (where you got to, what to try next)")
                    text: win.selected.note || ""
                    onEditingFinished: app.setNote(win.selectedKey, text)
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
                    Pill {
                        visible: !!detail.ach.total
                        label: "\u{1F3C6}  " + (detail.ach.done || 0) + " / " + (detail.ach.total || 0) + qsTr(" achievements")
                               + (detail.ach.scoreTotal ? "  ·  " + (detail.ach.score || 0) + " / " + detail.ach.scoreTotal + " G" : "")
                        accent: !!detail.ach.total && detail.ach.done === detail.ach.total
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
                        TapHandler { onTapped: viewer.show(detail.shots, index) }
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
                        TapHandler { onTapped: viewer.show(detail.info.screenshots, index) }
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
                              onClicked: { app.openUrl(detail.fit.acRuntime.url); toasts.append({ message: qsTr("Steam is installing it; open the game's page again afterwards") }) } }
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
    }

    // -------------------------------------------------------------------- store
    StorePage {
        id: storePage
        objectName: "storePage"
        theme: win.theme
        x: sidebar.width; y: 0
        width: win.width - sidebar.width; height: win.height
    }
    Connections {  // picking a store or a list in the sidebar goes back to the library
        target: library
        function onStoreFilterChanged() { storePage.close() }
        function onShelfChanged() { storePage.close() }
        function onShowHiddenChanged() { storePage.close() }
    }

    // -------------------------------------------------------------------- mods
    ModsPage { id: modsPage; objectName: "modsPage"; theme: win.theme }
    Connections {
        target: app
        // A Nexus "Mod Manager Download" link arrived: show that game's mods while it installs.
        function onModsOpenRequested(key) { if (!modsPage.opened || modsPage.gameKey !== key) modsPage.show(key) }
    }

    // -------------------------------------------------------------------- save conflict
    Connections {
        target: app
        function onSaveConflict(key, local, cloud) {
            conflict.key = key
            conflict.title = app.game(key).title || ""
            conflict.local = local
            conflict.cloud = cloud
            conflict.open()
        }
    }
    KDialog {
        id: conflict
        theme: win.theme
        property string key: ""
        property string title: ""
        property string local: ""
        property string cloud: ""
        heading: qsTr("Which saves should ") + title + qsTr(" use?")
        onOpened: useCloud.forceActiveFocus()
        width: Math.min(win.width - 60, 560)
        closePolicy: Popup.CloseOnEscape
        contentItem: ColumnLayout {
            spacing: 14
            Text {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                color: theme.onSurfaceVariant
                font.pixelSize: 13
                text: qsTr("Saves changed both on this PC and in the cloud since the last sync, probably because you played on another computer. The one you don't pick is replaced.")
            }
            KButton {
                id: useCloud
                theme: win.theme; primary: true; Layout.fillWidth: true
                KeyNavigation.down: keepLocal
                Keys.onReturnPressed: clicked()
                text: qsTr("Use the cloud save") + (conflict.cloud ? "  (" + conflict.cloud + ")" : "")
                onClicked: { conflict.close(); app.resolveConflict(conflict.key, "cloud") }
            }
            KButton {
                id: keepLocal
                theme: win.theme; Layout.fillWidth: true
                KeyNavigation.up: useCloud
                KeyNavigation.down: skipSync
                Keys.onReturnPressed: clicked()
                text: qsTr("Keep this PC's save") + (conflict.local ? "  (" + conflict.local + ")" : "")
                onClicked: { conflict.close(); app.resolveConflict(conflict.key, "local") }
            }
            KButton {
                id: skipSync
                theme: win.theme; Layout.fillWidth: true
                KeyNavigation.up: keepLocal
                Keys.onReturnPressed: clicked()
                text: qsTr("Play without syncing this time")
                onClicked: { conflict.close(); app.resolveConflict(conflict.key, "skip") }
            }
        }
    }

    // -------------------------------------------------------------------- storage
    // Every installed game by size, how full each drive is, and Move / Uninstall.
    // Built the first time it is needed (win.need), then kept: most people never open it,
    // and every dialog built at start costs memory for the whole session.
    Loader {
        id: storageLoader
        active: false
        onLoaded: win.storage = item
        sourceComponent: Component {
            KDialog {
                id: storage
                objectName: "storageBox"
                theme: win.theme
                heading: qsTr("Storage")
                headingIcon: "folder-open"
                property var d: ({ games: [], drives: [] })
                property bool loading: false
                property bool tidy: false   // "Free up space": big games not played for three months
                property string moveKey: ""
                function show() { loading = true; clean = ({}); app.loadStorage(); app.loadPrefixes(); app.loadLeftoverGames(); app.loadCleanup(); open() }
                // What games leave behind (cleanup.py): {groups: [{id, count, size, items}], size}
                property var clean: ({})
                Connections { target: app; function onCleanupReady(found) { storage.clean = found } }
                Connections { target: app; function onStorageReady(info) { storage.d = info; storage.loading = false } }
                property var prefixes: []
                Connections { target: app; function onPrefixesReady(rows) { storage.prefixes = rows } }
                property var leftovers: []   // game folders an uninstall left behind (storage.leftover_game_dirs)
                Connections { target: app; function onLeftoverGamesReady(rows) { storage.leftovers = rows } }
                Connections { target: app; function onGameChanged(key) { if (storage.opened && key && storage.loading === false && !app.game(key).job) app.loadStorage() } }
                width: Math.min(win.width - 60, 820)
                // As tall as what it holds, up to the window: few games make a short dialog.
                height: Math.min(win.height - 60, 760, implicitHeight)
                readonly property var shown: (d.games || []).filter(g => !tidy || (g.bytes > 2 * 1024 * 1024 * 1024
                                               && (!g.last || g.last < Date.now() / 1000 - 90 * 86400)))
                contentItem: ColumnLayout {
                    spacing: 14
                    // Drives
                    Repeater {
                        model: storage.d.drives || []
                        ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 6
                            RowLayout {
                                Layout.fillWidth: true
                                Text { text: modelData.label + "  (" + modelData.mount + ")"; color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold; Layout.fillWidth: true; elide: Text.ElideMiddle }
                                Text { text: modelData.freeText + qsTr(" free of ") + modelData.totalText; color: theme.onSurfaceVariant; font.pixelSize: 12 }
                                KButton { theme: win.theme; text: qsTr("Test speed"); iconName: "gauge"; onClicked: app.testDriveSpeed(modelData.mount) }
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 10; radius: 5
                                color: theme.surfaceContainerHighest
                                Rectangle {  // everything used
                                    height: parent.height; radius: 5
                                    width: parent.width * modelData.used / Math.max(1, modelData.total)
                                    color: Qt.alpha(theme.onSurfaceVariant, 0.45)
                                }
                                Rectangle {  // the games' share
                                    height: parent.height; radius: 5
                                    width: parent.width * modelData.gameBytes / Math.max(1, modelData.total)
                                    color: modelData.free / Math.max(1, modelData.total) < 0.1 ? theme.error : theme.primary
                                }
                            }
                            Text { text: modelData.games + (modelData.games === 1 ? qsTr(" game, ") : qsTr(" games, ")) + modelData.gamesText; color: theme.outline; font.pixelSize: 12 }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        // The total, when it says more than the one drive above does.
                        Text { text: storage.loading ? qsTr("Measuring your games…")
                                     : ((storage.d.drives || []).length > 1 || storage.tidy) ? (storage.shown.length + qsTr(" games · ") + (storage.d.total || "")) : ""
                               color: theme.onSurfaceVariant; font.pixelSize: 13; Layout.fillWidth: true }
                        // Free up space: all of them at once, saves kept (the Put away shelf brings them back).
                        KButton {
                            id: awayAll
                            property bool armed: false
                            theme: win.theme
                            primary: true
                            visible: storage.tidy && storage.shown.some(g => g.store !== "steam" && g.store !== "battlenet")
                            readonly property var keys: storage.shown.filter(g => g.store !== "steam" && g.store !== "battlenet").map(g => g.key)
                            readonly property real bytes: storage.shown.filter(g => g.store !== "steam" && g.store !== "battlenet").reduce((a, g) => a + g.bytes, 0)
                            text: armed ? qsTr("Sure? %1 games").arg(keys.length) : qsTr("Put away all (%1)").arg((bytes / 1073741824).toFixed(bytes > 10737418240 ? 0 : 1) + " GB")
                            iconName: "download"
                            onClicked: { if (!armed) { armed = true; return } armed = false; app.putAway(keys); storage.tidy = false }
                        }
                        // btrfs: identical Windows files shared between Proton prefixes (safety.py).
                        KButton {
                            theme: win.theme
                            visible: app.canCompress && !storage.tidy
                            text: qsTr("Share prefix files")
                            iconName: "copy"
                            ToolTip.visible: hovered; ToolTip.delay: 400
                            ToolTip.text: qsTr("Every Windows game has its own Proton prefix, mostly the same Windows files. Files that are exactly the same share their data on btrfs: the games see no change, the disk keeps one copy.")
                            onClicked: app.sharePrefixFiles()
                        }
                        // btrfs: compress every installed game not played for a month (compress.py).
                        KButton {
                            theme: win.theme
                            visible: app.canCompress && !storage.tidy
                            text: qsTr("Compress unplayed games")
                            iconName: "hard-drive"
                            ToolTip.visible: hovered; ToolTip.delay: 400
                            ToolTip.text: qsTr("Rewrites the files of games you have not played for a month with btrfs compression: often 20–40% less space, the games run as before. With btrfs snapshots of your games folder it uses more space until those go.")
                            onClicked: app.compressIdle()
                        }
                        KButton {
                            theme: win.theme
                            text: storage.tidy ? qsTr("Show all") : qsTr("Free up space")
                            iconName: storage.tidy ? "library" : "trash-2"
                            onClicked: storage.tidy = !storage.tidy
                        }
                    }
                    // Clean up: shader caches of uninstalled Steam games, old crash dumps, redist installers.
                    Rectangle {
                        Layout.fillWidth: true
                        readonly property var groups: (storage.clean.groups || []).filter(g => g.count > 0)
                        visible: groups.length > 0
                        implicitHeight: cleanCol.implicitHeight + 20
                        radius: 12
                        color: theme.surfaceContainerHigh
                        ColumnLayout {
                            id: cleanCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                            spacing: 6
                            Text {
                                Layout.fillWidth: true; wrapMode: Text.WordWrap
                                text: qsTr("Clean up: %1 that games left behind, safe to delete (saves and settings are never touched).").arg(storage.clean.size || "")
                                color: theme.onSurfaceVariant; font.pixelSize: 12
                            }
                            Repeater {
                                model: parent.parent.groups
                                RowLayout {
                                    id: cleanRow
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 8
                                    readonly property var names: ({
                                        shaders: [qsTr("Shader caches of uninstalled Steam games"), qsTr("Steam builds them again if you reinstall")],
                                        crashes: [qsTr("Crash dumps"), qsTr("Over a day old, from game folders and their Proton prefixes")],
                                        redist: [qsTr("DirectX and Visual C++ installers"), qsTr("Only needed the first time a game starts; Steam may fetch them again if it verifies a game")] })
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Text { text: cleanRow.names[cleanRow.modelData.id][0] + "  \u00B7  " + cleanRow.modelData.count
                                               color: theme.onSurface; font.pixelSize: 13; Layout.fillWidth: true; elide: Text.ElideRight
                                               ToolTip.visible: cleanTip.hovered; ToolTip.delay: 400
                                               ToolTip.text: cleanRow.modelData.items.slice(0, 8).map(i => i.name + "  " + i.size).join("\n")
                                               HoverHandler { id: cleanTip } }
                                        Text { text: cleanRow.names[cleanRow.modelData.id][1]; color: theme.outline; font.pixelSize: 11; Layout.fillWidth: true; elide: Text.ElideRight }
                                    }
                                    Text { text: cleanRow.modelData.size; color: theme.onSurfaceVariant; font.pixelSize: 12 }
                                    KButton { property bool armed: false; theme: win.theme; danger: true; iconName: "trash-2"
                                              text: armed ? qsTr("Sure?") : qsTr("Clean up")
                                              onClicked: { if (!armed) { armed = true; return } armed = false; app.cleanUp(cleanRow.modelData.id) } }
                                }
                            }
                        }
                    }
                    // Proton prefixes no installed game uses (and old ones put aside by Reset).
                    Rectangle {
                        Layout.fillWidth: true
                        visible: storage.prefixes.length > 0
                        implicitHeight: pfx.implicitHeight + 20
                        radius: 12
                        color: theme.surfaceContainerHigh
                        ColumnLayout {
                            id: pfx
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                            spacing: 6
                            Text {
                                Layout.fillWidth: true; wrapMode: Text.WordWrap
                                text: qsTr("Leftover Proton prefixes (Windows settings of games no longer installed). They can hold saves from games without cloud saves: delete only what you are sure about.")
                                color: theme.onSurfaceVariant; font.pixelSize: 12
                            }
                            Repeater {
                                model: storage.prefixes
                                RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Text { Layout.fillWidth: true; text: modelData.name + (modelData.reset ? qsTr("  (put aside by Reset)") : ""); color: theme.onSurface; font.pixelSize: 13; elide: Text.ElideMiddle }
                                    Text { text: modelData.size; color: theme.onSurfaceVariant; font.pixelSize: 12 }
                                    KButton { property bool armed: false; theme: win.theme; danger: true; iconName: "trash-2"
                                              text: armed ? qsTr("Sure?") : qsTr("Delete")
                                              onClicked: { if (!armed) { armed = true; return } app.deletePrefix(modelData.path) } }
                                }
                            }
                        }
                    }
                    // Game folders an uninstall could not remove: the game wrote saves or settings into them.
                    Rectangle {
                        objectName: "leftoverGames"
                        Layout.fillWidth: true
                        visible: storage.leftovers.length > 0
                        implicitHeight: lgf.implicitHeight + 20
                        radius: 12
                        color: theme.surfaceContainerHigh
                        ColumnLayout {
                            id: lgf
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                            spacing: 6
                            Text {
                                Layout.fillWidth: true; wrapMode: Text.WordWrap
                                text: qsTr("Leftover game folders: an uninstall left these behind because the game wrote its own files into them. Deleting one keeps its saves first, in a zip with your save backups.")
                                color: theme.onSurfaceVariant; font.pixelSize: 12
                            }
                            Repeater {
                                model: storage.leftovers
                                RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Text { Layout.fillWidth: true; text: modelData.name; color: theme.onSurface; font.pixelSize: 13; elide: Text.ElideMiddle
                                           ToolTip.visible: lgfTip.hovered; ToolTip.delay: 400; ToolTip.text: modelData.path
                                           HoverHandler { id: lgfTip } }
                                    Text { visible: modelData.saves > 0; text: modelData.saves === 1 ? qsTr("1 save file") : qsTr("%1 save files").arg(modelData.saves); color: theme.onSurfaceVariant; font.pixelSize: 12 }
                                    Text { text: modelData.size; color: theme.onSurfaceVariant; font.pixelSize: 12 }
                                    KButton { property bool armed: false; theme: win.theme; danger: true; iconName: "trash-2"
                                              text: armed ? qsTr("Sure?") : modelData.saves > 0 ? qsTr("Keep saves, delete") : qsTr("Delete")
                                              onClicked: { if (!armed) { armed = true; return } armed = false; app.deleteLeftoverGame(modelData.path) } }
                                }
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: storage.tidy
                        wrapMode: Text.WordWrap
                        text: storage.shown.length ? qsTr("Games over 2 GB you haven't played for three months, biggest first. Put away uninstalls a game and keeps its saves; it waits on the Put away shelf, one Install from coming back.")
                                                   : qsTr("Nothing to clear: every big game was played lately.")
                        color: theme.outline; font.pixelSize: 12
                    }
                    Text {
                        visible: !storage.loading && !storage.tidy && storage.shown.length === 0
                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                        text: qsTr("No games installed yet: what you install shows here by size.")
                        color: theme.outline; font.pixelSize: 12
                    }
                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredHeight: contentHeight
                        clip: true
                        spacing: 6
                        model: storage.shown
                        ScrollBar.vertical: KScrollBar { }
                        delegate: Rectangle {
                            required property var modelData
                            readonly property var live: app.game(modelData.key)
                            width: ListView.view.width
                            height: 62; radius: 12
                            color: theme.surfaceContainerHigh
                            RoundedArt {
                                x: 8; anchors.verticalCenter: parent.verticalCenter
                                width: 34; height: 48; radius: 6
                                ArtImage { anchors.fill: parent; sources: modelData.covers || []; sourceSize.width: 68 }
                            }
                            Column {
                                x: 54; anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 54 - actions.width - 20
                                spacing: 3
                                Text { width: parent.width; text: modelData.title; color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                Row {
                                    spacing: 6
                                    StoreIcon { size: 12; store: modelData.store; color: modelData.storeColor; anchors.verticalCenter: parent.verticalCenter }
                                    Text { text: live.job === "move" ? qsTr("Moving ") + Math.max(0, Math.floor(live.progress)) + "%"
                                                 : modelData.size + "  ·  " + qsTr("played ") + modelData.lastText
                                           color: live.job ? theme.primary : theme.onSurfaceVariant; font.pixelSize: 12 }
                                }
                            }
                            Row {
                                id: actions
                                anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                spacing: 6
                                KButton {
                                    theme: win.theme
                                    visible: !live.job && modelData.store !== "battlenet"
                                    text: qsTr("Move")
                                    iconName: "folder-open"
                                    onClicked: {
                                        if (!modelData.movable) { app.moveGame(modelData.key, ""); return }
                                        storage.moveKey = modelData.key
                                        moveDest.open()
                                    }
                                }
                                KButton {
                                    theme: win.theme
                                    visible: !!live.job
                                    text: qsTr("Cancel")
                                    iconName: "x"
                                    onClicked: app.cancel(modelData.key)
                                }
                                KButton {
                                    theme: win.theme
                                    visible: storage.tidy && !live.job && modelData.store !== "battlenet" && modelData.store !== "steam"
                                    text: qsTr("Put away")
                                    iconName: "download"
                                    onClicked: app.putAway([modelData.key])
                                }
                                KButton {
                                    id: rmBtn
                                    property bool armed: false
                                    theme: win.theme
                                    danger: true
                                    visible: !live.job && modelData.store !== "battlenet"
                                    text: armed ? qsTr("Sure?") : qsTr("Uninstall")
                                    iconName: "trash-2"
                                    onClicked: { if (!armed) { armed = true; return } armed = false; app.uninstall(modelData.key) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    FolderDialog {
        id: backupDest
        title: qsTr("Save the backup in which folder?")
        onAccepted: app.makeBackup(selectedFolder.toString())
    }
    FileDialog {  // a trainer, mod tool or installer, run in a game's own prefix (app.runInPrefix)
        id: prefixExePick
        property string key: ""
        title: qsTr("Run which program in the game's prefix?")
        nameFilters: [qsTr("Windows programs (*.exe *.msi *.bat)"), qsTr("All files (*)")]
        onAccepted: app.runInPrefix(key, selectedFile.toString())
    }
    FileDialog {  // Settings > Appearance > Theme pack > Save look
        id: lookSave
        title: qsTr("Save your look as")
        fileMode: FileDialog.SaveFile
        defaultSuffix: "json"
        nameFilters: [qsTr("Cornerplay looks (*.json)")]
        onAccepted: app.exportLook(selectedFile.toString())
    }
    FileDialog {
        id: lookLoad
        title: qsTr("Load which look?")
        nameFilters: [qsTr("Cornerplay looks (*.json)"), qsTr("All files (*)")]
        onAccepted: app.importLook(selectedFile.toString())
    }
    FileDialog {
        id: restoreFile
        title: qsTr("Restore which Cornerplay backup?")
        nameFilters: [qsTr("Cornerplay backups (Cornerplay-backup-*.zip)"), qsTr("Zip files (*.zip)")]
        onAccepted: app.restoreBackup(selectedFile.toString())
    }
    FolderDialog {
        id: syncDest
        title: qsTr("Which folder do your PCs sync?")
        onAccepted: app.setSyncDir(selectedFolder.toString())
    }
    FolderDialog {
        id: romDest
        title: qsTr("Which folder has your ROMs?")
        onAccepted: app.addRomFolder(selectedFolder.toString())
    }
    FolderDialog {
        id: moveDest
        title: qsTr("Move to which folder?")
        onAccepted: app.moveGame(win.storage.moveKey, selectedFolder.toString())
    }

    // Picking several games: Ctrl+click one, Shift+click a range, Ctrl+A all; Esc lets go.
    property var picked: ({})
    property int pickAnchor: -1
    readonly property int pickCount: Object.keys(picked).length
    function pick(index, range) {
        const p = Object.assign({}, picked)
        if (range && pickAnchor >= 0) {
            for (let i = Math.min(pickAnchor, index); i <= Math.max(pickAnchor, index); i++) {
                const k = library.keyAt(i); if (k) p[k] = true
            }
        } else {
            const k = library.keyAt(index)
            if (!k) return
            if (p[k]) delete p[k]; else p[k] = true
            pickAnchor = index
        }
        picked = p
    }
    function pickDo(action, arg) {
        app.bulk(Object.keys(picked), action, arg || "")
        picked = ({})
    }
    Shortcut { sequence: "Escape"; enabled: win.pickCount > 0; onActivated: win.picked = ({}) }
    Shortcut {
        sequence: "Ctrl+A"; enabled: !win.tv && grid.visible && !(activeFocusItem instanceof TextInput)
        onActivated: { const p = {}; for (let i = 0; i < grid.count; i++) { const k = library.keyAt(i); if (k) p[k] = true } win.picked = p }
    }
    property string pickShelf: ""
    Connections { target: library; function onFilterChanged() { if (library.shelf !== win.pickShelf) { win.pickShelf = library.shelf; win.picked = ({}) } } }
    Popup {
        id: pickMenu
        onVisibleChanged: win.notePopup(pickMenu, visible)
        property string kind: ""
        function showFor(k, item) {
            kind = k
            const p = item.mapToItem(win.contentItem, 0, 0)
            x = Math.max(8, Math.min(p.x, win.width - width - 8))
            y = Math.max(8, p.y - implicitHeight - 8)
            open()
        }
        parent: win.contentItem
        z: 900
        width: 240
        padding: 6
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle { radius: 12; color: theme.surfaceContainerHigh; border.width: 1; border.color: theme.outlineVariant }
        contentItem: Column {
            spacing: 2
            Repeater {
                model: pickMenu.kind === "status" ? app.statusNames.concat([{ id: "", name: qsTr("No status") }])
                       : app.collections.map(c => ({ id: c, name: c }))
                MenuRow {
                    required property var modelData
                    icon: pickMenu.kind === "status" ? "tag" : "bookmark"
                    text: modelData.name
                    onPicked: { pickMenu.close(); win.pickDo(pickMenu.kind, modelData.id) }
                }
            }
            Text {
                visible: pickMenu.kind === "collection" && app.collections.length === 0
                width: parent.width; padding: 12; wrapMode: Text.WordWrap
                text: qsTr("No collections yet: make one with the + next to Your lists in the sidebar.")
                color: theme.onSurfaceVariant; font.pixelSize: 12
            }
        }
    }

    // -------------------------------------------------------------------- right-click menu
    // Right-click a cover (library, list, Continue playing), or long-press it on a touchscreen:
    // the things you would otherwise open the game's page for.
    Popup {
        id: gameMenu
        onVisibleChanged: win.notePopup(gameMenu, visible)
        objectName: "gameMenu"
        property string key: ""
        property var g: ({})
        function showFor(k, item, at) {
            key = k
            g = app.game(k)
            if (!g || !g.key) return
            removeRow.armed = false
            const p = item.mapToItem(win.contentItem, at.x, at.y)
            x = Math.max(8, Math.min(p.x, win.width - width - 8))
            y = Math.max(8, Math.min(p.y, win.height - implicitHeight - 8))
            open()
        }
        Connections { target: app; function onGameChanged(k) { if (gameMenu.opened && (k === gameMenu.key || k === "")) gameMenu.g = app.game(gameMenu.key) } }
        parent: win.contentItem
        z: 900
        width: 250
        padding: 6
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle { radius: 12; color: theme.surfaceContainerHigh; border.width: 1; border.color: theme.outlineVariant }
        contentItem: Column {
            spacing: 2
            Text {
                width: parent.width; leftPadding: 12; rightPadding: 12; topPadding: 6; bottomPadding: 6
                text: gameMenu.g.title || ""; textFormat: Text.PlainText
                color: theme.outline; font.pixelSize: 12; font.weight: Font.DemiBold; elide: Text.ElideRight
            }
            MenuRow {
                visible: !gameMenu.g.job
                icon: gameMenu.g.installed ? "play" : "download"
                text: gameMenu.g.installed ? qsTr("Play") : qsTr("Install")
                onPicked: { const k = gameMenu.key; const inst = gameMenu.g.installed; gameMenu.close(); inst ? win.activate(k) : win.install(k) }
            }
            MenuRow {
                visible: !gameMenu.g.job && !gameMenu.g.installed && !gameMenu.g.external
                readonly property bool tonight: app.nightQueue.indexOf(gameMenu.key) !== -1
                icon: "moon"
                text: tonight ? qsTr("Don't install tonight") : qsTr("Install tonight")
                onPicked: { app.installTonight(gameMenu.key, !tonight); gameMenu.close() }
            }
            Repeater {  // a linked PC at home has it installed (lancopy.py)
                model: !gameMenu.g.job && !gameMenu.g.installed ? (gameMenu.g.lanFrom || []) : []
                delegate: MenuRow {
                    required property var modelData
                    icon: "hard-drive"
                    text: qsTr("Copy from %1").replace("%1", modelData.peer) + (modelData.size ? "  ·  " + app.niceSize(modelData.size) : "")
                    onPicked: { const k = gameMenu.key, p = modelData.peer; gameMenu.close(); app.copyFromPc(k, p) }
                }
            }
            MenuRow {
                visible: !!gameMenu.g.job
                icon: "x"; text: qsTr("Cancel")
                onPicked: { app.cancel(gameMenu.key); gameMenu.close() }
            }
            MenuRow { icon: "info"; text: qsTr("Details"); onPicked: { const k = gameMenu.key; gameMenu.close(); win.select(k) } }
            MenuRow {
                icon: "star"
                text: gameMenu.g.favourite ? qsTr("Remove from favourites") : qsTr("Add to favourites")
                onPicked: { app.toggleFavourite(gameMenu.key); gameMenu.close() }
            }
            MenuRow { icon: "bookmark"; text: qsTr("Add to a collection")
                      onPicked: { const k = gameMenu.key, t = gameMenu.g.title; gameMenu.close(); win.need(collPickLoader).show(k, t) } }
            MenuRow { visible: gameMenu.g.store === "prism"; icon: "folder-open"; text: qsTr("Open in Prism Launcher (mods, worlds)")
                      onPicked: { const k = gameMenu.key; gameMenu.close(); app.openInPrism(k) } }
            MenuRow { icon: "settings-2"; text: qsTr("Options"); onPicked: { const k = gameMenu.key; gameMenu.close(); win.need(gameOptsLoader).show(k) } }
            MenuRow { icon: "cloud"; text: qsTr("Save backups")
                      onPicked: { const k = gameMenu.key, t = gameMenu.g.title; gameMenu.close(); win.need(savesBoxLoader).show(k, t) } }
            MenuRow {
                visible: !!gameMenu.g.installed && !!gameMenu.g.installPath
                icon: "folder-open"; text: qsTr("Open folder")
                onPicked: { app.openFolder(gameMenu.g.installPath); gameMenu.close() }
            }
            // Proton's log for one start (what ProtonDB and forums ask for), and opening it after.
            MenuRow {
                readonly property bool proton: !app.onWindows && ["epic", "gog", "amazon", "custom", "humble"].indexOf(gameMenu.g.store) !== -1
                visible: proton && !!gameMenu.g.installed && !gameMenu.g.job
                icon: "info"; text: qsTr("Start with a Proton log")
                onPicked: { const k = gameMenu.key; gameMenu.close(); app.playWithLog(k) }
            }
            MenuRow {
                readonly property string log: gameMenu.opened ? app.protonLog(gameMenu.key) : ""
                visible: log !== ""
                icon: "search"; text: qsTr("What the Proton log says")
                onPicked: { const k = gameMenu.key, t = gameMenu.g.title; gameMenu.close(); win.need(logBoxLoader).show(k, t) }
            }
            MenuRow {
                readonly property string log: gameMenu.opened ? app.protonLog(gameMenu.key) : ""
                visible: log !== ""
                icon: "folder-open"; text: qsTr("Open the Proton log")
                onPicked: { app.openProtonLog(gameMenu.key); gameMenu.close() }
            }
            // A system update since it last ran (Mesa, kernel, driver): what changed, undo it (syschanges.py).
            MenuRow {
                visible: !app.onWindows && !!gameMenu.g.installed && gameMenu.g.store !== "retro"
                icon: "history"; text: qsTr("Broke after a system update?")
                onPicked: { const k = gameMenu.key, t = gameMenu.g.title; gameMenu.close(); win.need(changesBoxLoader).show(k, t) }
            }
            // btrfs: the safety copy from before the last update goes back (safety.py).
            MenuRow {
                readonly property real copied: gameMenu.opened && gameMenu.g.installed ? app.updateCopyTime(gameMenu.key) : 0
                property bool armed: false
                visible: copied > 0 && !gameMenu.g.job
                icon: "history"; danger: armed
                text: armed ? qsTr("Really go back? (the update's files go)") : qsTr("Undo the last update")
                onPicked: { if (!armed) { armed = true; return } armed = false; app.undoUpdate(gameMenu.key); gameMenu.close() }
            }
            // btrfs: rewrite the game's files compressed (compress.py); the same game plays as before.
            MenuRow {
                readonly property var ci: gameMenu.opened && gameMenu.g.installed ? app.compressInfo(gameMenu.key) : ({})
                visible: !!ci.can && !gameMenu.g.job
                icon: "hard-drive"
                text: ci.busy ? qsTr("Compressing…") : ci.done ? qsTr("Compress files again") : qsTr("Compress files (saves space)")
                onPicked: { if (!ci.busy) app.compressGame(gameMenu.key); gameMenu.close() }
            }
            MenuRow {
                icon: gameMenu.g.hidden ? "eye" : "eye-off"
                text: gameMenu.g.hidden ? qsTr("Unhide") : qsTr("Hide")
                onPicked: { app.setHidden(gameMenu.key, !gameMenu.g.hidden); gameMenu.close() }
            }
            MenuRow {
                id: removeRow
                property bool armed: false
                visible: !!gameMenu.g.installed && !gameMenu.g.job && gameMenu.g.store !== "battlenet" && gameMenu.g.store !== "retro"
                icon: "trash-2"; danger: true
                text: armed ? qsTr("Really uninstall?") : qsTr("Uninstall")
                onPicked: { if (!armed) { armed = true; return } armed = false; app.uninstall(gameMenu.key); gameMenu.close() }
            }
        }
    }

    // -------------------------------------------------------------------- what should I play?
    // Built the first time it is needed (win.need), then kept: most people never open it,
    // and every dialog built at start costs memory for the whole session.
    Loader {
        id: pickerLoader
        active: false
        onLoaded: win.picker = item
        sourceComponent: Component {
            KDialog {
                id: picker
                objectName: "picker"
                theme: win.theme
                heading: qsTr("What should I play?")
                headingIcon: "gamepad-2"
                property string length: ""
                property string company: ""
                property bool installedOnly: true
                property var picks: []
                readonly property var g: picks.length ? picks[0] : ({})
                property var seen: []
                function show() { seen = []; roll(); open() }
                function roll() {
                    picks = app.pickGames(length, installedOnly, seen.join(","), company)
                    seen = seen.concat(picks.map(p => p.key)).slice(-18)
                }
                function again() { seen = []; roll() }
                width: Math.min(win.width - 60, 620)
                component Choice: Rectangle {
                    property string label
                    property bool on: false
                    signal picked()
                    // Screen readers: one choice of several, the chosen one checked.
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: label
                    Accessible.checkable: true
                    Accessible.checked: on
                    Accessible.focusable: true
                    Accessible.onPressAction: picked()
                    height: 32; radius: 16
                    width: chText.implicitWidth + 28
                    color: on ? theme.primary : chHover.hovered ? theme.surfaceContainerHigh : "transparent"
                    border.width: on ? 0 : 1; border.color: theme.outlineVariant
                    Text { id: chText; anchors.centerIn: parent; text: parent.label; font.pixelSize: 13
                           color: parent.on ? theme.onPrimary : theme.onSurfaceVariant }
                    HoverHandler { id: chHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: parent.picked() }
                }
                contentItem: ColumnLayout {
                    spacing: 14
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: [{ id: "", name: qsTr("Any length") }, { id: "quick", name: qsTr("Half an hour") },
                                    { id: "short", name: qsTr("About an hour") }, { id: "long", name: qsTr("A long evening") }]
                            Choice { required property var modelData; label: modelData.name; on: picker.length === modelData.id
                                     onPicked: { picker.length = modelData.id; picker.again() } }
                        }
                    }
                    RowLayout {
                        spacing: 6
                        Choice { label: qsTr("Just me"); on: picker.company === ""; onPicked: { picker.company = ""; picker.again() } }
                        Choice { label: qsTr("Together, one screen"); on: picker.company === "together"; onPicked: { picker.company = "together"; picker.again() } }
                        Item { Layout.fillWidth: true }
                        Text { text: qsTr("Installed only"); color: theme.onSurfaceVariant; font.pixelSize: 13 }
                        Switch {
                            id: pickInst
                            checked: picker.installedOnly
                            onToggled: { picker.installedOnly = checked; picker.again() }
                        }
                    }
                    RowLayout {
                        visible: !!picker.g.key
                        spacing: 18
                        RoundedArt {
                            Layout.preferredWidth: 150; Layout.preferredHeight: 219
                            radius: 14
                            ArtImage { anchors.fill: parent; sources: picker.g.covers || []; sourceSize.width: 300 }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 10
                            Text { Layout.fillWidth: true; text: picker.g.title || ""; color: theme.onSurface; font.pixelSize: 22; font.weight: Font.Bold; wrapMode: Text.WordWrap
                                   font.family: app.titleFamily }
                            Text { Layout.fillWidth: true; text: picker.g.why || ""; color: theme.onSurfaceVariant; font.pixelSize: 14; wrapMode: Text.WordWrap }
                            Text { text: (picker.g.storeName || "") + (picker.g.installed ? "" : qsTr("  ·  not installed")); color: theme.outline; font.pixelSize: 12 }
                            Item { Layout.fillHeight: true }
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                KButton { theme: win.theme; primary: true; text: picker.g.installed ? qsTr("Play") : qsTr("Install"); iconName: picker.g.installed ? "play" : "download"
                                          onClicked: { const k = picker.g.key; const inst = picker.g.installed; picker.close(); inst ? win.activate(k) : win.install(k) } }
                                KButton { theme: win.theme; text: qsTr("Three more"); iconName: "refresh-cw"; onClicked: picker.roll() }
                                KButton { theme: win.theme; text: qsTr("Details"); onClicked: { const k = picker.g.key; picker.close(); win.select(k) } }
                            }
                        }
                    }
                    // The other two: a click makes one the main pick.
                    Text { visible: picker.picks.length > 1; text: qsTr("Or maybe"); color: theme.outline; font.pixelSize: 11; font.weight: Font.DemiBold
                           font.letterSpacing: 1.1; font.capitalization: Font.AllUppercase }
                    RowLayout {
                        visible: picker.picks.length > 1
                        Layout.fillWidth: true
                        spacing: 10
                        Repeater {
                            model: picker.picks.slice(1)
                            Rectangle {
                                id: alt
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                height: 74; radius: 12
                                color: altHover.hovered ? theme.surfaceContainerHighest : theme.surfaceContainerHigh
                                RoundedArt {
                                    x: 10; anchors.verticalCenter: parent.verticalCenter
                                    width: 38; height: 54; radius: 6
                                    Rectangle { anchors.fill: parent; color: theme.surfaceContainerHighest }
                                    ArtImage { anchors.fill: parent; sources: alt.modelData.covers || []; sourceSize.width: 76 }
                                }
                                Column {
                                    x: 58; width: parent.width - 66
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 3
                                    Text { width: parent.width; text: alt.modelData.title; color: theme.onSurface; font.pixelSize: 13
                                           font.weight: Font.DemiBold; elide: Text.ElideRight }
                                    Text { width: parent.width; text: alt.modelData.why; color: theme.onSurfaceVariant; font.pixelSize: 11
                                           wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight }
                                }
                                HoverHandler { id: altHover; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: { const p = picker.picks.slice(); const x = p.splice(alt.index + 1, 1)[0]; p.unshift(x); picker.picks = p } }
                            }
                        }
                    }
                    Text {
                        visible: !picker.g.key
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        color: theme.onSurfaceVariant; font.pixelSize: 14
                        text: picker.company === "together" ? qsTr("No game for one screen together matches. Try Any length, or turn off Installed only.")
                              : qsTr("Nothing matches: try Any length, or turn off Installed only.")
                    }
                }
            }
        }
    }
    // Built the first time it is needed (win.need), then kept: most people never open it,
    // and every dialog built at start costs memory for the whole session.
    Loader {
        id: addBoxLoader
        active: false
        onLoaded: win.addBox = item
        sourceComponent: Component {
            KDialog {
                id: addBox
                objectName: "addBox"
                theme: win.theme
                heading: qsTr("Add games")
                headingIcon: "plus"
                property string exe: ""
                property string importStore: "epic"
                property int heroic: 0
                property int lutris: 0
                property int bottles: 0
                function show() { exe = ""; addName.text = ""; addArgs.text = ""; heroic = app.heroicCount(); lutris = app.lutrisCount(); bottles = app.bottlesCount(); open() }
                width: Math.min(win.width - 60, 620)
                contentItem: ColumnLayout {
                    spacing: 16
                    // 1. any program
                    Text { text: qsTr("A game or app on this PC"); color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold }
                    Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 12
                           text: qsTr("A Windows program (.exe) runs through Proton in its own prefix; a Linux program runs as it is. It gets covers, playtime, Options and TV mode like any other game.") }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        KField { Layout.fillWidth: true; theme: win.theme; readOnly: true; placeholderText: qsTr("No program chosen")
                                 text: addBox.exe ? decodeURIComponent(addBox.exe.replace("file://", "")) : "" }
                        KButton { theme: win.theme; text: qsTr("Choose…"); iconName: "folder-open"; onClicked: addExe.open() }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        KField { id: addName; Layout.fillWidth: true; theme: win.theme; placeholderText: qsTr("Name (optional: taken from the file)") }
                        KField { id: addArgs; Layout.preferredWidth: 180; theme: win.theme; placeholderText: qsTr("Arguments") }
                        KButton { theme: win.theme; primary: true; text: qsTr("Add"); enabled: addBox.exe !== ""
                                  onClicked: { app.addGame(addBox.exe, addName.text, addArgs.text); addBox.close() } }
                    }
                    Rectangle { Layout.fillWidth: true; height: 1; color: theme.outlineVariant }
                    // 2. already installed
                    Text { text: qsTr("Games you already installed"); color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 12
                               text: qsTr("GOG games: pick the folder they are in (or one game's folder); every GOG game there is found.") }
                        KButton { theme: win.theme; text: qsTr("Choose folder…"); iconName: "folder-open"; onClicked: importDir.open() }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        KCombo { id: impStore; theme: win.theme; Layout.preferredWidth: 130
                                 model: [{ label: qsTr("Epic"), value: "epic" }, { label: qsTr("Amazon"), value: "amazon" }]
                                 onActivated: addBox.importStore = currentValue }
                        KCombo { id: impGame; theme: win.theme; Layout.fillWidth: true
                                 model: app.ownedNotInstalled(addBox.importStore).map(g => ({ label: g.title, value: g.id })) }
                        KButton { theme: win.theme; text: qsTr("Its folder…"); iconName: "folder-open"; enabled: impGame.count > 0; onClicked: importGameDir.open() }
                    }
                    // 3. Heroic
                    RowLayout {
                        visible: addBox.heroic > 0
                        Layout.fillWidth: true
                        spacing: 8
                        Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 12
                               text: qsTr("Heroic has ") + addBox.heroic + qsTr(" installed game") + (addBox.heroic === 1 ? "" : "s") + qsTr(". Bring them in (nothing is copied or downloaded).") }
                        KButton { theme: win.theme; primary: true; text: qsTr("Import from Heroic"); onClicked: { app.importHeroic(); addBox.close() } }
                    }
                    // 4. Lutris: its games start through Lutris (its runners and wine builds stay in charge)
                    RowLayout {
                        visible: addBox.lutris > 0
                        Layout.fillWidth: true
                        spacing: 8
                        Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 12
                               text: qsTr("Lutris has %1 installed games that are not here yet. Add them: they start through Lutris, with its own settings.").arg(addBox.lutris) }
                        KButton { theme: win.theme; primary: true; text: qsTr("Import from Lutris"); onClicked: { app.importLutris(); addBox.close() } }
                    }
                    // 5. Bottles: its programs start through bottles-cli (the bottle keeps its runner and DLLs)
                    RowLayout {
                        visible: addBox.bottles > 0
                        Layout.fillWidth: true
                        spacing: 8
                        Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 12
                               text: qsTr("Bottles has %1 programs that are not here yet. Add them: they start in their bottle, with its own settings.").arg(addBox.bottles) }
                        KButton { theme: win.theme; primary: true; text: qsTr("Import from Bottles"); onClicked: { app.importBottles(); addBox.close() } }
                    }
                }
            FileDialog {
                id: addExe
                title: qsTr("Which program?")
                onAccepted: { addBox.exe = selectedFile.toString(); if (!addName.text) addName.text = "" }
            FolderDialog {
                id: importDir
                title: qsTr("Which folder are the GOG games in?")
                onAccepted: { app.importFolder(selectedFolder.toString()); addBox.close() }
            FolderDialog {
                id: importGameDir
                title: qsTr("Where is the game installed?")
                onAccepted: { app.importGame(addBox.importStore, impGame.currentValue, selectedFolder.toString()); addBox.close() }
            }
        }
    }
    }
    }
    }

    // -------------------------------------------------------------------- save backups
    Loader {
        id: savesBoxLoader
        active: false
        onLoaded: win.savesBox = item
        sourceComponent: Component {
            KDialog {
                id: savesBox
                theme: win.theme
                property string key: ""
                property var meta: ({})
                property var rows: []
                property string armed: ""
                heading: qsTr("Save backups")
                headingIcon: "cloud"
                width: Math.min(win.width - 60, 560)
                function show(k, title) { key = k; heading = qsTr("Save backups \u00B7 ") + title; rows = []; meta = {}; armed = ""; app.loadSaveBackups(k); open() }
                Connections { target: app; function onSavesReady(key, list) { if (key !== savesBox.key) return
                                                                             savesBox.meta = list[0] || {}; savesBox.rows = list.slice(1) } }
                contentItem: ColumnLayout {
                    spacing: 12
                    Text {
                        Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 13
                        text: !savesBox.meta.indexed ? qsTr("Cornerplay is still fetching where games keep their saves; try again in a minute.")
                              : !savesBox.meta.known ? qsTr("Cornerplay does not know where this game keeps its saves (it is not in Ludusavi's list).")
                              : savesBox.meta.found ? qsTr("Backed up before each start (the last ") + app.settingsMap.backup_keep + qsTr(" are kept). Restoring keeps a copy of what is there now.")
                              : qsTr("No saves on this PC yet: they are backed up once the game has made some.")
                    }
                    Repeater {
                        model: savesBox.rows
                        Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            height: 52; radius: 12
                            color: theme.surfaceContainerHigh
                            Column {
                                x: 14; anchors.verticalCenter: parent.verticalCenter
                                Text { text: modelData.when; color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold }
                                Text { text: modelData.reason + "  \u00B7  " + modelData.files + (modelData.files === 1 ? qsTr(" file, ") : qsTr(" files, ")) + modelData.sizeText
                                       color: theme.onSurfaceVariant; font.pixelSize: 12 }
                            }
                            KButton {
                                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                theme: win.theme
                                text: savesBox.armed === modelData.name ? qsTr("Really put back?") : qsTr("Restore")
                                iconName: "refresh-cw"
                                onClicked: { if (savesBox.armed !== modelData.name) { savesBox.armed = modelData.name; return }
                                             savesBox.armed = ""; app.restoreSaves(savesBox.key, modelData.name) }
                            }
                        }
                    }
                    RowLayout {
                        spacing: 8
                        KButton { theme: win.theme; primary: true; text: qsTr("Back up now"); iconName: "download"; enabled: !!savesBox.meta.known
                                  onClicked: app.backupSavesNow(savesBox.key) }
                        KButton { theme: win.theme; text: qsTr("Open folder"); iconName: "folder-open"; onClicked: app.openSaveBackups(savesBox.key) }
                    }
                }
            }
        }
    }

    // -------------------------------------------------------------------- health check
    // What changed on the system since a game last worked, and how to undo it (syschanges.py).
    Loader {
        id: changesBoxLoader
        active: false
        onLoaded: win.changesBox = item
        sourceComponent: Component {
            KDialog {
                id: changesBox
                objectName: "changesBox"
                theme: win.theme
                headingIcon: "history"
                property var r: ({ groups: [] })
                function show(k, title) { heading = qsTr("What changed · ") + (title || app.game(k).title || ""); r = app.whatChanged(k); open() }
                function showKey(k) { show(k, "") }
                width: Math.min(win.width - 60, 680)
                height: Math.min(win.height - 60, 640)
                contentItem: Flickable {
                    clip: true
                    contentHeight: chCol.implicitHeight
                    ScrollBar.vertical: KScrollBar { }
                    ColumnLayout {
                        id: chCol
                        width: parent.width
                        spacing: 10
                        Text {
                            Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 13
                            text: !(changesBox.r.groups || []).length
                                  ? qsTr("Nothing that games depend on has changed since %1. The cause is more likely the game itself: try Repair files or another Proton version.").replace("%1", changesBox.r.since || qsTr("a month ago"))
                                  : changesBox.r.since ? qsTr("Updated since you last played it on %1:").replace("%1", changesBox.r.since)
                                                       : qsTr("Updated in the last month:")
                        }
                        Repeater {
                            model: changesBox.r.groups || []
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: Math.max(52, gcol.implicitHeight + 16)
                                radius: 12; color: theme.surfaceContainerHigh
                                Column {
                                    id: gcol
                                    x: 14; anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 28 - undoBtn.width
                                    spacing: 2
                                    Text { width: parent.width; elide: Text.ElideRight; color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold
                                           text: modelData.name + (modelData.pkgs.length > 1 ? qsTr(" and %1 more").replace("%1", modelData.pkgs.length - 1) : "") }
                                    Text { width: parent.width; elide: Text.ElideRight; color: theme.onSurfaceVariant; font.pixelSize: 12
                                           text: (modelData.old.replace(/^\d+:/, "") || "–") + "  →  " + (modelData.new.replace(/^\d+:/, "") || qsTr("removed")) + "  ·  " + modelData.whenText }
                                }
                                KButton {
                                    id: undoBtn
                                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                    theme: win.theme
                                    visible: modelData.canUndo && changesBox.r.pacman
                                    text: qsTr("Put back %1").replace("%1", modelData.old.replace(/^\d+:/, ""))
                                    onClicked: app.undoSystemUpdate(modelData.pkgs)
                                }
                            }
                        }
                        Text { visible: (changesBox.r.more || 0) > 0; color: theme.outline; font.pixelSize: 12
                               text: qsTr("%1 more updates, less likely to matter").replace("%1", changesBox.r.more || 0) }
                        // The whole system as it was: the snapshot from before these updates
                        Rectangle {
                            visible: !!(changesBox.r.snapshot && changesBox.r.snapshot.number) && (changesBox.r.groups || []).length > 0
                            Layout.fillWidth: true; radius: 12; color: Qt.alpha(theme.primary, 0.1)
                            implicitHeight: snapCol.implicitHeight + 24
                            ColumnLayout {
                                id: snapCol
                                x: 14; y: 12; width: parent.width - 28
                                spacing: 8
                                Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold
                                       text: qsTr("Snapshot %1, from %2, is the system before these updates").replace("%1", (changesBox.r.snapshot || {}).number || "").replace("%2", (changesBox.r.snapshot || {}).whenText || "") }
                                Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 12
                                       text: (changesBox.r.bootMenu ? qsTr("To try it: restart and pick it under Snapshots in the boot menu. Nothing changes until you restore it. ") : "")
                                             + (changesBox.r.tool ? qsTr("To keep it, restore it in %1.").replace("%1", changesBox.r.tool === "timeshift" ? "Timeshift" : "Btrfs Assistant") : "") }
                                KButton { visible: !!changesBox.r.tool; theme: win.theme
                                          text: changesBox.r.tool === "timeshift" ? qsTr("Open Timeshift") : qsTr("Open Btrfs Assistant")
                                          onClicked: app.openSnapshotTool(changesBox.r.tool) }
                            }
                        }
                    }
                }
            }
        }
    }

    // A Proton log, read (logreader.py): what went wrong in a few lines.
    // Built the first time it is needed (win.need), then kept: most people never open it,
    // and every dialog built at start costs memory for the whole session.
    Loader {
        id: logBoxLoader
        active: false
        onLoaded: win.logBox = item
        sourceComponent: Component {
            KDialog {
                id: logBox
                objectName: "logBox"
                theme: win.theme
                headingIcon: "search"
                property string key: ""
                property var r: ({})
                function show(k, title) { key = k; heading = qsTr("Proton log · ") + (title || app.game(k).title || ""); r = app.readProtonLog(k); open() }
                function showKey(k) { show(k, "") }
                width: Math.min(win.width - 60, 680)
                height: Math.min(win.height - 60, 640)
                contentItem: Flickable {
                    clip: true
                    contentHeight: logCol.implicitHeight
                    ScrollBar.vertical: KScrollBar { }
                    ColumnLayout {
                        id: logCol
                        width: parent.width
                        spacing: 12
                        Text { Layout.fillWidth: true; color: theme.outline; font.pixelSize: 12
                               text: qsTr("From %1 · %2 lines").replace("%1", logBox.r.when || "").replace("%2", logBox.r.lines || 0) }
                        // The verdict, with its fix
                        Rectangle {
                            visible: !!logBox.r.cause
                            Layout.fillWidth: true; radius: 12; color: Qt.alpha(theme.error, 0.12)
                            implicitHeight: verdictCol.implicitHeight + 24
                            ColumnLayout {
                                id: verdictCol
                                x: 14; y: 12; width: parent.width - 28
                                spacing: 6
                                Text { Layout.fillWidth: true; text: logBox.r.cause || ""; color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; wrapMode: Text.WordWrap }
                                Text { Layout.fillWidth: true; text: logBox.r.detail || ""; color: theme.onSurfaceVariant; font.pixelSize: 13; wrapMode: Text.WordWrap }
                                KButton { visible: !!logBox.r.fix && logBox.r.fix !== "proton"; theme: win.theme; primary: true
                                          text: logBox.r.fixLabel || qsTr("Fix it"); onClicked: { app.fixProblem(logBox.key, logBox.r.fix); logBox.close() } }
                            }
                        }
                        Text { visible: !logBox.r.cause && !(logBox.r.errors || []).length && !(logBox.r.crash || {}).what; Layout.fillWidth: true
                               text: qsTr("Nothing in this log looks wrong."); color: theme.onSurfaceVariant; font.pixelSize: 14 }
                        // Where it crashed
                        Text { visible: !!(logBox.r.crash && logBox.r.crash.what); Layout.fillWidth: true; wrapMode: Text.WordWrap
                               color: theme.onSurface; font.pixelSize: 13
                               text: qsTr("Crashed: %1").replace("%1", (logBox.r.crash || {}).what || "")
                                     + ((logBox.r.crash || {}).where ? qsTr(" in %1").replace("%1", logBox.r.crash.where + ((logBox.r.crash.offset) ? " +0x" + logBox.r.crash.offset : "")) : "") }
                        // Libraries it could not find
                        Repeater {
                            model: logBox.r.missing || []
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; color: theme.onSurface; font.pixelSize: 13; wrapMode: Text.WordWrap
                                       text: qsTr("Missing %1 (wanted by %2)").replace("%1", modelData.dll).replace("%2", modelData.by) }
                                KButton { visible: !!modelData.fix && modelData.fix !== logBox.r.fix; theme: win.theme; text: qsTr("Install it")
                                          onClicked: app.fixProblem(logBox.key, modelData.fix) }
                            }
                        }
                        Text { visible: (logBox.r.errors || []).length > 0; text: qsTr("First errors"); color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold }
                        Repeater {
                            model: logBox.r.errors || []
                            delegate: Text { required property var modelData; Layout.fillWidth: true; text: modelData; wrapMode: Text.WrapAnywhere
                                             color: theme.onSurfaceVariant; font.family: "monospace"; font.pixelSize: 11 }
                        }
                        Text { visible: (logBox.r.graphics || []).length > 0; text: qsTr("Graphics"); color: theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold }
                        Repeater {
                            model: logBox.r.graphics || []
                            delegate: Text { required property var modelData; Layout.fillWidth: true; text: modelData; wrapMode: Text.WrapAnywhere
                                             color: theme.onSurfaceVariant; font.family: "monospace"; font.pixelSize: 11 }
                        }
                        RowLayout {
                            spacing: 8
                            KButton { theme: win.theme; text: qsTr("Open the whole log"); iconName: "folder-open"; onClicked: app.openProtonLog(logBox.key) }
                            KButton { theme: win.theme; text: qsTr("Copy its path"); onClicked: app.copyText(logBox.r.path || "") }
                            KButton { theme: win.theme; text: qsTr("Copy a report"); iconName: "copy"; primary: !logBox.r.cause
                                      onClicked: app.copyReport(logBox.key) }
                        }
                    }
                }
            }
        }
    }

    KDialog {
        id: healthBox
        objectName: "healthBox"
        theme: win.theme
        heading: qsTr("Health check")
        headingIcon: "check"
        property var rows: []
        property bool busy: false
        readonly property int bad: rows.filter(r => r.ok === false).length
        function show() { busy = true; app.checkHealth(); open() }
        Connections { target: app; function onHealthReady(rows) { healthBox.rows = rows; healthBox.busy = false } }
        Timer { interval: 5000; running: true; onTriggered: app.checkHealth() }  // once, quietly, after start
        width: Math.min(win.width - 60, 680)
        height: Math.min(win.height - 60, 720)
        contentItem: ColumnLayout {
            spacing: 10
            Text {
                Layout.fillWidth: true
                text: healthBox.busy ? qsTr("Checking…") : healthBox.bad ? healthBox.bad + (healthBox.bad === 1 ? qsTr(" thing needs") : qsTr(" things need")) + qsTr(" fixing")
                                                                    : qsTr("Everything games need is in place")
                color: healthBox.bad ? theme.error : theme.onSurfaceVariant; font.pixelSize: 14; font.weight: Font.DemiBold
            }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 6
                model: healthBox.rows
                ScrollBar.vertical: KScrollBar { }
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width
                    height: Math.max(56, hcol.implicitHeight + 18)
                    radius: 12
                    color: modelData.ok === false ? Qt.alpha(theme.error, 0.12) : theme.surfaceContainerHigh
                    Rectangle {
                        x: 14; anchors.verticalCenter: parent.verticalCenter
                        width: 22; height: 22; radius: 11
                        color: modelData.ok === true ? "#6fd08c" : modelData.ok === false ? theme.error : theme.surfaceContainerHighest
                        Icon { anchors.centerIn: parent; visible: modelData.ok !== null; name: modelData.ok ? "check" : "x"; size: 13; color: "#111" }
                    }
                    Column {
                        id: hcol
                        x: 48; anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 48 - hfix.width - 24
                        spacing: 3
                        Text { width: parent.width; text: modelData.name; color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold }
                        Text { width: parent.width; text: modelData.detail; color: theme.onSurfaceVariant; font.pixelSize: 12; wrapMode: Text.WordWrap }
                        Text { width: parent.width; visible: modelData.fix.kind === "command"; text: modelData.fix.command || ""
                               color: theme.primary; font.family: "monospace"; font.pixelSize: 12; wrapMode: Text.WrapAnywhere }
                    }
                    KButton {
                        id: hfix
                        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        theme: win.theme
                        visible: !!modelData.fix.kind
                        primary: modelData.ok === false
                        text: modelData.fix.kind === "command" ? qsTr("Copy") : (modelData.fix.label || qsTr("Fix"))
                        onClicked: {
                            const f = modelData.fix
                            if (f.kind === "command") app.copyText(f.command)
                            else if (f.action === "openStorage") { healthBox.close(); win.need(storageLoader).show() }
                            else if (f.action === "loginBegin") { healthBox.close(); app.loginBegin(f.arg) }
                            else if (f.action === "fetchBackends") app.fetchBackends()
                            else if (f.action === "downloadGe") app.downloadGe()
                            else if (f.action === "allowUserns") { app.allowUserns(); healthBox.close() }
                        }
                    }
                }
            }
            RowLayout {
                spacing: 8
                KButton { theme: win.theme; text: qsTr("Check again"); iconName: "refresh-cw"; enabled: !healthBox.busy; onClicked: healthBox.show() }
                KButton { theme: win.theme; text: qsTr("Copy a report"); iconName: "copy"; enabled: !healthBox.busy; onClicked: app.copyAppReport() }
            }
        }
    }

    // -------------------------------------------------------------------- not enough space
    KDialog {
        id: diskBox
        theme: win.theme
        property string key: ""
        property var info: ({})
        heading: info.full ? qsTr("Not enough space for ") + (info.title || "") : (info.title || "") + qsTr(" would nearly fill your drive")
        headingIcon: "folder-open"
        width: Math.min(win.width - 60, 520)
        Connections { target: app; function onDiskWarning(key, info) { diskBox.key = key; diskBox.info = info; diskBox.open() } }
        contentItem: ColumnLayout {
            spacing: 12
            Text {
                Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 13
                text: (diskBox.info.need ? qsTr("It needs about ") + diskBox.info.need + ". " : "")
                      + diskBox.info.drive + " has " + diskBox.info.free + " free"
                      + (diskBox.info.need ? qsTr(", so ") + diskBox.info.after + qsTr(" would be left.") : ".")
                      + qsTr(" Under 10% free slows the PC down and can break updates.")
            }
            Text { visible: (diskBox.info.suggest || []).length > 0; text: qsTr("Big games you haven't played for three months:"); color: theme.onSurface; font.pixelSize: 13 }
            Repeater { model: diskBox.info.suggest || []; Text { required property string modelData; text: "\u2022  " + modelData; color: theme.onSurfaceVariant; font.pixelSize: 13 } }
            RowLayout {
                spacing: 8
                KButton { theme: win.theme; primary: true; text: qsTr("Free up space"); iconName: "trash-2"; onClicked: { diskBox.close(); win.need(storageLoader).tidy = true; win.need(storageLoader).show() } }
                KButton { theme: win.theme; visible: !diskBox.info.full; text: qsTr("Install anyway"); onClicked: { diskBox.close(); app.installAnyway(diskBox.key) } }
            }
        }
    }

    // -------------------------------------------------------------------- a game closed right away
    Connections { target: app; function onLaunchProblem(key, p) { const b = win.need(problemBoxLoader); b.key = key; b.p = p; b.open() } }
    // Built the first time it is needed (win.need), then kept: most people never open it,
    // and every dialog built at start costs memory for the whole session.
    Loader {
        id: problemBoxLoader
        active: false
        onLoaded: win.problemBox = item
        sourceComponent: Component {
            KDialog {
                id: problemBox
                theme: win.theme
                property string key: ""
                property var p: ({})
                heading: (p.title || qsTr("The game")) + qsTr(" closed right away")
                headingIcon: "x"
                width: Math.min(win.width - 60, 540)
                contentItem: ColumnLayout {
                    spacing: 12
                    Text { Layout.fillWidth: true; text: problemBox.p.cause || ""; color: theme.onSurface; font.pixelSize: 16; font.weight: Font.DemiBold; wrapMode: Text.WordWrap }
                    Text { Layout.fillWidth: true; text: problemBox.p.detail || ""; color: theme.onSurfaceVariant; font.pixelSize: 13; wrapMode: Text.WordWrap }
                    // What the log said, word for word (as Lutris shows it), to search for or to share.
                    Rectangle {
                        Layout.fillWidth: true
                        visible: !!problemBox.p.line
                        implicitHeight: lineText.implicitHeight + 20
                        radius: 10
                        color: theme.surfaceContainerHighest
                        Text {
                            id: lineText
                            anchors { left: parent.left; right: copyLine.left; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 8 }
                            text: problemBox.p.line || ""; textFormat: Text.PlainText
                            color: theme.onSurfaceVariant; font.family: "monospace"; font.pixelSize: 11
                            wrapMode: Text.WrapAnywhere; maximumLineCount: 4; elide: Text.ElideRight
                        }
                        Rectangle {
                            id: copyLine
                            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            width: 30; height: 30; radius: 15
                            color: copyHover.hovered ? theme.surfaceContainerHigh : "transparent"
                            Icon { anchors.centerIn: parent; name: "copy"; size: 15; color: theme.onSurfaceVariant }
                            HoverHandler { id: copyHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: app.copy(problemBox.p.line) }
                            ToolTip.visible: copyHover.hovered; ToolTip.text: qsTr("Copy"); ToolTip.delay: 400
                        }
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 8
                        KButton { theme: win.theme; primary: true; visible: problemBox.p.fix === "repair"; text: qsTr("Repair files"); iconName: "refresh-cw"
                                  onClicked: { app.fixProblem(problemBox.key, "repair"); problemBox.close() } }
                        KButton { theme: win.theme; primary: true; visible: String(problemBox.p.fix || "").startsWith("winetricks:")
                                  text: problemBox.p.fixLabel || qsTr("Install it"); iconName: "download"
                                  onClicked: { app.fixProblem(problemBox.key, problemBox.p.fix); problemBox.close() } }
                        KButton { theme: win.theme; primary: true; visible: problemBox.p.fix === "userns"; text: qsTr("Allow it"); iconName: "check"
                                  onClicked: { app.fixProblem(problemBox.key, "userns"); problemBox.close() } }
                        KButton { theme: win.theme; primary: true; visible: problemBox.p.fix === "steam"; text: qsTr("Start Steam"); iconName: "play"
                                  onClicked: { app.fixProblem(problemBox.key, "steam"); problemBox.close() } }
                        KButton { theme: win.theme; primary: true; visible: problemBox.p.fix === "vcrun"; text: qsTr("Install Visual C++"); iconName: "download"
                                  onClicked: { app.fixProblem(problemBox.key, "vcrun"); problemBox.close() } }
                        KButton { theme: win.theme; primary: true; visible: problemBox.p.fix === "dotnet"; text: qsTr("Install .NET"); iconName: "download"
                                  onClicked: { app.fixProblem(problemBox.key, "dotnet"); problemBox.close() } }
                        KButton { theme: win.theme; primary: problemBox.p.fix === "proton"; visible: problemBox.p.fix === "proton" || problemBox.p.fix === "vcrun"
                                  text: qsTr("Try another Proton"); iconName: "settings-2"; onClicked: { problemBox.close(); win.need(gameOptsLoader).show(problemBox.key) } }
                        KButton { theme: win.theme; primary: true; visible: problemBox.p.fix === "native"; text: qsTr("Use the Windows version"); iconName: "settings-2"
                                  onClicked: { problemBox.close(); win.need(gameOptsLoader).show(problemBox.key) } }
                        KButton { theme: win.theme; primary: true; visible: problemBox.p.fix === "vulkan"; text: qsTr("Open Health check"); iconName: "check"
                                  onClicked: { problemBox.close(); healthBox.show() } }
                        KButton { theme: win.theme; primary: true; visible: problemBox.p.fix === "storage"; text: qsTr("Free up space"); iconName: "trash-2"
                                  onClicked: { problemBox.close(); win.need(storageLoader).tidy = true; win.need(storageLoader).show() } }
                        KButton { theme: win.theme; text: qsTr("Open log"); iconName: "folder-open"; onClicked: app.openLog(problemBox.key) }
                        KButton { theme: win.theme; visible: !!win.selectedKey || true; text: qsTr("ProtonDB"); iconName: "external-link"
                                  onClicked: { const id = app.game(problemBox.key).steamAppId; app.openUrl(id ? "https://www.protondb.com/app/" + id : "https://www.protondb.com") } }
                    }
                }
            }
        }
    }

    InstallBox { id: installBox; theme: win.theme }

    // This PC hosts: accept a Moonlight by the PIN it shows.
    // Built the first time it is needed (win.need), then kept: most people never open it,
    // and every dialog built at start costs memory for the whole session.
    Loader {
        id: pairBoxLoader
        active: false
        onLoaded: win.pairBox = item
        sourceComponent: Component {
            KDialog {
                id: pairBox
                objectName: "pairBox"
                theme: win.theme
                heading: qsTr("Pair a device")
                headingIcon: "link"
                width: Math.min(win.width - 60, 440)
                onOpened: { pinField.text = ""; deviceField.text = ""; pinField.forceActiveFocus() }
                function send() {
                    if (pinField.text.trim().length !== 4) return
                    app.pairDevice(pinField.text, deviceField.text)
                    close()
                }
                ColumnLayout {
                    width: parent.width
                    spacing: 12
                    Text {
                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                        color: theme.onSurfaceVariant; font.pixelSize: 13
                        text: qsTr("In Moonlight on the other device, pick this PC (or add it by its address). Moonlight shows a 4-digit PIN: type it here.")
                    }
                    KField {
                        id: pinField
                        theme: win.theme; Layout.fillWidth: true
                        placeholderText: qsTr("PIN")
                        inputMethodHints: Qt.ImhDigitsOnly
                        validator: RegularExpressionValidator { regularExpression: /\d{0,4}/ }
                        font.pixelSize: 22; font.letterSpacing: 6
                        onAccepted: pairBox.send()
                    }
                    KField {
                        id: deviceField
                        theme: win.theme; Layout.fillWidth: true
                        placeholderText: qsTr("Its name (Living room TV, Steam Deck...)")
                        onAccepted: pairBox.send()
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Item { Layout.fillWidth: true }
                        KButton { theme: win.theme; text: qsTr("Cancel"); onClicked: pairBox.close() }
                        KButton { theme: win.theme; primary: true; enabled: pinField.text.length === 4; text: qsTr("Pair"); iconName: "link"; onClicked: pairBox.send() }
                    }
                }
            }
        }
    }

    // Play on TV: this PC streams one game (Sunshine), Moonlight on the TV, phone or tablet plays it.
    // Built the first time it is needed (win.need), then kept: most people never open it,
    // and every dialog built at start costs memory for the whole session.
    Loader {
        id: tvPlayBoxLoader
        active: false
        onLoaded: win.tvPlayBox = item
        sourceComponent: Component {
            KDialog {
                id: tvPlayBox
                objectName: "tvPlayBox"
                theme: win.theme
                readonly property var t: app.tvPlay
                readonly property var devices: t.devices || []
                heading: qsTr("Play %1 on the TV").arg(t.title || "")
                headingIcon: "tv"
                width: Math.min(win.width - 60, 560)
                onClosed: app.closeTvPlay()
                ColumnLayout {
                    width: parent.width
                    spacing: 12
                    RowLayout {
                        visible: tvPlayBox.t.phase === "working"
                        spacing: 12
                        BusyIndicator { running: parent.visible; Layout.preferredWidth: 32; Layout.preferredHeight: 32 }
                        Text { color: theme.onSurfaceVariant; font.pixelSize: 13; text: qsTr("Getting it ready to stream…") }
                    }
                    // Sunshine is what streams; without it there is nothing to connect to.
                    ColumnLayout {
                        visible: tvPlayBox.t.phase === "install"
                        spacing: 8
                        Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurface; font.pixelSize: 13
                               text: qsTr("This PC needs Sunshine to stream games. Install it, then press Play on TV again.") }
                        Text { visible: !!tvPlayBox.t.installCmd; Layout.fillWidth: true; wrapMode: Text.WrapAnywhere
                               font.family: "monospace"; font.pixelSize: 12; color: theme.primary; text: tvPlayBox.t.installCmd || "" }
                        Text { visible: !!tvPlayBox.t.installNote; Layout.fillWidth: true; wrapMode: Text.WordWrap
                               font.pixelSize: 12; color: theme.outline; text: tvPlayBox.t.installNote || "" }
                        RowLayout {
                            spacing: 8
                            KButton { visible: !!tvPlayBox.t.installCmd; theme: win.theme; text: qsTr("Copy the command"); iconName: "copy"
                                      onClicked: app.copyText(tvPlayBox.t.installCmd) }
                            KButton { theme: win.theme; text: qsTr("Try again"); iconName: "refresh-cw"; onClicked: app.playOnTv(tvPlayBox.t.key) }
                        }
                    }
                    ColumnLayout {
                        visible: tvPlayBox.t.phase === "error"
                        spacing: 8
                        Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.error; font.pixelSize: 13
                               text: qsTr("It could not be set up: %1").arg(tvPlayBox.t.message || "") }
                        KButton { theme: win.theme; text: qsTr("Try again"); iconName: "refresh-cw"; onClicked: app.playOnTv(tvPlayBox.t.key) }
                    }
                    // Ready: the game is in Moonlight's list. How to get there from the TV.
                    ColumnLayout {
                        visible: tvPlayBox.t.phase === "ready"
                        spacing: 10
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 16
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurface; font.pixelSize: 13
                                       text: qsTr("1. On the TV, phone or tablet, open Moonlight.") }
                                Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurface; font.pixelSize: 13
                                       text: qsTr("2. Pick %1. On the same network it shows up by itself; if it does not, add it by this address:").arg(tvPlayBox.t.host || qsTr("this PC")) }
                                Text { visible: (tvPlayBox.t.addresses || []).length > 0; color: theme.primary; font.pixelSize: 22; font.weight: Font.DemiBold
                                       text: (tvPlayBox.t.addresses || []).join("   ") }
                                Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurface; font.pixelSize: 13
                                       text: tvPlayBox.devices.length
                                             ? qsTr("3. Pick %1 in its list. Paired already: %2.").arg(tvPlayBox.t.title || "").arg(tvPlayBox.devices.map(d => d.name).join(", "))
                                             : qsTr("3. The first time, Moonlight shows a 4-digit PIN: type it below. Then pick %1 in its list.").arg(tvPlayBox.t.title || "") }
                            }
                            // A QR code to get Moonlight (phones and tablets), when qrencode is there to draw it.
                            ColumnLayout {
                                visible: !!tvPlayBox.t.qr
                                spacing: 4
                                Rectangle {
                                    Layout.preferredWidth: 132; Layout.preferredHeight: 132; radius: 10; color: "white"
                                    Image { anchors.fill: parent; anchors.margins: 6; source: tvPlayBox.t.qr || ""; fillMode: Image.PreserveAspectFit; smooth: false }
                                }
                                Text { Layout.preferredWidth: 132; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                                       color: theme.outline; font.pixelSize: 11; text: qsTr("No Moonlight yet? Scan to get it.") }
                            }
                        }
                        RowLayout {
                            spacing: 8
                            KField { id: tvPin; theme: win.theme; Layout.preferredWidth: 110; placeholderText: qsTr("PIN"); inputMethodHints: Qt.ImhDigitsOnly
                                     onAccepted: app.tvPair(tvPin.text, tvName.text) }
                            KField { id: tvName; theme: win.theme; Layout.fillWidth: true; placeholderText: qsTr("Name it (Living room TV)") }
                            KButton { theme: win.theme; primary: tvPlayBox.devices.length === 0; text: qsTr("Pair"); iconName: "link"
                                      enabled: tvPin.text.length === 4; onClicked: { app.tvPair(tvPin.text, tvName.text); tvPin.text = "" } }
                        }
                        Text { visible: !tvPlayBox.t.qr; Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.outline; font.pixelSize: 12
                               text: qsTr("No Moonlight yet? Get it for the TV, phone or tablet at %1.").arg(tvPlayBox.t.moonlight || "moonlight-stream.org") }
                    }
                }
            }
        }
    }

    // This PC is the screen: the gaming PC's games (Sunshine's list, through Moonlight).
    // Built the first time it is needed (win.need), then kept: most people never open it,
    // and every dialog built at start costs memory for the whole session.
    Loader {
        id: streamBoxLoader
        active: false
        onLoaded: win.streamBox = item
        sourceComponent: Component {
            KDialog {
                id: streamBox
                objectName: "streamBox"
                theme: win.theme
                readonly property var h: app.hostApps
                readonly property string pc: app.settingsMap.stream_pc || ""
                heading: pc ? qsTr("Play on %1").arg(pc) : qsTr("Play on another screen")
                headingIcon: "tv"
                width: Math.min(win.width - 60, 560)
                function show() { open(); app.refreshSunshine(); if (pc) app.loadHostApps() }
                readonly property bool noMoonlight: app.sunshine.moonlight === false
                ColumnLayout {
                    width: parent.width
                    spacing: 12
                    Text {
                        visible: !streamBox.pc
                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                        color: theme.onSurfaceVariant; font.pixelSize: 13
                        text: qsTr("Set the gaming PC first: Settings > Advanced > This PC is the screen.")
                    }
                    KButton {
                        visible: !streamBox.pc
                        theme: win.theme; primary: true; text: qsTr("Open Settings")
                        onClicked: { streamBox.close(); prefs.tab = 4; prefs.open() }
                    }
                    Text {
                        visible: !!streamBox.pc && !!streamBox.h.busy
                        color: theme.onSurfaceVariant; font.pixelSize: 13
                        text: qsTr("Asking %1 for its games…").arg(streamBox.pc)
                    }
                    ColumnLayout {
                        visible: !!streamBox.pc && !streamBox.h.busy && !!streamBox.h.error
                        Layout.fillWidth: true; spacing: 10
                        Text {
                            Layout.fillWidth: true; wrapMode: Text.WordWrap
                            color: theme.onSurface; font.pixelSize: 13
                            text: qsTr("Could not get its games: %1").arg(streamBox.h.error || "")
                        }
                        RowLayout {
                            visible: streamBox.noMoonlight && !!app.sunshine.moonlightCmd
                            Layout.fillWidth: true; spacing: 8
                            KField { theme: win.theme; Layout.fillWidth: true; readOnly: true; text: app.sunshine.moonlightCmd || "" }
                            KButton { theme: win.theme; primary: true; text: qsTr("Copy"); iconName: "copy"
                                      onClicked: { app.copyText(app.sunshine.moonlightCmd || ""); toasts.append({ message: qsTr("Copied: paste it in a terminal") }) } }
                        }
                        Flow {
                            Layout.fillWidth: true; spacing: 8
                            KButton { visible: !streamBox.noMoonlight; theme: win.theme; primary: true; text: qsTr("Pair with it"); iconName: "link"; onClicked: app.pairWithPc() }
                            KButton { visible: !!app.settingsMap.stream_mac; theme: win.theme; text: qsTr("Wake it"); onClicked: app.wakePc() }
                            KButton { theme: win.theme; text: qsTr("Try again"); iconName: "refresh-cw"; onClicked: app.loadHostApps() }
                        }
                        Rectangle {
                            visible: app.pairPin !== ""
                            Layout.fillWidth: true
                            implicitHeight: boxPin.implicitHeight + 24
                            radius: 10; color: Qt.alpha(theme.primary, 0.12)
                            ColumnLayout {
                                id: boxPin
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
                                Text { text: app.pairPin; color: theme.primary; font.pixelSize: 30; font.weight: Font.Bold; font.letterSpacing: 6 }
                                Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurface; font.pixelSize: 12
                                       text: qsTr("Type this PIN on %1: Cornerplay > Settings > Advanced > Pair a device, or Sunshine's page > PIN.").arg(streamBox.pc) }
                            }
                        }
                    }
                    ListView {
                        id: hostList
                        visible: !!streamBox.pc && !streamBox.h.busy && !streamBox.h.error
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(contentHeight, win.height * 0.55)
                        clip: true; spacing: 6
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: KScrollBar { }
                        model: streamBox.h.apps || []
                        delegate: Rectangle {
                            id: hostRow
                            required property var modelData
                            width: hostList.width - 12; height: 52; radius: 10
                            color: hostHover.hovered ? theme.surfaceContainerHigh : theme.surfaceContainer
                            readonly property bool tvMode: modelData.name === "Cornerplay (TV mode)"
                            Icon { x: 14; anchors.verticalCenter: parent.verticalCenter; name: hostRow.tvMode ? "tv" : "gamepad-2"; size: 18; color: theme.onSurfaceVariant }
                            Text {
                                x: 44; anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 44 - streamBtn.width - 24
                                text: hostRow.tvMode ? qsTr("Cornerplay's TV mode (the whole library)") : hostRow.modelData.name
                                color: theme.onSurface; font.pixelSize: 14; elide: Text.ElideRight
                            }
                            KButton {
                                id: streamBtn
                                anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                theme: win.theme; primary: hostRow.tvMode || hostHover.hovered; text: qsTr("Play"); iconName: "play"
                                onClicked: { app.streamApp(hostRow.tvMode ? "" : hostRow.modelData.name); streamBox.close() }
                            }
                            HoverHandler { id: hostHover }
                        }
                    }
                    Text {
                        visible: hostList.visible && hostList.count === 0
                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                        color: theme.onSurfaceVariant; font.pixelSize: 13
                        text: qsTr("It offers nothing yet. On %1: Settings > Advanced > Add Cornerplay to Sunshine.").arg(streamBox.pc)
                    }
                }
            }
        }
    }

    // -------------------------------------------------------------------- stats
    // Built the first time it is needed (win.need), then kept: most people never open it,
    // and every dialog built at start costs memory for the whole session.
    Loader {
        id: statsBoxLoader
        active: false
        onLoaded: win.statsBox = item
        sourceComponent: Component {
            KDialog {
                id: statsBox
                objectName: "statsBox"
                theme: win.theme
                heading: qsTr("Your games in numbers")
                headingIcon: "trophy"
                property var d: ({})
                property var yr: ({})
                property int page: 0
                property var journal: []
                property var ch: ({})
                function show() { d = app.stats(); yr = d.year || {}; journal = []; ch = app.challenges(); page = 0; open() }
                function go(p) { if (p === 2 && !journal.length) journal = app.journal(); if (p === 3) ch = app.challenges(); page = p }
                Shortcut { sequences: ["Ctrl+Tab", "Ctrl+PgDown"]; enabled: statsBox.visible; onActivated: statsBox.go((statsBox.page + 1) % 4) }
                Shortcut { sequences: ["Ctrl+Shift+Tab", "Ctrl+Backtab", "Ctrl+PgUp"]; enabled: statsBox.visible; onActivated: statsBox.go((statsBox.page + 3) % 4) }
                width: Math.min(win.width - 60, 760)
                height: Math.min(win.height - 60, 720)
                component Tile: Rectangle {
                    property string big: ""
                    property string small: ""
                    Layout.fillWidth: true
                    height: 78; radius: 14
                    color: theme.surfaceContainerHigh
                    Column {
                        anchors.centerIn: parent
                        spacing: 2
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: parent.parent.big; color: theme.onSurface; font.pixelSize: 26; font.weight: Font.Bold }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: parent.parent.small; color: theme.onSurfaceVariant; font.pixelSize: 12 }
                    }
                }
                contentItem: Flickable {
                    clip: true
                    contentHeight: statsCol.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: KScrollBar { }
                    ColumnLayout {
                        id: statsCol
                        width: parent.width - 14  // clear of the scroll bar
                        spacing: 16
                        Row {
                            spacing: 8
                            Chip { label: qsTr("Overview"); icon: "trophy"; active: statsBox.page === 0; onPicked: statsBox.page = 0 }
                            Chip { label: qsTr("Your year"); icon: "sparkles"; active: statsBox.page === 1; onPicked: statsBox.page = 1 }
                            Chip { label: qsTr("Journal"); icon: "history"; active: statsBox.page === 2; onPicked: statsBox.go(2) }
                            Chip { label: qsTr("Challenges"); icon: "zap"; active: statsBox.page === 3; onPicked: statsBox.go(3) }
                        }
                        // Challenges: a goal for this month (each person their own, synced), and how far along.
                        ColumnLayout {
                            Layout.fillWidth: true
                            visible: statsBox.page === 3
                            spacing: 14
                            Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 13
                                   text: qsTr("Set a goal for the month to chip away at the backlog. Cornerplay counts from your play sessions and the games you mark Finished, and cheers when you get there.") }
                            Repeater {
                                model: statsBox.ch.items || []
                                Row2 {
                                    required property var modelData
                                    label: modelData.label
                                    KCombo {
                                        theme: win.theme; Layout.fillWidth: true
                                        model: (modelData.id === "hours" ? [0, 5, 10, 20, 30, 40, 60, 80, 100] : [0, 1, 2, 3, 4, 5, 6, 8, 10, 15, 20])
                                               .map(v => ({ label: v ? (modelData.id === "hours" ? qsTr("%1 hours").arg(v) : qsTr("%1 games").arg(v)) : qsTr("Off"), value: v }))
                                        Component.onCompleted: select(modelData.goal)
                                        onActivated: { app.setGoal(modelData.id, currentValue); statsBox.ch = app.challenges() }
                                    }
                                }
                            }
                            ChallengeBars { Layout.fillWidth: true; Layout.topMargin: 6; theme: win.theme; info: statsBox.ch }
                        }
                        // Journal: month by month, what you played, started and finished.
                        ColumnLayout {
                            Layout.fillWidth: true
                            visible: statsBox.page === 2
                            spacing: 0
                            Text {
                                visible: statsBox.journal.length === 0
                                Layout.fillWidth: true; Layout.topMargin: 20
                                wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 13
                                text: qsTr("Your journal fills in as you play: every session of the games Cornerplay starts, and of Steam games while it runs, lands in its month.")
                            }
                            Repeater {
                                model: statsBox.journal
                                RowLayout {
                                    id: jm
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    spacing: 16
                                    // The month, its hours and what happened.
                                    Column {
                                        Layout.alignment: Qt.AlignTop
                                        Layout.topMargin: 6
                                        Layout.preferredWidth: 156
                                        spacing: 2
                                        Text { text: jm.modelData.label; color: theme.onSurface; font.pixelSize: 15; font.weight: Font.Bold
                                               width: 156; elide: Text.ElideRight }
                                        Text { text: jm.modelData.hours + " h  \u00B7  " + jm.modelData.games.length + qsTr(" games"); color: theme.onSurfaceVariant; font.pixelSize: 12 }
                                        Text { visible: jm.modelData.started > 0; text: jm.modelData.started + qsTr(" started"); color: theme.primary; font.pixelSize: 12 }
                                        Text { visible: jm.modelData.finished > 0; text: jm.modelData.finished + qsTr(" finished"); color: "#7bd88f"; font.pixelSize: 12 }
                                    }
                                    // The thread of the timeline, a dot per month.
                                    Item {
                                        Layout.fillHeight: true
                                        Layout.preferredWidth: 14
                                        Rectangle { x: 6; width: 2; height: parent.height; color: theme.outlineVariant
                                                    y: jm.index === 0 ? 14 : 0 }
                                        Rectangle { x: 1; y: 9; width: 12; height: 12; radius: 6; color: theme.primary
                                                    border.width: 3; border.color: theme.surfaceContainer }
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        Layout.topMargin: 2; Layout.bottomMargin: 22
                                        spacing: 8
                                        Repeater {
                                            model: jm.modelData.games
                                            Rectangle {
                                                id: jg
                                                required property var modelData
                                                width: Math.min(260, jgCol.implicitWidth + 58); height: 56; radius: 12
                                                color: jgHover.hovered ? theme.surfaceContainerHighest : theme.surfaceContainerHigh
                                                RoundedArt {
                                                    x: 8; anchors.verticalCenter: parent.verticalCenter
                                                    width: 30; height: 42; radius: 5
                                                    Rectangle { anchors.fill: parent; color: theme.surfaceContainerHighest }
                                                    ArtImage { anchors.fill: parent; sources: jg.modelData.covers || []; sourceSize.width: 60 }
                                                }
                                                Column {
                                                    id: jgCol
                                                    x: 48; anchors.verticalCenter: parent.verticalCenter
                                                    width: Math.min(implicitWidth, 200)
                                                    spacing: 2
                                                    Text { width: Math.min(implicitWidth, 200); text: jg.modelData.title; color: theme.onSurface
                                                           font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                                    Row {
                                                        spacing: 6
                                                        Text { text: (jg.modelData.hours > 0 ? jg.modelData.hours + " h" : "")
                                                                     + (jg.modelData.sessions > 1 ? "  \u00B7  " + jg.modelData.sessions + qsTr(" sessions") : "")
                                                               color: theme.onSurfaceVariant; font.pixelSize: 11 }
                                                        Rectangle { visible: jg.modelData.first; height: 16; width: nt.implicitWidth + 10; radius: 8
                                                                    color: Qt.alpha(theme.primary, 0.18)
                                                                    Text { id: nt; anchors.centerIn: parent; text: qsTr("Started"); color: theme.primary; font.pixelSize: 10; font.weight: Font.DemiBold } }
                                                        Rectangle { visible: jg.modelData.finished; height: 16; width: ft.implicitWidth + 10; radius: 8
                                                                    color: Qt.alpha("#7bd88f", 0.18)
                                                                    Text { id: ft; anchors.centerIn: parent; text: qsTr("Finished"); color: "#7bd88f"; font.pixelSize: 10; font.weight: Font.DemiBold } }
                                                    }
                                                }
                                                HoverHandler { id: jgHover; cursorShape: Qt.PointingHandCursor }
                                                TapHandler { onTapped: { statsBox.close(); win.select(jg.modelData.key) } }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            visible: statsBox.page === 0
                            spacing: 16
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                Tile { big: (statsBox.d.totalHours || 0) + " h"; small: qsTr("played in total") }
                                Tile { big: String(statsBox.d.played || 0); small: qsTr("of %1 games played").arg(statsBox.d.games || 0) }
                                Tile { big: String(statsBox.d.neverPlayed || 0); small: qsTr("never started") }
                                Tile { big: String(statsBox.d.installed || 0); small: qsTr("installed") }
                            }
                            // Last 14 days (Cornerplay's own record of Epic, GOG and Amazon sessions).
                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: qsTr("Last two weeks  ·  ") + (statsBox.d.weekHours || 0) + qsTr(" h this week, ") + (statsBox.d.monthHours || 0) + qsTr(" h this month")
                                       color: theme.onSurfaceVariant; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                // Days in a row with at least ten minutes played.
                                Rectangle {
                                    readonly property var st: statsBox.d.streak || ({})
                                    visible: (st.longest || 0) > 1
                                    height: 26; radius: 13
                                    width: streakRow.implicitWidth + 20
                                    color: (st.current || 0) > 1 ? Qt.alpha(theme.primary, 0.16) : theme.surfaceContainerHigh
                                    Row {
                                        id: streakRow
                                        anchors.centerIn: parent
                                        spacing: 6
                                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "sparkles"; size: 13
                                               color: (parent.parent.st.current || 0) > 1 ? theme.primary : theme.outline }
                                        Text { anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 12; color: theme.onSurface
                                               text: ((parent.parent.st.current || 0) > 1 ? parent.parent.st.current + qsTr(" days in a row") + "  \u00B7  " : "")
                                                     + qsTr("best ") + (parent.parent.st.longest || 0) }
                                    }
                                }
                            }
                            Item {
                                id: days14
                                Layout.fillWidth: true
                                height: 128
                                // Fourteen bars, today on the right; empty days still show as low stubs.
                                readonly property var vals: (statsBox.d.days && statsBox.d.days.length) ? statsBox.d.days : Array(14).fill(0)
                                readonly property real peak: Math.max(1, ...days14.vals)
                                Row {
                                    anchors.fill: parent
                                    spacing: 6
                                    Repeater {
                                        model: days14.vals
                                        Item {
                                            id: dayBar
                                            required property real modelData
                                            required property int index
                                            readonly property bool today: index === days14.vals.length - 1
                                            width: (parent.width - 13 * 6) / 14
                                            height: parent.height
                                            Rectangle {
                                                id: dayFill
                                                anchors.bottom: dayName.top; anchors.bottomMargin: 6
                                                width: parent.width
                                                height: Math.max(4, (parent.height - 40) * dayBar.modelData / days14.peak)
                                                radius: 4
                                                color: dayBar.modelData > 0 ? theme.primary : Qt.alpha(theme.onSurface, 0.08)
                                                Behavior on height { enabled: !app.still; NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
                                            }
                                            Text {
                                                visible: dayBar.modelData > 0
                                                anchors { bottom: dayFill.top; bottomMargin: 3; horizontalCenter: parent.horizontalCenter }
                                                text: dayBar.modelData >= 1 ? Math.round(dayBar.modelData * 10) / 10 + "h" : Math.round(dayBar.modelData * 60) + "m"
                                                color: theme.onSurfaceVariant; font.pixelSize: 10
                                            }
                                            Text {
                                                id: dayName
                                                anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
                                                text: new Date(Date.now() - (days14.vals.length - 1 - dayBar.index) * 86400000)
                                                      .toLocaleDateString(Qt.locale(app.uiLocale), "ddd").charAt(0).toUpperCase()
                                                color: dayBar.today ? theme.primary : theme.outline
                                                font.pixelSize: 11; font.weight: dayBar.today ? Font.Bold : Font.Normal
                                            }
                                        }
                                    }
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: (statsBox.d.sessions || 0) === 0
                                wrapMode: Text.WordWrap
                                text: qsTr("Play sessions are logged from now on (games started from Cornerplay on Epic, GOG and Amazon); this chart fills in as you play. Steam only shares totals.")
                                color: theme.outline; font.pixelSize: 12
                            }
                            // The last 12 weeks (sessions Cornerplay saw: its own games, and Steam's while it runs).
                            Text { text: qsTr("Last 12 weeks"); color: theme.onSurfaceVariant; font.pixelSize: 13; font.weight: Font.DemiBold
                                   visible: (statsBox.d.sessions || 0) > 0 }
                            Item {
                                Layout.fillWidth: true
                                visible: (statsBox.d.sessions || 0) > 0
                                height: 130
                                readonly property real peak: Math.max(1, ...((statsBox.d.weeks || []).map(w => w.hours)))
                                Row {
                                    anchors.fill: parent
                                    spacing: 6
                                    Repeater {
                                        model: statsBox.d.weeks || []
                                        Item {
                                            required property var modelData
                                            width: (parent.width - 11 * 6) / 12
                                            height: parent.height
                                            Text { id: wkHours; anchors.horizontalCenter: parent.horizontalCenter; y: wkBar.y - height - 2
                                                   visible: modelData.hours > 0; color: theme.onSurfaceVariant; font.pixelSize: 10
                                                   text: modelData.hours >= 1 ? Math.round(modelData.hours * 10) / 10 + "h" : Math.max(1, Math.round(modelData.hours * 60)) + "m" }
                                            Rectangle {
                                                id: wkBar
                                                anchors.bottom: wkLabel.top; anchors.bottomMargin: 4
                                                width: parent.width
                                                height: Math.max(3, (parent.height - 36) * modelData.hours / parent.parent.parent.peak)
                                                radius: 4
                                                color: modelData.hours > 0 ? theme.primary : Qt.alpha(theme.onSurface, 0.08)
                                            }
                                            Text { id: wkLabel; anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                                                   text: modelData.label; color: theme.outline; font.pixelSize: 10 }
                                        }
                                    }
                                }
                            }
                            // Backlog: of the games you meant to play (Playing, Want to play, Finished), how many are done.
                            Text { text: qsTr("Backlog"); color: theme.onSurfaceVariant; font.pixelSize: 13; font.weight: Font.DemiBold }
                            Text {
                                Layout.fillWidth: true
                                visible: !(statsBox.d.backlog || {}).total
                                wrapMode: Text.WordWrap
                                text: qsTr("Mark games as Playing, Want to play or Finished (a game's page, or right-click a cover) to see how far through your backlog you are.")
                                color: theme.outline; font.pixelSize: 12
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                visible: !!(statsBox.d.backlog || {}).total
                                spacing: 6
                                Text { text: (statsBox.d.backlog || {}).done + qsTr(" of ") + (statsBox.d.backlog || {}).total
                                             + qsTr(" finished  ·  ") + (statsBox.d.backlog || {}).percent + "%"
                                       color: theme.onSurface; font.pixelSize: 14 }
                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 10; radius: 5
                                    color: theme.surfaceContainerHighest
                                    Rectangle { height: parent.height; radius: 5; color: theme.primary
                                                width: parent.width * ((statsBox.d.backlog || {}).percent || 0) / 100 }
                                }
                            }
                            Text { text: qsTr("Most played"); color: theme.onSurfaceVariant; font.pixelSize: 13; font.weight: Font.DemiBold }
                            Repeater {
                                model: statsBox.d.top || []
                                RowLayout {
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    spacing: 12
                                    RoundedArt {
                                        Layout.preferredWidth: 34; Layout.preferredHeight: 48
                                        radius: 6
                                        ArtImage { anchors.fill: parent; sources: modelData.covers || []; sourceSize.width: 68 }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { Layout.fillWidth: true; text: modelData.title; color: theme.onSurface; font.pixelSize: 14; elide: Text.ElideRight }
                                            Text { text: modelData.hours + " h"; color: theme.onSurfaceVariant; font.pixelSize: 13 }
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true
                                            height: 6; radius: 3
                                            color: theme.surfaceContainerHighest
                                            Rectangle {
                                                height: parent.height; radius: 3
                                                width: parent.width * modelData.hours / Math.max(1, (statsBox.d.top[0] || {}).hours || 1)
                                                color: theme.primary
                                            }
                                        }
                                    }
                                }
                            }
                            Text { text: qsTr("By store"); color: theme.onSurfaceVariant; font.pixelSize: 13; font.weight: Font.DemiBold; visible: (statsBox.d.perStore || []).length > 0 }
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Repeater {
                                    model: statsBox.d.perStore || []
                                    Pill { required property var modelData; label: modelData.name + "  ·  " + modelData.hours + " h" }
                                }
                                Repeater {
                                    model: statsBox.d.statuses || []
                                    Pill { required property var modelData; label: modelData.name + "  ·  " + modelData.count; accent: true }
                                }
                            }
                        }
                        // ---- Your year
                        ColumnLayout {
                            Layout.fillWidth: true
                            visible: statsBox.page === 1
                            spacing: 16
                            readonly property var yr: statsBox.yr
                            KButton { theme: win.theme; iconName: "play"; enabled: !app.videoBusy && (statsBox.yr.hours || 0) > 0
                                      text: app.videoBusy ? qsTr("Making the video…") : qsTr("Make a video of this year")
                                      onClicked: app.makeYearVideo(statsBox.yr.year) }
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                visible: (statsBox.d.years || []).length > 1
                                Repeater {
                                    model: statsBox.d.years || []
                                    Chip { required property int modelData; label: String(modelData); active: statsBox.yr.year === modelData
                                           onPicked: statsBox.yr = app.yearStats(modelData) }
                                }
                            }
                            Text { text: qsTr("Your ") + (parent.yr.year || "") + qsTr(" in Cornerplay"); color: theme.onSurface
                                   font.pixelSize: 22; font.weight: Font.Bold }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                Tile { big: (parent.parent.yr.hours || 0) + " h"; small: qsTr("played") }
                                Tile { big: String(parent.parent.yr.games || 0); small: qsTr("games played") }
                                Tile { big: String(parent.parent.yr.newCount || 0); small: qsTr("started for the first time") }
                                Tile { big: String(parent.parent.yr.finishedCount || 0); small: qsTr("finished") }
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: !(parent.yr.hours > 0)
                                wrapMode: Text.WordWrap
                                text: qsTr("Hours fill in from the play sessions Cornerplay sees: the games it starts, and Steam games while Cornerplay is running (start it with the PC in Settings > Advanced to catch them all).")
                                color: theme.outline; font.pixelSize: 12
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: !!parent.yr.busiestMonth
                                wrapMode: Text.WordWrap
                                text: qsTr("Busiest month: ") + parent.yr.busiestMonth + " (" + parent.yr.busiestHours + " h)"
                                      + ((parent.yr.longest || {}).title ? qsTr("  ·  Longest session: ") + parent.yr.longest.title + ", "
                                         + parent.yr.longest.hours + qsTr(" h on ") + parent.yr.longest.date : "")
                                color: theme.onSurface; font.pixelSize: 14
                            }
                            // Hours per month
                            Item {
                                Layout.fillWidth: true
                                visible: parent.yr.hours > 0
                                height: 120
                                readonly property real peak: Math.max(1, ...((statsBox.yr.months || [0])))
                                Row {
                                    anchors.fill: parent
                                    spacing: 6
                                    Repeater {
                                        model: statsBox.yr.months || []
                                        Item {
                                            required property real modelData
                                            required property int index
                                            width: (parent.width - 11 * 6) / 12
                                            height: parent.height
                                            Rectangle {
                                                anchors.bottom: mLabel.top; anchors.bottomMargin: 4
                                                width: parent.width
                                                height: Math.max(3, (parent.height - 22) * modelData / parent.parent.parent.peak)
                                                radius: 4
                                                color: modelData > 0 ? theme.primary : theme.surfaceContainerHighest
                                            }
                                            Text { id: mLabel; anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                                                   text: qsTr("JFMAMJJASOND")[index]; color: theme.outline; font.pixelSize: 10 }
                                        }
                                    }
                                }
                            }
                            Text { text: qsTr("Most played"); color: theme.onSurfaceVariant; font.pixelSize: 13; font.weight: Font.DemiBold
                                   visible: (parent.yr.top || []).length > 0 }
                            Repeater {
                                model: statsBox.yr.top || []
                                RowLayout {
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    spacing: 12
                                    Text { text: (index + 1) + "."; color: theme.outline; font.pixelSize: 14; Layout.preferredWidth: 22 }
                                    Text { Layout.fillWidth: true; text: modelData.title; color: theme.onSurface; font.pixelSize: 14; elide: Text.ElideRight }
                                    Text { text: modelData.hours + " h"; color: theme.onSurfaceVariant; font.pixelSize: 13 }
                                }
                            }
                            Text { text: qsTr("Finished"); color: theme.onSurfaceVariant; font.pixelSize: 13; font.weight: Font.DemiBold
                                   visible: (parent.yr.finished || []).length > 0 }
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Repeater { model: statsBox.yr.finished || []; Pill { required property string modelData; label: modelData; accent: true } }
                            }
                            Text { text: qsTr("Started for the first time"); color: theme.onSurfaceVariant; font.pixelSize: 13; font.weight: Font.DemiBold
                                   visible: (parent.yr.newGames || []).length > 0 }
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Repeater { model: statsBox.yr.newGames || []; Pill { required property string modelData; label: modelData } }
                            }
                        }
                    }
                }
            }
        }
    }

    // -------------------------------------------------------------------- downloads
    // What is downloading, what waits its turn, and what is paused: reorder, pause, resume, cancel,
    // and a speed limit (throttle.py) so a big download leaves room for everything else.
    // Built the first time it is needed (win.need), then kept: most people never open it,
    // and every dialog built at start costs memory for the whole session.
    Loader {
        id: downloadsBoxLoader
        active: false
        onLoaded: win.downloadsBox = item
        sourceComponent: Component {
            KDialog {
                id: downloadsBox
                objectName: "downloadsBox"
                theme: win.theme
                heading: qsTr("Downloads")
                headingIcon: "download"
                width: Math.min(win.width - 60, 640)
                height: Math.min(win.height - 60, 560)
                function nice(secs) { return secs < 60 ? qsTr("under a minute left") : secs < 3600 ? Math.round(secs / 60) + qsTr(" min left")
                                             : Math.floor(secs / 3600) + " h " + Math.round((secs % 3600) / 60) + qsTr(" min left") }
                contentItem: ColumnLayout {
                    spacing: 12
                    EmptyScene {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 240; Layout.preferredHeight: 160
                        visible: app.downloads.length === 0
                        theme: win.theme; kind: "cat"
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: app.downloads.length === 0
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("Nothing is downloading.")
                        color: theme.onSurfaceVariant; font.pixelSize: 13
                    }
                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 8
                        model: app.downloads
                        ScrollBar.vertical: KScrollBar { }
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            width: ListView.view.width
                            height: 76; radius: 12
                            color: theme.surfaceContainerHigh
                            border.width: modelData.state === "running" ? 1 : 0; border.color: theme.primary
                            RowLayout {
                                anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                                spacing: 12
                                RoundedArt {
                                    Layout.preferredWidth: 40; Layout.preferredHeight: 56
                                    radius: 6
                                    ArtImage { anchors.fill: parent; sources: modelData.covers || []; sourceSize.width: 80 }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 5
                                    Text { Layout.fillWidth: true; text: modelData.title; color: theme.onSurface; font.pixelSize: 14
                                           font.weight: Font.DemiBold; elide: Text.ElideRight }
                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        color: theme.onSurfaceVariant; font.pixelSize: 12
                                        text: {
                                            const d = modelData
                                            const what = ({ install: qsTr("Installing"), update: qsTr("Updating"), dlc: qsTr("Installing DLC"),
                                                            verify: qsTr("Checking files"), move: qsTr("Moving"), fix: qsTr("Fixing") })[d.kind] || d.kind
                                            if (d.state === "queued") return qsTr("Waiting its turn  ·  ") + what
                                            if (d.state === "tonight") return qsTr("Tonight, %1:00 to %2:00").arg(String(app.settingsMap.auto_update_from).padStart(2, "0")).arg(String(app.settingsMap.auto_update_to).padStart(2, "0"))
                                            if (d.state === "paused") return qsTr("Paused") + (d.progress >= 0 ? "  ·  " + Math.floor(d.progress) + "%" : "")
                                            const parts = [what + (d.progress >= 0 ? " " + Math.floor(d.progress) + "%" : "…")]
                                            if (d.speed > 0) parts.push(d.speed >= 1e6 ? (d.speed / 1e6).toFixed(1) + " MB/s" : Math.round(d.speed / 1e3) + " kB/s")
                                            if (d.eta >= 0) parts.push(downloadsBox.nice(d.eta))
                                            return parts.join("  ·  ")
                                        }
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true
                                        height: 5; radius: 3
                                        color: theme.surfaceContainerHighest
                                        Rectangle { height: parent.height; radius: 3; width: parent.width * Math.max(0, modelData.progress) / 100
                                                    color: modelData.state === "running" ? theme.primary : theme.outline }
                                    }
                                }
                                KButton { theme: win.theme; visible: modelData.state === "queued"; iconName: "chevron-up"; text: ""
                                          enabled: index > 0 && app.downloads[index - 1].state === "queued"
                                          ToolTip.visible: hovered; ToolTip.text: qsTr("Earlier"); onClicked: app.moveDownload(modelData.key, -1) }
                                KButton { theme: win.theme; visible: modelData.state === "queued"; iconName: "chevron-down"; text: ""
                                          enabled: index + 1 < app.downloads.length && app.downloads[index + 1].state === "queued"
                                          ToolTip.visible: hovered; ToolTip.text: qsTr("Later"); onClicked: app.moveDownload(modelData.key, 1) }
                                KButton { theme: win.theme; visible: modelData.state === "tonight"; text: qsTr("Install now"); iconName: "download"
                                          onClicked: { app.installTonight(modelData.key, false); win.install(modelData.key) } }
                                KButton { theme: win.theme; visible: modelData.pausable && modelData.state !== "paused" && modelData.state !== "tonight"; text: qsTr("Pause")
                                          onClicked: app.pauseDownload(modelData.key) }
                                KButton { theme: win.theme; primary: true; visible: modelData.state === "paused"; text: qsTr("Resume"); iconName: "download"
                                          onClicked: app.resumeDownload(modelData.key) }
                                KButton { theme: win.theme; iconName: "x"; text: ""; ToolTip.visible: hovered; ToolTip.text: qsTr("Cancel")
                                          onClicked: app.cancel(modelData.key) }
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Text { text: qsTr("Speed limit"); color: theme.onSurface; font.pixelSize: 13 }
                        KField {
                            theme: win.theme
                            Layout.preferredWidth: 90
                            placeholderText: qsTr("none")
                            text: app.settingsMap.download_limit > 0 ? String(app.settingsMap.download_limit) : ""
                            validator: DoubleValidator { bottom: 0; top: 10000; decimals: 1; notation: DoubleValidator.StandardNotation }
                            onEditingFinished: app.setSetting("download_limit", parseFloat(text.replace(",", ".")) || 0)
                        }
                        Text { Layout.fillWidth: true; text: qsTr("MB/s for Epic, GOG and Amazon (empty: as fast as it goes)")
                               color: theme.onSurfaceVariant; font.pixelSize: 12; elide: Text.ElideRight }
                    }
                }
            }
        }
    }

    // -------------------------------------------------------------------- my keyboard layout
    // Controller as keyboard and mouse, your own layout (padkeys.py): each button's key or click,
    // and what each stick does. Starts from a template.
    Loader {
        id: keysEditLoader
        active: false
        onLoaded: win.keysEdit = item
        sourceComponent: Component {
            KDialog {
                id: keysEdit
                objectName: "keysEdit"
                theme: win.theme
                heading: qsTr("My layout: controller as keyboard and mouse")
                headingIcon: "gamepad-2"
                width: Math.min(win.width - 60, 640)
                height: Math.min(win.height - 60, 760)
                property var info: ({})
                property var lay: ({ buttons: {} })
                function show() {
                    info = app.padKeysInfo()
                    const c = info.custom || {}
                    lay = c.buttons ? JSON.parse(JSON.stringify(c)) : JSON.parse(JSON.stringify(info.layouts.wasd))
                    open()
                }
                function put(name, v) {
                    const l = JSON.parse(JSON.stringify(lay))
                    if (["left", "right", "lt", "rt"].indexOf(name) !== -1) l[name] = v; else l.buttons[name] = v
                    lay = l
                    app.setSetting("pad_keys_custom", lay)
                }
                readonly property var names: ({ a: "A", b: "B", x: "X", y: "Y", lb: "LB", rb: "RB", lt: "LT", rt: "RT", back: qsTr("View / Select"),
                                                start: qsTr("Menu / Start"), ls: qsTr("Left stick click"), rs: qsTr("Right stick click"),
                                                up: qsTr("D-pad up"), down: qsTr("D-pad down"), left: qsTr("D-pad left"), right: qsTr("D-pad right") })
                contentItem: ColumnLayout {
                    spacing: 10
                    Text {
                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                        visible: keysEdit.info.available === false
                        text: qsTr("/dev/uinput is not writable here, so the layout cannot be used yet. Steam's udev rules (the steam-devices package) allow it.")
                        color: theme.error; font.pixelSize: 12
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 8
                        Text { height: 36; verticalAlignment: Text.AlignVCenter; text: qsTr("Start from"); color: theme.onSurfaceVariant; font.pixelSize: 13 }
                        Repeater {
                            model: keysEdit.info.templates || []
                            KButton { required property var modelData; theme: win.theme; text: modelData.name
                                      onClicked: { keysEdit.lay = JSON.parse(JSON.stringify(keysEdit.info.layouts[modelData.id])); app.setSetting("pad_keys_custom", keysEdit.lay) } }
                        }
                    }
                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentHeight: keyGrid.implicitHeight
                        ScrollBar.vertical: KScrollBar { }
                        GridLayout {
                            id: keyGrid
                            width: parent.width - 14
                            columns: 2; columnSpacing: 14; rowSpacing: 6
                            Repeater {
                                model: [{ id: "left", stick: true }, { id: "right", stick: true }].concat((keysEdit.info.order || []).map(n => ({ id: n })))
                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.columnSpan: 2
                                    Layout.fillWidth: true
                                    spacing: 10
                                    Row {
                                        Layout.preferredWidth: 200
                                        spacing: 8
                                        PadButton { visible: !modelData.stick && ["a", "b", "x", "y", "lb", "rb", "lt", "rt", "back", "start"].indexOf(modelData.id) !== -1
                                                    anchors.verticalCenter: parent.verticalCenter; button: modelData.id; style: pad.style; size: 24 }
                                        Text { anchors.verticalCenter: parent.verticalCenter; color: theme.onSurface; font.pixelSize: 13
                                               text: modelData.stick ? (modelData.id === "left" ? qsTr("Left stick") : qsTr("Right stick")) : (keysEdit.names[modelData.id] || modelData.id) }
                                    }
                                    KCombo {
                                        theme: win.theme; Layout.fillWidth: true
                                        readonly property string cur: modelData.stick || modelData.id === "lt" || modelData.id === "rt"
                                                                      ? (keysEdit.lay[modelData.id] || "") : ((keysEdit.lay.buttons || {})[modelData.id] || "")
                                        model: modelData.stick
                                               ? [{ label: qsTr("Nothing"), value: "" }, { label: "W A S D", value: "wasd" }, { label: qsTr("Arrow keys"), value: "arrows" },
                                                  { label: qsTr("Mouse"), value: "mouse" }, { label: qsTr("Scroll wheel"), value: "scroll" }]
                                               : (keysEdit.info.actions || []).map(a => ({ label: a || qsTr("Nothing"), value: a }))
                                        onCurChanged: select(cur)
                                        Component.onCompleted: select(cur)
                                        onActivated: keysEdit.put(modelData.id, currentValue)
                                    }
                                }
                            }
                        }
                    }
                    Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.outline; font.pixelSize: 12
                           text: qsTr("Pick My layout for a game under its Options (or in TV mode's game menu). Guide, Guide + A and Guide + Y stay Cornerplay's.") }
                }
            }
        }
    }

    // -------------------------------------------------------------------- collections
    // Which collections a game is in: one row per collection, tap to add or remove.
    Loader {
        id: collPickLoader
        active: false
        onLoaded: win.collPick = item
        sourceComponent: Component {
            KDialog {
                id: collPick
                theme: win.theme
                property string key: ""
                property var inList: []
                heading: qsTr("Collections")
                headingIcon: "bookmark"
                width: Math.min(win.width - 60, 420)
                function show(k, title) { key = k; heading = title; inList = app.game(k).collections || []; open() }
                Connections { target: app; function onCollectionsChanged() { if (collPick.opened) collPick.inList = app.game(collPick.key).collections || [] } }
                contentItem: ColumnLayout {
                    spacing: 8
                    Text {
                        visible: app.collections.length === 0
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: qsTr("No collections yet. Make one for the games you play together, a backlog, anything.")
                        color: theme.onSurfaceVariant; font.pixelSize: 13
                    }
                    Repeater {
                        model: app.collections
                        Rectangle {
                            required property string modelData
                            readonly property bool on: collPick.inList.indexOf(modelData) !== -1
                            Layout.fillWidth: true
                            height: 44; radius: 10
                            color: collRowHover.hovered ? theme.surfaceContainerHigh : "transparent"
                            Rectangle {
                                x: 12; anchors.verticalCenter: parent.verticalCenter
                                width: 20; height: 20; radius: 6
                                color: parent.on ? theme.primary : "transparent"
                                border.width: parent.on ? 0 : 2; border.color: theme.outline
                                Icon { anchors.centerIn: parent; visible: parent.parent.on; name: "check"; size: 14; color: theme.onPrimary }
                            }
                            Text { x: 44; anchors.verticalCenter: parent.verticalCenter; text: parent.modelData; color: theme.onSurface; font.pixelSize: 14 }
                            HoverHandler { id: collRowHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: app.setInCollection(collPick.key, parent.modelData, !parent.on) }
                        }
                    }
                    KButton {
                        theme: win.theme
                        Layout.fillWidth: true
                        text: qsTr("New collection")
                        iconName: "plus"
                        onClicked: { const k = collPick.key; collPick.close(); win.need(newCollLoader).ask(k) }
                    }
                }
            }
        }
    }
    Loader {
        id: smartNameLoader
        active: false
        onLoaded: win.smartName = item
        sourceComponent: Component {
            KDialog {
                id: smartName
                theme: win.theme
                heading: qsTr("Save these filters as a list")
                headingIcon: "filter"
                width: Math.min(win.width - 60, 440)
                function ask() { smartField.text = ""; open() }
                onOpened: smartField.forceActiveFocus()
                function save() { if (app.saveSmartList(smartField.text)) close() }
                contentItem: ColumnLayout {
                    spacing: 14
                    Text {
                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                        color: theme.onSurfaceVariant; font.pixelSize: 13
                        text: qsTr("The list sits in the sidebar and always shows the games these filters find, new ones included.")
                    }
                    KField {
                        id: smartField
                        theme: win.theme
                        Layout.fillWidth: true
                        placeholderText: qsTr("Name, e.g. Short and unplayed")
                        Keys.onReturnPressed: smartName.save()
                        Keys.onEnterPressed: smartName.save()
                    }
                    KButton { theme: win.theme; primary: true; Layout.fillWidth: true; text: qsTr("Save"); enabled: smartField.text.trim() !== ""; onClicked: smartName.save() }
                }
            }
        }
    }
    Loader {
        id: newCollLoader
        active: false
        onLoaded: win.newColl = item
        sourceComponent: Component {
            KDialog {
                id: newColl
                theme: win.theme
                property string addKey: ""   // a game to put in the new collection straight away
                heading: qsTr("New collection")
                headingIcon: "bookmark"
                width: Math.min(win.width - 60, 420)
                function ask(k) { addKey = k; collName.text = ""; open() }
                onOpened: collName.forceActiveFocus()
                function create() {
                    const made = app.createCollection(collName.text)
                    if (!made) { collName.text = ""; return }
                    if (addKey) app.setInCollection(addKey, made, true)
                    close()
                }
                contentItem: ColumnLayout {
                    spacing: 14
                    KField {
                        id: collName
                        theme: win.theme
                        Layout.fillWidth: true
                        placeholderText: qsTr("Name, e.g. Co-op nights")
                        Keys.onReturnPressed: newColl.create()
                        Keys.onEnterPressed: newColl.create()
                    }
                    KButton { theme: win.theme; primary: true; Layout.fillWidth: true; text: qsTr("Create"); enabled: collName.text.trim() !== ""; onClicked: newColl.create() }
                }
            }
        }
    }
    KDialog {
        id: removeColl
        theme: win.theme
        property string name: ""
        readonly property string shelfId: "c:" + name
        heading: name
        headingIcon: "bookmark"
        width: Math.min(win.width - 60, 420)
        contentItem: ColumnLayout {
            spacing: 14
            Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 13
                   text: qsTr("Its own background picture shows behind the library while you look at this collection.") }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                KButton { theme: win.theme; Layout.fillWidth: true; text: qsTr("Background picture…"); iconName: "folder-open"
                          onClicked: collBgFile.open() }
                KButton { theme: win.theme; visible: !!(app.settingsMap.shelf_backgrounds || {})[removeColl.shelfId]; text: qsTr("Clear")
                          onClicked: app.setShelfBackground(removeColl.shelfId, "") }
            }
            Rectangle { Layout.fillWidth: true; height: 1; color: theme.outlineVariant }
            Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 13
                   text: qsTr("Deleting it takes the collection away; the games stay in your library.") }
            KButton { theme: win.theme; danger: true; Layout.fillWidth: true; text: qsTr("Delete collection"); iconName: "trash-2"
                      onClicked: { app.deleteCollection(removeColl.name); removeColl.close() } }
        }
    }
    FileDialog {
        id: collBgFile
        title: qsTr("A background picture for this collection")
        nameFilters: [qsTr("Pictures (*.png *.jpg *.jpeg *.webp)")]
        onAccepted: app.setShelfBackground(removeColl.shelfId, selectedFile.toString())
    }
    FileDialog {
        id: bgFile
        title: qsTr("A background picture")
        nameFilters: [qsTr("Pictures (*.png *.jpg *.jpeg *.webp)")]
        onAccepted: app.setBackgroundPicture(selectedFile.toString())
    }

    // -------------------------------------------------------------------- DLC
    // Built the first time it is needed (win.need), then kept: most people never open it,
    // and every dialog built at start costs memory for the whole session.
    Loader {
        id: dlcLoader
        active: false
        onLoaded: win.dlc = item
        sourceComponent: Component {
            KDialog {
                id: dlc
                objectName: "dlc"
                theme: win.theme
                property string key: ""
                property var rows: []
                property string note: ""
                property bool loading: false
                property string error: ""
                // The copies these DLC go into: this game, and your copies of it on other stores.
                readonly property var copyKeys: {
                    const out = [key]
                    for (const r of rows) if (r.gameKey && out.indexOf(r.gameKey) === -1) out.push(r.gameKey)
                    return out
                }
                property int tick: 0        // bumped when a copy's job changes: re-reads who is busy
                readonly property var busyKeys: { tick; return copyKeys.filter(k => app.dlcBusy(k)) }
                readonly property bool busy: busyKeys.length > 0   // a DLC install runs or waits on one of them
                function copyOf(r) { return r.gameKey || key }
                function installRows(list) {
                    app.installDlcs(list.map(r => ({ key: copyOf(r), id: r.id })))
                    tick++
                }
                property string storeFilter: ""   // "" = every store
                property bool searching: false     // your own stores' lists are in; the others still coming
                // All stores: one row per DLC (the same DLC on several stores is one row with each store's
                // price); one store: that store's rows.
                readonly property var stores: {   // [{id, name, count}] in list order
                    const out = [], at = {}
                    for (const r of rows) {
                        if (!(r.store in at)) { at[r.store] = out.length; out.push({ id: r.store, name: r.storeName || r.store, count: 0 }) }
                        out[at[r.store]].count++
                    }
                    return out
                }
                readonly property var shown: storeFilter ? rows.filter(r => r.store === storeFilter) : rows.filter(r => r.primary !== false)
                heading: qsTr("DLC")
                headingIcon: "puzzle"
                width: Math.min(win.width - 60, 680)
                function show(k, title) {
                    key = k; rows = []; note = ""; error = ""; loading = true; storeFilter = ""; searching = false
                    dlcList.tallest = 0
                    heading = qsTr("DLC · ") + title
                    open()
                    app.loadDlcs(k)
                    app.dlcsSeen(k)
                }
                Connections {
                    target: app
                    function onDlcsReady(key, rows, note) {
                        if (key !== dlc.key) return
                        dlc.rows = rows; dlc.loading = false
                        // with rows the message is a note on the game's own store; without, it is why none came
                        if (rows.length) { dlc.note = note; dlc.error = "" } else { dlc.error = note; dlc.note = "" }
                        if (dlc.storeFilter && !rows.some(r => r.store === dlc.storeFilter)) dlc.storeFilter = ""
                    }
                    function onDlcsSearching(key, on) { if (key === dlc.key) dlc.searching = on }
                    function onGameChanged(key) {
                        // the DLC install finished: show the new state
                        if (dlc.copyKeys.indexOf(key) === -1) return
                        const was = dlc.busyKeys.indexOf(key) !== -1
                        dlc.tick++
                        // a DLC install on one of the copies finished: show the new state
                        if (was && !app.dlcBusy(key) && dlc.opened) app.loadDlcs(dlc.key, true)
                    }
                }
                contentItem: ColumnLayout {
                    spacing: 12
                    readonly property var counts: {
                        const c = { installed: 0, owned: 0, missing: 0, available: 0 }
                        for (const r of dlc.shown) c[r.status] = (c[r.status] || 0) + 1
                        return c
                    }
                    // Summary: how many, and what you have.
                    Text {
                        Layout.fillWidth: true
                        visible: dlc.rows.length > 0
                        color: theme.onSurfaceVariant
                        font.pixelSize: 13
                        text: {
                            const c = parent.counts, parts = [dlc.shown.length + " DLC"]
                            if (c.installed) parts.push(c.installed + " installed")
                            if (c.owned) parts.push(c.owned + qsTr(" owned, not installed"))
                            const elsewhere = dlc.shown.filter(r => (r.ownedOn || []).length).length
                            if (c.available - elsewhere > 0) parts.push((c.available - elsewhere) + qsTr(" to buy"))
                            if (elsewhere) parts.push(elsewhere + qsTr(" owned on another store"))
                            return parts.join("  ·  ")
                        }
                    }
                    // Which store's DLC to show, when more than one store sells some.
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        visible: dlc.stores.length > 1
                        Repeater {
                            model: [{ id: "", name: qsTr("All stores"), count: dlc.rows.filter(r => r.primary !== false).length }].concat(dlc.stores)
                            delegate: Chip2 {
                                required property var modelData
                                label: modelData.name + "  " + modelData.count
                                on: dlc.storeFilter === modelData.id
                                onPicked: dlc.storeFilter = modelData.id
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: dlc.loading || (dlc.rows.length === 0 && !dlc.searching)
                        color: theme.onSurfaceVariant
                        font.pixelSize: 13
                        wrapMode: Text.WordWrap
                        text: dlc.loading ? qsTr("Looking up DLC…") : (dlc.error || qsTr("No DLC found for this game."))
                    }
                    // While it loads: the shape of the list to come.
                    Repeater {
                        model: dlc.loading ? 3 : 0
                        RowLayout {
                            required property int index
                            Layout.fillWidth: true
                            spacing: 14
                            opacity: 1 - index * 0.25
                            Skeleton { theme: win.theme; Layout.preferredWidth: 128; Layout.preferredHeight: 60; radius: 8 }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                Skeleton { theme: win.theme; Layout.preferredWidth: 220 - index * 30; Layout.preferredHeight: 14; radius: 7 }
                                Skeleton { theme: win.theme; Layout.preferredWidth: 120; Layout.preferredHeight: 12; radius: 6 }
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: dlc.searching
                        color: theme.onSurfaceVariant
                        font.pixelSize: 12
                        font.italic: true
                        text: qsTr("Looking for this game's DLC on the other stores…")
                    }
                    // Install all owned DLC at once (GOG installs them together anyway).
                    KButton {
                        theme: win.theme
                        primary: true
                        iconName: "download"
                        visible: !dlc.busy && dlc.shown.filter(r => r.canInstall).length > 1
                        text: qsTr("Install all owned DLC")
                        onClicked: dlc.installRows(dlc.shown.filter(r => r.canInstall))
                    }
                    Text {
                        visible: dlc.busy
                        color: theme.primary
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        readonly property var g: { dlc.tick; return dlc.busyKeys.length ? app.game(dlc.busyKeys[0]) : ({}) }
                        text: qsTr("Installing DLC… ") + (g.key && g.key !== dlc.key ? qsTr("into your %1 copy ").arg(g.storeName) : "")
                              + (g.job === "dlc" && g.progress >= 0 ? Math.floor(g.progress) + "%" : g.job === "queued" ? qsTr("(waiting for the current download)") : "")
                    }
                    ListView {
                        id: dlcList
                        Layout.fillWidth: true
                        // as tall as the longest list shown since the window opened: switching stores
                        // doesn't make the window jump
                        property real tallest: 0
                        onContentHeightChanged: tallest = Math.max(tallest, contentHeight)
                        Layout.preferredHeight: Math.min(tallest, Math.max(240, win.height - 320))
                        visible: dlc.shown.length > 0
                        clip: true
                        spacing: 8
                        model: dlc.shown
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: KScrollBar { }
                        delegate: Rectangle {
                            id: dlcRow
                            required property var modelData
                            readonly property var info: ({
                                installed: { label: qsTr("Installed"), icon: "check" },
                                owned: { label: qsTr("Owned"), icon: "check" },
                                missing: { label: qsTr("Not installed"), icon: "" },
                                available: { label: qsTr("Not owned"), icon: "" } })[modelData.status] || { label: modelData.status, icon: "" }
                            readonly property bool have: modelData.status === "installed" || modelData.status === "owned"
                            // other stores' prices: only for DLC you don't have yet
                            readonly property var offers: !dlc.storeFilter && !have && (modelData.offers || []).length > 1 ? modelData.offers : []
                            readonly property var ownedOn: modelData.ownedOn || []
                            width: dlcList.width - 10
                            height: Math.max(76, dlcInfo.implicitHeight + 20)
                            radius: 12
                            color: theme.surfaceContainerHigh
                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 8
                                anchors.rightMargin: 12
                                spacing: 14
                                // The DLC's own art (wide), or a placeholder tile.
                                Rectangle {
                                    Layout.preferredWidth: 128
                                    Layout.preferredHeight: 60
                                    radius: 8
                                    color: theme.surfaceContainerHighest
                                    clip: true
                                    Icon { anchors.centerIn: parent; name: "puzzle"; size: 22; color: theme.outline; visible: dlcArt.status !== Image.Ready }
                                    Image {
                                        id: dlcArt
                                        anchors.fill: parent
                                        source: dlcRow.modelData.image || ""
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        sourceSize.width: 256
                                        // the game's own art standing in (no store had a picture): quieter
                                        opacity: status === Image.Ready ? (dlcRow.modelData.artFromGame ? 0.45 : dlcRow.modelData.status === "available" ? 0.7 : 1) : 0
                                        Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 200 } }
                                    }
                                    Rectangle {
                                        visible: !!dlcRow.modelData.artFromGame && dlcArt.status === Image.Ready
                                        anchors { right: parent.right; bottom: parent.bottom; margins: 5 }
                                        width: 22; height: 22; radius: 11
                                        color: Qt.alpha("black", 0.6)
                                        Icon { anchors.centerIn: parent; name: "puzzle"; size: 12; color: "white" }
                                    }
                                }
                                ColumnLayout {
                                    id: dlcInfo
                                    Layout.fillWidth: true
                                    spacing: 5
                                    Text {
                                        Layout.fillWidth: true
                                        text: dlcRow.modelData.title
                                        color: theme.onSurface
                                        font.pixelSize: 14
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }
                                    Row {
                                        spacing: 8
                                        Rectangle {
                                            readonly property bool have: dlcRow.modelData.status === "installed" || dlcRow.modelData.status === "owned"
                                            height: 22; radius: 11
                                            width: stRow.implicitWidth + 18
                                            color: have ? theme.primaryContainer : "transparent"
                                            border.width: have ? 0 : 1
                                            border.color: theme.outlineVariant
                                            Row {
                                                id: stRow
                                                anchors.centerIn: parent
                                                spacing: 5
                                                Icon { visible: dlcRow.info.icon !== ""; name: dlcRow.info.icon; size: 12; color: theme.onPrimaryContainer; anchors.verticalCenter: parent.verticalCenter }
                                                Text {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: dlcRow.info.label
                                                    font.pixelSize: 11
                                                    font.weight: Font.DemiBold
                                                    color: parent.parent.have ? theme.onPrimaryContainer : theme.onSurfaceVariant
                                                }
                                            }
                                        }
                                        Text {
                                            visible: dlc.stores.length > 1 && !!dlcRow.modelData.storeName && dlcRow.offers.length === 0
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: dlcRow.modelData.storeName || ""
                                            color: theme.primary
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                        }
                                        // Already yours on another store: don't buy it twice.
                                        Rectangle {
                                            visible: dlcRow.ownedOn.length > 0
                                            anchors.verticalCenter: parent.verticalCenter
                                            height: 22; radius: 11
                                            width: ownTxt.implicitWidth + 18
                                            color: Qt.alpha(theme.error, 0.16)
                                            Text { id: ownTxt; anchors.centerIn: parent; font.pixelSize: 11; font.weight: Font.DemiBold
                                                   color: theme.error; text: qsTr("Owned on ") + dlcRow.ownedOn.join(", ") }
                                        }
                                        Text {
                                            visible: !!dlcRow.modelData.price && dlcRow.offers.length === 0 && dlcRow.ownedOn.length === 0
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: dlcRow.modelData.price || ""
                                            color: theme.onSurfaceVariant
                                            font.pixelSize: 12
                                        }
                                    }
                                    // The same DLC on each store that sells it; the cheapest marked.
                                    Flow {
                                        Layout.fillWidth: true
                                        visible: dlcRow.offers.length > 0 && dlcRow.ownedOn.length === 0
                                        spacing: 6
                                        Repeater {
                                            model: dlcRow.offers
                                            delegate: Rectangle {
                                                required property var modelData
                                                readonly property bool have: modelData.status === "installed" || modelData.status === "owned"
                                                height: 22; radius: 11
                                                width: offTxt.implicitWidth + 16
                                                color: modelData.cheapest ? theme.primaryContainer : "transparent"
                                                border.width: modelData.cheapest ? 0 : 1
                                                border.color: theme.outlineVariant
                                                Text {
                                                    id: offTxt
                                                    anchors.centerIn: parent
                                                    font.pixelSize: 11
                                                    font.weight: parent.modelData.cheapest ? Font.DemiBold : Font.Normal
                                                    color: parent.modelData.cheapest ? theme.onPrimaryContainer : theme.onSurfaceVariant
                                                    text: parent.modelData.storeName + "  " + (parent.have ? qsTr("owned") : (parent.modelData.price || "—"))
                                                          + (parent.modelData.cheapest ? qsTr("  · cheapest") : "")
                                                }
                                                MouseArea { anchors.fill: parent; enabled: !!parent.modelData.url; cursorShape: Qt.PointingHandCursor
                                                            onClicked: app.openUrl(parent.modelData.url) }
                                            }
                                        }
                                    }
                                    // IsThereAnyDeal: the best deal on any shop it follows, and the lowest price ever.
                                    Text {
                                        Layout.fillWidth: true
                                        visible: !!dlcRow.modelData.deal && dlcRow.ownedOn.length === 0
                                        readonly property var d: dlcRow.modelData.deal || {}
                                        text: qsTr("Best deal: ") + (d.price || "") + qsTr(" at ") + (d.shop || "")
                                              + (d.cut ? " (-" + d.cut + "%)" : "") + (d.low ? qsTr("  ·  lowest ever ") + d.low : "")
                                        color: theme.primary
                                        font.pixelSize: 12
                                        elide: Text.ElideRight
                                        MouseArea { anchors.fill: parent; enabled: !!parent.d.url; cursorShape: Qt.PointingHandCursor
                                                    onClicked: app.openUrl(parent.d.url) }
                                    }
                                }
                                KButton {
                                    theme: win.theme
                                    implicitHeight: 34
                                    primary: true
                                    iconName: "download"
                                    visible: !!dlcRow.modelData.canInstall && !dlc.busy
                                    // a DLC of your copy on another store goes into that copy
                                    text: dlc.copyOf(dlcRow.modelData) !== dlc.key ? qsTr("Install (%1 copy)").arg(dlcRow.modelData.storeName) : qsTr("Install")
                                    onClicked: dlc.installRows([dlcRow.modelData])
                                }
                                KButton {
                                    theme: win.theme
                                    implicitHeight: 34
                                    iconName: "external-link"
                                    visible: !dlcRow.modelData.canInstall && !!dlcRow.modelData.url
                                    text: dlcRow.modelData.url.indexOf("steam://") === 0 ? qsTr("Open in Steam") : qsTr("Store page")
                                    onClicked: app.openUrl(dlcRow.modelData.url)
                                }
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: dlc.note !== "" && dlc.rows.length > 0
                        wrapMode: Text.WordWrap
                        color: theme.outline
                        font.pixelSize: 12
                        text: dlc.note
                    }
                    // Steam does not say which of its DLC you own until you sign in to Steam here.
                    Text {
                        Layout.fillWidth: true
                        visible: dlc.rows.some(r => r.store === "steam" && r.status === "missing")
                        wrapMode: Text.WordWrap
                        color: theme.primary
                        font.pixelSize: 12
                        font.underline: steamHint.hovered
                        text: qsTr("Sign in to Steam to see which of its DLC you own")
                        HoverHandler { id: steamHint; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: { dlc.close(); app.steamWebLink() } }
                    }
                }
            }
        }
    }

    // -------------------------------------------------------------------- accounts
    KDialog {
        id: accounts
        objectName: "accounts"
        theme: win.theme
        heading: qsTr("Accounts")
        headingIcon: "user-round"
        width: Math.min(win.width - 60, 620)
        contentItem: ColumnLayout {
            spacing: 10
            Repeater {
                model: app.storesInfo.filter(s => s.inAccounts)
                Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    height: Math.max(78, accountRow.implicitHeight + 34)
                    radius: 14
                    color: theme.surfaceContainerHigh
                    border.width: 1
                    border.color: modelData.loggedIn ? Qt.alpha(modelData.color, 0.45) : theme.outlineVariant
                    RowLayout {
                        id: accountRow
                        anchors.fill: parent
                        anchors.leftMargin: 14; anchors.rightMargin: 12
                        spacing: 14
                        // The store's logo on a soft tile of its colour.
                        Rectangle {
                            Layout.preferredWidth: 48; Layout.preferredHeight: 48
                            radius: 12
                            color: Qt.alpha(modelData.color, 0.16)
                            StoreIcon { anchors.centerIn: parent; size: 28; store: modelData.id; color: modelData.color }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            Text { text: modelData.name; color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold }
                            Row {
                                spacing: 7
                                Layout.fillWidth: true
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 8; height: 8; radius: 4
                                    color: modelData.problem || (modelData.loggedIn && app.signins[modelData.id] === "expired") ? theme.error
                                           : modelData.loggedIn ? "#6fd08c" : theme.outline
                                }
                                Text {
                                    width: parent.parent.width - 15
                                    elide: Text.ElideRight
                                    font.pixelSize: 12
                                    color: modelData.problem ? theme.error : theme.onSurfaceVariant
                                text: modelData.problem ? modelData.problem
                                      // keepalive.py found the session ran out: say so before Play does
                                      : modelData.loggedIn && app.signins[modelData.id] === "expired" ? qsTr("Signed out by %1: sign in again").arg(modelData.name)
                                      : modelData.loggedIn ? ("Connected" + (modelData.account ? " · " + modelData.account : ""))
                                      : modelData.id === "battlenet" ? qsTr("Install the Battle.net app from the library, or link your Blizzard account to list your games")
                                      : modelData.id === "xbox" ? (app.onWindows ? qsTr("Connect opens the Xbox app; games it installs show up here")
                                                                                 : qsTr("Connect installs Nexus Launcher (unofficial) to sign in"))
                                      : qsTr("Not connected")
                                }
                            }
                            // Steam: every owned game (and Steam Family's) needs the account itself: a sign-in
                            // in Cornerplay, or a Web API key. Without either, only installed games are listed.
                            Text {
                                Layout.fillWidth: true
                                visible: modelData.id === "steam" && modelData.loggedIn
                                wrapMode: Text.WordWrap
                                font.pixelSize: 11
                                color: theme.outline
                                linkColor: theme.primary
                                text: app.steamWebLinked
                                      ? qsTr("All your games and Steam Family's, from your Steam account%1. ").arg(app.steamWebAccount ? " (" + app.steamWebAccount + ")" : "")
                                        + "<a href=\"out\">" + qsTr("Sign out") + "</a>"
                                      : app.settingsMap.steam_api_key
                                      ? qsTr("All your games, through your Web API key. For Steam Family's games too, ")
                                        + "<a href=\"in\">" + qsTr("sign in to Steam") + "</a>."
                                      : qsTr("Showing the games installed on this PC. For every game on your account, ")
                                        + "<a href=\"in\">" + qsTr("sign in to Steam") + "</a>" + qsTr(" or ")
                                        + "<a href=\"key\">" + qsTr("add a Steam Web API key") + "</a>."
                                onLinkActivated: link => {
                                    if (link === "in") app.steamWebLink()
                                    else if (link === "out") app.steamWebUnlink()
                                    else { accounts.close(); prefs.tab = 3; prefs.open() }
                                }
                                HoverHandler { cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
                            }
                        }
                        KButton {
                            theme: win.theme
                            visible: modelData.id === "battlenet" && typeof webLogin !== "undefined" && webLogin
                            text: app.blizzardLinked ? qsTr("Unlink account") : qsTr("Link account")
                            iconName: app.blizzardLinked ? "log-out" : "log-in"
                            onClicked: app.blizzardLinked ? app.blizzardUnlink() : app.blizzardLink()
                        }
                        KButton {
                            theme: win.theme
                            visible: modelData.loginKind === "paste" && modelData.loggedIn
                            text: qsTr("Sign out")
                            iconName: "log-out"
                            onClicked: app.logout(modelData.id)
                        }
                        KButton {
                            theme: win.theme
                            primary: !modelData.loggedIn
                            visible: !(modelData.loginKind === "paste" && modelData.loggedIn)
                            enabled: modelData.id === "gog" || !modelData.problem
                            // Xbox before it is set up: Connect installs Nexus Launcher (Linux) first.
                            text: modelData.id === "xbox" && !modelData.loggedIn ? qsTr("Connect")
                                  : modelData.loginKind === "external" ? qsTr("Open") : qsTr("Sign in")
                            iconName: modelData.id === "xbox" && !modelData.loggedIn ? "log-in"
                                      : modelData.loginKind === "external" ? "external-link" : "log-in"
                            onClicked: app.loginBegin(modelData.id)
                        }
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: 4
                wrapMode: Text.WordWrap
                color: theme.outline
                font.pixelSize: 12
                text: qsTr("Sign-ins happen in your browser or in the store's own client. Cornerplay never sees your passwords; it only keeps the session tokens the stores hand back.")
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    color: theme.outline
                    font.pixelSize: 12
                    text: app.settingsMap.keep_signed_in
                          ? qsTr("Cornerplay renews these sign-ins in the background every few hours, so a game never stops to ask for one.")
                          : qsTr("Background renewal of sign-ins is off (Settings > Games).")
                }
                KButton { theme: win.theme; text: qsTr("Check now"); iconName: "refresh-cw"; onClicked: app.refreshSignins() }
            }
        }
    }

    // -------------------------------------------------------------------- paste-code sign-in
    KDialog {
        id: login
        theme: win.theme
        property string store: ""
        property string url: ""
        property string prompt: ""
        property string error: ""
        property bool busy: false
        heading: qsTr("Sign in to ") + (win.storeInfo(store).name || "")
        width: Math.min(win.width - 60, 560)
        closePolicy: Popup.CloseOnEscape
        function submit() {
            if (!code.text.trim() || busy) return
            busy = true; error = ""
            app.loginFinish(store, code.text)
        }
        contentItem: ColumnLayout {
            spacing: 14
            Text {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                color: theme.onSurfaceVariant
                font.pixelSize: 13
                lineHeight: 1.25
                text: login.prompt
            }
            RowLayout {
                spacing: 10
                KButton { theme: win.theme; iconName: "external-link"; text: qsTr("Open login page again"); onClicked: app.openUrl(login.url) }
                KButton { theme: win.theme; text: qsTr("Copy link"); onClicked: { app.copy(login.url); toasts.append({ message: qsTr("Link copied") }) } }
            }
            KField {
                id: code
                theme: win.theme
                Layout.fillWidth: true
                placeholderText: qsTr("Paste here")
                onAccepted: login.submit()
            }
            Text {
                Layout.fillWidth: true
                visible: login.error !== ""
                wrapMode: Text.WordWrap
                color: theme.error
                font.pixelSize: 12
                text: login.error
            }
            KButton {
                theme: win.theme
                primary: true
                Layout.alignment: Qt.AlignRight
                enabled: code.text.trim() !== "" && !login.busy
                text: login.busy ? qsTr("Checking…") : qsTr("Finish sign-in")
                onClicked: login.submit()
            }
        }
    }

    // -------------------------------------------------------------------- settings
    // One setting, as a card: name, the control, and an optional hint underneath.
    component Row2: Rectangle {
        id: r2
        readonly property var theme: app.theme
        property string label
        property string hint: ""
        property bool linuxOnly: false  // hidden on Windows (Proton, gamescope, GameMode...)
        default property alias body: slot.data
        readonly property bool hit: prefs.query !== "" && (label + " " + hint).toLowerCase().indexOf(prefs.query) !== -1
        // Set once it is built, so a row's own `visible:` (shown when a tool is there) cannot undo it.
        Component.onCompleted: if (linuxOnly && app.onWindows) visible = false
        Layout.fillWidth: true
        implicitHeight: r2col.implicitHeight + 32
        radius: win.slate ? 8 : 16
        color: theme.surfaceContainerHigh
        // A faint hairline so the cards read as soft, separate pieces; the search hit stays bold.
        border.width: hit ? 2 : 1; border.color: hit ? theme.primary : Qt.alpha(theme.onSurface, 0.06)
        ColumnLayout {
            id: r2col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
            spacing: 8
            Text { visible: r2.label !== ""; text: r2.label; color: r2.theme.onSurface; font.pixelSize: 13; font.weight: Font.DemiBold
                   // Slate: the same tracked label as Home's sections
                   font.capitalization: win.slate ? Font.AllUppercase : Font.MixedCase
                   font.letterSpacing: win.slate ? 1.6 : 0
                   font.family: win.slate ? app.titleFamily : Qt.application.font.family }
            ColumnLayout { id: slot; Layout.fillWidth: true }
            Text {
                visible: r2.hint !== ""
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: r2.hint
                color: r2.theme.outline
                font.pixelSize: 12
                lineHeight: 1.15
                linkColor: r2.theme.primary
                onLinkActivated: link => app.openUrl(link)
            }
        }
    }
    // An on/off setting, as a card row.
    component Toggle: Rectangle {
        id: tg
        readonly property var theme: app.theme
        property string label
        property string settingKey
        property var act: null  // set: called with the new state instead of saving settingKey
        property var state: undefined  // set: shown instead of the setting (with act)
        readonly property bool hit: prefs.query !== "" && label.toLowerCase().indexOf(prefs.query) !== -1
        property bool linuxOnly: win.linuxOnlySettings[settingKey] === true  // hidden on Windows
        Component.onCompleted: if (linuxOnly && app.onWindows) visible = false  // wins over the row's own visible:
        Layout.fillWidth: true
        implicitHeight: Math.max(50, tgText.implicitHeight + 26)  // a long label wraps instead of losing its end
        radius: 16
        color: theme.surfaceContainerHigh
        border.width: hit ? 2 : 1; border.color: hit ? theme.primary : Qt.alpha(theme.onSurface, 0.06)
        Text {
            id: tgText
            anchors { left: parent.left; leftMargin: 14; right: sw.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
            text: tg.label; color: tg.theme.onSurface; font.pixelSize: 13
            wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight
        }
        Switch {
            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            id: sw
            checked: tg.state !== undefined ? tg.state === true : app.settingsMap[tg.settingKey] === true
            onToggled: tg.act ? tg.act(checked) : app.setSetting(tg.settingKey, checked)
            indicator: Rectangle {
                implicitWidth: 40; implicitHeight: 22; radius: 11
                y: parent.height / 2 - height / 2
                color: sw.checked ? theme.primary : theme.surfaceContainerHighest
                Rectangle {
                    x: sw.checked ? parent.width - width - 3 : 3
                    y: 3; width: 16; height: 16; radius: 8
                    color: sw.checked ? theme.onPrimary : theme.outline
                }
            }
        }
    }
    // A round icon button for the screenshot viewer.
    component Round: Rectangle {
        id: rb
        property string icon
        signal tapped()
        // Screen readers: a button, named by its icon unless the place that uses it says better (Accessible.name).
        Accessible.role: Accessible.Button
        Accessible.name: icon.replace(/-/g, " ")
        Accessible.focusable: true
        Accessible.onPressAction: tapped()
        width: 48; height: 48; radius: 24
        color: rbHover.hovered ? Qt.alpha("white", 0.22) : Qt.alpha("white", 0.12)
        Icon { anchors.centerIn: parent; name: rb.icon; size: 22; color: "white" }
        HoverHandler { id: rbHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: rb.tapped() }
    }

    // A small rounded label: optional store logo, text, optional accent colour.
    // One row of a small menu.
    component MenuRow: Rectangle {
        id: mr
        property string icon
        property string text
        property bool danger: false
        signal picked()
        // Screen readers: a menu entry.
        Accessible.role: Accessible.MenuItem
        Accessible.name: text
        Accessible.focusable: true
        Accessible.onPressAction: picked()
        width: parent ? parent.width : 220; height: 38; radius: 8
        color: mrHover.hovered ? (mr.danger ? Qt.alpha(app.theme.error, 0.16) : app.theme.surfaceContainerHighest) : "transparent"
        Icon { x: 12; anchors.verticalCenter: parent.verticalCenter; name: mr.icon; size: 16; color: mr.danger ? app.theme.error : app.theme.onSurfaceVariant }
        Text { x: 40; anchors.verticalCenter: parent.verticalCenter; text: mr.text; font.pixelSize: 13; color: mr.danger ? app.theme.error : app.theme.onSurface }
        HoverHandler { id: mrHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: mr.picked() }
    }

    // A quiet top-bar button: icon + label, a count badge, an "on" state.
    component TopButton: Rectangle {
        id: tb
        property string icon
        property string label
        property string tip: ""      // icon-only buttons: the name shows on hover
        property int badge: 0
        property bool on: false
        signal picked()
        Accessible.role: Accessible.Button
        Accessible.focusable: true
        Accessible.onPressAction: picked()
        implicitWidth: tb.label ? tbRow.implicitWidth + 24 : Math.max(38, tbRow.implicitWidth + 22); implicitHeight: 38; radius: 10
        ToolTip.visible: tb.tip !== "" && tbHover.hovered
        ToolTip.text: tb.tip
        ToolTip.delay: 500
        Accessible.name: tb.label || tb.tip
        color: on ? app.theme.primaryContainer : tbHover.hovered ? app.theme.surfaceContainerHigh : "transparent"
        Row {
            id: tbRow
            anchors.centerIn: parent
            spacing: 7
            Item {  // Slate: the icon on a coloured tile, like the sidebar's
                anchors.verticalCenter: parent.verticalCenter
                width: win.slate ? 24 : 16; height: width
                Rectangle { anchors.fill: parent; visible: win.slate; radius: 7; color: win.navColour(tb.icon) }
                Icon { anchors.centerIn: parent; name: tb.icon; size: win.slate ? 14 : 16
                       color: win.slate ? "white" : tb.on ? app.theme.onPrimaryContainer : app.theme.onSurfaceVariant }
            }
            Text { visible: tb.label !== ""; anchors.verticalCenter: parent.verticalCenter; text: tb.label; font.pixelSize: 13; color: tb.on ? app.theme.onPrimaryContainer : app.theme.onSurface }
            Rectangle { visible: tb.badge > 0; anchors.verticalCenter: parent.verticalCenter; width: 18; height: 18; radius: 9; color: app.theme.primary
                        Text { anchors.centerIn: parent; text: tb.badge; color: app.theme.onPrimary; font.pixelSize: 10; font.weight: Font.Bold } }
        }
        HoverHandler { id: tbHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: tb.picked() }
    }

    // A filter chip (on / off).
    component Chip2: Rectangle {
        id: c2
        property string label
        property string icon: ""
        property bool on: false
        signal picked()
        // Screen readers: a toggle button, pressed while on.
        Accessible.role: Accessible.Button
        Accessible.name: label
        Accessible.checkable: true
        Accessible.checked: on
        Accessible.focusable: true
        Accessible.onPressAction: picked()
        height: 30; radius: 15
        width: c2row.implicitWidth + 24
        color: on ? app.theme.primaryContainer : c2Hover.hovered ? app.theme.surfaceContainerHigh : "transparent"
        border.width: on ? 0 : 1; border.color: app.theme.outlineVariant
        Row {
            id: c2row
            anchors.centerIn: parent
            spacing: 6
            Icon { visible: c2.icon !== ""; anchors.verticalCenter: parent.verticalCenter; name: c2.icon; size: 13
                   color: c2.on ? app.theme.onPrimaryContainer : app.theme.onSurfaceVariant }
            Text { anchors.verticalCenter: parent.verticalCenter; text: c2.label; font.pixelSize: 12
                   color: c2.on ? app.theme.onPrimaryContainer : app.theme.onSurfaceVariant }
        }
        HoverHandler { id: c2Hover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: c2.picked() }
    }

    // A home section's title: click to fold it away; arrows on hover move it up or down.
    // Achievements as a ring: how many of them, filled in gold once all are done.
    component AchRing: Item {
        id: ar
        property int done: 0
        property int total: 0
        property int size: 40
        implicitWidth: size; implicitHeight: size
        Canvas {
            anchors.fill: parent
            property real p: ar.total > 0 ? ar.done / ar.total : 0
            onPChanged: requestPaint()
            onPaint: {
                const x = getContext("2d"), c = width / 2; x.reset(); x.lineWidth = Math.max(3, width * 0.1); x.lineCap = "round"
                x.strokeStyle = Qt.alpha(app.theme.onSurface, 0.15); x.beginPath(); x.arc(c, c, c - x.lineWidth, 0, Math.PI * 2); x.stroke()
                if (p > 0) { x.strokeStyle = p >= 1 ? "#f2c230" : app.theme.primary; x.beginPath(); x.arc(c, c, c - x.lineWidth, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * p); x.stroke() }
            }
        }
        Text { anchors.centerIn: parent; text: Math.round(ar.total > 0 ? ar.done / ar.total * 100 : 0) + "%"; color: app.theme.onSurface
               font.pixelSize: Math.max(9, Math.round(ar.size * 0.26)); font.weight: Font.Bold }
    }
    component SectionHead: RowLayout {
        id: sh
        property string sid
        property string title
        property string icon: ""
        property string extra: ""
        property string folded: ""  // shown next to the title while the section is folded away ("4 games")
        signal extraPicked()
        // Screen readers: the heading folds and unfolds its section (pressed).
        Accessible.role: Accessible.Button
        Accessible.name: title
        Accessible.focusable: true
        Accessible.onPressAction: win.toggleHome(sid)
        width: parent ? parent.width : 0
        spacing: 8
        Icon { visible: sh.icon !== ""; name: sh.icon; size: 15; color: app.theme.primary }
        Text { text: sh.title; color: app.theme.onSurface
               // Slate: a small tracked-out label in the heading font, the same on every shelf.
               font.pixelSize: win.slate ? 14 : win.bigTitles ? 22 : 15
               font.weight: win.slate ? Font.DemiBold : win.bigTitles ? Font.Bold : Font.DemiBold
               font.capitalization: win.slate ? Font.AllUppercase : Font.MixedCase
               font.letterSpacing: win.slate ? 2 : 0
               font.family: win.slate || win.bigTitles ? app.titleFamily : Qt.application.font.family }
        Text { visible: sh.folded !== "" && win.homeFolded(sh.sid); text: "\u00B7  " + sh.folded; color: app.theme.outline; font.pixelSize: 13 }
        Icon { name: win.homeFolded(sh.sid) ? "chevron-right" : "chevron-down"; size: 14; color: app.theme.outline }
        Item { Layout.fillWidth: true }
        Text {  // an extra, quiet action
            visible: sh.extra !== "" && shHover.hovered
            text: sh.extra; color: app.theme.primary; font.pixelSize: 12
            TapHandler { onTapped: sh.extraPicked() }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
        }
        HoverHandler { id: shHover }
        TapHandler { onTapped: win.toggleHome(sh.sid) }
    }

    component Pill: Rectangle {
        id: pill
        readonly property var theme: app.theme
        property string label: ""
        property string store: ""
        property string dot: ""
        property bool accent: false
        height: 28
        radius: win.slate ? 6 : 14
        width: pillRow.implicitWidth + 24
        color: accent ? Qt.alpha(theme.primary, 0.18) : Qt.alpha(theme.surfaceContainerHighest, 0.9)
        border.width: accent ? 1 : 0
        border.color: Qt.alpha(theme.primary, 0.6)
        Row {
            id: pillRow
            anchors.centerIn: parent
            spacing: 7
            Rectangle {
                visible: pill.store === "" && pill.dot !== ""
                anchors.verticalCenter: parent.verticalCenter
                width: 9; height: 9; radius: 5
                color: pill.dot || "transparent"
            }
            StoreIcon {
                visible: pill.store !== ""
                anchors.verticalCenter: parent.verticalCenter
                size: 14; store: pill.store; color: pill.dot || "white"
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: pill.label
                color: theme.onSurface
                font.pixelSize: 12
                font.weight: pill.accent ? Font.DemiBold : Font.Normal
            }
        }
    }

    component Chip: Rectangle {
        id: chip
        readonly property var theme: app.theme
        property string label
        property bool active: false
        property string dot: ""
        property string store: ""
        property string icon: ""
        signal picked()
        implicitWidth: chipText.implicitWidth + (dot || icon ? 42 : 26)
        implicitHeight: 32
        radius: win.slate ? 8 : 16
        color: active ? theme.primaryContainer : chipHover.hovered ? theme.surfaceContainerHighest : theme.surfaceContainerHigh
        border.width: 1
        border.color: active ? theme.primary : theme.outlineVariant
        StoreIcon { visible: chip.dot !== ""; x: 11; anchors.verticalCenter: parent.verticalCenter; size: 14; store: chip.store; color: chip.dot || "transparent" }
        Icon {
            visible: chip.dot === "" && chip.icon !== ""
            x: 12; anchors.verticalCenter: parent.verticalCenter
            name: chip.icon; size: 15
            color: chip.active ? theme.onPrimaryContainer : theme.onSurfaceVariant
        }
        Text {
            id: chipText
            x: chip.dot || chip.icon ? 31 : 13
            anchors.verticalCenter: parent.verticalCenter
            text: chip.label
            color: chip.active ? theme.onPrimaryContainer : theme.onSurface
            font.pixelSize: 13
        }
        HoverHandler { id: chipHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: chip.picked() }
    }

    KDialog {
        id: prefs
        objectName: "prefs"
        theme: win.theme
        heading: qsTr("Settings")
        headingIcon: "sliders-horizontal"
        width: Math.min(win.width - 60, 720)  // room for the five tabs on one line, in Romanian too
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
            Shortcut { sequences: ["Ctrl+Tab", "Ctrl+PgDown"]; enabled: prefs.visible; onActivated: prefs.tab = (prefs.tab + 1) % 5 }
            Shortcut { sequences: ["Ctrl+Shift+Tab", "Ctrl+Backtab", "Ctrl+PgUp"]; enabled: prefs.visible; onActivated: prefs.tab = (prefs.tab + 4) % 5 }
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
                    model: [{ name: qsTr("Appearance"), icon: "eye" }, { name: app.onWindows ? qsTr("Games") : qsTr("Games & Proton"), icon: "gamepad-2" },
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
                Layout.preferredHeight: Math.min(pageHeight, win.height - 220)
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
                                    Chip { label: qsTr("Save look…"); icon: "download"; onPicked: lookSave.open() }
                                    Chip { label: qsTr("Load look…"); icon: "folder-open"; onPicked: lookLoad.open() }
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
                            Row2 {
                                label: qsTr("Background")
                                hint: qsTr("Behind the library. A collection can have its own picture too (the \u00D7 next to it in the sidebar).")
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Chip { label: qsTr("Plain"); active: !app.settingsMap.bg_mode; onPicked: app.setSetting("bg_mode", "") }
                                    Chip { label: qsTr("Moving gradient"); active: app.settingsMap.bg_mode === "gradient"; onPicked: app.setSetting("bg_mode", "gradient") }
                                    Chip { label: qsTr("Last played game"); active: app.settingsMap.bg_mode === "game"; onPicked: app.setSetting("bg_mode", "game") }
                                    Chip { label: qsTr("Picture…"); active: app.settingsMap.bg_mode === "picture"; onPicked: bgFile.open() }
                                }
                            }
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
                            Toggle { label: qsTr("Seasonal touches: snow in winter, leaves in autumn and Halloween, petals in spring, and the accent leaning toward the season"); settingKey: "seasonal" }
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
                            Row2 {
                                label: qsTr("Cover size")
                                KSlider {
                                    theme: win.theme; Layout.fillWidth: true; unit: " px"
                                    from: 130; to: 320; stepSize: 2
                                    value: app.settingsMap.card_size
                                    onMoved: app.setSetting("card_size", value)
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
                                label: qsTr("Cover shadows")
                                KCombo {
                                    theme: win.theme; Layout.fillWidth: true
                                    model: [{ label: qsTr("None (flat)"), value: "none" }, { label: qsTr("Soft"), value: "soft" }, { label: qsTr("Deep"), value: "deep" }]
                                    Component.onCompleted: select(app.settingsMap.card_shadow || "none")
                                    onActivated: app.setSetting("card_shadow", currentValue)
                                }
                            }
                            Toggle { visible: app.settingsMap.theme_mode === "ryoku"; label: qsTr("Show the wallpaper behind Cornerplay (blurred)"); settingKey: "wallpaper_backdrop" }
                            Toggle { label: qsTr("Play a game's trailer inside its cover while pointed at"); settingKey: "hover_trailers" }
                            Toggle { label: qsTr("Animated covers: the covers on screen move, when SteamGridDB has animated art for them (needs its key, under Advanced)"); settingKey: "desk_animated" }
                            Toggle { label: qsTr("Warmer colours in the evening and at night"); settingKey: "evening_warmth" }
                            Toggle { label: qsTr("TV mode: covers reflected on the shelf"); settingKey: "tv_reflection" }
                            Toggle { label: qsTr("A card with the game's details when the pointer rests on a cover"); settingKey: "hover_preview" }
                            Toggle { label: qsTr("Covers tilt toward the pointer"); settingKey: "card_tilt" }
                            Text { text: qsTr("Look"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 8 }
                            KButton {
                                theme: win.theme
                                iconName: "eye"
                                text: qsTr("Try them one by one")
                                onClicked: { prefs.close(); lookTour.start("settings") }
                            }
                            Toggle { label: qsTr("The game's colour: a soft glow behind the library and coloured shadows under covers"); settingKey: "look_ambient" }
                            Toggle { label: qsTr("Frosted glass: the sidebar over the last game's art"); settingKey: "look_glass" }
                            Toggle { label: qsTr("Showcase banner: taller, drifting, turns between your last three games"); settingKey: "look_showcase" }
                            Toggle { label: qsTr("Rich covers: title and time played under them, grey until pointed at when not installed"); settingKey: "look_rich" }
                            Toggle { label: qsTr("Big titles and a greeting"); settingKey: "look_titles" }
                            Toggle { label: qsTr("Motion: covers come in one after another"); settingKey: "look_motion" }
                            Toggle { label: qsTr("Game page: tall drifting art in the game's colour"); settingKey: "look_page" }
                            Toggle { label: qsTr("Home as rows: Continue, Ready to play, Recently added, Not played yet"); settingKey: "look_shelves" }
                            Toggle { label: qsTr("Big Continue playing cards, with hours and achievements"); settingKey: "look_wide" }
                            Toggle { label: qsTr("Floating search with quick filters"); settingKey: "look_search" }
                            Toggle { label: qsTr("Sidebar in the game's colour"); settingKey: "look_sidebar" }
                            Toggle { label: qsTr("Covers open up into a wide card with art, trailer and Play"); settingKey: "look_expand" }
                            Toggle { label: qsTr("Covers shimmer while their art loads"); settingKey: "look_skeleton" }
                            Toggle { label: qsTr("Play turns into a ring while the game starts"); settingKey: "look_playring" }
                            Toggle { label: qsTr("Aurora: three colours from the game's cover drift behind the library"); settingKey: "look_aurora" }
                            Toggle { label: qsTr("Cover glow: the cover you point at glows in its own colours"); settingKey: "look_coverglow" }
                            Toggle { label: qsTr("Welcome back: Home says which game you were in, when and how far"); settingKey: "look_welcome" }
                            Toggle { label: qsTr("Game page: section tabs, a header that stays, achievements as a ring"); settingKey: "look_pagetabs" }
                            Toggle { label: qsTr("The window as art: the game under the pointer fills the whole window"); settingKey: "look_fullart" }
                            Toggle { label: qsTr("Island: a pill at the top for the download, the game running, or the time"); settingKey: "look_island" }
                            Toggle { label: qsTr("TV mode: start-up animation and chime"); settingKey: "tv_intro" }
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
                            Toggle { label: qsTr("Cornerplay draws its own title bar, in its colours (the same on every desktop)"); settingKey: "own_titlebar" }
                            Toggle { label: qsTr("Show the store on a cover when pointed at"); settingKey: "show_badges" }
                            Toggle { label: qsTr("Always show game titles"); settingKey: "show_titles" }
                            Toggle { label: qsTr("Dim games that are not installed"); settingKey: "dim_uninstalled" }
                        Toggle { visible: typeof canPlayVideo !== "undefined" && canPlayVideo; label: qsTr("TV mode: play the focused game's trailer (muted)"); settingKey: "tv_trailers" }
                        Toggle { label: qsTr("TV mode: animated covers and banners (SteamGridDB key needed; only when plugged in)"); settingKey: "tv_animated" }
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
                        Toggle { label: qsTr("TV mode: the controller buzzes lightly when moving and choosing"); settingKey: "tv_rumble" }
                        Toggle { visible: typeof canPlayVideo !== "undefined" && canPlayVideo; label: qsTr("TV mode: calm background music (quiet during trailers and games)"); settingKey: "tv_music" }
                        Toggle { label: qsTr("TV mode: ask \"Who's playing?\" at start (when several people use this PC)"); settingKey: "tv_who" }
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
                        Toggle { label: qsTr("Phone remote and web library on your home network (a code keeps others out)"); settingKey: "phone_remote" }
                        Text {
                            visible: !!app.remoteInfo.on || !!app.remoteInfo.error
                            Layout.fillWidth: true; wrapMode: Text.WordWrap; font.pixelSize: 12
                            color: app.remoteInfo.error ? theme.error : theme.onSurfaceVariant
                            text: app.remoteInfo.error || qsTr("On a phone or another PC: %1  ·  code %2  (the web library is at %1web)").arg(app.remoteInfo.url).arg(app.remoteInfo.code)
                        }
                        // A login session (loginsession.py): one password to add or remove.
                        Toggle { visible: app.sessionAvailable || app.sessionInstalled
                                 label: qsTr("\"Cornerplay (TV)\" at the login screen: straight into TV mode, like a console (asks for your password)")
                                 state: app.sessionInstalled
                                 act: on => app.setLoginSession(on) }
                        // Which screen TV mode opens on (tvscreen.py): the TV when one is plugged in.
                        Row2 {
                            label: qsTr("Screen for TV mode")
                            hint: qsTr("Automatic: a TV or monitor plugged in next to this PC's own screen, at its best resolution and refresh rate on Hyprland; everything goes back when you leave TV mode.")
                            KCombo {
                                theme: win.theme
                                Layout.preferredWidth: 260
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
                        Toggle { label: qsTr("Show the ProtonDB rating on a cover when pointed at"); settingKey: "show_protondb" }
                        Row2 {
                            label: qsTr("Retro games (ROM folders)")
                            hint: (app.settingsMap.rom_dirs || []).length
                                  ? (app.settingsMap.rom_dirs || []).join("  ·  ") + (app.retroProblem ? "  —  " + app.retroProblem : "")
                                  : qsTr("Add a folder with ROMs (a folder per system works best: snes, psx, gba ...). They play in RetroArch, with box art, playtime and TV mode.")
                            RowLayout {
                                spacing: 8
                                KButton { theme: win.theme; iconName: "folder-open"; text: qsTr("Add folder"); onClicked: romDest.open() }
                                KButton { theme: win.theme; text: qsTr("Clear"); visible: (app.settingsMap.rom_dirs || []).length > 0
                                          onClicked: { app.setSetting("rom_dirs", []); app.refresh("retro") } }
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
                        }

                        // ---- Games & Proton
                        ColumnLayout {
                            spacing: 16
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
                            Toggle { label: qsTr("MangoHud overlay"); settingKey: "mangohud" }
                            Toggle { label: qsTr("Feral GameMode"); settingKey: "gamemode" }
                            Toggle { label: qsTr("FPS counter in games"); settingKey: "show_fps" }
                            Toggle { label: qsTr("Performance overlay levels in quick access (off / FPS / basic / full, while playing)"); settingKey: "hud_levels" }
                            // Linux extras: NTSYNC, the graphics card on two-card PCs, safety copies on btrfs.
                            Toggle { visible: app.ntsyncAvailable; label: qsTr("NTSYNC for Proton games (smoother; the kernel has it)"); settingKey: "ntsync" }
                            Toggle { visible: app.fastCores !== ""; label: qsTr("Games on the fast cores (%1); other programs keep the rest").replace("%1", app.fastCores); settingKey: "fast_cores" }
                            Toggle { visible: app.canCompress; label: qsTr("A free safety copy before a game updates (btrfs), to undo a bad update for a week"); settingKey: "update_safety" }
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
                            // Store apps out of sight (launcherhide.py): Hyprland moves their windows away, Windows hides them.
                            Toggle { visible: app.hyprland || app.onWindows
                                     label: app.onWindows ? qsTr("Keep store apps hidden while their games start: Steam, Battle.net, Prism (they show when they need you)")
                                                          : qsTr("Keep store apps hidden while their games start: Steam, Battle.net, Nexus, Prism (they show when they need you)")
                                     settingKey: "launchers_hide" }
                            Toggle { label: qsTr("Keep store sign-ins fresh in the background (Epic, GOG, Amazon, Steam), so a game never stops to ask"); settingKey: "keep_signed_in" }
                            Toggle { visible: app.hyprland; label: qsTr("Battle.net: ready in the background, so its games start in seconds (uses some memory)"); settingKey: "battlenet_warm" }
                            Text { text: qsTr("While you play"); color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.topMargin: 6 }
                            Toggle { label: qsTr("Do not disturb (on Ryoku: its Game Mode)"); settingKey: "focus_dnd" }
                            Toggle { label: qsTr("Keep the screen on and the PC awake"); settingKey: "focus_awake" }
                            Toggle { label: qsTr("Performance power mode, back to yours after"); settingKey: "focus_power" }
                            // sched-ext LAVD (scx.py): turning it on asks for the administrator's password once.
                            Toggle { visible: app.schedulerAvailable; linuxOnly: true
                                     label: qsTr("Gaming CPU scheduler (LAVD), back to yours after — asks for your password once")
                                     state: !!app.settingsMap.focus_scheduler
                                     act: on => app.setGamingScheduler(on) }
                            Toggle { label: qsTr("Pause downloads, carry on after"); settingKey: "focus_downloads" }
                            Toggle { visible: app.hyprland; label: qsTr("Low-latency mode: full-screen games may tear, variable refresh on (Ryoku: its Game Mode)"); settingKey: "focus_lowlat" }
                            Toggle { visible: app.hyprland; label: qsTr("Games open on an empty workspace; back to yours when they close"); settingKey: "game_workspace" }
                            Toggle { label: qsTr("Installs, updates and compression at low priority, so the game you play never stutters"); settingKey: "jobs_low_priority" }
                            Toggle { label: qsTr("Checks before a game (low battery, a download running, a full drive)"); settingKey: "prelaunch_checks" }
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
                            Toggle { label: qsTr("Record how games run (FPS, stutters, temperatures; needs MangoHud). A game's page shows it, by Proton version too"); settingKey: "perf_log" }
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
                            Toggle { label: qsTr("GOG: install the Linux version when a game has one (no Proton needed)"); settingKey: "gog_native" }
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
                            Toggle { label: qsTr("Clips: keep the last 30 seconds of a game, saved from quick access (Guide + A)"); settingKey: "clips"
                                     enabled: app.clipsAvailable }
                            Text { visible: !app.clipsAvailable; text: qsTr("Clips need gpu-screen-recorder (install it from your distribution's packages).")
                                   color: theme.outline; font.pixelSize: 12; Layout.fillWidth: true; wrapMode: Text.WordWrap }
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
                                    KButton { theme: win.theme; text: qsTr("Choose…"); iconName: "folder-open"; onClicked: syncDest.open() }
                                }
                            }
                            Rectangle { Layout.fillWidth: true; height: 1; color: theme.outlineVariant }
                            Row2 {
                                label: qsTr("Back up Cornerplay")
                                hint: qsTr("One file with your settings, people, favourites, collections, notes and playtime: for a new PC, or before trying things. Store sign-ins are not in it (sign in again on the new PC).")
                                RowLayout {
                                    spacing: 8
                                    KButton { theme: win.theme; text: qsTr("Save a backup…"); iconName: "download"; onClicked: backupDest.open() }
                                    KButton { theme: win.theme; text: qsTr("Restore…"); iconName: "refresh-cw"; onClicked: restoreFile.open() }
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
                            Toggle { label: qsTr("Before installing from Epic, GOG or Amazon, ask where, which language and which DLCs"); settingKey: "install_window" }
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
                            Toggle { label: qsTr("Back up a game's saves before it starts (keeps the last 5; a game's More > Save backups to restore)"); settingKey: "save_backups" }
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
                            Row2 {
                                label: ""
                                hint: qsTr("Epic and GOG saves are downloaded before you play and uploaded when the game closes. Steam and Battle.net sync saves in their own apps; Amazon has no cloud saves.")
                                Toggle { label: qsTr("Sync cloud saves"); settingKey: "cloud_saves" }
                            }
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
                                label: qsTr("Or a custom Proton folder")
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
                                    KButton { theme: win.theme; text: qsTr("Copy"); iconName: "copy"; onClicked: { app.copyText(sunRow.st.installCmd); toasts.append({ message: qsTr("Copied: paste it in a terminal") }) } }
                                    KButton { theme: win.theme; text: qsTr("Check again"); onClicked: app.refreshSunshine() }
                                }
                                Flow {
                                    visible: !!sunRow.st.kind
                                    Layout.fillWidth: true; spacing: 8
                                    KButton { visible: !sunRow.st.running; theme: win.theme; primary: true; text: qsTr("Start Sunshine"); iconName: "play"; onClicked: app.startSunshine() }
                                    KButton { theme: win.theme; primary: !!sunRow.st.running; text: qsTr("Add Cornerplay to Sunshine"); iconName: "tv"; onClicked: app.addToSunshine() }
                                    KButton { visible: !!sunRow.st.login; theme: win.theme; text: qsTr("Pair a device"); iconName: "link"; onClicked: win.need(pairBoxLoader).open() }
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
                                    onLinkActivated: { app.copyText(app.sunshinePassword()); toasts.append({ message: qsTr("Password copied") }) }
                                }
                            }
                            Toggle {
                                visible: !!app.sunshine.kind
                                label: qsTr("While streaming, switch this PC's display to the stream's size (a laptop gets its 16:10, a TV its 4K); put back after")
                                       + (app.sunshine.backend ? "" : qsTr(" (works on Hyprland, Sway and KDE)"))
                                settingKey: "stream_fit"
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
                                    KButton { theme: win.theme; text: qsTr("Copy"); iconName: "copy"; onClicked: { app.copyText(app.sunshine.moonlightCmd || ""); toasts.append({ message: qsTr("Copied: paste it in a terminal") }) } }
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
                                    KButton { theme: win.theme; primary: true; text: qsTr("Its games"); iconName: "gamepad-2"; onClicked: { prefs.close(); win.need(streamBoxLoader).show() } }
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

    // -------------------------------------------------------------------- per-game options
    // Built the first time it is needed (win.need), then kept: most people never open it,
    // and every dialog built at start costs memory for the whole session.
    Loader {
        id: gameOptsLoader
        active: false
        onLoaded: win.gameOpts = item
        sourceComponent: Component {
            KDialog {
                id: gameOpts
                objectName: "gameOpts"
                theme: win.theme
                property string key: ""
                property var game: ({})
                property var opts: ({})
                property var outputs: []   // the PC's sound outputs (Sound output)
                property var gpus: []      // the graphics cards a game can use (two-card PCs)
                readonly property var fixes: app.commonFixes()
                property var steamProton: ({ choices: [], current: "" })
                // Runs through Proton (Linux only: on Windows every game runs as it is)
                readonly property bool compat: !app.onWindows && (["epic", "gog", "amazon", "custom", "humble"].includes(game.store) || key === "battlenet:battlenet-app")
                // Runs without Proton: a GOG Linux version, or a Linux program added by hand.
                readonly property bool runsNative: game.platform === "linux"
                heading: qsTr("Options · ") + (game.title || "")
                width: Math.min(win.width - 60, 600)
                property string exe: ""
                function show(k) {
                    key = k
                    game = app.game(k)
                    exe = app.customExe(k)
                    opts = app.gameOptions(k)
                    optProton.select(opts.proton === undefined ? "default" : opts.proton)
                    steamProton = game.store === "steam" ? app.steamProton(k) : ({ choices: [], current: "" })
                    optSteamProton.model = steamProton.choices
                    optSteamProton.select(steamProton.current)
                    optHud.select(opts.mangohud === undefined ? "default" : opts.mangohud)
                    optPerf.select(opts.perf === undefined ? "default" : opts.perf)
                    optPlatform.select(opts.platform === undefined ? "default" : opts.platform)
                    optFps.select(opts.show_fps === undefined ? "default" : opts.show_fps)
                    optCap.select(opts.fps_cap === undefined ? "default" : opts.fps_cap)
                    optTdp.select(opts.tdp === undefined ? "default" : opts.tdp)
                    optPad.select(opts.pad_layout === undefined ? "default" : opts.pad_layout)
                    outputs = app.audioOutputs()
                    optAudio.select(opts.audio_out === undefined ? "default" : opts.audio_out)
                    optKeys.select(opts.pad_keys === undefined ? "default" : opts.pad_keys)
                    optScope.select(opts.gamescope === undefined ? "default" : opts.gamescope)
                    optHdr.select(opts.gamescope_hdr === undefined ? "default" : opts.gamescope_hdr)
                    resetArmed = false
                    optMode.select(opts.gamemode === undefined ? "default" : opts.gamemode)
                    optSaves.select(opts.cloud_saves === undefined ? "default" : opts.cloud_saves)
                    optEnv.text = opts.env || ""
                    gpus = app.gpuChoices()
                    optGpu.select(opts.gpu === undefined ? "default" : opts.gpu)
                    optNtsync.select(opts.ntsync === undefined ? "default" : opts.ntsync)
                    optCores.select(opts.fast_cores === undefined ? "default" : opts.fast_cores)
                    optWayland.select(opts.wayland === undefined ? "default" : opts.wayland)
                    optDlls.text = opts.dll_overrides || ""
                    optAudioLat.select(opts.audio_lowlat === true)
                    optHdrDesk.select(opts.hdr_desktop === true)
                    optBnetDirect.select(opts.bnet_direct === true)
                    optFreeze.select(opts.freeze_away === true)
                    screenModes = app.screenModes()
                    optScreen.select(opts.screen_mode || "")
                    optVrr.select(opts.screen_vrr === true)
                    optArgs.text = opts.args || ""
                    optBefore.text = opts.before || ""
                    optAfter.text = opts.after || ""
                    optCover.text = opts.cover || ""
                    optsScroll.contentY = 0
                    open()
                }
                property var screenModes: []
                readonly property var triState: [{ label: qsTr("Use default"), value: "default" }, { label: qsTr("On"), value: true }, { label: qsTr("Off"), value: false }]
                property bool resetArmed: false

                // Taller than the window on most screens: it scrolls, like Settings.
                contentItem: Flickable {
                    id: optsScroll
                    implicitWidth: optsCol.implicitWidth
                    implicitHeight: Math.min(optsCol.implicitHeight, win.height - 150)
                    contentHeight: optsCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: KScrollBar { }
                    ColumnLayout {
                        id: optsCol
                        width: optsScroll.width - 12
                        spacing: 14
                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            color: theme.onSurfaceVariant
                            font.pixelSize: 12
                            visible: !gameOpts.compat && gameOpts.game.store !== "steam"
                            text: qsTr("Battle.net games all run inside the Battle.net app, so Proton and overlay options are set on the Battle.net tile.")
                        }
                        // Games added by hand: which program Play starts (the launcher or the game itself).
                        Row2 {
                            visible: gameOpts.game.store === "custom"
                            label: qsTr("Program")
                            hint: gameOpts.runsNative ? qsTr("A Linux program: it runs as it is.")
                                                      : qsTr("A Windows program: it runs through Proton.")
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                KField { Layout.fillWidth: true; theme: win.theme; readOnly: true; text: gameOpts.exe }
                                KButton { theme: win.theme; text: qsTr("Change…"); iconName: "folder-open"; onClicked: optExePicker.open() }
                            }
                        }
                        // Steam games: Steam's own per-game compatibility tool, set from here.
                        Row2 {
                            visible: gameOpts.game.store === "steam"
                            label: qsTr("Proton version (Steam's setting)")
                            hint: gameOpts.steamProton.choices.length
                                  ? qsTr("The same as the game's Properties → Compatibility in Steam. Cornerplay closes and reopens Steam to change it; Steam downloads a Valve Proton the first time a game uses it. Launch options stay in Steam.")
                                  : qsTr("Steam is not set up on this PC yet: start Steam and sign in once.")
                            KCombo {
                                id: optSteamProton
                                theme: win.theme; Layout.fillWidth: true
                                enabled: gameOpts.steamProton.choices.length > 0 && !app.steamShortcut.busy
                                onActivated: { const k = gameOpts.key, v = currentValue; win.protonChange(k, () => app.setSteamProton(k, v), () => optSteamProton.select(gameOpts.steamProton.current)) }
                            }
                        }
                        Row2 {
                            visible: gameOpts.compat && !gameOpts.runsNative
                            label: qsTr("Proton version")
                            KCombo {
                                id: optProton
                                theme: win.theme; Layout.fillWidth: true
                                model: [{ label: qsTr("Use default"), value: "default" }].concat(app.protonVersions)
                                onActivated: { const k = gameOpts.key, v = currentValue; win.protonChange(k, () => app.setGameOption(k, "proton", v),
                                                                () => optProton.select(gameOpts.opts.proton === undefined ? "default" : gameOpts.opts.proton)) }
                            }
                        }
                        RowLayout {
                            visible: gameOpts.compat
                            spacing: 14
                            Row2 {
                                Layout.fillHeight: true; Layout.preferredWidth: 1
                                label: qsTr("MangoHud")
                                KCombo { id: optHud; theme: win.theme; Layout.fillWidth: true; model: gameOpts.triState
                                         onActivated: app.setGameOption(gameOpts.key, "mangohud", currentValue) }
                            }
                            Row2 {
                                linuxOnly: true
                                label: qsTr("GameMode")
                                KCombo { id: optMode; theme: win.theme; Layout.fillWidth: true; model: gameOpts.triState
                                         onActivated: app.setGameOption(gameOpts.key, "gamemode", currentValue) }
                            }
                        }
                        // GOG games with a Linux version: which one to install.
                        Row2 {
                            visible: gameOpts.game.store === "gog" && !!gameOpts.game.linuxVersion
                            label: qsTr("Version")
                            hint: gameOpts.game.installed
                                  ? qsTr("Installed: the ") + (gameOpts.game.platform === "linux" ? qsTr("Linux") : qsTr("Windows")) + qsTr(" version. To switch, pick the other one, then uninstall and install again.")
                                  : qsTr("The Linux version runs without Proton (lighter, but old ones can need extra libraries); the Windows version runs through Proton.")
                            KCombo { id: optPlatform; theme: win.theme; Layout.fillWidth: true
                                     model: [{ label: qsTr("Use default (Settings)"), value: "default" }, { label: qsTr("Linux version (native)"), value: "linux" },
                                             { label: qsTr("Windows version (Proton)"), value: "windows" }]
                                     onActivated: app.setGameOption(gameOpts.key, "platform", currentValue) }
                        }
                        // Performance profile: frame cap + FSR upscaling (Steam games: set in Steam).
                        RowLayout {
                            visible: gameOpts.compat && gameOpts.game.store !== "battlenet"
                            spacing: 14
                            Row2 {
                                Layout.fillHeight: true; Layout.preferredWidth: 1
                                label: qsTr("Performance")
                                hint: qsTr("Battery saver caps at 30 fps, Balanced at 60, both with FSR upscaling when the game runs below your screen's resolution.")
                                KCombo { id: optPerf; theme: win.theme; Layout.fillWidth: true
                                         model: [{ label: qsTr("Use default"), value: "default" }, { label: qsTr("No change"), value: "none" },
                                                 { label: qsTr("Battery saver (30 fps)"), value: "battery" },
                                                 { label: qsTr("Balanced (60 fps)"), value: "balanced" },
                                                 { label: qsTr("Max quality (no cap)"), value: "quality" }]
                                         onActivated: app.setGameOption(gameOpts.key, "perf", currentValue) }
                            }
                            Row2 {
                                Layout.fillHeight: true; Layout.preferredWidth: 1
                                label: qsTr("FPS counter")
                                KCombo { id: optFps; theme: win.theme; Layout.fillWidth: true; model: gameOpts.triState
                                         onActivated: app.setGameOption(gameOpts.key, "show_fps", currentValue) }
                            }
                        }
                        RowLayout {
                            visible: gameOpts.compat && gameOpts.game.store !== "battlenet"
                            spacing: 14
                            Row2 {
                                Layout.fillHeight: true; Layout.preferredWidth: 1
                                label: qsTr("Frame cap")
                                KCombo { id: optCap; theme: win.theme; Layout.fillWidth: true
                                         model: [{ label: qsTr("Use default"), value: "default" }].concat([{ label: qsTr("No cap"), value: 0 }, { label: "30 fps", value: 30 }, { label: "40 fps", value: 40 }, { label: "45 fps", value: 45 }, { label: "60 fps", value: 60 }, { label: "90 fps", value: 90 }, { label: "120 fps", value: 120 }])
                                         onActivated: app.setGameOption(gameOpts.key, "fps_cap", currentValue) }
                            }
                            Row2 {
                                Layout.fillHeight: true; Layout.preferredWidth: 1
                                visible: app.tdpAvailable
                                label: qsTr("Power limit (TDP)")
                                KCombo { id: optTdp; theme: win.theme; Layout.fillWidth: true
                                         model: [{ label: qsTr("Use default"), value: "default" }].concat([{ label: qsTr("Leave it to the PC"), value: 0 }, { label: "5 W", value: 5 }, { label: "8 W", value: 8 }, { label: "10 W", value: 10 }, { label: "12 W", value: 12 }, { label: "15 W", value: 15 }, { label: "18 W", value: 18 }, { label: "20 W", value: 20 }, { label: "25 W", value: 25 }, { label: "30 W", value: 30 }])
                                         onActivated: app.setGameOption(gameOpts.key, "tdp", currentValue) }
                            }
                        }
                        Row2 {
                            label: qsTr("Controller as keyboard and mouse")
                            hint: qsTr("For games that only take a keyboard and mouse: while the game is in front the controller types keys, clicks and moves the mouse. Guide still opens Cornerplay.")
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                KCombo { id: optKeys; theme: win.theme; Layout.fillWidth: true
                                         model: [{ label: qsTr("Off"), value: "default" }].concat((app.padKeysInfo().templates || []).map(t => ({ label: t.name, value: t.id })))
                                                .concat([{ label: qsTr("My layout"), value: "custom" }])
                                         onActivated: app.setGameOption(gameOpts.key, "pad_keys", currentValue) }
                                KButton { theme: win.theme; text: qsTr("Edit my layout"); iconName: "gamepad-2"; onClicked: win.need(keysEditLoader).show() }
                            }
                        }
                        // Sound output: this game's sound on headphones, speakers or the TV (audioout.py).
                        Row2 {
                            visible: optAudio.count > 2 || (gameOpts.opts.audio_out || "default") !== "default"
                            label: qsTr("Sound output")
                            hint: qsTr("While this game plays, its sound goes here; the usual output comes back when it closes.")
                            KCombo { id: optAudio; theme: win.theme; Layout.fillWidth: true
                                     model: [{ label: qsTr("The usual output"), value: "default" }].concat(gameOpts.outputs)
                                     onActivated: app.setGameOption(gameOpts.key, "audio_out", currentValue) }
                        }
                        Row2 {
                            visible: gameOpts.game.store !== "steam"
                            label: qsTr("Controller layout")
                            hint: qsTr("For games that read the controller through SDL (most Proton and native games). Steam games use Steam Input.")
                            KCombo { id: optPad; theme: win.theme; Layout.fillWidth: true
                                     model: [{ label: qsTr("Default (Settings > Games & Proton)"), value: "default" }, { label: qsTr("Standard"), value: "none" },
                                             { label: qsTr("Swap A and B"), value: "swap_ab" }, { label: qsTr("Nintendo (A/B and X/Y swapped)"), value: "nintendo" },
                                             { label: qsTr("Southpaw (sticks swapped)"), value: "southpaw" }, { label: qsTr("Bumpers and triggers swapped"), value: "shoulders" }]
                                     onActivated: app.setGameOption(gameOpts.key, "pad_layout", currentValue) }
                        }
                        // Gamescope (not for the Battle.net app, which stays open after its games close).
                        RowLayout {
                            visible: gameOpts.compat && gameOpts.game.store !== "battlenet"
                            spacing: 14
                            Row2 {
                                Layout.fillHeight: true; Layout.preferredWidth: 1
                                label: qsTr("Gamescope")
                                hint: app.hasGamescope ? qsTr("Full screen at your screen's resolution, or drawn at 2/3 size and upscaled with FSR.")
                                                       : qsTr("gamescope is not installed, so this has no effect yet.")
                                KCombo { id: optScope; theme: win.theme; Layout.fillWidth: true
                                         model: [{ label: qsTr("Use default"), value: "default" }, { label: qsTr("Off"), value: "off" },
                                                 { label: qsTr("Full screen"), value: "fullscreen" }, { label: qsTr("FSR upscaling"), value: "fsr" }]
                                         onActivated: app.setGameOption(gameOpts.key, "gamescope", currentValue) }
                            }
                            Row2 {
                                Layout.fillHeight: true; Layout.preferredWidth: 1
                                label: qsTr("HDR")
                                KCombo { id: optHdr; theme: win.theme; Layout.fillWidth: true; model: gameOpts.triState
                                         onActivated: app.setGameOption(gameOpts.key, "gamescope_hdr", currentValue) }
                            }
                        }
                        // Linux extras (gpu.py, runner.proton_extras): graphics card, NTSYNC, Wine's Wayland driver, DLL overrides.
                        Row2 {
                            visible: gameOpts.gpus.length > 0
                            label: qsTr("Graphics card")
                            hint: qsTr("On PCs with two: games run on the fast one unless you choose here. Steam games: Steam picks.")
                            KCombo { id: optGpu; theme: win.theme; Layout.fillWidth: true
                                     model: [{ label: qsTr("Use default"), value: "default" }].concat(gameOpts.gpus)
                                     onActivated: app.setGameOption(gameOpts.key, "gpu", currentValue) }
                        }
                        RowLayout {
                            visible: gameOpts.compat
                            Layout.fillWidth: true
                            spacing: 12
                            Row2 {
                                visible: app.fastCores !== ""
                                label: qsTr("Fast cores")
                                hint: qsTr("Only on the CPU's fastest cores (%1). Off for games that want every core.").replace("%1", app.fastCores)
                                KCombo { id: optCores; theme: win.theme; Layout.fillWidth: true; model: gameOpts.triState
                                         onActivated: app.setGameOption(gameOpts.key, "fast_cores", currentValue) }
                            }
                            Row2 {
                                visible: app.ntsyncAvailable
                                label: qsTr("NTSYNC")
                                hint: qsTr("Smoother Windows games (the kernel does their waiting). Off only if a game misbehaves.")
                                KCombo { id: optNtsync; theme: win.theme; Layout.fillWidth: true; model: gameOpts.triState
                                         onActivated: app.setGameOption(gameOpts.key, "ntsync", currentValue) }
                            }
                            Row2 {
                                linuxOnly: true
                                label: qsTr("Wayland (no XWayland)")
                                hint: qsTr("Wine's own Wayland driver: can help HDR, scaling and frame pacing; some games do not like it yet.")
                                KCombo { id: optWayland; theme: win.theme; Layout.fillWidth: true; model: gameOpts.triState
                                         onActivated: app.setGameOption(gameOpts.key, "wayland", currentValue) }
                            }
                        }
                        // HDR on Hyprland while it plays (playtweaks.py), on a screen that can show it.
                        Row2 {
                            visible: app.hyprland
                            label: qsTr("HDR while playing")
                            hint: qsTr("Turns the screen to HDR while this game runs, if the screen can show it; back to normal after. For games with an HDR option.")
                            KCombo { id: optHdrDesk; theme: win.theme; Layout.fillWidth: true
                                     model: [{ label: qsTr("Off"), value: false }, { label: qsTr("On"), value: true }]
                                     onActivated: app.setGameOption(gameOpts.key, "hdr_desktop", currentValue) }
                        }
                        // The screen's mode and VRR while this game plays (screenmode.py); gamescope sets its own.
                        RowLayout {
                            visible: gameOpts.screenModes.length > 1
                            Layout.fillWidth: true
                            spacing: 12
                            Row2 {
                                visible: gameOpts.screenModes.length > 2  // one mode only: nothing to choose
                                label: qsTr("Screen while playing")
                                hint: qsTr("A refresh rate or resolution for this game only; yours again when it closes.")
                                KCombo { id: optScreen; theme: win.theme; Layout.fillWidth: true; model: gameOpts.screenModes
                                         onActivated: app.setGameOption(gameOpts.key, "screen_mode", currentValue) }
                            }
                            Row2 {
                                label: qsTr("Variable refresh")
                                hint: qsTr("Smoother when the game cannot keep up with the screen (VRR, FreeSync, G-Sync).")
                                KCombo { id: optVrr; theme: win.theme; Layout.fillWidth: true
                                         model: [{ label: qsTr("As it is"), value: false }, { label: qsTr("On"), value: true }]
                                         onActivated: app.setGameOption(gameOpts.key, "screen_vrr", currentValue) }
                            }
                        }
                        // Hyprland: the game stops while another window has the focus (freeze.py).
                        Row2 {
                            visible: app.hyprland && gameOpts.game.store !== "steam"
                            label: qsTr("Pause when you switch away")
                            hint: qsTr("The game stops using the CPU, graphics card and battery while you are in another window, and carries on when you come back. Not for online games: they would lose the connection.")
                            KCombo { id: optFreeze; theme: win.theme; Layout.fillWidth: true
                                     model: [{ label: qsTr("Off"), value: false }, { label: qsTr("On"), value: true }]
                                     onActivated: app.setGameOption(gameOpts.key, "freeze_away", currentValue) }
                        }
                        // WoW has its own sign-in screen: it can start without the Battle.net app (stores/battlenet.py DIRECT).
                        Row2 {
                            visible: gameOpts.game.bnetDirect === true
                            label: qsTr("Start without Battle.net")
                            hint: qsTr("The game opens straight away and asks for your Blizzard sign-in itself. Battle.net still installs its updates.")
                            KCombo { id: optBnetDirect; theme: win.theme; Layout.fillWidth: true
                                     model: [{ label: qsTr("Off"), value: false }, { label: qsTr("On"), value: true }]
                                     onActivated: app.setGameOption(gameOpts.key, "bnet_direct", currentValue) }
                        }
                        // Rhythm and fighting games: a small PipeWire buffer while it plays (playtweaks.py).
                        Row2 {
                            linuxOnly: true
                            label: qsTr("Low audio latency")
                            hint: qsTr("Sound in time with your button presses (rhythm and fighting games). Uses a little more CPU.")
                            KCombo { id: optAudioLat; theme: win.theme; Layout.fillWidth: true
                                     model: [{ label: qsTr("Off"), value: false }, { label: qsTr("On"), value: true }]
                                     onActivated: app.setGameOption(gameOpts.key, "audio_lowlat", currentValue) }
                        }
                        // Tools inside this game's own prefix: a trainer or mod tool beside the game, Wine's settings.
                        Row2 {
                            visible: gameOpts.key !== "" && app.prefixToolsFor(gameOpts.key)
                            label: qsTr("In this game's prefix")
                            hint: qsTr("Runs beside the game, with its Proton: trainers, mod tools, installers, Wine's own settings.")
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                KButton { theme: win.theme; text: qsTr("Run a program…"); iconName: "play"
                                          onClicked: { prefixExePick.key = gameOpts.key; prefixExePick.open() } }
                                KButton { theme: win.theme; text: qsTr("Wine settings"); onClicked: app.runInPrefix(gameOpts.key, "winecfg") }
                                KButton { theme: win.theme; text: qsTr("Registry"); onClicked: app.runInPrefix(gameOpts.key, "regedit") }
                                KButton { theme: win.theme; text: qsTr("Command prompt"); onClicked: app.runInPrefix(gameOpts.key, "cmd") }
                                KButton { theme: win.theme; text: qsTr("Task manager"); onClicked: app.runInPrefix(gameOpts.key, "taskmgr") }
                            }
                        }
                        // Protontricks-style fixes into this game's own prefix (winetricks through umu).
                        Row2 {
                            visible: gameOpts.compat && gameOpts.game.installed === true
                            label: qsTr("Common fixes")
                            hint: qsTr("Installs a Windows part some games need into this game's own prefix. Takes a few minutes.")
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                KCombo { id: optFix; theme: win.theme; Layout.fillWidth: true; model: gameOpts.fixes }
                                KButton { theme: win.theme; text: qsTr("Install"); iconName: "download"
                                          onClicked: app.fixProblem(gameOpts.key, "winetricks:" + optFix.currentValue) }
                            }
                        }
                        Row2 {
                            visible: gameOpts.compat
                            label: qsTr("DLL overrides")
                            hint: qsTr("For mods that load as a DLL, e.g. dinput8=n,b;winhttp=n,b")
                            KField { id: optDlls; theme: win.theme; Layout.fillWidth: true; placeholderText: "dinput8=n,b"
                                     onEditingFinished: app.setGameOption(gameOpts.key, "dll_overrides", text.trim()) }
                        }
                        Row2 {
                            visible: gameOpts.compat
                            label: qsTr("Environment variables")
                            KField { id: optEnv; theme: win.theme; Layout.fillWidth: true; placeholderText: qsTr("KEY=value KEY2=value")
                                     onEditingFinished: app.setGameOption(gameOpts.key, "env", text) }
                        }
                        Row2 {
                            visible: gameOpts.compat && gameOpts.game.store !== "battlenet"
                            label: qsTr("Launch arguments")
                            KField { id: optArgs; theme: win.theme; Layout.fillWidth: true; placeholderText: qsTr("-windowed -skipintro")
                                     onEditingFinished: app.setGameOption(gameOpts.key, "args", text) }
                        }
                        // Before it starts and after it closes: commands, one per line ("&" at the end: leave it running).
                        component StepsBox: Rectangle {
                            id: sb
                            property alias text: sbArea.text
                            property string placeholder: ""
                            signal saved(string text)
                            Layout.fillWidth: true
                            implicitHeight: Math.max(64, sbArea.implicitHeight + 12)
                            radius: 10
                            color: theme.surfaceContainerHigh
                            border.width: sbArea.activeFocus ? 1 : 0; border.color: theme.primary
                            TextArea {
                                id: sbArea
                                anchors.fill: parent; anchors.margins: 2
                                wrapMode: TextArea.NoWrap
                                font.family: "monospace"; font.pixelSize: 12
                                color: theme.onSurface
                                placeholderText: sb.placeholder; placeholderTextColor: theme.outline
                                background: null
                                onEditingFinished: sb.saved(text)
                            }
                        }
                        Row2 {
                            label: qsTr("Before it starts")
                            hint: qsTr("One command per line, each given up to a minute; end a line with & to leave it running (Discord, a server).")
                            StepsBox { id: optBefore; placeholder: "discord &\nnmcli connection up my-vpn"
                                       onSaved: t => app.setGameOption(gameOpts.key, "before", t) }
                        }
                        Row2 {
                            label: qsTr("After it closes")
                            hint: gameOpts.game.store === "prism" || gameOpts.game.store === "battlenet"
                                  ? qsTr("Cornerplay cannot tell when this game closes, so these do not run for it.")
                                  : qsTr("Run one after another once the game has closed.")
                            StepsBox { id: optAfter; placeholder: "powerprofilesctl set balanced"
                                       onSaved: t => app.setGameOption(gameOpts.key, "after", t) }
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: [{ id: "discord", t: qsTr("+ Open Discord") }, { id: "power", t: qsTr("+ Performance power mode while playing") },
                                        { id: "close_discord", t: qsTr("+ Close Discord after") }]
                                Chip2 {
                                    required property var modelData
                                    label: modelData.t
                                    onPicked: { app.addStepPreset(gameOpts.key, modelData.id); const o = app.gameOptions(gameOpts.key)
                                                optBefore.text = o.before || ""; optAfter.text = o.after || "" }
                                }
                            }
                        }
                        RowLayout {
                            visible: app.cloudSaveStores.includes(gameOpts.game.store)
                            spacing: 14
                            Row2 {
                                Layout.fillHeight: true; Layout.preferredWidth: 1
                                label: qsTr("Cloud saves")
                                KCombo { id: optSaves; theme: win.theme; Layout.fillWidth: true; model: gameOpts.triState
                                         onActivated: app.setGameOption(gameOpts.key, "cloud_saves", currentValue) }
                            }
                            KButton {
                                theme: win.theme
                                Layout.alignment: Qt.AlignBottom
                                text: qsTr("Sync saves now")
                                enabled: !!gameOpts.game.installed
                                onClicked: app.syncNow(gameOpts.key)
                            }
                        }
                        // When a game misbehaves.
                        Row2 {
                            visible: !!gameOpts.game.installed && gameOpts.game.store !== "steam"
                            label: qsTr("Fix it")
                            hint: gameOpts.resetArmed
                                  ? qsTr("A fresh Proton prefix starts Windows settings from scratch. The old one is kept beside it (renamed), so saves stored there are not lost.")
                                  : ["epic", "gog", "amazon"].includes(gameOpts.game.store)
                                    ? qsTr("Repair checks every file and downloads the broken or missing ones.")
                                    : gameOpts.compat && !gameOpts.runsNative
                                      ? qsTr("Reset Proton prefix gives the game a fresh Windows setup, for when it stopped starting after a change.")
                                      : ""
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                KButton { theme: win.theme; visible: ["epic", "gog", "amazon"].includes(gameOpts.game.store)
                                          text: qsTr("Repair files"); iconName: "refresh-cw"
                                          onClicked: { app.verifyGame(gameOpts.key); gameOpts.close() } }
                                KButton { theme: win.theme; visible: gameOpts.compat && !gameOpts.runsNative; danger: gameOpts.resetArmed
                                          text: gameOpts.resetArmed ? qsTr("Really reset?") : qsTr("Reset Proton prefix"); iconName: "trash-2"
                                          onClicked: { if (!gameOpts.resetArmed) { gameOpts.resetArmed = true; return }
                                                       gameOpts.resetArmed = false; app.resetPrefix(gameOpts.key) } }
                                KButton { theme: win.theme; text: qsTr("Open log"); iconName: "folder-open"; onClicked: app.openLog(gameOpts.key) }
                            }
                        }
                        Row2 {
                            label: qsTr("Custom cover")
                            hint: qsTr("An image file or a web address. Leave empty to use the automatic cover.")
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                KField { id: optCover; theme: win.theme; Layout.fillWidth: true; placeholderText: qsTr("Automatic")
                                         onEditingFinished: app.setGameOption(gameOpts.key, "cover", text) }
                                KButton { theme: win.theme; text: qsTr("Choose…"); onClicked: coverPicker.open() }
                                KButton { theme: win.theme; text: qsTr("Reset"); enabled: optCover.text !== ""
                                          onClicked: { optCover.text = ""; app.setGameOption(gameOpts.key, "cover", "") } }
                            }
                        }
                    }
                }
            FileDialog {
                id: optExePicker
                title: qsTr("Which program?")
                currentFolder: gameOpts.exe ? "file://" + gameOpts.exe.substring(0, gameOpts.exe.lastIndexOf("/")) : ""
                onAccepted: { app.setCustomExe(gameOpts.key, selectedFile.toString()); gameOpts.close() }
            FileDialog {
                id: coverPicker
                title: qsTr("Choose a cover image")
                nameFilters: [qsTr("Images (*.png *.jpg *.jpeg *.webp)")]
                onAccepted: {
                    app.setGameOption(gameOpts.key, "cover", selectedFile.toString())
                    optCover.text = app.gameOptions(gameOpts.key).cover || ""
                }
            }
        }
    }
    }
    }

    // -------------------------------------------------------------------- splash
    // While the library loads: the icon's corner lights up and the name appears. Short, and it
    // goes as soon as there is something to show.
    //
    // It starts on the window's first frame: started while the window was still being built, it
    // was over before anything was on screen. Until the mark has come in, the library behind it
    // is not drawn at all (contentShown): the first frames then only have the splash to draw,
    // so they come at once and the main thread is free to start the animation on time. Its
    // animations are Animators (Qt's render thread), so a busy main thread cannot stutter them.
    property bool shown: false  // the window has drawn its first frame (TV mode's intro waits for it)
    readonly property bool contentShown: !splash.visible || splash.ready || win.tv
    Connections {
        target: win
        enabled: !win.shown
        function onFrameSwapped() { win.shown = true; splash.begin() }
    }
    Rectangle {
        id: splash
        objectName: "splash"
        anchors.fill: parent
        z: 1000
        color: theme.background
        Seasonal { anchors.fill: parent; theme: win.theme; count: 22 }
        // Started in TV mode with its intro on: the intro is the welcome, not this.
        visible: !(win.tv && app.settingsMap.tv_intro && !app.light)
        property bool started: false
        property bool ready: false
        property bool leaving: false
        readonly property bool loaded: app.totalCount > 0 || !app.refreshing
        function begin() {
            if (started || !visible) return
            started = true
            if (app.light) { readyTimer.interval = 300; return }
            splashIcon.play()
            splashIn.start()
        }
        function leave() {
            if (leaving) return
            leaving = true
            if (app.light) { visible = false; return }
            splashOut.start()
            goneTimer.start()
        }
        // Animators only move when the compositor asks for frames; a window it does not draw
        // (minimised, on another output) gets none. The splash never stays over the library
        // because of that: shortly after its fade should have ended, it goes regardless.
        Timer { id: goneTimer; interval: 700; onTriggered: splash.visible = false }
        // Ready once the mark has come in (its animation ends on the render thread and says so);
        // the timer only covers an animation that never reports back. Never longer than the cap.
        Connections {
            target: splashIcon
            function onPlayingChanged() { if (!splashIcon.playing && splash.started) splash.ready = true }
        }
        Timer { id: readyTimer; interval: 1500; running: splash.started; onTriggered: splash.ready = true }
        Timer { interval: 2600; running: splash.started; onTriggered: splash.leave() }
        // No frame at all (started minimised, a compositor that never shows the window): never
        // let a late first frame put the splash over a library that is long there.
        Timer { interval: 5000; running: true; onTriggered: if (!splash.started) { splash.started = true; splash.leave() } }
        onReadyChanged: { if (ready) app.startupAnimationDone(); if (ready && loaded) leave() }
        onLoadedChanged: if (ready && loaded) leave()
        SequentialAnimation {
            id: splashOut
            OpacityAnimator { target: splash; from: 1; to: 0; duration: 350; easing.type: Easing.InCubic }
            ScriptAction { script: splash.visible = false }
        }
        ParallelAnimation {
            id: splashIn
            ScaleAnimator { target: splashIcon; from: 0.85; to: 1.0; duration: 520; easing.type: Easing.OutBack }
            OpacityAnimator { target: splashIcon; from: 0; to: 1; duration: 360 }
            OpacityAnimator { target: splashName; from: 0; to: 1; duration: 600 }
            // Slate: the accent line draws itself out under the name
            NumberAnimation { target: slateLine; property: "width"; from: 0; to: 150; duration: 700; easing.type: Easing.OutCubic }
        }
        // Slate: a faint glow of the accent behind the mark
        RectangularShadow {
            visible: win.slate && GraphicsInfo.api !== GraphicsInfo.Software
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -24
            width: 150; height: 150; radius: 75
            blur: 150; spread: 0
            color: Qt.alpha(theme.primary, 0.16)
        }
        Column {
            anchors.centerIn: parent
            spacing: 22
            BrandMark {
                id: splashIcon
                objectName: "splashIcon"
                anchors.horizontalCenter: parent.horizontalCenter
                size: 108
                opacity: app.light ? 1 : 0  // faded in by splashIn
            }
            Item {  // the name: the word mark, or under Slate its condensed, tracked capitals
                id: splashName
                anchors.horizontalCenter: parent.horizontalCenter
                width: win.slate ? slateName.width : wordMark.width
                height: win.slate ? slateName.height : wordMark.height
                opacity: app.light ? 1 : 0
                WordMark {
                    id: wordMark
                    visible: !win.slate
                    showIcon: false; size: 30
                }
                Column {
                    id: slateName
                    visible: win.slate
                    spacing: 10
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "CORNERPLAY"
                        color: theme.onSurface
                        font.family: app.titleFamily; font.pixelSize: 28; font.weight: Font.DemiBold
                        font.letterSpacing: 9
                    }
                    Rectangle {
                        id: slateLine
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: app.light ? 150 : 0; height: 2; radius: 1
                        color: theme.primary
                    }
                }
            }
        }
    }

    // -------------------------------------------------------------------- trailer on hover
    // Pointing at a cover for a moment plays its trailer inside it, muted (Settings > Appearance).
    property string trailerKey: ""
    property string trailerUrl: ""
    // Animated covers (Settings > Appearance): every cover on screen with SteamGridDB animated art
    // moves, only while Cornerplay is in front and motion is not reduced. A cover asks for its art
    // when it is made; the art comes as a sheet of frames (app.animatedArt), false when there is none.
    property var animSheets: ({})
    property int animCount: 0  // covers with a sheet: the clock runs only when there is one
    property int animTick: 0
    Timer {
        interval: 83  // 12 frames a second, as covers.SHEET_FPS
        repeat: true
        running: win.animOk && win.animCount > 0 && grid.visible && !detail.visible
        onTriggered: win.animTick++
    }
    readonly property bool animOk: !!app.settingsMap.desk_animated && !app.still && !win.tv && win.active
    function askAnim(key) {
        if (!key || animSheets[key] !== undefined) return
        const d = app.animatedArt(key)   // {} until looked up; animatedArtReady follows
        if (d.sheet) putAnim(key, d.sheet)
        else if (d.grid === "") putAnim(key, false)
    }
    // A cover with animated art plays that instead of its trailer (which took over before the art
    // had loaded, so it was never seen).
    function putAnim(key, sheet) {
        if (sheet && !animSheets[key]) animCount++
        const m = Object.assign({}, animSheets); m[key] = sheet; animSheets = m
        if (sheet && trailerKey === key) { trailerKey = ""; trailerUrl = "" }
    }
    Connections {
        target: app
        function onAnimatedArtReady(key, d) { win.putAnim(key, d.sheet || (d.grid === "" ? false : undefined)) }
    }
    // Only while Cornerplay is the window in front: a trailer left playing behind other windows
    // costs a tenth of a CPU core and its video memory for nothing.
    readonly property bool trailersOk: app.settingsMap.hover_trailers !== false && !app.light && !win.tv && win.active
                                       && typeof canPlayVideo !== "undefined" && canPlayVideo
                                       && Qt.application.state === Qt.ApplicationActive
    onHoverKeyChanged: { trailerKey = ""; trailerUrl = ""; if (hoverKey && trailersOk) trailerWait.restart(); else trailerWait.stop() }
    onTrailersOkChanged: if (!trailersOk) { trailerWait.stop(); trailerKey = ""; trailerUrl = "" }
    Timer {
        id: trailerWait
        interval: 1200
        onTriggered: {
            if (!win.hoverKey || grid.hoverIndex < 0 || win.popupOpen || (win.animOk && win.animSheets[win.hoverKey])) return
            const d = app.gameDetails(win.hoverKey)   // {} until fetched; detailsReady follows
            if (d.trailer) { win.trailerKey = win.hoverKey; win.trailerUrl = d.trailerSmall || d.trailer }
        }
    }
    Connections {
        target: app
        function onDetailsReady(key, d) {
            if (key === win.hoverKey && grid.hoverIndex >= 0 && !trailerWait.running && win.trailersOk && d.trailer && !(win.animOk && win.animSheets[key])) {
                win.trailerKey = key; win.trailerUrl = d.trailerSmall || d.trailer
            }
        }
    }

    // -------------------------------------------------------------------- cover flight
    // Opening a game: its cover lifts off the grid and lands on the game page, where the page's
    // own cover takes over. Closing: it flies back into its place in the grid.
    Item {
        id: flyer
        parent: Overlay.overlay
        z: 1000
        visible: false
        property var covers: []
        property real fromRadius: 14
        property rect gridRect: Qt.rect(0, 0, 0, 0)
        property string key: ""
        readonly property bool on: !app.light && GraphicsInfo.api !== GraphicsInfo.Software
        // Where the game page shows its cover (it is the first thing on the page).
        function pageRect() {
            // (detail.x reads 0 until the page has opened: it always sits right of the sidebar)
            return Qt.rect(sidebar.width + detail.leftPadding, detail.topPadding - detailFlick.contentY, 220, 320)
        }
        // inset: a grid card's cover sits 8 px inside it; any other cover (Continue playing) is the item.
        // owner: the delegate the cover belongs to (a grid card, a Continue playing tile); a view
        // may hand that delegate to another game meanwhile, so its game is checked on the way back.
        property var fromItem: null
        property var fromOwner: null
        property int fromInset: 8
        function ownerKey(o) {
            try { return o ? (o.key !== undefined ? o.key : (o.modelData ? o.modelData.key : "")) : "" } catch (e) { return "" }
        }
        function from(key, card, inset, owner) {
            if (!on || !card) return
            fromInset = inset === undefined ? 8 : inset
            const r = card.mapToItem(null, fromInset, fromInset, card.width - 2 * fromInset, card.height - 2 * fromInset)
            gridRect = r; flyer.key = key; fromItem = card; fromOwner = owner || card
            covers = app.game(key).covers || []
            fromRadius = card.cornerRadius || 14
            fly(r, pageRect(), true)
        }
        function back() {
            if (!on || !key || key !== win.selectedKey) return
            // Back where it came from: the same cover if it still shows this game, else the grid's card.
            let card = fromItem, inset = fromInset
            try { if (!card || !card.visible || !card.parent || ownerKey(fromOwner) !== key) card = null } catch (e) { card = null }
            if (!card) {
                card = grid.itemAtIndex(grid.currentIndex); inset = 8
                if (!card || card.key !== key) return
            }
            const r = card.mapToItem(null, inset, inset, card.width - 2 * inset, card.height - 2 * inset)
            if (r.y + r.height < 0 || r.y > win.height || r.width <= 0) return  // scrolled out of sight
            fly(pageRect(), r, false)
        }
        function fly(a, b, opening) {
            flight.stop()
            x = a.x; y = a.y; width = a.width; height = a.height
            ax.to = b.x; ay.to = b.y; aw.to = b.width; ah.to = b.height
            flight.opening = opening
            detailCoverBox.opacity = 0
            visible = true
            flight.start()
        }
        ParallelAnimation {
            id: flight
            property bool opening: true
            NumberAnimation { id: ax; target: flyer; property: "x"; duration: 380; easing.type: Easing.OutCubic }
            NumberAnimation { id: ay; target: flyer; property: "y"; duration: 380; easing.type: Easing.OutCubic }
            NumberAnimation { id: aw; target: flyer; property: "width"; duration: 380; easing.type: Easing.OutCubic }
            NumberAnimation { id: ah; target: flyer; property: "height"; duration: 380; easing.type: Easing.OutCubic }
            onFinished: { flyer.visible = false; detailCoverBox.opacity = 1; if (!flight.opening) flyer.key = "" }
        }
        RectangularShadow {
            anchors.fill: parent
            radius: 14; blur: 34; offset.y: 14
            color: Qt.alpha("black", 0.5)
        }
        RoundedArt {
            anchors.fill: parent
            radius: 14
            Rectangle { anchors.fill: parent; color: theme.surfaceContainerHigh }
            ArtImage { anchors.fill: parent; sources: flyer.covers; sourceSize.width: 400 }
        }
    }

    // `cornerplay --launcher`: the small search-and-play window.
    QuickLauncher {
        id: quickLauncher
        objectName: "quickLauncher"
        theme: win.theme
        onOpenGame: key => { win.show(); win.raise(); win.requestActivate(); win.select(key) }
    }
    Connections { target: app; function onLauncherRequested() { quickLauncher.toggle() } }

    // -------------------------------------------------------------------- desktop skins
    // Settings > Appearance > Desktop skin: TV mode's skins on the desktop. Phosphor draws an old
    // CRT's scanlines and a soft glow over everything; Arcade Night gives covers a neon glow;
    // Gallery is calm and flat (its colours and serif type come from its theme).
    readonly property string deskSkin: app.settingsMap.desk_skin || ""
    Canvas {
        id: scanlines
        anchors.fill: parent
        z: 800
        enabled: false   // never takes a click
        visible: win.deskSkin === "phosphor" && !win.tv
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: requestPaint()
        onPaint: {
            const x = getContext("2d"); x.reset()
            x.fillStyle = "rgba(0,0,0,0.22)"
            for (let y = 0; y < height; y += 3) x.fillRect(0, y, width, 1)
            const g = x.createRadialGradient(width / 2, height / 2, Math.min(width, height) * 0.35, width / 2, height / 2, Math.max(width, height) * 0.75)
            g.addColorStop(0, "rgba(0,0,0,0)"); g.addColorStop(1, "rgba(0,0,0,0.45)")
            x.fillStyle = g; x.fillRect(0, 0, width, height)
        }
    }
    Rectangle {  // the phosphor's faint green glow
        anchors.fill: parent; z: 799; enabled: false
        visible: scanlines.visible
        color: Qt.alpha("#4dff88", 0.035)
    }

    // -------------------------------------------------------------------- dynamic island
    // Look > Island: a pill at the top of the library that turns into what is happening: the
    // download running (with its progress), the game being played (with the session's time), or
    // the time and date. It grows to fit and opens the downloads or the game on a click.
    Rectangle {
        id: island
        visible: !!app.settingsMap.look_island && !win.tv && !detail.visible
        z: 45
        readonly property var dl: (app.downloads || []).find(d => d.state === "running") || null
        readonly property var playing: (app.nowPlaying || [])[0] || null
        readonly property string kind: playing ? "play" : dl ? "dl" : "clock"
        readonly property var g: kind === "play" ? app.game(playing.key) : kind === "dl" ? app.game(dl.key) : ({})
        property string now: ""
        Timer { interval: 1000; repeat: true; running: island.visible; triggeredOnStart: true
                onTriggered: island.now = Qt.formatTime(new Date(), "HH:mm") + "  ·  " + Qt.formatDate(new Date(), "ddd d MMM") }
        x: sidebar.width + (win.width - sidebar.width - width) / 2
        y: 20
        height: 40
        width: islandRow.implicitWidth + 30
        Behavior on width { enabled: !app.still; NumberAnimation { duration: 320; easing.type: Easing.OutBack } }
        radius: 20
        color: Qt.alpha("black", islandHover.hovered ? 0.82 : 0.72)
        border.width: 1; border.color: Qt.alpha("white", 0.08)
        Row {
            id: islandRow
            anchors.centerIn: parent
            spacing: 10
            RoundedArt {
                visible: island.kind !== "clock"
                width: 22; height: 30; radius: 5; anchors.verticalCenter: parent.verticalCenter
                ArtImage { anchors.fill: parent; sources: island.g.covers || []; sourceSize.width: 60 }
            }
            Rectangle { visible: island.kind === "play"; width: 8; height: 8; radius: 4; color: "#6dc04b"; anchors.verticalCenter: parent.verticalCenter }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: island.kind === "clock" ? island.now : (island.g.title || "")
                color: "white"; font.pixelSize: 13; font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
            }
            Item {  // the download's progress, as a short bar and its percentage
                visible: island.kind === "dl"
                width: 110; height: 20; anchors.verticalCenter: parent.verticalCenter
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 66; height: 4; radius: 2; color: Qt.alpha("white", 0.2)
                    Rectangle { width: parent.width * Math.max(0, (island.dl ? island.dl.progress : 0) / 100); height: 4; radius: 2; color: theme.primary } }
                Text { x: 74; anchors.verticalCenter: parent.verticalCenter; text: island.dl && island.dl.progress >= 0 ? Math.floor(island.dl.progress) + "%" : "…"
                       color: Qt.alpha("white", 0.8); font.pixelSize: 12; font.features: { "tnum": 1 } }
            }
        }
        HoverHandler { id: islandHover; cursorShape: island.kind === "clock" ? Qt.ArrowCursor : Qt.PointingHandCursor }
        TapHandler { onTapped: { if (island.kind === "dl") win.need(downloadsBoxLoader).open(); else if (island.kind === "play") win.select(island.playing.key) } }
    }

    // -------------------------------------------------------------------- a cover opening up
    // Look > Covers open up: resting on a cover grows it into a wide card over its neighbours,
    // with the game's wide art (and its trailer, muted), its logo, the time played and Play.
    Item {
        id: expandCard
        z: 55
        visible: false
        property var g: ({})
        property string key: ""
        property string trailer: ""
        property real fromScale: 0.5
        width: 460; height: 300
        function showOver(card, k) {
            key = k; g = app.game(k); trailer = ""
            const p = card.mapToItem(win.contentItem, 0, 0)
            width = Math.round(Math.min(520, Math.max(380, card.width * 2.3)))
            height = Math.round(width * 0.62)
            x = Math.max(8, Math.min(win.width - width - 8, p.x + card.width / 2 - width / 2))
            y = Math.max(8, Math.min(win.height - height - 8, p.y + card.height / 2 - height / 2))
            fromScale = card.width / width
            visible = true
            grow.restart()
            const d = app.gameDetails(k)
            if (win.trailersOk && d.trailer) trailerSoon.restart()
        }
        function hide() { if (!visible) return; trailerSoon.stop(); trailer = ""; visible = false; win.quietUntil = Date.now() + 300 }
        Connections { target: app; enabled: expandCard.visible
                      function onDetailsReady(k, d) { if (k === expandCard.key && win.trailersOk && d.trailer && !expandCard.trailer) trailerSoon.restart() } }
        Timer { id: trailerSoon; interval: 600; onTriggered: expandCard.trailer = app.gameDetails(expandCard.key).trailer || "" }
        Timer { id: leaveTimer; interval: 180; onTriggered: if (!expandHover.hovered) expandCard.hide() }
        Connections { target: win; function onPopupOpenChanged() { if (win.popupOpen) expandCard.hide() } }
        ParallelAnimation {
            id: grow
            NumberAnimation { target: expandCard; property: "scale"; from: expandCard.fromScale; to: 1; duration: app.still ? 0 : 240; easing.type: Easing.OutCubic }
            NumberAnimation { target: expandCard; property: "opacity"; from: 0.3; to: 1; duration: app.still ? 0 : 180 }
        }
        // Takes every click and the hover (a click must never reach the cover underneath); a
        // click outside the buttons opens the game's page.
        MouseArea {
            id: expandHover
            anchors.fill: parent
            z: 1
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
            cursorShape: Qt.PointingHandCursor
            onContainsMouseChanged: if (!containsMouse) leaveTimer.restart()
            onClicked: mouse => { if (mouse.button === Qt.LeftButton) { const k = expandCard.key; expandCard.hide(); win.select(k) } }
            onWheel: wheel => { expandCard.hide(); wheel.accepted = false }
        }
        RectangularShadow {
            anchors.fill: parent; radius: 18; blur: 40; offset.y: 16
            color: Qt.alpha("black", 0.6)
            visible: GraphicsInfo.api !== GraphicsInfo.Software
        }
        Rectangle {
            id: expandBody
            anchors.fill: parent
            z: 2
            radius: 18
            color: theme.surfaceContainerHigh
            border.width: 1; border.color: Qt.alpha("white", 0.1)
            RoundedArt {
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: parent.height * 0.62
                radius: 18
                ArtImage {
                    anchors.fill: parent
                    sources: (expandCard.g.heroes || []).concat(expandCard.g.covers || [])
                    sourceSize.width: 1040
                }
                Loader {
                    anchors.fill: parent
                    active: expandCard.trailer !== "" && typeof canPlayVideo !== "undefined" && canPlayVideo
                    source: "TvTrailer.qml"
                    onLoaded: item.source = Qt.binding(() => expandCard.trailer)
                }
                Rectangle {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: parent.height * 0.55
                    gradient: Gradient {
                        GradientStop { position: 0; color: "transparent" }
                        GradientStop { position: 1; color: theme.surfaceContainerHigh }
                    }
                }
            }
            LogoTitle {
                anchors { left: parent.left; leftMargin: 18; bottom: infoRow.top; bottomMargin: 8 }
                logos: expandCard.g.logos || []
                title: expandCard.g.title || ""
                color: theme.onSurface
                pixelSize: 22
                logoHeight: Math.round(expandCard.height * 0.2)
                maxWidth: expandCard.width * 0.6
            }
            RowLayout {
                id: infoRow
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 16 }
                spacing: 10
                KButton {
                    theme: win.tinted(app.gameColour(expandCard.key))
                    primary: true
                    text: expandCard.g.installed ? qsTr("Play") : qsTr("Install")
                    iconName: expandCard.g.installed ? "play" : "download"
                    onClicked: { const k = expandCard.key; expandCard.hide(); if (expandCard.g.installed) win.activate(k); else win.install(k) }
                }
                KButton {
                    theme: win.theme
                    text: qsTr("Details")
                    onClicked: { const k = expandCard.key; expandCard.hide(); win.select(k) }
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    text: [expandCard.g.storeName || "", (expandCard.g.playtime || 0) > 0 ? qsTr("%1 h played").arg(Math.max(1, Math.round(expandCard.g.playtime / 3600))) : qsTr("Not played yet")].join("  \u00B7  ")
                    color: theme.onSurfaceVariant; font.pixelSize: 12; elide: Text.ElideLeft
                }
            }
        }
    }

    // -------------------------------------------------------------------- hover preview
    Item {
        id: preview
        property var g: ({})
        visible: false
        z: 50
        width: 260
        readonly property bool art: (g.heroes || []).length > 0
        height: pcol.implicitHeight + 26 + (art ? 78 : 0)
        opacity: visible ? 1 : 0
        scale: visible ? 1 : 0.96
        Behavior on opacity { NumberAnimation { duration: 140 } }
        Behavior on scale { enabled: !app.still; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        RectangularShadow {
            anchors.fill: parent
            visible: !app.light && GraphicsInfo.api !== GraphicsInfo.Software
            radius: 16; blur: 30; offset.y: 10
            color: Qt.alpha("black", 0.5)
        }
        RoundedArt {
            anchors.fill: parent
            radius: 16
            Rectangle { anchors.fill: parent; color: theme.surfaceContainerHigh }
            // The game's wide art along the top, fading into the card.
            ArtImage {
                id: previewArt
                visible: preview.art
                width: parent.width; height: 104
                sources: preview.visible ? (preview.g.heroes || []) : []
                sourceSize.width: 520
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200 } }
            }
            Rectangle {
                visible: preview.art
                width: parent.width; height: 104
                gradient: Gradient {
                    GradientStop { position: 0.35; color: "transparent" }
                    GradientStop { position: 1.0; color: Qt.alpha(theme.surfaceContainerHigh, 0.97) }
                }
            }
        }
        Rectangle {
            anchors.fill: parent; radius: 16; color: "transparent"
            border.width: 1; border.color: theme.dark === false ? Qt.alpha("black", 0.08) : Qt.alpha("white", 0.09)
        }
        Column {
            id: pcol
            x: 16; y: preview.art ? 90 : 14
            width: parent.width - 32
            spacing: 6
            Text { width: parent.width; text: preview.g.title || ""; color: theme.onSurface; font.pixelSize: 15; font.weight: Font.Bold; wrapMode: Text.WordWrap }
            Row { spacing: 6
                  StoreTile { anchors.verticalCenter: parent.verticalCenter; size: 16; store: preview.g.store || "" }
                  Text { text: (preview.g.storeName || "") + (preview.g.installed ? qsTr("  ·  installed") : qsTr("  ·  not installed")); color: theme.onSurfaceVariant; font.pixelSize: 12 } }
            Text { width: parent.width; visible: text !== ""; text: preview.g.key ? app.playedText(preview.g.playtime, preview.g.lastPlayed) : ""
                   color: theme.onSurfaceVariant; font.pixelSize: 12; wrapMode: Text.WordWrap }
            Text { visible: !!preview.g.status || !!preview.g.rating; color: theme.onSurfaceVariant; font.pixelSize: 12
                   text: [({ playing: qsTr("Playing"), want: qsTr("Want to play"), finished: qsTr("Finished"), dropped: qsTr("Dropped") })[preview.g.status] || "",
                          preview.g.rating ? "\u2605".repeat(preview.g.rating) : ""].filter(x => x).join("   ") }
            Text { visible: !!preview.g.protondb; color: theme.onSurfaceVariant; font.pixelSize: 12
                   text: qsTr("ProtonDB: ") + (preview.g.protondb || "").charAt(0).toUpperCase() + (preview.g.protondb || "").slice(1) }
        }
    }

    // -------------------------------------------------------------------- built-in sign-in window
    Loader {
        id: loginWindow
        active: false
        source: typeof webLogin !== "undefined" && webLogin ? "LoginWindow.qml" : ""
        Connections {
            target: loginWindow.item
            function onFallback() { app.loginBegin(loginWindow.item.store, true) }
        }
    }

    // Xbox on Linux: Microsoft's sign-in pages, for the Xbox backend (xboxauth.py).
    Loader {
        id: xboxLogin
        active: false
        source: typeof webLogin !== "undefined" && webLogin ? "XboxLogin.qml" : ""
        onLoaded: item.begin()
    }

    // Blizzard account: its own sign-in window and the hidden page that reads the owned games.
    // Loaded only once an account is linked (or being linked): it starts Chromium.
    Loader {
        id: blizzardSync
        active: false  // switched on by the first sync or sign-in (it starts Chromium)
        source: "BlizzardSync.qml"
    }
    // Loaded by file name only when needed: naming LoginWindow here would load Chromium at every start.
    Loader { id: blizzardLogin }

    // -------------------------------------------------------------------- screenshot viewer
    Popup {
        id: viewer
        onVisibleChanged: win.notePopup(viewer, visible)
        objectName: "viewer"
        property var shots: []
        property int at: 0
        function show(list, i) { shots = list || []; at = i; open() }
        function step(d) { if (shots.length) at = (at + d + shots.length) % shots.length }
        parent: Overlay.overlay
        x: 0; y: 0
        width: win.width; height: win.height
        modal: true
        focus: true
        padding: 0
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle { color: Qt.alpha("black", 0.92) }
        enter: Transition { enabled: !app.still; NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 180 } }
        exit: Transition { enabled: !app.still; NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 120 } }
        contentItem: Item {
            focus: true
            Keys.onLeftPressed: viewer.step(-1)
            Keys.onRightPressed: viewer.step(1)
            readonly property var shot: viewer.shots.length ? viewer.shots[viewer.at] : ({})
            Image {  // the small version shows at once; the full one replaces it when it arrives
                anchors.fill: parent; anchors.margins: 70
                source: parent.shot.thumb || ""
                fillMode: Image.PreserveAspectFit
                visible: full.status !== Image.Ready
            }
            Image {
                id: full
                anchors.fill: parent; anchors.margins: 70
                source: parent.shot.full || ""
                sourceSize.width: Math.ceil(Screen.width * app.dpr)
                fillMode: Image.PreserveAspectFit
                asynchronous: true
            }
            Round { anchors.left: parent.left; anchors.leftMargin: 14; anchors.verticalCenter: parent.verticalCenter; icon: "play"; rotation: 180; Accessible.name: qsTr("Previous screenshot"); visible: viewer.shots.length > 1; onTapped: viewer.step(-1) }
            Round { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; icon: "play"; Accessible.name: qsTr("Next screenshot"); visible: viewer.shots.length > 1; onTapped: viewer.step(1) }
            Round { anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 14; icon: "x"; Accessible.name: qsTr("Close"); onTapped: viewer.close() }
            Round { anchors.right: parent.right; anchors.top: parent.top; anchors.topMargin: 14; anchors.rightMargin: 70
                    visible: !!parent.shot.path; icon: "folder-open"; Accessible.name: qsTr("Show in folder"); onTapped: app.showInFolder(parent.shot.path) }
            Text {
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 26 }
                text: (viewer.at + 1) + " / " + viewer.shots.length
                color: Qt.alpha("white", 0.8)
                font.pixelSize: 14
            }
        }
    }

    // -------------------------------------------------------------------- toasts
    // After a session: "You played Celeste for 1 h 12 min", with stars, Finished and a note.
    Item {
        id: recap
        z: 999
        parent: Overlay.overlay
        property string key: ""
        property var d: ({})
        property bool shown: false
        width: 380; height: recapBody.implicitHeight + 32
        anchors { right: parent.right; bottom: parent.bottom; margins: 24 }
        visible: opacity > 0
        opacity: shown && !win.tv ? 1 : 0
        transform: Translate { y: recap.shown ? 0 : 24; Behavior on y { enabled: !app.still; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } } }
        Behavior on opacity { NumberAnimation { duration: app.still ? 0 : 220 } }
        Connections {
            target: app
            function onSessionRecap(key, d) { recap.key = key; recap.d = d; recapNote.visible = false; recap.shown = true; recapLife.restart() }
        }
        function hours(s) { return s >= 3600 ? (Math.round(s / 360) / 10) + " h" : Math.max(1, Math.round(s / 60)) + " min" }
        function len(m) { return m >= 60 ? Math.floor(m / 60) + " h " + (m % 60 ? m % 60 + " min" : "") : m + " min" }
        // Stays 14 s, or as long as the pointer is on it or the note is being written.
        Timer { id: recapLife; interval: 14000; running: false; onTriggered: if (!recapHover.hovered && !recapNote.activeFocus) recap.shown = false; else restart() }
        HoverHandler { id: recapHover }
        Rectangle {
            anchors.fill: parent
            radius: 20
            color: theme.surfaceContainerHigh
            border.width: 1
            border.color: theme.dark === false ? Qt.alpha("black", 0.08) : Qt.alpha("white", 0.1)
            RectangularShadow { z: -1; anchors.fill: parent; visible: !app.light && GraphicsInfo.api !== GraphicsInfo.Software
                                radius: parent.radius; blur: 32; offset.y: 10; color: Qt.alpha("black", 0.45) }
        }
        RowLayout {
            id: recapBody
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
            spacing: 14
            RoundedArt {
                Layout.alignment: Qt.AlignTop
                width: 64; height: 90; radius: 10
                Rectangle { anchors.fill: parent; color: theme.surfaceContainerHighest }
                ArtImage { anchors.fill: parent; sources: recap.d.covers || []; sourceSize.width: 128 }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                Text { Layout.fillWidth: true; text: qsTr("Good session"); color: theme.primary; font.pixelSize: 11; font.weight: Font.Bold
                       font.letterSpacing: 1.2; font.capitalization: Font.AllUppercase }
                Text { Layout.fillWidth: true; text: recap.d.title || ""; color: theme.onSurface; font.pixelSize: 16
                       font.family: app.titleFamily; font.weight: Font.DemiBold; elide: Text.ElideRight }
                Text { Layout.fillWidth: true; color: theme.onSurfaceVariant; font.pixelSize: 13; wrapMode: Text.WordWrap
                       text: qsTr("You played ") + recap.len(recap.d.minutes || 0) + (recap.d.total > 0 ? qsTr(" · ") + recap.hours(recap.d.total) + qsTr(" in total") : "") }
                Row {
                    spacing: 2
                    Repeater {
                        model: 5
                        Item {
                            required property int index
                            width: 24; height: 24
                            Icon { anchors.centerIn: parent; size: 18
                                   name: index < (recap.d.rating || 0) ? "star-filled" : "star"
                                   color: index < (recap.d.rating || 0) ? "#ffd166" : theme.outline }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: { const r = (recap.d.rating || 0) === index + 1 ? 0 : index + 1
                                                     app.setRating(recap.key, r); recap.d = Object.assign({}, recap.d, { rating: r }); recapLife.restart() } }
                        }
                    }
                }
                RowLayout {
                    spacing: 8
                    KButton { theme: win.theme; implicitHeight: 32; iconName: "check"
                              text: recap.d.status === "finished" ? qsTr("Finished") : qsTr("I finished it")
                              primary: recap.d.status === "finished"
                              onClicked: { app.setStatus(recap.key, "finished"); recap.d = Object.assign({}, recap.d, { status: "finished" }); recapLife.restart() } }
                    KButton { theme: win.theme; implicitHeight: 32; iconName: "bookmark"; text: qsTr("Note")
                              onClicked: { recapNote.visible = true; recapNote.text = app.game(recap.key).note || ""; recapNote.forceActiveFocus() } }
                    Item { Layout.fillWidth: true }
                    KButton { theme: win.theme; implicitHeight: 32; flat: true; iconName: "x"; onClicked: recap.shown = false }
                }
                KField {
                    id: recapNote
                    theme: win.theme
                    Layout.fillWidth: true
                    visible: false
                    placeholderText: qsTr("Where you got to, what to try next")
                    onAccepted: { app.setNote(recap.key, text); visible = false; recapLife.restart() }
                    onEditingFinished: app.setNote(recap.key, text)
                }
            }
        }
    }

    ListModel { id: toasts }
    Column {
        z: 1000
        parent: Overlay.overlay
        anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: 24 }
        spacing: 8
        Repeater {
            model: toasts
            Rectangle {
                id: toast
                required property string message
                required property int index
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(toastText.implicitWidth + 70, win.width - 80)
                height: Math.max(48, toastText.height + 26)
                radius: Math.min(24, height / 2)
                color: Qt.alpha(theme.surfaceContainerHighest, 0.96)
                border.width: 1
                border.color: theme.dark === false ? Qt.alpha("black", 0.08) : Qt.alpha("white", 0.1)
                RectangularShadow {
                    z: -1
                    anchors.fill: parent
                    visible: !app.light && GraphicsInfo.api !== GraphicsInfo.Software
                    radius: parent.radius; blur: 26; offset.y: 8
                    color: Qt.alpha("black", 0.45)
                }
                // How long it stays: a thin line in the accent that runs out.
                Rectangle {
                    anchors { bottom: parent.bottom; bottomMargin: 5; horizontalCenter: parent.horizontalCenter }
                    height: 2; radius: 1
                    width: (parent.width - 2 * parent.radius) * toast.life
                    color: Qt.alpha(toast.bad ? theme.error : theme.primary, 0.7)
                }
                property real life: 1
                NumberAnimation on life { from: 1; to: 0; duration: 5000; running: !app.still }
                // Slide up and fade in.
                opacity: 0
                transform: Translate { id: toastShift; y: 14 }
                Component.onCompleted: toastIn.start()
                ParallelAnimation {
                    id: toastIn
                    NumberAnimation { target: toast; property: "opacity"; to: 1; duration: app.still ? 0 : 200; easing.type: Easing.OutCubic }
                    NumberAnimation { target: toastShift; property: "y"; to: 0; duration: app.still ? 0 : 260; easing.type: Easing.OutCubic }
                }
                // An icon picked from what the message says.
                readonly property bool bad: /fail|could not|not (uploaded|synced|added|found|started)|rejected|error/i.test(message)
                readonly property string icon: bad ? "x"
                    : /^launching/i.test(message) ? "play"
                    : /update available|updates available/i.test(message) ? "arrow-up"
                    : /^removed|uninstall/i.test(message) ? "trash-2"
                    : /save|sync|upload|cloud/i.test(message) ? "cloud"
                    : /hidden/i.test(message) ? "eye-off"
                    : /cancel/i.test(message) ? "x"
                    : /installed|updated|added|is back|copied|in steam|ready/i.test(message) ? "check"
                    : "gamepad-2"
                Rectangle {
                    x: 12; anchors.verticalCenter: parent.verticalCenter
                    width: 28; height: 28; radius: 14
                    color: Qt.alpha(toast.bad ? theme.error : theme.primary, 0.18)
                    Icon { anchors.centerIn: parent; name: toast.icon; size: 15; color: toast.bad ? theme.error : theme.primary }
                }
                Text {
                    id: toastText
                    x: 50; anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, win.width - 144)
                    wrapMode: Text.WordWrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    text: toast.message
                    color: theme.onSurface
                    font.pixelSize: 13
                }
                Timer { interval: 5000; running: true; onTriggered: toasts.remove(0) }
                MouseArea {  // takes the click, so a card under the message does not open
                    anchors.fill: parent
                    onClicked: toasts.remove(toast.index)
                }
            }
        }
    }

    LookTour {
        id: lookTour
        objectName: "lookTour"
        x: Math.round((win.width - width) / 2)
        y: win.height - height - 28
        onShowGame: {
            const recent = app.recentGames
            const key = recent.length ? recent[0].key : (library.rowCount() > 0 ? library.keyAt(0) : "")
            if (key && (!detail.visible || win.selectedKey !== key)) win.select(key)
        }
        onHideGame: if (detail.visible) detail.close()
    }
}
