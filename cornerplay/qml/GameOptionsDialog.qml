import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs
import "protondb.js" as ProtonDB

// -------------------------------------------------------------------- per-game options
// Built the first time it is needed (win.need), then kept: most people never open it,
// and every dialog built at start costs memory for the whole session.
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
    property var steamInput: ({ choices: [], current: "" })
    // Runs through Proton (Linux only: on Windows every game runs as it is)
    readonly property bool compat: !app.onWindows && (["epic", "gog", "amazon", "custom", "humble"].includes(game.store) || key === "battlenet:battlenet-app")
    // Runs without Proton: a GOG Linux version, or a Linux program added by hand.
    readonly property bool runsNative: game.platform === "linux"
    // A Steam game that Steam starts through Cornerplay (steamwrap.py): Cornerplay's options apply to it too.
    property bool wrapOn: false
    readonly property bool wrapped: !app.onWindows && game.store === "steam" && wrapOn
    readonly property bool tuned: compat || wrapped
    heading: qsTr("Options · ") + (game.title || "")
    headingIcon: "settings-2"  // as on the game menu's Options row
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
        steamInput = game.store === "steam" ? app.steamInput(k) : ({ choices: [], current: "" })
        optSteamInput.model = steamInput.choices
        optSteamInput.select(steamInput.current)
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
        optLook.select(opts.look === undefined ? "default" : opts.look)
        optWayland.select(opts.wayland === undefined ? "default" : opts.wayland)
        optDlls.text = opts.dll_overrides || ""
        optAudioLat.select(opts.audio_lowlat === true)
        optHdrDesk.select(opts.hdr_desktop === true)
        wrapOn = opts.steam_wrap === true
        optWrap.select(wrapOn)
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
            // Steam games: Steam's own per-game Steam Input override, set from here.
            Row2 {
                visible: gameOpts.game.store === "steam"
                label: qsTr("Steam Input (Steam's setting)")
                hint: gameOpts.steamInput.choices.length
                      ? qsTr("The same as the game's Properties → Controller in Steam. Turn it on if the game ignores your controller, off if it sees two controllers or the buttons are doubled. Cornerplay closes and reopens Steam to change it.")
                      : qsTr("Steam is not set up on this PC yet: start Steam and sign in once.")
                KCombo {
                    id: optSteamInput
                    theme: win.theme; Layout.fillWidth: true
                    enabled: gameOpts.steamInput.choices.length > 0 && !app.steamShortcut.busy
                    onActivated: app.setSteamInput(gameOpts.key, currentValue)
                }
            }
            Row2 {
                visible: gameOpts.game.store === "steam" && !app.onWindows
                label: qsTr("Cornerplay's options in Steam")
                hint: qsTr("Steam starts the game through Cornerplay (in its launch options), so the frame cap, MangoHud, GameMode, gamescope, HDR and the performance coach below work for it too. Cornerplay closes and reopens Steam to change it.")
                KCombo { id: optWrap; theme: win.theme; Layout.fillWidth: true
                         enabled: !app.steamShortcut.busy
                         model: [{ label: qsTr("Off"), value: false }, { label: qsTr("On"), value: true }]
                         onActivated: { gameOpts.wrapOn = currentValue === true; app.setGameOption(gameOpts.key, "steam_wrap", currentValue) } }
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
                visible: gameOpts.tuned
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
                visible: gameOpts.tuned && gameOpts.game.store !== "battlenet"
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
                visible: gameOpts.tuned && gameOpts.game.store !== "battlenet"
                spacing: 14
                Row2 {
                    Layout.fillHeight: true; Layout.preferredWidth: 1
                    label: qsTr("Frame cap")
                    KCombo { id: optCap; theme: win.theme; Layout.fillWidth: true
                             model: [{ label: qsTr("Use default"), value: "default" }, { label: qsTr("No cap"), value: 0 }]
                                    .concat(app.frameCaps(gameOpts.opts ? gameOpts.opts.fps_cap : 0).map(f => ({ label: f + " fps", value: f })))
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
                visible: gameOpts.tuned && gameOpts.game.store !== "battlenet"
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
                visible: gameOpts.tuned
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
            // Its banner, opening and Play button follow what the game is about (identity.py); this says otherwise.
            Row2 {
                label: qsTr("Look")
                hint: qsTr("The world its banner and Play button take after, and the emblem that goes with it. Normally the game's own story, tags and artwork decide.")
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    KCombo { id: optLook; theme: win.theme; Layout.fillWidth: true; model: [{ label: qsTr("Chosen by the game"), value: "default" }].concat(app.looks())
                             onActivated: { app.setGameOption(gameOpts.key, "look", currentValue); app.lookChanged(gameOpts.key) } }
                    KButton { theme: win.theme; text: qsTr("Another emblem"); onClicked: app.anotherEmblem(gameOpts.key) }
                    KButton { theme: win.theme; text: qsTr("Reset"); onClicked: { optLook.select("default"); app.setGameOption(gameOpts.key, "look", "default"); app.resetLook(gameOpts.key) } }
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
                radius: 8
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
