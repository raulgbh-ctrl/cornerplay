import QtQuick
import QtQuick.Effects

// The words on a stage, set in the game's own style: its name, the one button and a short line.
// The banner and a game's page both use it, so the words stand in the same place as the picture grows.
Item {
    id: sw
    required property var stage          // LiveStage
    property var game: ({})
    property string status: ""
    property real grown: 1               // 0 in the banner, 1 filling the window: how big the words are for its height
    property real keep: 0                // room at the right edge that is taken (the page's cover)
    property string label: game.installed ? qsTr("Play") : qsTr("Install")
    signal play()
    signal cancel()
    readonly property string style: stage.base || "poster"
    readonly property bool mono: stage.mono
    readonly property bool hush: style === "hush" && !stage.aside
    readonly property bool flip: !mono && !hush && stage.words === "right"
    // Growing with a game's page, the words are set once, at the size they end up at, and scaled on the way:
    // set anew for every frame, each new letter size made Qt build the typeface again (40-80 ms of stumbling).
    property real full: 0                // the height it grows to; 0: it does not grow
    readonly property real wanted: Math.max(.55, height / (560 + 340 * grown))
    readonly property real u: full > 0 ? Math.max(.55, full / 900) : wanted
    readonly property real k: wanted / u
    // the game's own logo decides how its button and line are set; until it is known, the picture's style
    readonly property var own: logo.own
    readonly property color key: own.colour || stage.key
    readonly property string face: own.small || ({ slash: "Barlow Condensed", monolith: "Barlow Condensed", hush: "Lora", poster: "Outfit" })[style]
    readonly property real enter: stage.late ? 1 : Math.max(0, Math.min(1, stage.reveal))
    readonly property real far: app.still ? 0 : ({ slash: 260, poster: 120 })[style] || 0
    visible: (stage.staged || stage.late) && opacity > 0
    property real show: 1                // 0 while the same words stand on something over it
    opacity: Math.min(1, enter * (acts ? 10 : 1.6)) * show
    transform: Translate { x: sw.acts ? 0 : (1 - sw.enter) * (sw.flip ? 1 : -1) * sw.far; y: app.still || sw.far || sw.acts ? 0 : (1 - sw.enter) * 26 }

    // The name comes up in the manner of the game's world (logoin.frag), once its picture has begun to.
    readonly property var ways: ({ hell: 1, ash: 1, nuclear: 1, war: 1, snow: 2, north: 2, blossom: 3, wash: 3, fiesta: 3, glitch: 4, hud: 4, rain: 4, pixels: 5, sea: 6, pirate: 6, dread: 6, abyss: 6,
        toys: 7, slats: 7, dots: 7, cards: 8, clues: 8, map: 8, frame: 9, myth: 9, steam: 9, manor: 9, speed: 10, rays: 10, slash: 10, noir: 11, cinema: 11, kitchen: 11, hush: 11, monolith: 11,
        forest: 12, jungle: 12, farm: 12, sand: 13, torn: 13, cave: 13, school: 14, music: 15, shards: 16, poster: 10,
        blueprint: 17, saber: 18, stars: 19, skies: 19, magic: 20, dream: 20, garden: 20, tape: 21, ink: 22, arena: 23, heist: 23, hero: 10, horde: 24, vampire: 24, siege: 9, fallen: 11, lantern: 3, planet: 13, airlock: 4,
        mech: 9, loot: 10, storm: 4, blocks: 7, tomb: 13, pals: 20 })
    // games of one world do not all do it the same way
    readonly property var alike: ({ 1: [9, 10], 2: [16, 20], 3: [22, 17], 4: [21, 18], 5: [7], 6: [11, 22], 7: [10, 8], 8: [7, 17], 9: [1, 18], 10: [18, 24], 11: [13, 22], 12: [20, 3], 13: [11, 16], 14: [17, 3], 15: [10, 7],
        16: [10, 24], 17: [14, 8], 18: [19, 9], 19: [18, 20], 20: [13, 12], 21: [4, 23], 22: [11, 3], 23: [15, 10], 24: [10, 1] })
    readonly property bool acts: stage.entrance && !stage.late && !mono && !app.still && !app.light && GraphicsInfo.api !== GraphicsInfo.Software
    property real came: 1
    readonly property bool cue: came === 0 && enter >= .1 && (logo.hasLogo ? logo.measured : !logo.pending)
    function wait() { if (acts && enter < .1 && came !== 0) { arrive.stop(); came = 0 } }
    onEnterChanged: wait()
    onActsChanged: if (!acts) { arrive.stop(); came = 1 } else wait()
    onCueChanged: if (cue) Qt.callLater(() => { if (sw.cue) arrive.restart() })   // not within the change that asked for it
    Component.onCompleted: wait()
    NumberAnimation { id: arrive; target: sw; property: "came"; from: .001; to: 1; duration: 760; easing.type: Easing.OutSine }
    Loader {
        id: comes
        active: sw.came < 1
        readonly property real pad: Math.round(30 * sw.u)
        x: col.x + (logo.x - pad) * sw.k; y: col.y + (logo.y - pad) * sw.k; width: logo.width + 2 * pad; height: logo.height + 2 * pad
        scale: sw.k; transformOrigin: Item.TopLeft
        sourceComponent: ShaderEffect {
            property var source: ShaderEffectSource { sourceItem: logo; hideSource: true; sourceRect: Qt.rect(-comes.pad, -comes.pad, comes.width, comes.height) }
            property real way: { const w = sw.ways[sw.stage.style] || 10, more = sw.alike[w] || []; return [w, w, ...more][sw.stage.seed % (more.length + 2)] }
            property real at: sw.came
            property size size: Qt.size(width / Math.max(1, height), 1)
            property color key: sw.key
            fragmentShader: "shaders/logoin.frag.qsb"
        }
    }

    Binding { target: sw.stage; property: "lettering"; value: sw.own }   // the title standing in the picture, too
    Rectangle {  // poster: a flat block beside the words
        visible: (sw.stage.style || "poster") === "poster"
        width: 12 * sw.wanted; height: col.height * sw.k; y: col.y; x: sw.flip ? col.x + col.width * sw.k + 24 * sw.wanted : col.x - 36 * sw.wanted
        color: sw.key
    }
    Column {
        id: col
        width: (sw.hush ? sw.width * .6 : sw.mono ? sw.width * .55 : sw.width * .33) / sw.k
        scale: sw.k; transformOrigin: Item.TopLeft
        spacing: 22 * sw.u
        x: sw.hush ? (sw.width - width * sw.k) / 2 : sw.mono ? 80 * sw.wanted : sw.flip ? sw.width - width * sw.k - 96 * sw.wanted : 96 * sw.wanted
        y: sw.hush || sw.mono ? sw.height - height * sw.k - (34 + 70 * sw.grown) * sw.wanted : (sw.height - height * sw.k) * sw.stage.rise
        LogoTitle {
            id: logo
            study: true
            fades: sw.stage.entrance
            visible: !sw.mono   // its title stands in the picture
            x: sw.hush ? (col.width - width) / 2 : 0   // not an anchor: letting go of one leaves it where it was
            logos: sw.game.logos || []
            title: sw.game.title || ""
            color: "white"; family: sw.face
            kind: sw.stage.style; centred: sw.hush
            pixelSize: Math.round(104 * sw.u)
            logoHeight: Math.round(170 * sw.u)
            largest: Math.round(170 * Math.max(.55, sw.Window.height / 900))   // the page's, in the banner too: one copy for both
            maxWidth: Math.round(Math.min(col.width, 520 * sw.u))
        }
        Row {
            id: act
            // the name first, then what to do with it; it can be pressed before it has come up
            readonly property real after: Math.max(0, Math.min(1, (sw.came - .6) / .4))
            opacity: after
            transform: Translate { y: app.still ? 0 : (1 - act.after) * 10 * sw.u }
            spacing: 22 * Math.min(1, sw.wanted * 1.2) / sw.k
            x: sw.hush ? (col.width - width) / 2 : 0   // not an anchor: letting go of one leaves it where it was
            StagePlay {
                id: playBtn
                enabled: !busy
                unit: 56 / 46 * sw.u
                job: sw.game.job || ""; progress: sw.game.progress ?? -1
                style: sw.style; colour: sw.key; own: sw.own; kind: sw.stage.style
                text: sw.label
                onClicked: sw.play()
            }
            KButton {
                id: cancelBtn
                anchors.verticalCenter: parent.verticalCenter
                theme: app.theme
                visible: !!sw.game.job
                text: qsTr("Cancel"); iconName: "x"
                onClicked: sw.cancel()
            }
            Column {   // how long, then the rest: two short lines stay on the calm side of the picture
                id: line
                anchors.verticalCenter: parent.verticalCenter
                spacing: Math.round(2 * sw.u)
                readonly property var parts: (sw.game.job && sw.game.jobDetail || sw.status).split("  ·  ").filter(x => x)
                readonly property real room: Math.max(90, (sw.width - sw.keep - 20 - col.x) / sw.k - playBtn.width - act.spacing - (cancelBtn.visible ? cancelBtn.width + act.spacing : 0))
                component Line: Text {
                    width: Math.min(implicitWidth, line.room); elide: Text.ElideRight
                    visible: text !== ""
                    color: "white"; font.family: sw.face; font.weight: Font.DemiBold; font.pixelSize: Math.round(20 * sw.u)
                    font.variableAxes: ["Lora", "Outfit", "Oxanium", "Baloo 2", "Pixelify Sans"].indexOf(sw.face) >= 0 ? ({ "wght": 650 }) : ({})
                }
                Line {
                    // a Minecraft instance shows Minecraft's logo: its own name goes here
                    text: (!sw.game.job && sw.game.store === "prism" && (sw.game.title || "").toLowerCase().indexOf("minecraft") < 0 ? sw.game.title + "  ·  " : "") + (line.parts[0] || "")
                }
                Line { text: line.parts.slice(1).join("  ·  "); opacity: .88 }
                layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software && !app.light
                layer.effect: MultiEffect { shadowEnabled: true; shadowColor: "black"; shadowOpacity: 1; shadowBlur: 1; blurMax: 20; shadowScale: 1.04; shadowVerticalOffset: 1; autoPaddingEnabled: true }
            }
        }
    }
}
