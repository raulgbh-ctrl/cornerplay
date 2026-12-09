import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs
import "protondb.js" as ProtonDB

// -------------------------------------------------------------------- storage
// Every installed game by size, how full each drive is, and Move / Uninstall.
// Built the first time it is needed (win.need), then kept: most people never open it,
// and every dialog built at start costs memory for the whole session.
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
                        visible: !live.job && modelData.key !== "battlenet:battlenet-app"  // Battle.net games: Blizzard's uninstaller
                        text: armed ? qsTr("Sure?") : qsTr("Uninstall")
                        iconName: "trash-2"
                        onClicked: { if (!armed) { armed = true; return } armed = false; app.uninstall(modelData.key) }
                    }
                }
            }
        }
    }
}
