import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import "protondb.js" as ProtonDB

// One cover tile in the library grid.
Item {
    id: card
    required property var theme
    required property bool current
    required property string key
    required property string store
    required property var covers
    required property string title
    required property string storeName
    required property string storeColor
    required property string cover
    required property string coverFallback
    required property bool installed
    required property string job
    required property real progress
    required property int copies
    required property bool update
    required property string protondb
    required property bool favourite
    required property real achieved   // 0..1 of the game's achievements earned; -1 when unknown
    required property bool isNew      // bought or claimed this week and not played yet
    required property int dlcToBuy    // DLC you don't own on any store (0 until looked up)
    required property int dlcNew      // DLC that came out since you last looked
    required property var heroes
    required property var logos
    // "cover" (the box art), "logo" (wide art with the game's logo: the logo wall) or "box"
    // (a game case with a spine, standing on a shelf). View menu, desktop library only.
    property string style: "cover"
    readonly property real spine: style === "box" ? Math.round(width * 0.075) : 0
    property bool showProtonDb: true
    property int cornerRadius: 6
    property bool showBadge: true
    property int gap: 8   // around the cover (Settings > Appearance > Density)
    property bool dim: true
    property var sheet: null  // animated cover art (SteamGridDB) as small frames on one picture: {src, cols, n, w, h, fps}
    property int animTick: 0  // the window's one animation clock (12 a second); held still, the cover does not move
    property string trailer: ""   // a trailer to play inside the cover (the main window sets it while pointed at)
    signal opened()
    signal activated()
    signal installRequested()   // the Install button on the cover
    signal menuRequested(point at)
    signal pickRequested(bool range)  // Ctrl+click (one) or Shift+click (a range): several games at once
    property bool picked: false       // one of the games picked for an action
    property bool picking: false      // some game is picked: a plain click picks too  // right-click, or a long press on a touchscreen (in the card's coordinates)

    readonly property bool hovered: hover.hovered
    readonly property point hoverAt: hover.point.scenePosition  // where the pointer is (TV: did it really move?)
    readonly property bool lit: hover.hovered || current
    property real focusScale: 1.03
    readonly property alias coverItem: frame   // the cover alone, without the lines under it: what flies to its page (CoverFlight.qml)
    readonly property real frameScale: frame.scale  // the cover's own size step, for things laid over it (TV mode)
    // One colour per status, the same everywhere a card shows: NEW the theme's own, an update
    // green, new DLC amber (outlined, so it never reads as NEW), downloads the theme's.
    readonly property color updateColour: "#3fb27f"
    readonly property color dlcColour: "#f0a630"
    // Built when first needed, not with every cover: a search or a filter makes some seventy covers
    // at once, and nearly all of them only ever show their picture and title.
    property bool touched: false   // pointed at or selected at least once: its chips and Play button exist
    onLitChanged: if (lit) touched = true
    // Tilt: the cover tips toward the pointer, like a game case held in the hand (-1 to 1 each way). The desktop library's.
    property bool tilt: false
    readonly property bool tilting: tilt && hover.hovered && !away && !app.still && !app.light && GraphicsInfo.api !== GraphicsInfo.Software
    property var tips: null        // its two turns, made the first time it is pointed at
    readonly property bool leaning: !!tips && (tips[0].angle !== 0 || tips[1].angle !== 0)
    property bool tipped: false    // a step after tilting: made level first, so the first tilt eases in like the rest
    onTiltingChanged: {
        if (tilting && !tips) { tips = [tipY.createObject(frame), tipX.createObject(frame)]; frame.transform = [tips[0], tips[1], rise] }
        tipped = tilting
    }
    Component {
        id: tipY
        Rotation {
            origin.x: frame.width / 2; origin.y: frame.height / 2
            axis { x: 0; y: 1; z: 0 }
            angle: card.tipped ? Math.max(-1, Math.min(1, hover.point.position.x / Math.max(1, card.width) * 2 - 1)) * 7 : 0
            Behavior on angle { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        }
    }
    Component {
        id: tipX
        Rotation {
            origin.x: frame.width / 2; origin.y: frame.height / 2
            axis { x: 1; y: 0; z: 0 }
            angle: card.tipped ? Math.max(-1, Math.min(1, hover.point.position.y / Math.max(1, card.height) * 2 - 1)) * -6 : 0
            Behavior on angle { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        }
    }
    property bool late: false      // the art takes its time: the title and the sweeping light stand in for it
    readonly property bool waiting: img.status !== Image.Ready
    onWaitingChanged: if (!waiting) late = false
    Timer { interval: 120; running: card.waiting && !card.late; onTriggered: card.late = true }
    readonly property bool bare: caption   // the library: a clean cover, what matters is said under it
    property color ink: theme.primary               // the light's colour
    property bool welcome: false   // back from this game: it glows for a moment
    property string jobWas: ""
    property real progressWas: -1
    onProgressChanged: if (job !== "") progressWas = progress
    onJobChanged: {
        if (!app.still && job === "" && ["install", "update", "dlc"].indexOf(jobWas) !== -1 && progressWas >= 95) shone.active = true
        if (job !== jobWas) progressWas = -1
        jobWas = job
    }
    property bool away: false     // its cover is in the air, on the way to the game's page or back
    property bool caption: false
    property string captionSub: ""
    readonly property bool held: tap.pressed && !onQuick   // it gives a little under a click

    // Pointed at, a cover stands in a soft pool of its game's own colour. (On this dark ground a shadow would not show.)
    z: poolLoader.item && poolLoader.item.visible ? -1 : 0   // the pool lies under the covers on both sides
    Loader {
        id: poolLoader
        anchors.fill: frame
        active: card.touched && card.tilt && card.bare && !app.light && GraphicsInfo.api !== GraphicsInfo.Software
        sourceComponent: Component { RectangularShadow {
            id: pool
            property bool on: false   // set once it is there, so that it fades in the first time too
            Component.onCompleted: on = Qt.binding(() => card.hovered && !card.away)
            property string tone: app.gameColour(card.key) || ""   // "" until it is worked out
            Connections { target: app; function onGameColourReady(key, colour) { if (key === card.key) pool.tone = colour } }
            opacity: on && tone !== "" ? .42 : 0; visible: opacity > 0
            Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
            radius: frame.radius; blur: 46; spread: -2; offset.y: 9
            color: tone || "transparent"
        } }
    }

    Loader {
        anchors.fill: frame
        active: card.welcome && !app.still   // Main.qml ends it a little after the glow has gone
        sourceComponent: Component {
            RectangularShadow {
                id: welcomeGlow
                opacity: 0; visible: opacity > 0
                radius: frame.radius; blur: 44; spread: 6
                color: app.gameColour(card.key) || card.theme.primary
                SequentialAnimation {
                    running: true
                    PauseAnimation { duration: 500 }
                    NumberAnimation { target: welcomeGlow; property: "opacity"; to: .9; duration: 450; easing.type: Easing.OutCubic }
                    PauseAnimation { duration: 1200 }
                    NumberAnimation { target: welcomeGlow; property: "opacity"; to: 0; duration: 1800; easing.type: Easing.InOutSine }
                }
            }
        }
    }
    // Box view: a dark shelf under each row; the cells sit edge to edge, so the planks join up.
    Loader {
        anchors.fill: parent
        active: card.style === "box"
        sourceComponent: Component { Item {
            Rectangle {
                visible: card.style === "box"
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: card.gap - 2 }
                height: 16
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.lighter(card.theme.surfaceContainerHighest, 1.25) }
                    GradientStop { position: 0.18; color: card.theme.surfaceContainerHighest }
                    GradientStop { position: 1.0; color: card.theme.surfaceContainer }
                }
                Rectangle {  // its shadow on the wall
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.bottom
                    height: 10
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.alpha("black", 0.35) }
                        GradientStop { position: 1; color: "transparent" }
                    }
                }
            }
        } }
    }
    Rectangle {
        id: frame
        opacity: card.away ? 0 : 1
        anchors.fill: parent
        anchors.margins: card.gap
        anchors.bottomMargin: card.style === "box" ? card.gap + 18 : card.caption ? card.gap + (card.bare ? 40 : 46) : card.gap
        radius: card.cornerRadius
        color: theme.surfaceContainerHigh
        // TV mode's focus reads from across the room: a bigger step than the desktop's hover.
        scale: app.still ? 1 : card.bare ? (card.held ? .975 : 1) : card.lit ? card.focusScale : 1
        // Only the cover comes up: its title stays in line with the others.
        transform: Translate {
            id: rise
            y: card.bare && card.hovered && !app.still ? -5 : 0
            Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        }
        Behavior on scale { enabled: !app.still; NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

        // Box view: the case's spine, with the title running up it.
        Loader {
            anchors.fill: parent
            active: card.style === "box"
            sourceComponent: Component { Item {
                Rectangle {
                    visible: card.style === "box"
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                    width: card.spine + 6
                    radius: 3
                    color: Qt.darker(card.storeColor || theme.primary, 2.6)
                    Text {
                        anchors.centerIn: parent
                        width: parent.height - 16
                        rotation: -90
                        text: card.title
                        color: Qt.alpha("white", 0.85)
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                        font.family: app.titleFamily
                        font.pixelSize: Math.max(8, Math.round(card.spine * 0.55)); font.weight: Font.DemiBold
                    }
                }
            } }
        }
        Item {
            id: art
            anchors.fill: parent
            anchors.leftMargin: card.spine
            layer.enabled: !app.light && GraphicsInfo.api !== GraphicsInfo.Software
            layer.smooth: true   // it is drawn a little larger while pointed at
            layer.effect: RoundCut { radius: frame.radius; inset: card.leaning ? .5 : 0 }

            // Placeholder shown until (or instead of) a cover.
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.darker(card.storeColor, 2.2) }
                    GradientStop { position: 1; color: theme.surfaceContainerLowest || theme.surfaceContainerLow }
                }
                Loader {
                    anchors.fill: parent
                    active: card.waiting && card.late
                    sourceComponent: Component { Item {
                        Text {
                            anchors.centerIn: parent
                            width: parent.width - 28
                            text: card.title
                            color: theme.onSurface
                            font.pixelSize: 18
                            font.family: app.titleFamily
                            font.weight: Font.DemiBold
                            wrapMode: Text.WordWrap
                            horizontalAlignment: Text.AlignHCenter
                            maximumLineCount: 4
                            elide: Text.ElideRight
                        }
                    } }
                }
            }

            // Only wide art for this game: show all of it, centred, over a blurred, enlarged
            // copy that fills the card (rather than cropping a slice out of the middle).
            readonly property bool wideArt: card.style === "cover" && img.status === Image.Ready && img.implicitWidth > img.implicitHeight * 1.1
            Loader {
                anchors.fill: parent
                active: parent.wideArt
                sourceComponent: Component { Item {
                    Image {
                        id: wideBack
                        anchors.fill: parent
                        visible: false
                        source: img.source
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize.width: 160
                    }
                    MultiEffect {
                        anchors.fill: parent
                        source: wideBack
                        visible: !app.light && wideBack.status === Image.Ready
                        blurEnabled: true; blur: 1.0; blurMax: 48
                        brightness: -0.15
                        opacity: img.opacity
                    }
                } }
            }
            ArtImage {
                id: img
                anchors.fill: parent
                sources: card.style === "logo" ? (card.heroes || []).concat(card.covers) : card.covers
                fillMode: parent.wideArt ? Image.PreserveAspectFit : Image.PreserveAspectCrop
                sourceSize.width: Math.min(app.light ? 280 : 600, Math.max(160, Math.ceil(width * app.dpr / 40) * 40))
                opacity: status === Image.Ready ? (card.installed || !card.dim ? 1 : 0.78) : 0
                Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 200 } }
            }

            // While the art is on its way, a soft band of light sweeps the empty cover. Only then: art
            // that cannot be had (no network, a dead link) kept it, and the whole window, drawing for good.
            Loader {
                anchors.fill: parent
                active: card.late && img.status === Image.Loading && !app.still
                sourceComponent: Component {
                    Rectangle {
                        id: shimBox
                        color: Qt.alpha(card.theme.onSurface, 0.05)
                        clip: true
                        Rectangle {
                            width: parent.width * 0.6; height: parent.height * 1.6
                            y: -parent.height * 0.3
                            rotation: 18
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: "transparent" }
                                GradientStop { position: 0.5; color: Qt.alpha(card.theme.onSurface, 0.09) }
                                GradientStop { position: 1.0; color: "transparent" }
                            }
                            NumberAnimation on x { running: true; loops: Animation.Infinite; from: -shimBox.width; to: shimBox.width * 1.4; duration: 1300; easing.type: Easing.InOutQuad }
                        }
                    }
                }
            }

            // Logo wall: the game's logo over its wide art (its title when there is no logo).
            Loader {
                anchors.fill: parent
                active: card.style === "logo"
                sourceComponent: Component { Item {
                    Rectangle {
                        visible: card.style === "logo"
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0.35; color: "transparent" }
                            GradientStop { position: 1.0; color: Qt.alpha("black", 0.75) }
                        }
                    }
                    Image {
                        id: logoImg
                        visible: card.style === "logo"
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: parent.width * 0.07 }
                        height: parent.height * 0.38
                        source: card.style === "logo" ? ((card.logos || [])[0] || "") : ""
                        fillMode: Image.PreserveAspectFit
                        horizontalAlignment: Image.AlignLeft
                        verticalAlignment: Image.AlignBottom
                        asynchronous: true
                        sourceSize.height: 160
                    }
                    Text {
                        visible: card.style === "logo" && logoImg.status !== Image.Ready
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: parent.width * 0.07 }
                        text: card.title
                        color: "white"
                        wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                        font.family: app.titleFamily
                        font.pixelSize: Math.round(parent.height * 0.13); font.weight: Font.Bold
                    }
                } }
            }
            // Box view: the case's plastic catches the light along its hinge.
            Loader {
                anchors.fill: parent
                active: card.style === "box"
                sourceComponent: Component { Item {
                    Rectangle {
                        visible: card.style === "box"
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                        width: parent.width * 0.12
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Qt.alpha("white", 0.22) }
                            GradientStop { position: 1.0; color: "transparent" }
                        }
                    }
                } }
            }

            // Animated cover art over the still one (a trailer, when there is one, goes over both).
            // It plays by moving the picture of frames (nothing is decoded while it plays), so every
            // cover on screen can move at once.
            Loader {
                anchors.fill: parent
                active: !!card.sheet && card.trailer === ""
                sourceComponent: Component {
                    Item {
                        id: animCover
                        anchors.fill: parent
                        clip: true
                        visible: !!card.sheet && card.trailer === ""
                        readonly property int cols: card.sheet ? card.sheet.cols : 1
                        readonly property int count: card.sheet ? card.sheet.n : 1
                        readonly property real k: card.sheet ? Math.max(width / card.sheet.w, height / card.sheet.h) : 1
                        readonly property real fw: card.sheet ? card.sheet.w * k : 0
                        readonly property real fh: card.sheet ? card.sheet.h * k : 0
                        readonly property int rows: Math.ceil(count / cols)
                        // One clock for every cover (Main.qml's animTick): they all step in the same frame, so the
                        // window draws 12 times a second however many move.
                        readonly property int frame: card.sheet ? Math.floor(card.animTick * card.sheet.fps / 12) % count : 0
                        opacity: sheetImg.status === Image.Ready ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 220 } }
                        Image {
                            id: sheetImg
                            source: animCover.visible ? card.sheet.src : ""
                            asynchronous: true
                            cache: false
                            smooth: true
                            // Loaded at the size it is drawn (never larger than it is): less video memory.
                            sourceSize.width: card.sheet ? Math.min(card.sheet.cols * card.sheet.w,
                                                                    Math.ceil(animCover.cols * animCover.fw * app.dpr)) : 0
                            width: animCover.cols * animCover.fw
                            height: animCover.rows * animCover.fh
                            x: (animCover.width - animCover.fw) / 2 - (animCover.frame % animCover.cols) * animCover.fw
                            y: (animCover.height - animCover.fh) / 2 - Math.floor(animCover.frame / animCover.cols) * animCover.fh
                        }
                    }
                }
            }

            // The trailer, muted, inside the cover (fades in once it plays).
            Loader {
                anchors.fill: parent
                active: card.trailer !== "" && typeof canPlayVideo !== "undefined" && canPlayVideo
                source: "TvTrailer.qml"
                onLoaded: item.source = Qt.binding(() => card.trailer)
            }


            // Title strip, on hover or when there is no art to read.
            Loader {
                anchors.fill: parent
                active: card.touched && !card.bare
                sourceComponent: Component { Item {
                    id: strip
                    property bool on: false   // set once it is there, so that it fades in the first time too
                    Component.onCompleted: on = Qt.binding(() => card.lit)
                    Rectangle {
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: Math.min(110, parent.height * 0.45)
                        // Not under the install / update strip: the two texts were drawn over each other.
                        opacity: strip.on && img.status === Image.Ready && card.job === "" ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 120 } }
                        gradient: Gradient {
                            GradientStop { position: 0; color: "transparent" }
                            GradientStop { position: 0.55; color: Qt.alpha("black", 0.55) }
                            GradientStop { position: 1; color: Qt.alpha("black", 0.9) }
                        }
                        Text {
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 12; bottomMargin: card.achieved > 0 ? 20 : 11   // over the achievements bar
                                      rightMargin: extras.item && extras.item.quickShown ? extras.item.quickWidth + 20 : 12 }
                            text: card.title
                            color: "white"
                            font.pixelSize: 14
                            font.family: app.titleFamily
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                    }
                } }
            }

            // Install / update progress: the cover stays visible; a strip along the bottom
            // says what is happening, with the bar running along the very edge.
            Loader {
                anchors.fill: parent
                active: card.job !== ""
                sourceComponent: Component {
                    Item {
                        Rectangle { anchors.fill: parent; color: Qt.alpha("black", 0.22); visible: !water.visible }
                        Rectangle {  // still dark above the line, in colour below it
                            id: water
                            visible: card.progress >= 0
                            anchors { left: parent.left; right: parent.right; top: parent.top }
                            height: parent.height * (1 - Math.max(0, Math.min(1, card.progress / 100)))
                            color: Qt.alpha("black", 0.66)
                            Behavior on height { enabled: !app.still; NumberAnimation { duration: 400 } }
                            Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 2; color: Qt.lighter(card.ink, 1.3) }
                            Rectangle {
                                anchors { left: parent.left; right: parent.right; top: parent.bottom } height: 26
                                gradient: Gradient { GradientStop { position: 0; color: Qt.alpha(card.ink, 0.45) } GradientStop { position: 1; color: "transparent" } }
                            }
                        }
                        Rectangle {
                            visible: !card.bare
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                            height: 64
                            gradient: Gradient {
                                GradientStop { position: 0; color: "transparent" }
                                GradientStop { position: 0.45; color: Qt.alpha("black", 0.7) }
                                GradientStop { position: 1; color: Qt.alpha("black", 0.88) }
                            }
                        }
                        Row {
                            visible: !card.bare
                            anchors { left: parent.left; bottom: parent.bottom; leftMargin: 12; bottomMargin: 14 }
                            spacing: 7
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: card.job === "uninstall" ? "trash-2" : card.job === "update" ? "arrow-up" : card.job === "dlc" ? "puzzle" : card.job === "move" ? "folder-open" : "download"
                                size: 14; color: "white"
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                color: "white"
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                text: card.job === "uninstall" ? qsTr("Removing…") : card.job === "queued" ? qsTr("Queued")
                                      : card.job === "paused" ? qsTr("Paused") + (card.progress >= 0 ? " · " + Math.floor(card.progress) + "%" : "")
                                      : card.progress < 0 ? qsTr("Starting…")
                                      : (card.job === "update" ? qsTr("Updating ") : card.job === "dlc" ? qsTr("DLC ") : card.job === "move" ? qsTr("Moving ") : card.job === "verify" ? qsTr("Checking ") : card.job === "fix" ? qsTr("Fixing ") : qsTr("Installing ")) + Math.floor(card.progress) + "%"
                            }
                        }
                        Rectangle {
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                            height: 4
                            color: Qt.alpha("white", 0.18)
                            Rectangle {
                                height: parent.height
                                color: theme.primary
                                width: card.progress < 0 ? parent.width * 0.3 : parent.width * Math.max(0.02, card.progress / 100)
                                Behavior on width { NumberAnimation { duration: 300 } }
                                // No percentage yet: a short bar slides back and forth.
                                SequentialAnimation on x {
                                    running: card.job !== "" && card.job !== "paused" && card.job !== "queued" && card.progress < 0 && !app.still
                                    loops: Animation.Infinite
                                    NumberAnimation { from: 0; to: card.width * 0.6; duration: 900; easing.type: Easing.InOutQuad }
                                    NumberAnimation { from: card.width * 0.6; to: 0; duration: 900; easing.type: Easing.InOutQuad }
                                }
                            }
                        }
                    }
                }
            }
        }

        Loader {  // a download just finished
            id: shone
            anchors.fill: parent
            active: false
            sourceComponent: Component {
                Item {
                    clip: true
                    Rectangle {
                        id: shine
                        width: parent.width * .55; height: parent.height * 1.6; y: -parent.height * .3; rotation: 20
                        gradient: Gradient { orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: "transparent" } GradientStop { position: .5; color: Qt.alpha("white", .55) } GradientStop { position: 1; color: "transparent" } }
                        NumberAnimation on x { running: true; onFinished: shone.active = false; from: -shine.width * 1.3; to: frame.width * 1.3; duration: 900; easing.type: Easing.InOutSine }
                    }
                }
            }
        }


        // Achievements earned: a thin bar along the bottom edge, in gold once all are done.
        Item {
            visible: card.achieved > 0 && (!card.bare || card.lit) && card.job === "" && opacity > 0
            opacity: card.lit || card.achieved >= 1 ? 1 : 0.85
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 10 }
            height: 4
            Rectangle { anchors.fill: parent; radius: 2; color: Qt.alpha("black", 0.45) }
            Rectangle {
                height: parent.height; radius: 2
                width: Math.max(height, parent.width * Math.min(1, card.achieved))
                color: card.achieved >= 1 ? "#ffd166" : card.theme.primary
            }
        }

        // NEW, NEW DLC and the update marker (the library says these under the cover instead).
        Loader {
            anchors.fill: parent
            active: !card.bare && (card.isNew || card.dlcNew > 0 || (card.installed && card.update && card.job === ""))
            sourceComponent: Component { Item {
                // New: bought or claimed this week, not played yet. Gives way to the store chip when pointed at.
                Rectangle {
                    visible: card.isNew && opacity > 0
                    opacity: card.lit ? 0 : 1
                    Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 140 } }
                    x: 10; y: 10
                    height: 20; radius: 6
                    width: newText.implicitWidth + 18
                    color: card.theme.primary
                    Text { id: newText; anchors.centerIn: parent; text: qsTr("NEW"); color: card.theme.onPrimary
                           font.pixelSize: 11; font.weight: Font.Black; font.letterSpacing: 1.0 }
                }

                // New DLC out since you last opened the game's DLC list (gives way like NEW does).
                Rectangle {
                    visible: card.dlcNew > 0 && !card.isNew && opacity > 0
                    opacity: card.lit ? 0 : 1
                    Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 140 } }
                    x: 10; y: 10
                    height: 20; radius: 6
                    width: newDlcRow.implicitWidth + 16
                    color: Qt.alpha("black", 0.62)
                    border.width: 1.5; border.color: card.dlcColour
                    Row {
                        id: newDlcRow
                        anchors.centerIn: parent
                        spacing: 4
                        Icon { name: "puzzle"; size: 11; color: card.dlcColour; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: qsTr("NEW DLC"); color: card.dlcColour; font.pixelSize: 11; font.weight: Font.Black
                               font.letterSpacing: 1.0; anchors.verticalCenter: parent.verticalCenter }
                    }
                }

                // Update-available marker.
                Rectangle {
                    visible: card.installed && card.update && card.job === ""
                    anchors { right: parent.right; top: parent.top; margins: 10 }
                    width: 22; height: 22; radius: 6
                    color: card.updateColour
                    Text { anchors.centerIn: parent; text: "↑"; color: "white"; font.pixelSize: 13; font.bold: true }
                }
            } }
        }

        // What shows while the card is pointed at or selected.
        Loader {
            id: extras
            anchors.fill: parent
            active: card.touched
            sourceComponent: Component { Item {
                id: extra
                property bool on: false   // set once they are there, so that they fade in the first time too
                Component.onCompleted: on = Qt.binding(() => card.lit)
                readonly property bool quickShown: quick.shown
                readonly property real quickWidth: quick.width
                readonly property bool quickHovered: quickHover.hovered
                // Play (or Install) right on the cover while the pointer is on it, as in Heroic and Lutris:
                // one click instead of opening the game or double-clicking.
                Rectangle {
                    id: quick
                    readonly property bool shown: extra.on && card.quickAction && card.hovered && card.job === "" && !card.picking
                    visible: opacity > 0
                    opacity: shown ? 1 : 0
                    scale: !shown ? .8 : quickTap.pressed ? .94 : quickHover.hovered ? 1.08 : 1
                    Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 140 } }
                    Behavior on scale { enabled: !app.still; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    anchors { right: parent.right; bottom: parent.bottom; margins: 10; bottomMargin: card.achieved > 0 ? 20 : 10 }
                    width: Math.max(34, Math.min(44, Math.round(frame.width * 0.2))); height: width; radius: 8
                    color: quickHover.hovered ? Qt.lighter(card.theme.primary, 1.08) : card.theme.primary
                    border.width: 1; border.color: Qt.alpha("white", 0.25)
                    Icon {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: card.installed ? 1 : 0   // a play triangle looks centred a touch right
                        name: card.installed ? "play" : "download"
                        size: Math.round(parent.width * 0.42)
                        color: card.theme.onPrimary
                    }
                    HoverHandler { id: quickHover; enabled: card.interactive; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        id: quickTap
                        enabled: card.interactive
                        gesturePolicy: TapHandler.WithinBounds
                        grabPermissions: PointerHandler.CanTakeOverFromAnything
                        onTapped: if (card.interactive) {
                            card.installed ? card.activated() : card.installRequested()
                        }
                    }
                    ToolTip.visible: quickHover.hovered
                    ToolTip.delay: 600
                    ToolTip.text: card.installed ? qsTr("Play") : qsTr("Install")
                }

                // Store chip: shown while the card is pointed at or selected, so covers stay clean.
                Rectangle {
                    visible: card.showBadge && opacity > 0
                    opacity: extra.on ? 1 : 0
                    Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 140 } }
                    x: 10; y: 10
                    height: 22; radius: 6
                    width: chip.implicitWidth + 31
                    color: Qt.alpha("black", 0.58)
                    border.width: 1; border.color: Qt.alpha("white", 0.14)
                    StoreIcon { x: 7; anchors.verticalCenter: parent.verticalCenter; size: 12; store: card.store; color: card.storeColor }
                    Text { id: chip; x: 23; anchors.verticalCenter: parent.verticalCenter; text: card.storeName + (card.copies > 1 ? "  +" + (card.copies - 1) : ""); color: "white"; font.pixelSize: 11 }
                }

                // DLC to get, under the store and ProtonDB chips while pointed at.
                Rectangle {
                    visible: card.dlcToBuy > 0 && opacity > 0
                    opacity: extra.on ? 1 : 0
                    Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 140 } }
                    x: 10; y: 10 + (card.showBadge ? 28 : 0) + (card.showProtonDb && card.protondb !== "" ? 28 : 0)
                    height: 22; radius: 6
                    width: dlcChipText.implicitWidth + 31
                    color: Qt.alpha("black", 0.58)
                    border.width: 1; border.color: Qt.alpha("white", 0.14)
                    Icon { x: 7; anchors.verticalCenter: parent.verticalCenter; name: "puzzle"; size: 12; color: card.dlcColour }
                    Text { id: dlcChipText; x: 23; anchors.verticalCenter: parent.verticalCenter; text: qsTr("%1 DLC to get").arg(card.dlcToBuy)
                           color: "white"; font.pixelSize: 11 }
                }

                // Not-installed marker.
                Rectangle {
                    visible: !card.installed && card.job === "" && opacity > 0
                    opacity: extra.on ? 1 : 0   // the dimmed cover says it already; the marker on hover only
                    Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 140 } }
                    anchors { right: parent.right; top: parent.top; margins: 10 }
                    width: 22; height: 22; radius: 6
                    color: Qt.alpha("black", 0.58)
                    border.width: 1; border.color: Qt.alpha("white", 0.14)
                    Text { anchors.centerIn: parent; text: "↓"; color: "white"; font.pixelSize: 13; font.bold: true }
                }

                // ProtonDB rating, under the store chip (the bottom is used by the title and progress).
                Rectangle {
                    visible: card.showProtonDb && card.protondb !== "" && opacity > 0
                    opacity: extra.on ? 1 : 0
                    Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 140 } }
                    x: 10; y: card.showBadge ? 38 : 10
                    height: 22; radius: 6
                    width: pdbText.implicitWidth + 31
                    color: Qt.alpha("black", 0.58)
                    border.width: 1; border.color: Qt.alpha("white", 0.14)
                    StoreIcon { x: 7; anchors.verticalCenter: parent.verticalCenter; size: 12; store: "protondb"; color: ProtonDB.color(card.protondb) }
                    Text { id: pdbText; x: 23; anchors.verticalCenter: parent.verticalCenter; text: ProtonDB.label(card.protondb); color: "white"; font.pixelSize: 11 }
                }

                // Favourite marker, top right (moves left of the update marker when both show).
                Rectangle {
                    visible: card.favourite && opacity > 0
                    opacity: extra.on ? 1 : 0
                    Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 140 } }
                    anchors { right: parent.right; top: parent.top; margins: 10; rightMargin: card.installed && card.update && card.job === "" ? 38 : 10 }
                    width: 22; height: 22; radius: 6
                    color: Qt.alpha("black", 0.58)
                    border.width: 1; border.color: Qt.alpha("white", 0.14)
                    Icon { anchors.centerIn: parent; name: "star-filled"; size: 12; color: "#ffd166" }
                }
            } }
        }

        Rectangle {
            anchors.fill: parent
            radius: frame.radius
            color: "transparent"
            border.width: card.lit && !card.bare ? 2 : 1
            border.color: card.lit && !card.bare ? theme.primary
                          : Qt.alpha("white", 0.09)
        }
    }

    // Off while a pop-up is open (and just after one closes), so a click meant for the
    // pop-up never reaches the card underneath.
    property bool interactive: true
    property bool quickAction: true   // the Play / Install button on the cover while pointed at
    // The title and how long you played, under the cover.
    Column {
        visible: card.caption
        anchors { left: frame.left; right: frame.right; top: frame.bottom; topMargin: 8 }
        spacing: 2
        Text { width: parent.width; text: card.title; elide: Text.ElideRight; color: card.theme.onSurface
               font.pixelSize: card.bare ? 16 : 13; font.weight: Font.DemiBold; font.family: app.titleFamily }
        Text { width: parent.width; text: card.bare && card.job !== "" ? card.jobLine : card.bare && card.installed && card.update ? qsTr("Update ready") : card.job !== "" ? (card.progress >= 0 ? Math.floor(card.progress) + "%" : qsTr("Starting…"))
                                                           : card.installed ? card.captionSub : card.dim ? "" : qsTr("Not installed")   // only what tells you something: a dimmed cover says it is not installed
               elide: Text.ElideRight; color: card.job !== "" ? card.ink : card.bare ? card.theme.outline : card.theme.onSurfaceVariant; font.pixelSize: card.bare ? 12 : 11 }
    }
    readonly property string jobLine: job === "uninstall" ? qsTr("Removing…") : progress < 0 ? qsTr("Starting…")
                                      : (job === "update" ? qsTr("Updating %1%") : qsTr("Downloading %1%")).arg(Math.floor(progress))
    Rectangle {  // the keys' ring stands a little off the cover
        visible: card.bare && card.current
        anchors.fill: frame; anchors.margins: -4
        radius: frame.radius + 4; color: "transparent"; border.width: 2; border.color: card.ink
    }
    HoverHandler { id: hover; enabled: card.interactive; cursorShape: Qt.PointingHandCursor }
    readonly property bool onQuick: !!extras.item && extras.item.quickHovered   // the pointer is on its Play button
    TapHandler {
        id: tap
        enabled: card.interactive
        acceptedModifiers: Qt.NoModifier
        onSingleTapped: if (card.interactive && !card.onQuick) { if (card.picking) card.pickRequested(false); else card.opened() }
        onDoubleTapped: if (card.interactive && !card.picking && !card.onQuick) card.activated()
        onLongPressed: if (card.interactive) card.menuRequested(point.position)
    }
    TapHandler { enabled: card.interactive; acceptedModifiers: Qt.ControlModifier; onTapped: card.pickRequested(false) }
    TapHandler { enabled: card.interactive; acceptedModifiers: Qt.ShiftModifier; onTapped: card.pickRequested(true) }
    // Picked: a ring in the accent colour and a tick in the corner.
    Loader {
        active: card.picked
        anchors.fill: parent; anchors.margins: card.gap / 2 - 2
        z: 50
        sourceComponent: Component {
            Rectangle {
                radius: card.cornerRadius + 2
                color: Qt.alpha(card.theme.primary, 0.12)
                border.width: 3; border.color: card.theme.primary
                Rectangle {
                    x: 10; y: 10; width: 26; height: 26; radius: 6
                    color: card.theme.primary
                    Icon { anchors.centerIn: parent; name: "check"; size: 16; color: card.theme.onPrimary }
                }
            }
        }
    }
    TapHandler {
        enabled: card.interactive
        acceptedButtons: Qt.RightButton
        onTapped: (eventPoint, button) => card.menuRequested(eventPoint.position)
    }
    // Screen readers: one list item per cover, named by the game and described by its state;
    // "press" opens the game's page, as a click does.
    Accessible.role: Accessible.ListItem
    Accessible.name: card.title
    Accessible.description: [card.storeName,
                             card.job !== "" ? (card.progress >= 0 ? qsTr("%1% done").replace("%1", Math.floor(card.progress)) : qsTr("Starting…"))
                                             : card.installed ? qsTr("Installed") : qsTr("Not installed"),
                             card.update ? qsTr("Update ready") : "",
                             card.isNew ? qsTr("New") : "",
                             card.favourite ? qsTr("Favourite") : ""].filter(s => s !== "").join(", ")
    Accessible.selected: card.current
    Accessible.focusable: true
    Accessible.onPressAction: if (card.interactive) card.opened()
}
