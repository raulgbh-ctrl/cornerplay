import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "protondb.js" as ProtonDB

// A game's page, right under its first screen: what you can do with it, what it is, and everything
// known about it in one quiet list. page is GamePage, win the main window.
ColumnLayout {
    id: ga
    required property var page
    required property var win
    readonly property var theme: page.tint
    readonly property var g: win.selected
    readonly property var info: page.info
    readonly property bool narrow: width < 900
    spacing: 22
    function reset() { calm(); noteField.text = win.selected.note || ""; noteField.forKey = win.selectedKey }
    function calm() { noteField.keep(); confirmRemove.armed = false; moreMenu.close() }

    // One line of the list: a name, what is known, and where a click leads.
    component Fact: Item {
        id: fact
        property string label
        property string value
        property string dot: ""
        property string tip: ""
        property bool link: false
        signal picked()
        visible: value !== ""
        Layout.fillWidth: true
        implicitHeight: Math.max(42, factValue.implicitHeight + 22)
        Accessible.role: link ? Accessible.Link : Accessible.StaticText
        Accessible.name: label + ": " + value
        Accessible.onPressAction: if (link) picked()
        Rectangle { width: parent.width; height: 1; color: ga.theme.outlineVariant; opacity: .7 }   // above each line: none hangs under the last
        Text { id: factLabel; y: 12; width: 118; text: fact.label; color: ga.theme.outline; font.pixelSize: 13; wrapMode: Text.WordWrap }
        Rectangle { visible: fact.dot !== ""; x: 124; y: 17; width: 8; height: 8; radius: 2; color: fact.dot || "transparent" }
        Text {
            id: factValue
            anchors { left: parent.left; leftMargin: fact.dot !== "" ? 140 : 124; right: parent.right; rightMargin: fact.link ? 20 : 0 }
            y: 11
            text: fact.value; textFormat: Text.PlainText
            color: fact.link && factHover.hovered ? ga.page.tint.primary : ga.theme.onSurface
            font.pixelSize: 14; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
        }
        Icon { visible: fact.link; anchors { right: parent.right; verticalCenter: parent.verticalCenter } name: "chevron-right"; size: 14
               color: factHover.hovered ? ga.page.tint.primary : ga.theme.outline }
        HoverHandler { id: factHover; enabled: fact.link; cursorShape: Qt.PointingHandCursor }
        TapHandler { enabled: fact.link; onTapped: fact.picked() }
        ToolTip.visible: fact.tip !== "" && factHover.hovered; ToolTip.delay: 500; ToolTip.text: fact.tip
    }

    // Fix it for me, trying one fix after another: which one, and the way out.
    RowLayout {
        visible: page.heal.at > 0
        Layout.fillWidth: true
        spacing: 12
        Text {
            Layout.maximumWidth: 720; wrapMode: Text.WordWrap
            color: theme.onSurface; font.pixelSize: 14
            text: qsTr("Trying fix %1 of %2: %3").arg(page.heal.at || 0).arg(page.heal.of || 0).arg(page.heal.label || "")
        }
        KButton { theme: page.tint; text: qsTr("Stop trying"); iconName: "x"; onClicked: app.healStop(win.selectedKey) }
        Item { Layout.fillWidth: true }
    }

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
        spacing: 8
        // Play anywhere: installed on the gaming PC, so it plays now, streamed from there.
        KButton {
            theme: page.tint
            visible: !win.selected.job && !win.selected.installed && !!win.selected.streamFrom
            text: qsTr("Stream from %1").replace("%1", win.selected.streamFrom || "")
            iconName: "tv"
            onClicked: app.streamGame(win.selectedKey)
        }
        // Play on TV (Sunshine here, Moonlight there): the dialog below walks through it.
        KButton {
            theme: page.tint
            visible: !win.selected.job && !!win.selected.installed
            text: qsTr("Play on TV")
            iconName: "tv"
            onClicked: { app.playOnTv(win.selectedKey); win.need(win.parts.tvPlayBoxLoader).open() }
        }
        KButton {
            theme: page.tint
            visible: !win.selected.job && !!win.selected.update
            text: qsTr("Update")
            iconName: "arrow-up"
            onClicked: app.update(win.selectedKey)
        }
        KButton {
            theme: page.tint
            visible: !!win.selected.job
            text: qsTr("Cancel")
            iconName: "x"
            onClicked: app.cancel(win.selectedKey)
        }
        KButton {
            theme: page.tint
            visible: !!win.selected.hasDlc && page.dlcCount !== 0
            text: page.dlcCount > 0 ? qsTr("DLC · ") + page.dlcCount : qsTr("DLC")
            iconName: "puzzle"
            onClicked: win.need(win.parts.dlcLoader).show(win.selectedKey, win.selected.title)
        }
        // Mods, for the games Cornerplay can mod (mods.py): how many are switched on.
        KButton {
            theme: page.tint
            visible: page.modInfo.gid !== undefined
            readonly property int n: (page.modInfo.enabled || 0) + (page.modInfo.workshop || 0)
            text: n ? qsTr("Mods \u00B7 ") + n : qsTr("Mods")
            iconName: "sliders-horizontal"
            onClicked: win.need(win.parts.modsPageLoader).show(win.selectedKey)
        }
        KButton {
            theme: page.tint
            text: win.selected.favourite ? qsTr("Favourited") : qsTr("Favourite")
            iconName: win.selected.favourite ? "star-filled" : "star"
            onClicked: app.toggleFavourite(win.selectedKey)
        }
        // Everything else, one click away.
        KButton {
            id: moreBtn
            theme: page.tint
            text: qsTr("More")
            iconName: "ellipsis"
            onClicked: moreMenu.opened ? moreMenu.close() : moreMenu.open()
            Popup {
                id: moreMenu
                onVisibleChanged: win.notePopup(moreMenu, visible)
                focus: true   // Escape closes it
                y: -height - 8
                width: 240
                padding: 6
                onClosed: confirmRemove.armed = false
                background: Rectangle { radius: 8; color: theme.surfaceContainerHigh; border.width: 1; border.color: theme.outlineVariant }
                contentItem: Column {
                    spacing: 2
                    MenuRow { icon: "bookmark"; text: (win.selected.collections || []).length ? qsTr("Collections · ") + win.selected.collections.length : qsTr("Add to a collection")
                              onPicked: { moreMenu.close(); win.need(win.parts.collPickLoader).show(win.selectedKey, win.selected.title) } }
                    MenuRow { icon: "settings-2"; text: qsTr("Options"); onPicked: { moreMenu.close(); win.need(win.parts.gameOptsLoader).show(win.selectedKey) } }
                    MenuRow { icon: "cloud"; text: qsTr("Save backups"); onPicked: { moreMenu.close(); win.need(win.parts.savesBoxLoader).show(win.selectedKey, win.selected.title) } }
                    MenuRow { icon: win.selected.hidden ? "eye" : "eye-off"; text: win.selected.hidden ? qsTr("Unhide") : qsTr("Hide")
                              onPicked: { moreMenu.close(); app.setHidden(win.selectedKey, !win.selected.hidden); page.close() } }
                    MenuRow {
                        id: confirmRemove
                        property bool armed: false
                        visible: !!win.selected.installed && !win.selected.job && win.selectedKey !== "battlenet:battlenet-app"  // its games go through Blizzard's uninstaller
                        icon: "trash-2"; danger: true
                        text: armed ? qsTr("Really uninstall?") : qsTr("Uninstall")
                        onPicked: { if (!armed) { armed = true; return } armed = false; moreMenu.close(); app.uninstall(win.selectedKey) }
                    }
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 18
        spacing: 56
        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 3
            Layout.alignment: Qt.AlignTop
            spacing: 14
            Heading { face: ga.page.face; visible: about.visible; text: qsTr("About") }
            Text {
                id: about
                visible: text !== ""
                Layout.fillWidth: true
                Layout.maximumWidth: 720
                text: ga.info.description || ""; textFormat: Text.PlainText
                color: Qt.tint("#dcd6d6", Qt.alpha(ga.page.tint.primary, .10)); font.pixelSize: 18; lineHeight: 1.5; wrapMode: Text.WordWrap
            }
            Text {
                visible: text !== ""
                Layout.fillWidth: true
                text: (ga.info.genres || []).join("   ·   ")
                color: ga.page.tint.primary; font.pixelSize: 14; font.weight: Font.DemiBold; wrapMode: Text.WordWrap
            }
            Item { implicitHeight: 14 }
            Heading { face: ga.page.face; text: qsTr("Your take") }
            RowLayout {
                Layout.fillWidth: true
                spacing: 18
                KCombo {
                    id: statusBox
                    theme: page.tint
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
                Item { Layout.fillWidth: true }
            }
            KField {
                id: noteField
                theme: page.tint
                Layout.fillWidth: true
                Layout.maximumWidth: 720   // as wide as the text above it
                iconName: "bookmark"
                placeholderText: qsTr("Your note (where you got to, what to try next)")
                // The game this note is for: another one can be picked while it is being typed.
                property string forKey: ""
                property bool typed: false
                function keep() { if (typed && forKey) { typed = false; app.setNote(forKey, text) } }
                onTextEdited: typed = true
                onEditingFinished: keep()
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
                                ga.page.load(true)
                            }
                        }
                    }
                }
            }

            FactList { visible: ga.narrow; Layout.topMargin: 14 }
        }
        FactList { visible: !ga.narrow; Layout.preferredWidth: 2; Layout.alignment: Qt.AlignTop }
    }
    component FactList: ColumnLayout {
        id: facts
        Layout.fillWidth: true
        spacing: 0
        readonly property string key: visible && ga.page.visible ? ga.g.key || "" : ""
        readonly property var run: key ? ((app.perfHistory(key).runs || [])[0] || null) : null
        readonly property var ach: ga.page.ach
        readonly property var reviews: ga.info.reviews || ({})
        readonly property var critic: ga.info.metacritic || ({})
        readonly property bool steam: !!ga.g.steamAppId
        Heading { face: ga.page.face; text: qsTr("The facts"); bottomPadding: 12 }
        Fact { label: qsTr("Developer"); value: ga.info.developer || "" }
        Fact { label: qsTr("Released"); value: ga.info.year ? String(ga.info.year) : "" }
        Fact { label: qsTr("How long"); value: ga.info.ttbLabel || "" }   // IGDB, when a key is set in Settings > Library
        Fact { label: qsTr("Time played")
               value: { const s = ga.g.playtime || 0; return s >= 3600 ? qsTr("%1 h").arg((s / 3600).toFixed(1).replace(/\.0$/, "")) : s >= 60 ? qsTr("%1 min").arg(Math.round(s / 60)) : qsTr("Not yet") } }
        Fact { label: qsTr("Last played"); value: ga.g.lastPlayed > 0 ? new Date(ga.g.lastPlayed * 1000).toLocaleDateString(Qt.locale(app.uiLocale), "d MMMM yyyy") : "" }
        // the count; a click lists them one by one (AchievementsDialog.qml)
        Fact {
            label: qsTr("Achievements"); link: true
            value: !(facts.ach.total || (facts.ach.partial && facts.ach.done)) ? ""
                   : (facts.ach.partial ? qsTr("%1 unlocked").arg(facts.ach.done || 0) : (facts.ach.done || 0) + " / " + (facts.ach.total || 0))
                     + (facts.ach.scoreTotal ? "  ·  " + (facts.ach.score || 0) + " / " + facts.ach.scoreTotal + " G" : "")
            onPicked: ga.win.need(ga.win.parts.achBoxLoader).show(ga.win.selectedKey, ga.g.title)
        }
        // The newest recorded session (perf.py): average and 1 % low, as the coach sees them
        Fact { label: qsTr("How it ran"); value: facts.run ? qsTr("%1 fps, lows of %2 (%3)").arg(Math.round(facts.run.avgFps)).arg(Math.round(facts.run.low1 || 0)).arg(facts.run.when || "") : "" }
        // What others think (Steam's reviews, Metacritic) and Valve's Steam Deck rating (details.py)
        Fact {
            readonly property var r: facts.reviews
            label: qsTr("Steam reviews"); link: true
            dot: r.percent >= 70 ? "#66c0f4" : r.percent >= 40 ? "#b9a074" : "#a34c25"
            value: r.total && facts.steam ? (r.label ? r.label + "  ·  " : "") + r.percent + "%  ·  " + (r.total >= 1000 ? Math.round(r.total / 1000) + "k" : r.total) : ""
            onPicked: app.openUrl("https://store.steampowered.com/app/" + ga.g.steamAppId + "#app_reviews_hash")
        }
        Fact { label: "Metacritic"; value: facts.critic.score ? String(facts.critic.score) : ""
               dot: facts.critic.score >= 75 ? "#66cc33" : facts.critic.score >= 50 ? "#ffcc33" : "#ff0000"
               link: !!facts.critic.url; onPicked: app.openUrl(facts.critic.url) }
        Fact {
            label: "ProtonDB"; link: true
            dot: ga.g.protondb ? ProtonDB.color(ga.g.protondb) : ""
            value: ga.g.protondb ? ProtonDB.label(ga.g.protondb) + (ga.g.protondbTrending && ga.g.protondbTrending !== ga.g.protondb
                                   ? "  ·  " + qsTr("trending %1").arg(ProtonDB.label(ga.g.protondbTrending)) : "") : ""
            onPicked: app.openUrl("https://www.protondb.com/app/" + ga.g.steamAppId)
        }
        Fact {
            readonly property string d: facts.steam ? ga.info.deck || "" : ""
            label: "Steam Deck"
            dot: d === "verified" ? "#59bf40" : d === "playable" ? "#ffc82c" : "#808080"
            value: d === "" ? "" : d === "verified" ? qsTr("Verified") : d === "playable" ? qsTr("Playable") : qsTr("Not supported")
        }
        // Controller support (Steam's store data); not full: Steam Input can map one.
        Fact {
            label: qsTr("Controller")
            link: ga.g.store === "steam" && ga.info.controller !== "full"
            value: ga.info.controller === undefined || !facts.steam ? "" : ga.info.controller === "full" ? qsTr("Full support")
                   : ga.info.controller === "partial" ? qsTr("Partial support") : qsTr("Mouse and keyboard")
            tip: qsTr("Set one up in Steam")
            onPicked: app.openUrl("steam://controllerconfig/" + ga.g.steamAppId)
        }
        Fact { label: qsTr("Version"); value: ga.g.store !== "gog" ? "" : ga.g.platform === "linux" ? qsTr("Linux version") : !ga.g.installed && ga.g.linuxVersion ? qsTr("Has a Linux version") : "" }
        // Where the game came from (your account, this PC, a giveaway, a family member)
        Fact { label: qsTr("Store"); value: ga.g.storeName || "" }
        Fact { label: qsTr("Why it's here"); value: facts.key ? app.whyHere(facts.key) : "" }
        Fact { label: qsTr("Size on disk"); value: { const b = ga.g.sizeBytes || 0; return b <= 0 ? "" : b >= 1073741824 ? (b / 1073741824).toFixed(1) + qsTr(" GB") : Math.max(1, Math.round(b / 1048576)) + " MB" } }
        Fact { label: qsTr("Folder"); link: true; tip: ga.g.installPath || ""
               value: ga.g.installed ? (ga.g.installPath || "").replace(/^\/home\/[^\/]+/, "~") : ""
               onPicked: app.openFolder(ga.g.installPath) }
    }
}
