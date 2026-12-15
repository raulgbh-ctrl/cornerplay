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
        peer_reports: true, show_protondb: true, steam_games: true, stream_fit: true, stream_exact: true, stream_screen_off: true,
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
    // TV mode stays full screen. A game's window opening on the same workspace takes full screen
    // from it (Hyprland's misc:on_focus_under_fullscreen, other compositors alike), and nothing
    // asked for it back: after the game, TV mode was a small window. Asked again once no game
    // is running (never during one: that would take full screen from the game), and whenever
    // the window is used again.
    function keepFullscreen() {
        if (!tv || !tvPlaced || hiddenAtStart || !win.visible || (app.nowPlaying || []).length > 0) return
        if (win.visibility !== Window.FullScreen) win.showFullScreen()
        else app.tvKeepFullscreen()  // Qt thinks it still is: ask the compositor (Hyprland)
    }
    Timer { id: refull; interval: 600; onTriggered: win.keepFullscreen() }
    onVisibilityChanged: if (tv && tvPlaced && visibility === Window.Windowed) refull.restart()
    Connections { target: app; function onNowPlayingChanged() { if (win.tv && (app.nowPlaying || []).length === 0) refull.restart() } }
    property string selectedKey: ""
    // Dialogs built on first use (see their Loaders): null until then. win.need(loader) builds
    // one (synchronously) and returns it; reads elsewhere check for null first.
    // The library's grid, search box and welcome card (LibraryArea.qml), by their old names.
    readonly property Item grid: libraryArea.gridView
    readonly property Item search: libraryArea.searchField
    readonly property Item welcome: libraryArea.welcomeCard
    function need(loader) { loader.active = true; return loader.item }
    function showAchievements(key) { win.need(achBoxLoader).show(key, "") }  // a game's achievements, one by one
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
    property var achBox: null   // a game's achievements (AchievementsDialog.qml), once opened
    property var pairBox: null
    property var storePage: null
    property var modsPage: null
    readonly property bool storeOpen: !!storePage && storePage.opened
    property var detail: null   // the game's page (GamePage.qml), once a game has been opened
    readonly property bool detailOpen: !!detail && detail.visible
    // What the game's page opens, as it cannot name this file's ids itself.
    readonly property var parts: ({ tvPlayBoxLoader: tvPlayBoxLoader, dlcLoader: dlcLoader, achBoxLoader: achBoxLoader, modsPageLoader: modsPageLoader,
                                    collPickLoader: collPickLoader, gameOptsLoader: gameOptsLoader, storageLoader: storageLoader,
                                    savesBoxLoader: savesBoxLoader, changesBoxLoader: changesBoxLoader, viewer: viewer,
                                    lookSave: lookSave, lookLoad: lookLoad, bgFile: bgFile, lookTour: lookTour, romDest: romDest,
                                    syncDest: syncDest, backupDest: backupDest, restoreFile: restoreFile,
                                    pairBoxLoader: pairBoxLoader, streamBoxLoader: streamBoxLoader })
    function say(message) { toasts.append({ message: message }) }
    property var prefs: null    // Settings (SettingsPage.qml), once opened
    readonly property bool prefsOpen: !!prefs && prefs.visible
    readonly property string prefsQuery: prefs ? prefs.query : ""   // Settings' search: Row2 and Toggle light up on a hit
    function needPrefs() {
        if (!win.prefs) win.prefs = prefsComponent.createObject(win, { win: win, theme: Qt.binding(() => win.theme) })
        return win.prefs
    }
    function openStore() { win.need(storePageLoader).open() }
    function openMods(key) { win.need(modsPageLoader).show(key) }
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
        if (selected.key) win.needPage().open()
    }
    // Play straight away when it is clear which copy to start; otherwise open the game's panel.
    // Install from a button: the Install window first when it applies (Epic, GOG, Amazon), else straight away.
    function install(key) {
        if (app.installAsks(key)) installBox.ask(key)
        else app.install(key)
    }
    // Play, unless an update is waiting: then ask whether to update first or play what is installed.
    function playOrUpdate(key) {
        const g = app.game(key)
        if (g && g.installed && g.update && !g.job) { win.need(updateAskLoader).ask(key, g.title || ""); return }
        app.play(key)
    }
    function activate(key) {
        const target = app.launchTarget(key)
        if (target) { app.uiSound("desk:select"); win.playOrUpdate(target); return }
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

    onActiveChanged: if (active) { app.windowActivated(); if (tv) refull.restart() }  // refull: TV mode back to full screen

    Connections {
        target: app
        function onGameChanged(key) {
            if (win.selectedKey && (key === "" || key === win.selectedKey)) {
                const g = app.game(win.selectedKey)
                if (g.key) win.selected = g
                else if (win.detail) win.detail.close()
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
    Shortcut { sequence: "Ctrl+F"; onActivated: win.prefsOpen ? win.prefs.find.forceActiveFocus() : search.forceActiveFocus() }
    Shortcut { sequence: "Ctrl+R"; onActivated: app.refresh("", true) }
    Shortcut { sequence: "F5"; onActivated: app.refresh("", true) }
    Shortcut { sequence: "F11"; onActivated: win.tv = !win.tv }
    Shortcut { sequence: "F10"; enabled: !win.tv; onActivated: win.tv = true }  // the controller's Guide button
    Shortcut { sequence: "Ctrl+Q"; onActivated: Qt.quit() }
    // Quick ways to the tools in the sidebar; F1 (or ?) lists every key.
    Shortcut { sequence: "Ctrl+,"; enabled: !win.tv; onActivated: win.needPrefs().open() }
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
                  s.leftovers = [{ path: "/smoke/epic/Demo", name: "epic/Demo", bytes: 1024, size: "1 KB", saves: 2 }] } },
            { name: "friendsPage", dialog: () => win.friendsPage, open: k => win.need(friendsPageLoader).show() },
            { name: "picker", dialog: () => win.picker, open: k => win.need(pickerLoader).show() },
            { name: "statsBox", dialog: () => win.statsBox, open: k => win.need(statsBoxLoader).show() },
            { name: "dlc", dialog: () => win.dlc, open: k => win.need(dlcLoader).show(k, "Smoke") },
            { name: "achBox", dialog: () => win.achBox, open: k => win.need(achBoxLoader).show(k, "Smoke") }
        ]
    }
    function smokeStep(step, key) {
        const tabs = 6  // Settings' tabs (SettingsPage.qml); __main__.py's smoke test counts the same steps
        if (step < tabs) { const p = win.needPrefs(); p.tab = step; if (!p.visible) p.open() }
        else if (step === tabs) { if (win.prefs) win.prefs.close(); if (key) win.need(gameOptsLoader).show(key) }
        else if (step === tabs + 1) (win.gameOpts && win.gameOpts.close())
        else {  // then each dialog that is built only when first opened (win.need): one at a time
            for (const d of win.smokeLazy().map(l => l.dialog())) if (d && d.visible) d.close()
            const l = win.smokeLazy()[step - tabs - 2]
            if (l) l.open(key)
            return "lazy " + (l ? l.name + " " + !!(l.dialog() && l.dialog().visible) : "(done)")
        }
        return "settings " + (!!win.prefs && (win.prefs.opened || win.prefs.visible)) + " tab " + (win.prefs ? win.prefs.tab : 0) + ", options " + (!!win.gameOpts && (win.gameOpts.opened || win.gameOpts.visible)) + " " + (win.gameOpts ? win.gameOpts.key : "")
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
    // Slate can show the names too (Settings > Appearance, or the button by Settings in the sidebar).
    readonly property bool rail: width < 1080 || (slate && app.settingsMap.side_names !== true)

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
    readonly property bool popupOpen: openPopups.length > 0 || win.detailOpen || login.visible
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
        if (["grid", "list", "logos", "boxes", "shelves"].indexOf(v) === -1) v = "grid"  // an old or hand-edited value: covers, never a blank page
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
        Sidebar { id: sidebar }

        // ---------------------------------------------------------------- library
        LibraryArea { id: libraryArea }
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
        sourceComponent: Component { FriendsDialog { } }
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
            { t: qsTr("Settings"), i: "sliders-horizontal", k: "Ctrl+,", run: () => win.needPrefs().open() },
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

    // The game's page (GamePage.qml): built the first time a game is opened (win.needPage), then
    // kept. win goes in as an initial property, so the page's bindings never see it missing.
    Component { id: gamePageComponent; GamePage { } }
    function needPage() {
        if (!win.detail) {
            const page = gamePageComponent.createObject(win, { win: win, theme: Qt.binding(() => win.theme),
                                                               x: Qt.binding(() => sidebar.width),
                                                               width: Qt.binding(() => win.width - sidebar.width) })
            page.aboutToHide.connect(flyer.back)
            win.detail = page
        }
        return win.detail
    }


    // -------------------------------------------------------------------- store
    // Built the first time the store is opened (win.need), then kept.
    Loader {
        id: storePageLoader
        active: false
        onLoaded: win.storePage = item
        sourceComponent: Component {
            StorePage {
                objectName: "storePage"
                theme: win.theme
                x: sidebar.width; y: 0
                width: win.width - sidebar.width; height: win.height
            }
        }
    }
    Connections {  // picking a store or a list in the sidebar goes back to the library
        target: library
        enabled: !!win.storePage
        function onStoreFilterChanged() { win.storePage.close() }
        function onShelfChanged() { win.storePage.close() }
        function onShowHiddenChanged() { win.storePage.close() }
    }

    // -------------------------------------------------------------------- mods
    // Built the first time a game's mods are opened (win.need), then kept.
    Loader {
        id: modsPageLoader
        active: false
        onLoaded: win.modsPage = item
        sourceComponent: Component { ModsPage { objectName: "modsPage"; theme: win.theme } }
    }
    Connections {
        target: app
        // A Nexus "Mod Manager Download" link arrived: show that game's mods while it installs.
        function onModsOpenRequested(key) { const m = win.need(modsPageLoader); if (!m.opened || m.gameKey !== key) m.show(key) }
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
        sourceComponent: Component { StorageDialog { } }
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
            MenuRow {  // Play anywhere: the gaming PC has it, so it plays now, streamed
                visible: !gameMenu.g.job && !gameMenu.g.installed && !!gameMenu.g.streamFrom
                icon: "tv"
                text: qsTr("Stream from %1").replace("%1", gameMenu.g.streamFrom || "")
                onPicked: { const k = gameMenu.key; gameMenu.close(); app.streamGame(k) }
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
                visible: !!gameMenu.g.installed && !gameMenu.g.job && gameMenu.key !== "battlenet:battlenet-app" && gameMenu.g.store !== "retro"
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
        sourceComponent: Component { PickerDialog { } }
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
                              : savesBox.meta.found ? qsTr("Backed up before each start. Kept: the last %1, then one a day for a week and one a week for two months; a pinned one stays for good. Restoring keeps a copy of what is there now.").arg(app.settingsMap.backup_keep)
                              : qsTr("No saves on this PC yet: they are backed up once the game has made some.")
                    }
                    // the other PCs' latest saves (the sync folder or the cloud drive)
                    Repeater {
                        model: savesBox.meta.others || []
                        Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            height: 52; radius: 12
                            color: Qt.alpha(theme.primary, 0.12)
                            Column {
                                x: 14; anchors.verticalCenter: parent.verticalCenter
                                Text { text: qsTr("From %1").arg(modelData.from); color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold }
                                Text { text: qsTr("Its latest save, %1").arg(modelData.when); color: theme.onSurfaceVariant; font.pixelSize: 12 }
                            }
                            KButton {
                                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                theme: win.theme
                                text: savesBox.armed === "pc:" + modelData.machine ? qsTr("Really put back?") : qsTr("Use this one")
                                iconName: "download"
                                onClicked: { if (savesBox.armed !== "pc:" + modelData.machine) { savesBox.armed = "pc:" + modelData.machine; return }
                                             savesBox.armed = ""; app.takeSavesFrom(savesBox.key, modelData.machine) }
                            }
                        }
                    }
                    Flickable {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(backupCol.implicitHeight, win.height * 0.45)
                        contentHeight: backupCol.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: ScrollBar { policy: backupCol.implicitHeight > height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
                    ColumnLayout {
                        id: backupCol
                        width: parent.width
                        spacing: 8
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
                                id: restoreBtn
                                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                theme: win.theme
                                text: savesBox.armed === modelData.name ? qsTr("Really put back?") : qsTr("Restore")
                                iconName: "refresh-cw"
                                onClicked: { if (savesBox.armed !== modelData.name) { savesBox.armed = modelData.name; return }
                                             savesBox.armed = ""; app.restoreSaves(savesBox.key, modelData.name) }
                            }
                            KButton {
                                id: pinBtn
                                anchors { right: restoreBtn.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                theme: win.theme; iconName: "bookmark"; primary: !!modelData.pinned
                                ToolTip.visible: hovered; ToolTip.text: modelData.pinned ? qsTr("Pinned: kept for good. Unpin") : qsTr("Pin: keep this one for good")
                                onClicked: app.pinSaves(savesBox.key, modelData.name, !modelData.pinned)
                            }
                        }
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
                function show(k, title, since) { heading = qsTr("What changed · ") + (title || app.game(k).title || ""); r = since ? app.whatChangedSince(k, since) : app.whatChanged(k); open() }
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
                                  : changesBox.r.since ? (changesBox.r.ranWell ? qsTr("Updated since it last ran well, on %1:") : qsTr("Updated since you last played it on %1:")).replace("%1", changesBox.r.since)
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
    Connections { target: app; function onLaunchProblem(key, p) { if (win.tv) return  // TV mode has its own (TvView's problem sheet)
                                                                   const b = win.need(problemBoxLoader); b.key = key; b.p = p; b.open() } }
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
                property bool canHeal: false
                onAboutToShow: canHeal = app.canHeal(key)
                heading: (p.title || qsTr("The game")) + qsTr(" closed right away")
                headingIcon: "x"
                width: Math.min(win.width - 60, 540)
                contentItem: ColumnLayout {
                    spacing: 12
                    // The cause, unless it only says again what the heading says ("It closed right away").
                    Text { Layout.fillWidth: true; text: problemBox.p.cause || ""; color: theme.onSurface; font.pixelSize: 16; font.weight: Font.DemiBold; wrapMode: Text.WordWrap
                           visible: text !== "" && problemBox.heading.toLowerCase().indexOf(text.toLowerCase().replace(/^it /, "")) === -1 }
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
                        // Fix it for me (healing.py): tries the fixes that suit this, starting the game after each
                        KButton { theme: win.theme; primary: true; visible: !problemBox.p.gaveUp && problemBox.canHeal
                                  text: qsTr("Fix it for me"); iconName: "sparkles"
                                  onClicked: { app.healStart(problemBox.key); problemBox.close() } }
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
                        onClicked: { streamBox.close(); const p = win.needPrefs(); p.tab = 5; p.open() }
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
        sourceComponent: Component { StatsDialog { } }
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
        id: updateAskLoader
        active: false
        sourceComponent: Component {
            KDialog {
                id: updateAsk
                theme: win.theme
                property string key: ""
                property string title: ""
                heading: qsTr("Update available")
                headingIcon: "arrow-up"
                width: Math.min(win.width - 60, 440)
                function ask(k, t) { key = k; title = t; open() }
                onOpened: updateFirst.forceActiveFocus()
                contentItem: ColumnLayout {
                    spacing: 14
                    Text {
                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                        text: qsTr("%1 has an update waiting. Update it first, or play the version you have now?").arg(updateAsk.title)
                        color: win.theme.onSurface; font.pixelSize: 14
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        KButton { id: updateFirst; theme: win.theme; primary: true; Layout.fillWidth: true; iconName: "arrow-up"; text: qsTr("Update first")
                                  onClicked: { app.update(updateAsk.key); updateAsk.close() } }
                        KButton { theme: win.theme; Layout.fillWidth: true; iconName: "play"; text: qsTr("Play now")
                                  onClicked: { app.play(updateAsk.key); updateAsk.close() } }
                    }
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
        sourceComponent: Component { DlcDialog { } }
    }
    // A game's achievements one by one, from the achievements pill on its page.
    Loader {
        id: achBoxLoader
        active: false
        onLoaded: win.achBox = item
        sourceComponent: Component { AchievementsDialog { } }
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
                                text: app.steamWebLinked && app.steamWebExpired
                                      ? qsTr("Steam wants you to sign in again: until then Steam Family's games are missing. ")
                                        + "<a href=\"in\">" + qsTr("Sign in to Steam") + "</a>"
                                      : app.steamWebLinked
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
                                    else { accounts.close(); const p = win.needPrefs(); p.tab = 4; p.open() }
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

    // -------------------------------------------------------------------- small pieces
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

    // One row of a small menu.




    // A home section's title: click to fold it away; arrows on hover move it up or down.






    // Settings (SettingsPage.qml): built the first time it is opened (win.needPrefs), then kept.
    Component { id: prefsComponent; SettingsPage { } }

    // -------------------------------------------------------------------- per-game options
    // Built the first time it is needed (win.need), then kept: most people never open it,
    // and every dialog built at start costs memory for the whole session.
    Loader {
        id: gameOptsLoader
        active: false
        onLoaded: win.gameOpts = item
        sourceComponent: Component { GameOptionsDialog { } }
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
        running: win.animOk && win.animCount > 0 && grid.visible && !win.detailOpen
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
            // (the page's x reads 0 until it has opened: it always sits right of the sidebar)
            const d = win.needPage()
            return Qt.rect(sidebar.width + d.leftPadding, d.topPadding + d.pageTop - d.flick.contentY, 220, 320)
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
            win.needPage().coverBox.opacity = 0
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
            onFinished: { flyer.visible = false; if (win.detail) win.detail.coverBox.opacity = 1; if (!flight.opening) flyer.key = "" }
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
        visible: !!app.settingsMap.look_island && !win.tv && !win.detailOpen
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
        // Room for the wide art only once it has loaded: a link that fails (or is slow) left an
        // empty block on top of the card. The card grows into it smoothly when it arrives.
        readonly property bool art: (g.heroes || []).length > 0 && previewArt.status === Image.Ready
        height: pcol.implicitHeight + 26 + (art ? 78 : 0)
        Behavior on height { enabled: !app.still && preview.visible; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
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
            Behavior on y { enabled: !app.still && preview.visible; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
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
        property var unlocked: []   // achievements unlocked in the session (app.achievementsUnlocked)
        property bool shown: false
        width: 380; height: recapBody.implicitHeight + 32
        anchors { right: parent.right; bottom: parent.bottom; margins: 24 }
        visible: opacity > 0
        opacity: shown && !win.tv ? 1 : 0
        transform: Translate { y: recap.shown ? 0 : 24; Behavior on y { enabled: !app.still; NumberAnimation { duration: 260; easing.type: Easing.OutCubic } } }
        Behavior on opacity { NumberAnimation { duration: app.still ? 0 : 220 } }
        Connections {
            target: app
            function onSessionRecap(key, d) { recap.key = key; recap.d = d; recap.unlocked = []; recapNote.visible = false; recap.shown = true; recapLife.restart() }
            // A moment after the game closed: the session's achievements. On the card while it
            // shows; otherwise a toast, for the ones nobody told you of yet (Steam's own pop-up did).
            function onAchievementsUnlocked(key, items) {
                if (recap.shown && recap.key === key) { recap.unlocked = items; recapLife.restart(); return }
                if (items.length && !win.tv && items.some(a => a.told === false))
                    win.say(items.length === 1 ? qsTr("Achievement unlocked in %1: %2").arg(app.game(key).title || "").arg(items[0].name)
                                               : qsTr("%1 achievements unlocked in %2").arg(items.length).arg(app.game(key).title || ""))
            }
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
                // The achievements you got in it; a click lists the game's (AchievementsDialog.qml).
                RowLayout {
                    Layout.fillWidth: true
                    visible: recap.unlocked.length > 0
                    spacing: 6
                    Icon { name: "trophy"; size: 14; color: "#f2c230" }
                    Text { Layout.fillWidth: true; color: theme.onSurface; font.pixelSize: 13; elide: Text.ElideRight
                           text: (recap.unlocked.length === 1 ? qsTr("1 achievement: ") : qsTr("%1 achievements: ").arg(recap.unlocked.length))
                                 + recap.unlocked.map(a => a.name).join(", ") }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { win.need(achBoxLoader).show(recap.key, recap.d.title || ""); recap.shown = false } }
                }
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
        // TV mode: along the top, in the empty band between the menu and the clock. At the bottom
        // a message sat on the focused cover's frame and the button hints.
        anchors.horizontalCenter: parent.horizontalCenter
        y: win.tv ? Math.round(parent.height * 0.05) : parent.height - height - 24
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
                transform: Translate { id: toastShift; y: win.tv ? -14 : 14 }  // in from the edge it sits at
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
            if (key && (!win.detailOpen || win.selectedKey !== key)) win.select(key)
        }
        onHideGame: if (win.detailOpen) win.detail.close()
    }
}
