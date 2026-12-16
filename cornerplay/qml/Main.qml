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
    onVisibilityChanged: if (tv && tvPlaced && win.visibility === Window.Windowed) refull.restart()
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
    WindowBackdrop { id: backdrop }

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
            ScreenshotsPage {}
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
    JumpBox { id: jump }

    // Every keyboard shortcut on one card: F1, ? or the keyboard icon in the sidebar.
    Loader {
        id: keysBoxLoader
        active: false
        onLoaded: win.keysBox = item
        sourceComponent: Component {
            KeysBox {}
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
    ConflictBox { id: conflict }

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
    GameMenu { id: gameMenu }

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
            AddGameBox {}
    }
    }

    // -------------------------------------------------------------------- save backups
    Loader {
        id: savesBoxLoader
        active: false
        onLoaded: win.savesBox = item
        sourceComponent: Component {
            SavesBox {}
        }
    }

    // -------------------------------------------------------------------- health check
    // What changed on the system since a game last worked, and how to undo it (syschanges.py).
    Loader {
        id: changesBoxLoader
        active: false
        onLoaded: win.changesBox = item
        sourceComponent: Component {
            ChangesBox {}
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
            LogBox {}
        }
    }

    HealthBox { id: healthBox }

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
            ProblemBox {}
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
            PairBox {}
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
            TvPlayBox {}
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
            StreamBox {}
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
            DownloadsBox {}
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
            KeysEditBox {}
        }
    }

    // -------------------------------------------------------------------- collections
    // Which collections a game is in: one row per collection, tap to add or remove.
    Loader {
        id: collPickLoader
        active: false
        onLoaded: win.collPick = item
        sourceComponent: Component {
            CollectionPicker {}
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
    AccountsBox { id: accounts }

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
    SplashScreen { id: splash }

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
    CoverFlight { id: flyer }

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
    LibraryIsland { id: island }

    // -------------------------------------------------------------------- a cover opening up
    // Look > Covers open up: resting on a cover grows it into a wide card over its neighbours,
    // with the game's wide art (and its trailer, muted), its logo, the time played and Play.
    ExpandCard { id: expandCard }

    // -------------------------------------------------------------------- hover preview
    HoverPreview { id: preview }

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
    SessionRecap { id: recap }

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
