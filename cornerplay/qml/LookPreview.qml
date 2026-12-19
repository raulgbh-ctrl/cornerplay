import QtQuick
import QtQuick.Shapes

// Settings > Appearance: a small library drawn from the settings as they are now, so a change shows
// while Settings still covers the window. Your recently played games give it real art; without any,
// plain tiles in the theme's colours stand in.
Rectangle {
    id: pv
    required property var theme
    readonly property var st: app.settingsMap
    readonly property var games: (app.recentGames || []).slice(0, 6)
    readonly property var lead: games.length ? games[0] : ({})
    readonly property bool calmMotion: !!st.a11y_motion || app.light
    readonly property bool railed: st.desk_skin === "slate"
    readonly property real density: ({ compact: 0.85, roomy: 1.15 })[st.density] || 1.0
    readonly property real coverW: Math.round(40 * density * Math.max(0.8, Math.min(1.5, (st.card_size || 196) / 196)))
    readonly property real coverR: Math.max(0, Math.min(10, (st.card_radius || 0) / 3))
    readonly property color glow: theme.primary
    readonly property bool titled: !!st.show_titles || !!st.look_rich

    implicitHeight: Math.max(140, stack.y + stack.implicitHeight + 22)
    radius: 14
    color: theme.background
    clip: true
    border.width: 1
    border.color: theme.outlineVariant
    Accessible.role: Accessible.Graphic
    Accessible.name: qsTr("Preview of the library with these settings")

    // ---- behind everything: the background choice, the aurora, the game's glow
    ArtImage {
        anchors.fill: parent
        visible: pv.st.bg_mode === "game" || pv.st.look_fullart
        sources: (pv.lead.heroes || []).concat(pv.lead.covers || [])
        sourceSize.width: 600
        fillMode: Image.PreserveAspectCrop
        opacity: pv.st.look_fullart ? 0.55 : 0.3
    }
    Image {
        anchors.fill: parent
        visible: pv.st.bg_mode === "picture" && !!pv.st.bg_picture
        source: visible ? "file://" + pv.st.bg_picture : ""
        sourceSize.width: 600
        fillMode: Image.PreserveAspectCrop
        opacity: 0.35
    }
    Rectangle {
        anchors.fill: parent
        visible: pv.st.bg_mode === "gradient"
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.alpha(pv.glow, 0.22) }
            GradientStop { position: 1; color: "transparent" }
        }
    }
    Repeater {  // aurora: three soft colours drifting
        model: pv.st.look_aurora ? 3 : 0
        Rectangle {
            required property int index
            width: pv.width * 0.45; height: width; radius: width / 2
            x: pv.width * (0.15 + 0.3 * index) - width / 2 + drift
            y: pv.height * (index === 1 ? 0.1 : 0.5) - height / 2
            property real drift: 0
            readonly property color tint: index === 0 ? pv.glow : index === 1 ? Qt.tint(pv.glow, "#6040ff80") : Qt.tint(pv.glow, "#60ff6080")
            color: "transparent"
            Blob { anchors.fill: parent; tint: parent.tint; strength: 0.3 }
            SequentialAnimation on drift {
                running: !pv.calmMotion && pv.visible
                loops: Animation.Infinite
                NumberAnimation { to: 24; duration: 4000 + 900 * index; easing.type: Easing.InOutSine }
                NumberAnimation { to: -24; duration: 4000 + 900 * index; easing.type: Easing.InOutSine }
            }
        }
    }

    // ---- the sidebar: wide, or Slate's icon rail; frosted over the art, or lit in the game's colour
    Rectangle {
        id: side
        x: 0; y: 0; width: pv.railed ? 22 : 78; height: pv.height
        color: pv.st.look_glass ? Qt.alpha(pv.theme.surfaceContainer, 0.55) : pv.theme.surfaceContainerLow
        Column {
            x: pv.railed ? 6 : 10; y: 14; spacing: 9
            Repeater {
                model: 5
                Rectangle {
                    required property int index
                    width: pv.railed ? 10 : (index === 0 ? 50 : 34 + (index * 7) % 16); height: pv.railed ? 10 : 7
                    radius: pv.railed ? 3 : 3.5
                    color: index === 0 ? (pv.st.look_sidebar ? pv.glow : pv.theme.primaryContainer) : Qt.alpha(pv.theme.onSurfaceVariant, 0.35)
                }
            }
        }
    }

    // ---- the library
    Item {
        id: main
        x: side.width + 12; y: 10
        width: pv.width - side.width - 24; height: stack.y + stack.implicitHeight

        Rectangle {  // search: a floating pill, or the plain bar
            id: search
            x: pv.st.look_search ? (main.width - width) / 2 : 0
            width: pv.st.look_search ? 120 : 150; height: 14; radius: 7
            color: pv.st.look_search ? pv.theme.surfaceContainerHighest : pv.theme.surfaceContainerHigh
            border.width: pv.st.look_search ? 1 : 0
            border.color: pv.theme.outlineVariant
        }
        Rectangle {  // island: the pill at the top
            visible: !!pv.st.look_island
            anchors.right: parent.right
            width: 54; height: 14; radius: 7
            color: "#000000"
            Text { anchors.centerIn: parent; text: "21:30"; color: "#ffffff"; font.pixelSize: 8; font.weight: Font.DemiBold }
        }

        Column {
            id: stack
            y: 24
            width: main.width
            spacing: 6
            Text {  // the greeting
                visible: !!pv.st.look_welcome || !!pv.st.look_titles
                // the greeting of the hour, as the library says it (LibraryArea.qml)
                readonly property string hello: { const h = new Date().getHours(); return h < 5 ? qsTr("Good night") : h < 12 ? qsTr("Good morning") : h < 18 ? qsTr("Good afternoon") : qsTr("Good evening") }
                text: pv.st.look_welcome && pv.lead.title ? qsTr("%1 · you were in %2").arg(hello).arg(pv.lead.title) : hello
                color: pv.theme.onSurface
                font.pixelSize: pv.st.look_titles ? 15 : 11
                font.weight: pv.st.look_titles ? Font.Bold : Font.DemiBold
                elide: Text.ElideRight; width: main.width
            }
            Rectangle {  // the banner (taller with Showcase), or the big Continue card
                width: pv.st.look_wide ? Math.min(main.width * 0.55, 190) : main.width
                height: pv.st.look_showcase ? 46 : 30
                radius: pv.coverR + 2
                clip: true
                color: pv.theme.surfaceContainerHigh
                ArtImage {
                    anchors.fill: parent
                    sources: (pv.lead.heroes || []).concat(pv.lead.covers || [])
                    sourceSize.width: 500
                    fillMode: Image.PreserveAspectCrop
                }
                Rectangle {
                    visible: !!pv.st.look_wide
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: 10
                    color: Qt.alpha("#000000", 0.45)
                    Rectangle { x: 4; anchors.verticalCenter: parent.verticalCenter; width: parent.width * 0.4; height: 3; radius: 1.5; color: pv.glow }
                }
            }
            Item {  // the covers
                width: main.width
                height: pv.coverW * 1.5 + (pv.titled ? 12 : 0)
                Blob {  // the game's colour: a soft glow behind the row
                    visible: !!pv.st.look_ambient
                    x: -20; y: -24; width: Math.min(parent.width, 360) + 40; height: parent.height + 48
                    tint: pv.glow; strength: 0.28
                }
                Row {
                    spacing: 6 * pv.density
                    Repeater {
                        model: Math.max(1, Math.min(10, Math.floor((main.width + 6) / (pv.coverW + 6 * pv.density))))
                        Column {
                            id: tile
                            required property int index
                            readonly property var g: pv.games.length ? pv.games[index % pv.games.length] : ({})
                            readonly property bool lit: index === 0 && !!pv.st.look_coverglow
                            readonly property bool absent: index >= 3 && !!pv.st.dim_uninstalled
                            spacing: 3
                            opacity: absent ? 0.45 : 1
                            Item {
                                width: pv.coverW; height: pv.coverW * 1.5
                                Rectangle {  // the glow of the cover in focus, or its shadow
                                    readonly property bool deep: pv.st.card_shadow === "deep"
                                    visible: tile.lit || pv.st.card_shadow === "soft" || deep
                                    anchors.fill: parent
                                    anchors.margins: tile.lit ? -3 : 0
                                    anchors.topMargin: tile.lit ? -3 : deep ? 4 : 2
                                    anchors.bottomMargin: tile.lit ? -3 : deep ? -4 : -2
                                    radius: pv.coverR + (tile.lit ? 3 : 0)
                                    color: tile.lit ? Qt.alpha(pv.glow, 0.45) : Qt.alpha("#000000", deep ? 0.55 : 0.3)
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: pv.coverR
                                    color: pv.theme.surfaceContainerHighest
                                    border.width: tile.lit ? 1.5 : 0
                                    border.color: pv.glow
                                }
                                RoundedArt {
                                    anchors.fill: parent; anchors.margins: tile.lit ? 1.5 : 0
                                    radius: pv.coverR
                                    ArtImage {
                                        anchors.fill: parent
                                        sources: tile.g.covers || []
                                        sourceSize.width: 80
                                        fillMode: Image.PreserveAspectCrop
                                    }
                                }
                            }
                            Rectangle {  // titles under the covers
                                visible: pv.titled
                                width: pv.coverW * 0.8; height: 4; radius: 2
                                color: Qt.alpha(pv.theme.onSurfaceVariant, 0.45)
                            }
                        }
                    }
                }
            }
        }
    }

    // a soft round patch of colour, fading out to the edges (no blur pass needed)
    component Blob: Shape {
        id: blob
        property color tint
        property real strength: 0.25
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: 0; strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: blob.width / 2; centerY: blob.height / 2; focalX: centerX; focalY: centerY
                centerRadius: Math.max(blob.width, blob.height) / 2; focalRadius: 0
                GradientStop { position: 0; color: Qt.alpha(blob.tint, blob.strength) }
                GradientStop { position: 1; color: "transparent" }
            }
            PathRectangle { x: 0; y: 0; width: blob.width; height: blob.height }
        }
    }
}
