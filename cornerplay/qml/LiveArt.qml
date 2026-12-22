import QtQuick

// The stage, one picture of it: a game's wide art framed on its own subject, with depth, a light
// that falls on its shapes, and dressed as the kind of game it is (themes.py). stage.py looks at the picture (once, in
// the background); until it has, and wherever it could not, the picture simply shows as it is.
Item {
    id: la
    property var sources: []
    property string title: ""          // the big title inside the picture (monolith); "" for none
    property point look: Qt.point(0, 0)  // where the light is, -1 to 1 each way
    property real dive: 0              // how far the camera has moved into the picture
    property string side: ""           // the words' side; "" lets the picture choose
    property real scrim: 1             // how dark it gets behind the words
    property real warmth: 0            // late at night
    property bool entrance: true
    property var lettering: ({})       // lettering.py's facts about its logo
    property bool alive: true          // false: framed, but nothing moves
    property var facts: ({})
    // With a graphics card and once stage.py knows the picture it has depth and light (shaded). Without,
    // the same framing words and shade over the picture as it is; with no picture at all, a plain ground.
    readonly property bool gpu: !app.light && GraphicsInfo.api !== GraphicsInfo.Software
    readonly property bool shaded: gpu && !!facts.style && depthImg.status === Image.Ready && artImg.status === Image.Ready
    readonly property bool staged: shaded || failed || (artImg.status === Image.Ready && (waited || (!gpu && !!facts.style)))
    readonly property string style: facts.style || "poster"
    readonly property string base: facts.base || "poster"   // which of the four settings of the words goes with it
    readonly property string words: side || facts.side || "left"
    readonly property bool mono: shaded && style === "monolith" && title !== "" && (facts.sure || 0) > .3
    readonly property color key: facts.key || app.theme.primary
    readonly property color deep: facts.deep || app.theme.background
    readonly property bool ready: staged
    readonly property bool failed: artImg.status === Image.Error || !(sources || []).some(u => !!u)
    property bool waited: false        // the picture is here but nothing is known about it yet
    property real reveal: 0
    signal arrived()
    onArrived: wake()
    readonly property var how: ({
        slash:    { mode: 0, zoom: 1.22, amount: .040, ms: 620,  ease: Easing.OutQuart,   fog: .30, lit: 1.0 },
        hush:     { mode: 1, zoom: 1.04, amount: .018, ms: 1200, ease: Easing.InOutSine,  fog: .12, lit: .55 },
        monolith: { mode: 2, zoom: 1.12, amount: .030, ms: 820,  ease: Easing.InOutCubic, fog: .55, lit: 1.0 },
        poster:   { mode: 3, zoom: 1.10, amount: .030, ms: 760,  ease: Easing.InOutCubic, fog: .10, lit: .7 },
        shards:   { mode: 4, zoom: 1.24, amount: .030, ms: 760,  ease: Easing.OutCubic,   fog: .25, lit: 1.0 },
        hud:      { mode: 5, zoom: 1.08, amount: 0.026, ms: 900, ease: Easing.InOutCubic, fog: 0.3, lit: 0.8 },
        frame:    { mode: 6, zoom: 1.08, amount: 0.026, ms: 1000, ease: Easing.InOutSine, fog: 0.15, lit: 0.7 },
        cinema:   { mode: 7, zoom: 1.10, amount: 0.024, ms: 980, ease: Easing.InOutCubic, fog: 0.25, lit: 0.8 },
        dots:     { mode: 8, zoom: 1.12, amount: 0.030, ms: 760, ease: Easing.InOutSine, fog: 0.05, lit: 0.6 },
        slats:    { mode: 9, zoom: 1.14, amount: 0.026, ms: 820, ease: Easing.OutCubic, fog: 0.1, lit: 0.8 },
        noir:     { mode: 10, zoom: 1.12, amount: 0.028, ms: 900, ease: Easing.InOutSine, fog: 0.2, lit: 0.6 },
        rays:     { mode: 11, zoom: 1.10, amount: 0.032, ms: 720, ease: Easing.InOutCubic, fog: 0.1, lit: 0.8 },
        dread:    { mode: 12, zoom: 1.08, amount: 0.022, ms: 1500, ease: Easing.InOutSine, fog: 0.45, lit: 0.9 },
        glitch:   { mode: 13, zoom: 1.14, amount: 0.032, ms: 640, ease: Easing.OutQuad, fog: 0.25, lit: 1.0 },
        pixels:   { mode: 14, zoom: 1.10, amount: 0.026, ms: 800, ease: Easing.Linear, fog: 0.1, lit: 0.7 },
        speed:    { mode: 15, zoom: 1.22, amount: 0.034, ms: 520, ease: Easing.OutQuart, fog: 0.15, lit: 0.9 },
        map:      { mode: 16, zoom: 1.06, amount: 0.022, ms: 1100, ease: Easing.InOutSine, fog: 0.1, lit: 0.6 },
        wash:     { mode: 17, zoom: 1.06, amount: 0.022, ms: 1100, ease: Easing.InOutSine, fog: 0.0, lit: 0.5 },
        torn:     { mode: 18, zoom: 1.12, amount: 0.028, ms: 900, ease: Easing.InOutSine, fog: 0.15, lit: 0.7 },
        // the places a game happens in
        snow:     { mode: 19, zoom: 1.06, amount: 0.026, ms: 1400, ease: Easing.InOutSine, fog: 0.1, lit: 0.7 },
        sea:      { mode: 20, zoom: 1.1, amount: 0.034, ms: 1500, ease: Easing.InOutSine, fog: 0.0, lit: 0.6 },
        sand:     { mode: 21, zoom: 1.08, amount: 0.026, ms: 1300, ease: Easing.InOutSine, fog: 0.1, lit: 0.7 },
        blossom:  { mode: 22, zoom: 1.08, amount: 0.026, ms: 1300, ease: Easing.InOutSine, fog: 0.0, lit: 0.6 },
        steam:    { mode: 23, zoom: 1.1, amount: 0.028, ms: 1000, ease: Easing.InOutCubic, fog: 0.15, lit: 0.8 },
        cave:     { mode: 24, zoom: 1.08, amount: 0.03, ms: 1500, ease: Easing.InOutSine, fog: 0.0, lit: 0.6 },
        myth:     { mode: 25, zoom: 1.08, amount: 0.026, ms: 1300, ease: Easing.InOutSine, fog: 0.0, lit: 0.7 },
        manor:    { mode: 26, zoom: 1.06, amount: 0.024, ms: 1300, ease: Easing.InOutCubic, fog: 0.0, lit: 0.5 },
        war:      { mode: 27, zoom: 1.12, amount: 0.03, ms: 1200, ease: Easing.OutCubic, fog: 0.1, lit: 0.7 },
        ash:      { mode: 28, zoom: 1.08, amount: 0.026, ms: 1400, ease: Easing.InOutSine, fog: 0.1, lit: 0.7 },
        forest:   { mode: 29, zoom: 1.08, amount: 0.03, ms: 1300, ease: Easing.InOutSine, fog: 0.0, lit: 0.7 },
        rain:     { mode: 30, zoom: 1.12, amount: 0.028, ms: 1000, ease: Easing.InOutSine, fog: 0.1, lit: 0.7 } })[style]
        || { mode: 1, zoom: 1, amount: 0, ms: 420, ease: Easing.OutCubic, fog: 0, lit: 0 }

    // Its own motion, while somebody is there: the pointer moving (or a new picture) wakes it, and after a
    // while alone it slows down and stops where it is. At rest nothing is drawn.
    property bool moving: true         // false: covered by something, no use
    property bool here: Window.active  // the window is the one in use
    property bool awake: false
    property real pace: 0
    property real clock: 0
    readonly property bool stirs: shaded && alive && moving && visible && reveal >= 1 && dive < .5 && here
    function wake() { if (alive) { awake = true; alone.restart() } }
    onLookChanged: wake()
    Timer { id: alone; interval: 15000; onTriggered: la.awake = false }
    Timer {
        interval: 16; repeat: true
        running: la.stirs && (la.awake || la.pace > 0)
        property real last: 0
        onRunningChanged: last = Date.now()
        onTriggered: {
            const now = Date.now(), dt = Math.min(.1, (now - last) / 1000); last = now
            la.pace = Math.max(0, Math.min(1, la.pace + (la.awake ? dt : -dt) / 1.2))
            la.clock = (la.clock + dt * la.pace) % 3600
        }
    }
    readonly property string shown: artImg.status === Image.Ready ? String(artImg.source) : ""
    onReadyChanged: if (ready && reveal === 0) enter()
    Component.onCompleted: if (ready && reveal === 0) enter()
    Rectangle { anchors.fill: parent; visible: !la.shaded; color: app.theme.surfaceContainerHigh; opacity: la.reveal }
    function enter() {
        if (!entrance || app.still) { reveal = 1; arrived(); return }
        coming.restart()
    }
    // The same way back: ice grows over the picture, the door closes.
    function leave() {
        if (app.still) { reveal = 0; return }
        coming.stop(); going.restart()
    }
    NumberAnimation {
        id: going
        target: la; property: "reveal"; to: 0; duration: Math.max(900, la.how.ms)
        easing.type: ({ [Easing.OutQuart]: Easing.InQuart, [Easing.OutCubic]: Easing.InCubic, [Easing.OutQuad]: Easing.InQuad })[la.how.ease] ?? la.how.ease
    }
    NumberAnimation { id: coming; target: la; property: "reveal"; from: 0; to: 1; duration: la.how.ms; easing.type: la.how.ease; onFinished: la.arrived() }

    ArtImage {
        id: artImg
        anchors.fill: parent
        sources: la.sources
        sourceSize.width: Math.min(3840, Math.max(640, Math.ceil(la.width * app.dpr / 320) * 320))
        // the shader reads it; without facts it is shown itself
        visible: !la.shaded && status === Image.Ready
        opacity: la.reveal
        mipmap: true
        onStatusChanged: if (status === Image.Ready) la.study()
    }
    function study() {
        const url = String(artImg.source)
        facts = app.stageFacts(url)
        if (!facts.style) patience.restart()
    }
    Timer { id: patience; interval: 900; onTriggered: la.waited = true }
    Connections {
        target: app
        function onStageReady(url, f) { if (url === String(artImg.source)) { patience.stop(); la.facts = f; if (!f.style) la.waited = true } }
    }
    // the shade behind the words, for a picture shown as it is
    Rectangle {
        anchors.fill: parent
        visible: !la.shaded
        opacity: la.reveal * la.scrim * (1 - Math.min(1, Math.max(0, la.dive)))
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.alpha(app.theme.background, la.words === "left" ? .92 : 0) }
            GradientStop { position: .5; color: Qt.alpha(app.theme.background, .45) }
            GradientStop { position: 1; color: Qt.alpha(app.theme.background, la.words === "left" ? 0 : .92) }
        }
    }
    Image { id: depthImg; source: la.gpu ? la.facts.depth || "" : ""; visible: false; asynchronous: false }

    // The title that stands inside the picture.
    Loader {
        id: ghost
        anchors.fill: parent
        active: la.mono
        visible: false
        layer.enabled: active
        sourceComponent: Item {
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height * .05; width: parent.width * .92; height: parent.height * .58
                text: la.title.toUpperCase().split(/[:–]| - /)[0].trim()
                font.family: la.lettering.family || "Barlow Condensed"; font.weight: la.lettering.weight || Font.Bold
                font.variableAxes: ["Cinzel", "Lora", "Grenze Gotisch", "Oxanium", "Pixelify Sans", "Baloo 2", "Outfit"].indexOf(la.lettering.family) >= 0 ? ({ "wght": la.lettering.weight }) : ({})
                font.pixelSize: 640; minimumPixelSize: 40; fontSizeMode: Text.Fit
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                color: la.lettering.colour || la.key; opacity: .92
            }
        }
    }
    ShaderEffect {
        id: fx
        anchors.fill: parent
        visible: la.shaded && la.reveal > 0
        readonly property var f: la.facts
        property var art: artImg
        property var depthMap: depthImg
        property var typeLayer: la.mono ? ghost : depthImg
        property real typed: la.mono ? Math.max(0, Math.min(1, la.reveal * 2 - 1)) : 0
        property real amount: la.alive ? Math.min(la.how.amount * (.45 + .55 * (f.sure || 0)), .12 / Math.max(.5, f.steep || 9)) : 0  // nothing stretches by more than about 12%
        property real dive: la.dive - (1 - la.reveal) * .10
        property real lit: la.how.lit
        property real fog: la.how.fog * (f.sure || 0)
        property real occlude: (f.sure || 0) > .3 ? .6 : 0   // a trace of the title shows through, so it still reads
        property real scrimSide: la.mono && la.side === "" ? 0 : la.words === "left" ? -1 : 1
        property real scrim: la.scrim * (1 - Math.min(1, Math.max(0, la.dive)))
        property real reveal: la.reveal
        property real mode: la.how.mode + (la.facts.grim ? 100 : 0) + (la.facts.blocky ? 200 : 0)   // horror takes the light away wherever it is; pixel art has pixel weather
        property real wide: width / Math.max(1, height)
        property real px: 1 / Math.max(1, height * app.dpr)
        property real t: la.clock
        property point look: la.look
        property point aim: Qt.point(f.cx || .5, f.cy || .5)
        readonly property real ratio: f.ratio || 1.8
        readonly property real zoom: 1 + (la.how.zoom - 1) * (.3 + .7 * (f.sure || 0))   // unsure of the subject: show more of the picture
        property point span: wide > ratio ? Qt.point(1 / zoom, ratio / wide / zoom) : Qt.point(wide / ratio / zoom, 1 / zoom)
        // the subject stands on the third away from the words, as far as the picture reaches
        readonly property real wantX: la.mono && la.side === "" ? .5 : la.words === "left" ? .66 : .34
        function fit(v, sp) { const pad = sp / 2 + .012; return pad >= .5 ? .5 : Math.max(pad, Math.min(1 - pad, v)) }
        property point anchor: Qt.point(fit(aim.x + (.5 - wantX) * span.x, span.x), fit(aim.y + .02, span.y))
        property color key: Qt.tint(la.key, Qt.alpha("#ff9a50", la.warmth * .5))
        property color rim: f.rim || "white"
        property color deep: f.deep || "black"
        fragmentShader: "shaders/stage.frag.qsb"
    }
    // slash: one hard diagonal in the game's colour
    Item {
        anchors.fill: parent; clip: true
        visible: la.shaded && la.style === "slash"
        opacity: Math.max(0, la.reveal * 3 - 2) * (1 - Math.min(1, la.dive * 2)) * la.scrim
        Rectangle {
            width: Math.max(4, la.height / 90); height: la.height * 1.4; y: -la.height * .2
            x: (la.words === "left" ? .46 : .54) * la.width; rotation: 14; color: la.key; antialiasing: true
            clip: true
            Rectangle {   // a glint runs down it
                width: parent.width; height: la.height * .3; y: ((la.clock * .16) % 1) * la.height * 3 - height * 2
                visible: la.clock > 0
                gradient: Gradient { GradientStop { position: 0; color: "#00ffffff" } GradientStop { position: .5; color: "#d0ffffff" } GradientStop { position: 1; color: "#00ffffff" } }
            }
        }
    }
}
