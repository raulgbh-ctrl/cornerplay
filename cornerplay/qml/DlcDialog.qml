import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs
import "protondb.js" as ProtonDB

// -------------------------------------------------------------------- DLC
// Built the first time it is needed (win.need), then kept: most people never open it,
// and every dialog built at start costs memory for the whole session.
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
        // the library refresh found DLC you just bought (or refunded): look again, keeping the list shown meanwhile
        function onDlcsStale(key) { if (key === dlc.key && dlc.opened) app.loadDlcs(dlc.key, true) }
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
