import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// A game's achievements one by one (Steam, GOG, Epic, Xbox): what you have and when, what is left and
// how rare each is. Opened from the achievements pill on a game's page (appparts/achieve.py).
// Built the first time it is needed (win.need), then kept.
KDialog {
    id: achBox
    objectName: "achievements"
    theme: win.theme
    heading: qsTr("Achievements")
    headingIcon: "trophy"
    width: Math.min(win.width - 60, 640)
    property string key: ""
    property var info: ({})
    property string filter: ""   // "" every one, "done", "left"
    readonly property var items: info.items || []
    readonly property var shown: filter === "done" ? items.filter(a => a.done)
                               : filter === "left" ? items.filter(a => !a.done) : items
    function show(k, title) {
        key = k; filter = ""
        heading = qsTr("Achievements · ") + (title || app.game(k).title || "")
        achList.tallest = 0   // before the rows arrive: they set it again
        info = app.achievementList(k)
        open()
    }
    Connections {
        target: app
        function onAchievementListReady(k, d) { if (k === achBox.key) achBox.info = d }
    }
    function when(t) { return t ? new Date(t * 1000).toLocaleDateString(Qt.locale(app.uiLocale), "d MMM yyyy") : "" }
    // Rarer than 5% of players: gold; rarer than 20%: the theme's colour.
    function rareColour(p) { return p >= 0 && p < 5 ? "#f2c230" : p >= 0 && p < 20 ? theme.primary : theme.onSurfaceVariant }

    contentItem: ColumnLayout {
        spacing: 14
        // How far you are: the count, the bar, and Xbox's gamerscore.
        ColumnLayout {
            Layout.fillWidth: true
            visible: achBox.items.length > 0
            spacing: 8
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    color: theme.onSurface; font.pixelSize: 15; font.weight: Font.DemiBold
                    text: achBox.info.partial ? qsTr("%1 unlocked").arg(achBox.info.done || 0)
                                              : qsTr("%1 of %2 unlocked").arg(achBox.info.done || 0).arg(achBox.info.total || 0)
                }
                Text {
                    visible: !!achBox.info.scoreTotal && !!achBox.info.unit
                    color: theme.onSurfaceVariant; font.pixelSize: 13
                    text: (achBox.info.score || 0) + " / " + (achBox.info.scoreTotal || 0) + " " + (achBox.info.unit || "")
                }
                Text {
                    visible: !achBox.info.partial && !!achBox.info.total
                    color: theme.onSurfaceVariant; font.pixelSize: 13
                    text: Math.round(100 * (achBox.info.done || 0) / Math.max(1, achBox.info.total || 0)) + "%"
                }
            }
            Rectangle {
                Layout.fillWidth: true
                visible: !achBox.info.partial
                height: 6; radius: 3
                color: theme.surfaceContainerHighest
                Rectangle {
                    height: parent.height; radius: 3
                    width: parent.width * Math.min(1, (achBox.info.done || 0) / Math.max(1, achBox.info.total || 0))
                    color: achBox.info.total && achBox.info.done === achBox.info.total ? "#f2c230" : theme.primary
                    Behavior on width { enabled: !app.still; NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                }
            }
            Text {
                Layout.fillWidth: true
                visible: !!achBox.info.partial
                color: theme.onSurfaceVariant; font.pixelSize: 12; wrapMode: Text.WordWrap
                text: qsTr("This game only shows the achievements you have unlocked.")
            }
        }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            visible: achBox.items.length > 0 && !achBox.info.partial
            Repeater {
                model: [{ id: "", name: qsTr("All") }, { id: "done", name: qsTr("Unlocked") }, { id: "left", name: qsTr("Still to get") }]
                delegate: Chip2 {
                    required property var modelData
                    label: modelData.name
                    on: achBox.filter === modelData.id
                    onPicked: achBox.filter = modelData.id
                }
            }
        }
        // Why there is nothing to show, with the way to fix it when there is one.
        ColumnLayout {
            Layout.fillWidth: true
            visible: achBox.items.length === 0
            spacing: 10
            Text {
                Layout.fillWidth: true
                color: theme.onSurfaceVariant; font.pixelSize: 13; wrapMode: Text.WordWrap
                text: achBox.info.why === "loading" ? qsTr("Looking up achievements…")
                    : achBox.info.why === "steam_key" ? qsTr("Steam lists your achievements to Cornerplay when you sign in to Steam (Accounts) or add a Steam Web API key in Settings > Library.")
                    : achBox.info.why === "signin" ? qsTr("Sign in to this game's store (Accounts) to see its achievements.")
                    : achBox.info.why === "offline" ? qsTr("The store did not answer. Try again in a moment.")
                    : qsTr("No achievements for this game.")
            }
            KButton {
                theme: win.theme
                visible: achBox.info.why === "steam_key"
                text: qsTr("Open Settings > Library"); iconName: "settings"
                onClicked: { achBox.close(); const p = win.needPrefs(); p.tab = 4; p.open() }
            }
        }
        ListView {
            id: achList
            Layout.fillWidth: true
            // as tall as the longest list shown since the window opened: the filters don't make it jump
            property real tallest: 0
            onContentHeightChanged: tallest = Math.max(tallest, contentHeight)
            Layout.preferredHeight: Math.min(tallest, Math.max(240, win.height - 300))
            visible: achBox.shown.length > 0
            clip: true
            spacing: 6
            model: achBox.shown
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: KScrollBar { }
            delegate: Rectangle {
                id: achRow
                required property var modelData
                readonly property bool secret: modelData.hidden && !modelData.done
                width: achList.width - 10
                height: Math.max(64, achInfo.implicitHeight + 18)
                radius: 12
                color: theme.surfaceContainerHigh
                opacity: modelData.done ? 1 : 0.78
                Accessible.role: Accessible.ListItem
                Accessible.name: (secret ? qsTr("Hidden achievement") : modelData.name) + ", " + (modelData.done ? qsTr("unlocked") : qsTr("locked"))
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    anchors.rightMargin: 14
                    spacing: 14
                    Rectangle {
                        Layout.preferredWidth: 48; Layout.preferredHeight: 48
                        radius: 10
                        color: theme.surfaceContainerHighest
                        clip: true
                        Icon { anchors.centerIn: parent; size: 20; visible: achIcon.status !== Image.Ready
                               name: achRow.secret ? "eye-off" : achRow.modelData.done ? "trophy" : "lock"
                               color: achRow.modelData.done ? "#f2c230" : theme.outline }
                        Image {
                            id: achIcon
                            anchors.fill: parent
                            source: achRow.secret ? "" : (achRow.modelData.done ? achRow.modelData.icon : achRow.modelData.iconLocked) || ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize.width: 96
                            opacity: status === Image.Ready ? 1 : 0
                        }
                    }
                    ColumnLayout {
                        id: achInfo
                        Layout.fillWidth: true
                        spacing: 3
                        Text {
                            Layout.fillWidth: true
                            text: achRow.secret ? qsTr("Hidden achievement") : achRow.modelData.name
                            color: theme.onSurface; font.pixelSize: 14; font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: achRow.secret ? qsTr("Keep playing to find out what it is.") : (achRow.modelData.desc || "")
                            color: theme.onSurfaceVariant; font.pixelSize: 12
                            wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight
                        }
                        // How far towards a locked one (Epic, Xbox).
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.topMargin: 3
                            visible: !achRow.modelData.done && achRow.modelData.progress > 0
                            height: 4; radius: 2
                            color: theme.surfaceContainerHighest
                            Rectangle { height: parent.height; radius: 2; color: theme.primary
                                        width: parent.width * Math.min(1, achRow.modelData.progress || 0) }
                        }
                    }
                    ColumnLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 3
                        Text {
                            Layout.alignment: Qt.AlignRight
                            visible: text !== ""
                            text: achRow.modelData.done ? achBox.when(achRow.modelData.time) || qsTr("Unlocked") : ""
                            color: theme.onSurface; font.pixelSize: 12
                        }
                        Text {
                            Layout.alignment: Qt.AlignRight
                            visible: achRow.modelData.rarity >= 0
                            text: qsTr("%1% of players").arg(achRow.modelData.rarity)
                            color: achBox.rareColour(achRow.modelData.rarity); font.pixelSize: 12
                        }
                        Text {
                            Layout.alignment: Qt.AlignRight
                            visible: achRow.modelData.points > 0 && !!achBox.info.unit
                            text: achRow.modelData.points + " " + (achBox.info.unit || "")
                            color: theme.onSurfaceVariant; font.pixelSize: 12
                        }
                    }
                }
            }
        }
    }
}
