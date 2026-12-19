import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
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
        wantY = p.y
        open()
        place()
    }
    // Where the click was. The rows show or hide by the game, so the height is only right once the
    // menu is open: placed again then, it opens upward from the click when there is no room below.
    property real wantY: 0
    function place() {
        const h = implicitHeight
        y = wantY + h > win.height - 8 ? Math.max(8, wantY - h) : wantY
    }
    onImplicitHeightChanged: if (visible) place()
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
