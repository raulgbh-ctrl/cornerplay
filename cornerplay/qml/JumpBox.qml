import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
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
