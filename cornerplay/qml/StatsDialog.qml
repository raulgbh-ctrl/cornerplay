import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs
import "protondb.js" as ProtonDB

// -------------------------------------------------------------------- stats
// Built the first time it is needed (win.need), then kept: most people never open it,
// and every dialog built at start costs memory for the whole session.
KDialog {
    id: statsBox
    objectName: "statsBox"
    theme: win.theme
    heading: qsTr("Your games in numbers")
    headingIcon: "trophy"
    property var d: ({})
    property var yr: ({})
    property int page: 0
    property var journal: []
    property var ch: ({})
    property real risen: 1        // the bars stand up as it opens
    Glide { id: rising; target: statsBox; property: "risen"; from: 0; to: 1; duration: 600 }
    onAboutToShow: if (!app.still) { risen = 0; rising.restart() }
    readonly property color past: Qt.alpha(theme.onSurface, 0.26)   // bars that are not now: one colour marks today, this week, the busiest month
    function hours(v) { return v >= 1 ? v.toFixed(1) + " h" : Math.max(1, Math.round(v * 60)) + " min" }
    function show() { d = app.stats(); yr = d.year || {}; journal = []; ch = app.challenges(); page = 0; open() }
    function go(p) { if (p === 2 && !journal.length) journal = app.journal(); if (p === 3) ch = app.challenges(); page = p }
    Shortcut { sequences: ["Ctrl+Tab", "Ctrl+PgDown"]; enabled: statsBox.visible; onActivated: statsBox.go((statsBox.page + 1) % 4) }
    Shortcut { sequences: ["Ctrl+Shift+Tab", "Ctrl+Backtab", "Ctrl+PgUp"]; enabled: statsBox.visible; onActivated: statsBox.go((statsBox.page + 3) % 4) }
    width: Math.min(win.width - 60, 760)
    height: Math.min(win.height - 60, 720)
    component Tile: Rectangle {
        property string big: ""
        property string small: ""
        Layout.fillWidth: true
        height: 78; radius: 8
        color: theme.surfaceContainerHigh
        Column {
            anchors.centerIn: parent
            spacing: 2
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: parent.parent.big; color: theme.onSurface; font.pixelSize: 26; font.weight: Font.Bold }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: parent.parent.small; color: theme.onSurfaceVariant; font.pixelSize: 12 }
        }
    }
    contentItem: Flickable {
        clip: true
        contentHeight: statsCol.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: KScrollBar { }
        ColumnLayout {
            id: statsCol
            width: parent.width - 14  // clear of the scroll bar
            spacing: 16
            Row {
                spacing: 8
                Chip { label: qsTr("Overview"); active: statsBox.page === 0; onPicked: statsBox.page = 0 }
                Chip { label: qsTr("Your year"); active: statsBox.page === 1; onPicked: statsBox.page = 1 }
                Chip { label: qsTr("Journal"); active: statsBox.page === 2; onPicked: statsBox.go(2) }
                Chip { label: qsTr("Challenges"); active: statsBox.page === 3; onPicked: statsBox.go(3) }
            }
            // Challenges: a goal for this month (each person their own, synced), and how far along.
            ColumnLayout {
                Layout.fillWidth: true
                visible: statsBox.page === 3
                spacing: 14
                Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 13
                       text: qsTr("Set a goal for the month to chip away at the backlog. Cornerplay counts from your play sessions and the games you mark Finished, and cheers when you get there.") }
                Repeater {
                    model: statsBox.ch.items || []
                    Row2 {
                        required property var modelData
                        label: modelData.label
                        KCombo {
                            theme: win.theme; Layout.fillWidth: true
                            model: (modelData.id === "hours" ? [0, 5, 10, 20, 30, 40, 60, 80, 100] : [0, 1, 2, 3, 4, 5, 6, 8, 10, 15, 20])
                                   .map(v => ({ label: v ? (modelData.id === "hours" ? qsTr("%1 hours").arg(v) : qsTr("%1 games").arg(v)) : qsTr("Off"), value: v }))
                            Component.onCompleted: select(modelData.goal)
                            onActivated: { app.setGoal(modelData.id, currentValue); statsBox.ch = app.challenges() }
                        }
                    }
                }
                ChallengeBars { Layout.fillWidth: true; Layout.topMargin: 6; theme: win.theme; info: statsBox.ch }
            }
            // Journal: month by month, what you played, started and finished.
            ColumnLayout {
                Layout.fillWidth: true
                visible: statsBox.page === 2
                spacing: 0
                Text {
                    visible: statsBox.journal.length === 0
                    Layout.fillWidth: true; Layout.topMargin: 20
                    wrapMode: Text.WordWrap; color: theme.onSurfaceVariant; font.pixelSize: 13
                    text: qsTr("Your journal fills in as you play: every session of the games Cornerplay starts, and of Steam games while it runs, lands in its month.")
                }
                Repeater {
                    model: statsBox.journal
                    RowLayout {
                        id: jm
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        spacing: 16
                        // The month, its hours and what happened.
                        Column {
                            Layout.alignment: Qt.AlignTop
                            Layout.topMargin: 6
                            Layout.preferredWidth: 156
                            spacing: 2
                            Text { text: jm.modelData.label; color: theme.onSurface; font.pixelSize: 16; font.weight: Font.Bold
                                   width: 156; elide: Text.ElideRight }
                            Text { text: jm.modelData.hours + " h  \u00B7  " + jm.modelData.games.length + qsTr(" games"); color: theme.onSurfaceVariant; font.pixelSize: 12 }
                            Text { visible: jm.modelData.started > 0; text: jm.modelData.started + qsTr(" started"); color: theme.primary; font.pixelSize: 12 }
                            Text { visible: jm.modelData.finished > 0; text: jm.modelData.finished + qsTr(" finished"); color: theme.good; font.pixelSize: 12 }
                        }
                        // The thread of the timeline, a dot per month.
                        Item {
                            Layout.fillHeight: true
                            Layout.preferredWidth: 14
                            Rectangle { x: 6; width: 2; height: parent.height; color: theme.outlineVariant
                                        y: jm.index === 0 ? 14 : 0 }
                            Rectangle { x: 1; y: 9; width: 12; height: 12; radius: 6; color: theme.primary
                                        border.width: 3; border.color: theme.surfaceContainer }
                        }
                        Flow {
                            Layout.fillWidth: true
                            Layout.topMargin: 2; Layout.bottomMargin: 22
                            spacing: 8
                            Repeater {
                                model: jm.modelData.games
                                Rectangle {
                                    id: jg
                                    required property var modelData
                                    width: Math.min(260, jgCol.implicitWidth + 58); height: 56; radius: 8
                                    color: jgHover.hovered ? theme.surfaceContainerHighest : theme.surfaceContainerHigh
                                    RoundedArt {
                                        x: 8; anchors.verticalCenter: parent.verticalCenter
                                        width: 30; height: 42; radius: 5
                                        Rectangle { anchors.fill: parent; color: theme.surfaceContainerHighest }
                                        ArtImage { anchors.fill: parent; sources: jg.modelData.covers || []; sourceSize.width: 60 }
                                    }
                                    Column {
                                        id: jgCol
                                        x: 48; anchors.verticalCenter: parent.verticalCenter
                                        width: Math.min(implicitWidth, 200)
                                        spacing: 2
                                        Text { width: Math.min(implicitWidth, 200); text: jg.modelData.title; color: theme.onSurface
                                               font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight }
                                        Row {
                                            spacing: 6
                                            Text { text: (jg.modelData.hours > 0 ? jg.modelData.hours + " h" : "")
                                                         + (jg.modelData.sessions > 1 ? "  \u00B7  " + jg.modelData.sessions + qsTr(" sessions") : "")
                                                   color: theme.onSurfaceVariant; font.pixelSize: 11 }
                                            Rectangle { visible: jg.modelData.first; height: 16; width: nt.implicitWidth + 10; radius: 8
                                                        color: Qt.alpha(theme.primary, 0.18)
                                                        Text { id: nt; anchors.centerIn: parent; text: qsTr("Started"); color: theme.primary; font.pixelSize: 11; font.weight: Font.DemiBold } }
                                            Rectangle { visible: jg.modelData.finished; height: 16; width: ft.implicitWidth + 10; radius: 8
                                                        color: Qt.alpha(theme.good, 0.18)
                                                        Text { id: ft; anchors.centerIn: parent; text: qsTr("Finished"); color: theme.good; font.pixelSize: 11; font.weight: Font.DemiBold } }
                                        }
                                    }
                                    HoverHandler { id: jgHover; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { onTapped: { statsBox.close(); win.select(jg.modelData.key) } }
                                }
                            }
                        }
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                visible: statsBox.page === 0
                spacing: 16
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Tile { big: (statsBox.d.totalHours || 0) + " h"; small: qsTr("played in total") }
                    Tile { big: String(statsBox.d.played || 0); small: qsTr("of %1 games played").arg(statsBox.d.games || 0) }
                    Tile { big: String(statsBox.d.neverPlayed || 0); small: qsTr("never started") }
                    Tile { big: String(statsBox.d.installed || 0); small: qsTr("installed") }
                }
                // Last 14 days (Cornerplay's own record of Epic, GOG and Amazon sessions).
                RowLayout {
                    Layout.fillWidth: true
                    Heading { Layout.fillWidth: true; text: qsTr("Last two weeks  ·  ") + (statsBox.d.weekHours || 0) + qsTr(" h this week, ") + (statsBox.d.monthHours || 0) + qsTr(" h this month")
                           font.pixelSize: 16; elide: Text.ElideRight }
                    // Days in a row with at least ten minutes played.
                    Rectangle {
                        readonly property var st: statsBox.d.streak || ({})
                        visible: (st.longest || 0) > 1
                        height: 26; radius: 6
                        width: streakRow.implicitWidth + 20
                        color: (st.current || 0) > 1 ? Qt.alpha(theme.primary, 0.16) : theme.surfaceContainerHigh
                        Row {
                            id: streakRow
                            anchors.centerIn: parent
                            spacing: 6
                            Icon { anchors.verticalCenter: parent.verticalCenter; name: "calendar"; size: 13
                                   color: (parent.parent.st.current || 0) > 1 ? theme.primary : theme.outline }
                            Text { anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 12; color: theme.onSurface
                                   text: ((parent.parent.st.current || 0) > 1 ? parent.parent.st.current + qsTr(" days in a row") + "  \u00B7  " : "")
                                         + qsTr("longest run %1 days").arg(parent.parent.st.longest || 0) }
                        }
                    }
                }
                Item {
                    id: days14
                    Layout.fillWidth: true
                    height: 176
                    // Fourteen bars, today on the right; empty days still show as low stubs.
                    readonly property var vals: (statsBox.d.days && statsBox.d.days.length) ? statsBox.d.days : Array(14).fill(0)
                    readonly property real peak: Math.max(1, ...days14.vals)
                    Row {
                        anchors.fill: parent
                        spacing: 6
                        Repeater {
                            model: days14.vals
                            Item {
                                id: dayBar
                                required property real modelData
                                required property int index
                                readonly property bool today: index === days14.vals.length - 1
                                width: (parent.width - 13 * 6) / 14
                                height: parent.height
                                HoverHandler { id: dayHover }
                                Rectangle {
                                    id: dayFill
                                    anchors.bottom: dayName.top; anchors.bottomMargin: 6
                                    width: parent.width
                                    height: Math.max(4, (parent.height - 40) * dayBar.modelData / days14.peak * statsBox.risen)
                                    radius: 4
                                    color: dayBar.modelData <= 0 ? Qt.alpha(theme.onSurface, 0.08) : dayBar.today ? theme.primary : statsBox.past
                                }
                                Text {
                                    visible: dayBar.modelData > 0 && (dayBar.today || dayBar.modelData === Math.max(...days14.vals) || dayHover.hovered)
                                    anchors { bottom: dayFill.top; bottomMargin: 3; horizontalCenter: parent.horizontalCenter }
                                    text: statsBox.hours(dayBar.modelData)
                                    color: dayBar.today ? theme.onSurface : theme.onSurfaceVariant; font.pixelSize: 11
                                }
                                Text {
                                    id: dayName
                                    anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
                                    text: { const d = new Date(); d.setDate(d.getDate() - (days14.vals.length - 1 - dayBar.index))
                                            return d.toLocaleDateString(Qt.locale(app.uiLocale), "ddd").charAt(0).toUpperCase() }
                                    color: dayBar.today ? theme.primary : theme.outline
                                    font.pixelSize: 11; font.weight: dayBar.today ? Font.Bold : Font.Normal
                                }
                            }
                        }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    visible: (statsBox.d.sessions || 0) === 0
                    wrapMode: Text.WordWrap
                    text: qsTr("Play sessions are logged from now on (games started from Cornerplay on Epic, GOG and Amazon); this chart fills in as you play. Steam only shares totals.")
                    color: theme.outline; font.pixelSize: 12
                }
                // The last 12 weeks (sessions Cornerplay saw: its own games, and Steam's while it runs).
                Heading { text: qsTr("Last 12 weeks"); font.pixelSize: 16; Layout.topMargin: 10
                       visible: (statsBox.d.sessions || 0) > 0 }
                Item {
                    Layout.fillWidth: true
                    visible: (statsBox.d.sessions || 0) > 0
                    height: 84
                    readonly property real peak: Math.max(1, ...((statsBox.d.weeks || []).map(w => w.hours)))
                    Row {
                        anchors.fill: parent
                        spacing: 6
                        Repeater {
                            model: statsBox.d.weeks || []
                            Item {
                                required property var modelData
                                required property int index
                                readonly property bool now: index === (statsBox.d.weeks || []).length - 1
                                width: (parent.width - 11 * 6) / 12
                                height: parent.height
                                HoverHandler { id: wkHover }
                                Text { id: wkHours; anchors.horizontalCenter: parent.horizontalCenter; y: wkBar.y - height - 2
                                       visible: modelData.hours > 0 && (parent.now || modelData.hours === Math.max(...statsBox.d.weeks.map(w => w.hours)) || wkHover.hovered); color: parent.now ? theme.onSurface : theme.outline; font.pixelSize: 11
                                       text: statsBox.hours(modelData.hours) }
                                Rectangle {
                                    id: wkBar
                                    anchors.bottom: wkLabel.top; anchors.bottomMargin: 4
                                    width: parent.width
                                    height: Math.max(3, (parent.height - 36) * modelData.hours / parent.parent.parent.peak)
                                    radius: 4
                                    color: modelData.hours <= 0 ? Qt.alpha(theme.onSurface, 0.08) : parent.now ? theme.primary : statsBox.past
                                }
                                Text { id: wkLabel; anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                                       text: modelData.label; color: parent.now ? theme.primary : theme.outline; font.pixelSize: 11 }
                            }
                        }
                    }
                }
                // Backlog: of the games you meant to play (Playing, Want to play, Finished), how many are done.
                Heading { text: qsTr("Backlog"); font.pixelSize: 16; Layout.topMargin: 10 }
                Text {
                    Layout.fillWidth: true
                    visible: !(statsBox.d.backlog || {}).total
                    wrapMode: Text.WordWrap
                    text: qsTr("Mark games as Playing, Want to play or Finished (a game's page, or right-click a cover) to see how far through your backlog you are.")
                    color: theme.outline; font.pixelSize: 12
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: !!(statsBox.d.backlog || {}).total
                    spacing: 6
                    Text { text: (statsBox.d.backlog || {}).done + qsTr(" of ") + (statsBox.d.backlog || {}).total
                                 + qsTr(" finished  ·  ") + (statsBox.d.backlog || {}).percent + "%"
                           color: theme.onSurface; font.pixelSize: 14 }
                    Rectangle {
                        Layout.fillWidth: true
                        height: 10; radius: 5
                        color: theme.surfaceContainerHighest
                        Rectangle { height: parent.height; radius: 5; color: theme.primary
                                    width: parent.width * ((statsBox.d.backlog || {}).percent || 0) / 100 }
                    }
                }
                Heading { text: qsTr("Most played"); font.pixelSize: 16; Layout.topMargin: 10 }
                Repeater {
                    model: statsBox.d.top || []
                    RowLayout {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        spacing: 12
                        RoundedArt {
                            Layout.preferredWidth: 34; Layout.preferredHeight: 48
                            radius: 6
                            ArtImage { anchors.fill: parent; sources: modelData.covers || []; sourceSize.width: 68 }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: modelData.title; color: theme.onSurface; font.pixelSize: 14; elide: Text.ElideRight }
                                Text { text: modelData.hours + " h"; color: theme.onSurfaceVariant; font.pixelSize: 13 }
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                height: 6; radius: 3
                                color: theme.surfaceContainerHighest
                                Rectangle {
                                    height: parent.height; radius: 3
                                    width: parent.width * modelData.hours / Math.max(1, (statsBox.d.top[0] || {}).hours || 1)
                                    color: theme.primary
                                }
                            }
                        }
                    }
                }
                Heading { text: qsTr("By store"); font.pixelSize: 16; Layout.topMargin: 10; visible: (statsBox.d.perStore || []).length > 0 }
                Flow {
                    Layout.fillWidth: true
                    spacing: 8
                    Repeater {
                        model: statsBox.d.perStore || []
                        Pill { required property var modelData; label: modelData.name + "  ·  " + modelData.hours + " h" }
                    }
                    Repeater {
                        model: statsBox.d.statuses || []
                        Pill { required property var modelData; label: modelData.name + "  ·  " + modelData.count; accent: true }
                    }
                }
            }
            // ---- Your year
            ColumnLayout {
                Layout.fillWidth: true
                visible: statsBox.page === 1
                spacing: 16
                readonly property var yr: statsBox.yr
                KButton { theme: win.theme; enabled: !app.videoBusy && (statsBox.yr.hours || 0) > 0
                          text: app.videoBusy ? qsTr("Making the video…") : qsTr("Make a video of this year")
                          onClicked: app.makeYearVideo(statsBox.yr.year) }
                Flow {
                    Layout.fillWidth: true
                    spacing: 8
                    visible: (statsBox.d.years || []).length > 1
                    Repeater {
                        model: statsBox.d.years || []
                        Chip { required property int modelData; label: String(modelData); active: statsBox.yr.year === modelData
                               onPicked: statsBox.yr = app.yearStats(modelData) }
                    }
                }
                Text { text: qsTr("Your ") + (parent.yr.year || "") + qsTr(" in Cornerplay"); color: theme.onSurface
                       font.pixelSize: 22; font.weight: Font.Bold }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Tile { big: (parent.parent.yr.hours || 0) + " h"; small: qsTr("played") }
                    Tile { big: String(parent.parent.yr.games || 0); small: qsTr("games played") }
                    Tile { big: String(parent.parent.yr.newCount || 0); small: qsTr("started for the first time") }
                    Tile { big: String(parent.parent.yr.finishedCount || 0); small: qsTr("finished") }
                }
                Text {
                    Layout.fillWidth: true
                    visible: !(parent.yr.hours > 0)
                    wrapMode: Text.WordWrap
                    text: qsTr("Hours fill in from the play sessions Cornerplay sees: the games it starts, and Steam games while Cornerplay is running (start it with the PC in Settings > Advanced to catch them all).")
                    color: theme.outline; font.pixelSize: 12
                }
                Text {
                    Layout.fillWidth: true
                    visible: !!parent.yr.busiestMonth
                    wrapMode: Text.WordWrap
                    text: qsTr("Busiest month: ") + parent.yr.busiestMonth + " (" + parent.yr.busiestHours + " h)"
                          + ((parent.yr.longest || {}).title ? qsTr("  ·  Longest session: ") + parent.yr.longest.title + ", "
                             + parent.yr.longest.hours + qsTr(" h on ") + parent.yr.longest.date : "")
                    color: theme.onSurface; font.pixelSize: 14
                }
                // Hours per month
                Item {
                    Layout.fillWidth: true
                    visible: parent.yr.hours > 0
                    height: 120
                    readonly property real peak: Math.max(1, ...((statsBox.yr.months || [0])))
                    Row {
                        anchors.fill: parent
                        spacing: 6
                        Repeater {
                            model: statsBox.yr.months || []
                            Item {
                                required property real modelData
                                required property int index
                                width: (parent.width - 11 * 6) / 12
                                height: parent.height
                                Rectangle {
                                    anchors.bottom: mLabel.top; anchors.bottomMargin: 4
                                    width: parent.width
                                    height: Math.max(3, (parent.height - 22) * modelData / parent.parent.parent.peak)
                                    radius: 4
                                    color: modelData <= 0 ? theme.surfaceContainerHighest : modelData === parent.parent.parent.peak ? theme.primary : statsBox.past
                                }
                                Text { id: mLabel; anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                                       text: qsTr("JFMAMJJASOND")[index]; color: theme.outline; font.pixelSize: 11 }
                            }
                        }
                    }
                }
                Heading { text: qsTr("Most played"); font.pixelSize: 16; Layout.topMargin: 10
                       visible: (parent.yr.top || []).length > 0 }
                Repeater {
                    model: statsBox.yr.top || []
                    RowLayout {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        spacing: 12
                        Text { text: (index + 1) + "."; color: theme.outline; font.pixelSize: 14; Layout.preferredWidth: 22 }
                        Text { Layout.fillWidth: true; text: modelData.title; color: theme.onSurface; font.pixelSize: 14; elide: Text.ElideRight }
                        Text { text: modelData.hours + " h"; color: theme.onSurfaceVariant; font.pixelSize: 13 }
                    }
                }
                Heading { text: qsTr("Finished"); font.pixelSize: 16; Layout.topMargin: 10
                       visible: (parent.yr.finished || []).length > 0 }
                Flow {
                    Layout.fillWidth: true
                    spacing: 8
                    Repeater { model: statsBox.yr.finished || []; Pill { required property string modelData; label: modelData; accent: true } }
                }
                Heading { text: qsTr("Started for the first time"); font.pixelSize: 16; Layout.topMargin: 10
                       visible: (parent.yr.newGames || []).length > 0 }
                Flow {
                    Layout.fillWidth: true
                    spacing: 8
                    Repeater { model: statsBox.yr.newGames || []; Pill { required property string modelData; label: modelData } }
                }
            }
        }
    }
}
