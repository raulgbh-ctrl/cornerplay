import QtQuick
import QtQuick.Layouts

// A game's achievements in TV mode (its page > Achievements), readable from the sofa: how far
// you are, then each one. Up and down move through them; left and right switch between all,
// unlocked and still to get; B goes back. The same list as AchievementsDialog.qml.
Rectangle {
    id: ta
    TvShield {}  // clicks on the empty parts stop here, never reaching the covers behind
    objectName: "tvAchievements"
    required property var theme
    required property var tint
    signal closed()
    color: theme.background
    visible: false
    readonly property real u: Math.min(height, 1100) / 100   // one per cent of the height, up to an 1100 px screen
    property string key: ""
    property string title: ""
    property var info: ({})
    property int filter: 0   // 0 all, 1 unlocked, 2 still to get
    readonly property var filters: [qsTr("All"), qsTr("Unlocked"), qsTr("Still to get")]
    readonly property var items: info.items || []
    readonly property var shown: filter === 1 ? items.filter(a => a.done) : filter === 2 ? items.filter(a => !a.done) : items

    function show(k, t) {
        key = k; title = t || ""; filter = 0
        info = app.achievementList(k)
        list.currentIndex = 0
        visible = true
        forceActiveFocus()
    }
    function open(k) { show(k, (app.game(k) || {}).title || "") }   // by key alone (tools/shoot.py)
    function close() { app.uiSound("back"); visible = false; closed() }
    Connections {
        target: app
        function onAchievementListReady(k, d) { if (ta.visible && k === ta.key) ta.info = d }
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_F10 || event.key === Qt.Key_F9) { event.accepted = false; return }  // Guide / quick access, over this page
        event.accepted = true
        const k = event.key
        if (k === Qt.Key_Escape || k === Qt.Key_Backspace) close()
        else if (k === Qt.Key_Down && list.currentIndex < list.count - 1) { list.currentIndex++; app.uiSound("move") }
        else if (k === Qt.Key_Up && list.currentIndex > 0) { list.currentIndex--; app.uiSound("move") }
        else if ((k === Qt.Key_Left || k === Qt.Key_Right) && items.length && !info.partial) {
            filter = (filter + (k === Qt.Key_Right ? 1 : 2)) % 3
            list.currentIndex = 0
            app.uiSound("move")
        }
    }
    function when(t) { return t ? new Date(t * 1000).toLocaleDateString(Qt.locale(app.uiLocale), "d MMM yyyy") : "" }

    ColumnLayout {
        anchors { fill: parent; margins: ta.u * 7 }
        spacing: ta.u * 2.4
        Text { Layout.fillWidth: true; text: qsTr("Achievements") + (ta.title ? " · " + ta.title : ""); color: ta.theme.onSurface
               font.pixelSize: Math.round(ta.u * 5); font.weight: Font.Bold; elide: Text.ElideRight }
        RowLayout {
            Layout.fillWidth: true
            visible: ta.items.length > 0
            spacing: ta.u * 2
            Text {
                color: ta.theme.onSurface; font.pixelSize: Math.round(ta.u * 2.8); font.weight: Font.DemiBold
                text: ta.info.partial ? qsTr("%1 unlocked").arg(ta.info.done || 0)
                                      : qsTr("%1 of %2 unlocked").arg(ta.info.done || 0).arg(ta.info.total || 0)
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                visible: !ta.info.partial
                implicitHeight: ta.u * 1.1; radius: height / 2   // in a row: its height comes from implicitHeight
                color: Qt.alpha(ta.theme.onSurface, 0.12)
                Rectangle { height: parent.height; radius: parent.radius
                            width: parent.width * Math.min(1, (ta.info.done || 0) / Math.max(1, ta.info.total || 0))
                            color: ta.info.total && ta.info.done === ta.info.total ? "#f2c230" : ta.tint.primary }
            }
            Text { visible: !!ta.info.scoreTotal && !!ta.info.unit; color: ta.theme.onSurfaceVariant; font.pixelSize: Math.round(ta.u * 2.4)
                   text: (ta.info.score || 0) + " / " + (ta.info.scoreTotal || 0) + " " + (ta.info.unit || "") }
        }
        // All, unlocked, still to get: left and right.
        Row {
            visible: ta.items.length > 0 && !ta.info.partial
            spacing: ta.u * 1.2
            Repeater {
                model: ta.filters
                Rectangle {
                    required property string modelData
                    required property int index
                    readonly property bool on: ta.filter === index
                    width: fl.implicitWidth + ta.u * 4; height: ta.u * 5; radius: height / 2
                    color: on ? ta.tint.primary : Qt.alpha(ta.theme.onSurface, 0.08)
                    Text { id: fl; anchors.centerIn: parent; text: parent.modelData; font.pixelSize: Math.round(ta.u * 2.2)
                           color: parent.on ? ta.tint.onPrimary : ta.theme.onSurface; font.weight: Font.DemiBold }
                }
            }
        }
        Text {
            Layout.fillWidth: true
            visible: ta.items.length === 0
            wrapMode: Text.WordWrap
            color: ta.theme.onSurfaceVariant; font.pixelSize: Math.round(ta.u * 2.6)
            text: ta.info.why === "loading" ? qsTr("Looking up achievements…")
                : ta.info.why === "steam_key" ? qsTr("Steam lists your achievements to Cornerplay when you sign in to Steam (Accounts) or add a Steam Web API key in Settings > Library.")
                : ta.info.why === "signin" ? qsTr("Sign in to this game's store (Accounts) to see its achievements.")
                : ta.info.why === "offline" ? qsTr("The store did not answer. Try again in a moment.")
                : qsTr("No achievements for this game.")
        }
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: ta.u * 1.2
            model: ta.shown
            interactive: false
            highlightMoveDuration: app.still ? 0 : 160
            preferredHighlightBegin: height * 0.3; preferredHighlightEnd: height * 0.6
            highlightRangeMode: ListView.ApplyRange
            delegate: Rectangle {
                id: row
                required property var modelData
                required property int index
                readonly property bool secret: modelData.hidden && !modelData.done
                readonly property bool current: ListView.isCurrentItem
                width: list.width
                height: ta.u * 11
                radius: ta.u * 2
                color: current ? Qt.alpha(ta.tint.primary, 0.22) : Qt.alpha(ta.theme.surfaceContainerHigh, 0.9)
                border.width: current ? Math.max(2, ta.u * 0.3) : 0
                border.color: ta.tint.primary
                opacity: modelData.done || current ? 1 : 0.75
                RowLayout {
                    anchors { fill: parent; leftMargin: ta.u * 1.6; rightMargin: ta.u * 2.4 }
                    spacing: ta.u * 2
                    Rectangle {
                        Layout.preferredWidth: ta.u * 8; Layout.preferredHeight: ta.u * 8
                        radius: ta.u * 1.4
                        color: Qt.alpha(ta.theme.onSurface, 0.08)
                        clip: true
                        Icon { anchors.centerIn: parent; size: Math.round(ta.u * 3.4); visible: art.status !== Image.Ready
                               name: row.secret ? "eye-off" : row.modelData.done ? "trophy" : "lock"
                               color: row.modelData.done ? "#f2c230" : ta.theme.outline }
                        Image { id: art; anchors.fill: parent; asynchronous: true; fillMode: Image.PreserveAspectCrop
                                sourceSize.width: 160; opacity: status === Image.Ready ? 1 : 0
                                source: row.secret ? "" : (row.modelData.done ? row.modelData.icon : row.modelData.iconLocked) || "" }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: ta.u * 0.5
                        Text { Layout.fillWidth: true; elide: Text.ElideRight; color: ta.theme.onSurface
                               font.pixelSize: Math.round(ta.u * 2.8); font.weight: Font.DemiBold
                               text: row.secret ? qsTr("Hidden achievement") : row.modelData.name }
                        Text { Layout.fillWidth: true; elide: Text.ElideRight; color: ta.theme.onSurfaceVariant
                               font.pixelSize: Math.round(ta.u * 2.2); visible: text !== ""
                               text: row.secret ? qsTr("Keep playing to find out what it is.") : (row.modelData.desc || "") }
                        Rectangle {
                            Layout.fillWidth: true
                            visible: !row.modelData.done && row.modelData.progress > 0
                            height: ta.u * 0.6; radius: height / 2
                            color: Qt.alpha(ta.theme.onSurface, 0.12)
                            Rectangle { height: parent.height; radius: parent.radius; color: ta.tint.primary
                                        width: parent.width * Math.min(1, row.modelData.progress || 0) }
                        }
                    }
                    ColumnLayout {
                        spacing: ta.u * 0.4
                        Text { Layout.alignment: Qt.AlignRight; visible: text !== ""; color: ta.theme.onSurface; font.pixelSize: Math.round(ta.u * 2.2)
                               text: row.modelData.done ? ta.when(row.modelData.time) || qsTr("Unlocked") : "" }
                        Text { Layout.alignment: Qt.AlignRight; visible: row.modelData.rarity >= 0; font.pixelSize: Math.round(ta.u * 2.2)
                               color: row.modelData.rarity < 5 ? "#f2c230" : ta.theme.onSurfaceVariant
                               text: qsTr("%1% of players").arg(row.modelData.rarity) }
                    }
                }
            }
        }
        TvHints {
            Layout.fillWidth: true
            theme: ta.theme
            hints: [{ b: "b", k: "Esc", t: qsTr("Back") }].concat(ta.items.length && !ta.info.partial ? [{ b: "", k: "\u2190 \u2192", t: qsTr("all, unlocked, still to get") }] : [])
        }
    }
}
