import QtQuick
import QtQuick.Effects

// A game's own logo (transparent art) when one loads, otherwise its title in big type.
Item {
    id: lt
    property var logos: []
    property string title: ""
    property color color: "white"
    property int pixelSize: 36
    property int logoHeight: 96
    property int maxWidth: 520
    property string family: app.titleFamily  // TV mode's skins choose their own
    readonly property bool hasLogo: logo.status === Image.Ready
    // How the logo that shows is lettered (lettering.py): what stands beside it can follow. {} until known.
    property var lettering: ({})
    property bool study: false
    readonly property string shown: study && hasLogo ? String(logo.source) : ""
    onShownChanged: lettering = shown ? app.lettering(shown, title) : ({})
    onTitleChanged: if (shown) lettering = app.lettering(shown, title)
    Connections {
        target: lt.study ? app : null
        function onLetteringReady(url, title, facts) { if (url === lt.shown && title === lt.title) lt.lettering = facts }
    }
    implicitWidth: hasLogo ? Math.min(maxWidth, logo.paintedWidth) : Math.min(maxWidth, text.implicitWidth)
    implicitHeight: hasLogo ? logoHeight : text.implicitHeight

    ArtImage {
        id: logo
        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
        width: lt.maxWidth
        height: lt.logoHeight
        sources: lt.logos || []
        fillMode: Image.PreserveAspectFit
        horizontalAlignment: Image.AlignLeft
        // In steps: it grows with a game's page, and every new size is another copy, loaded and kept by Qt.
        sourceSize.height: Math.ceil(lt.logoHeight / 90) * 180
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 220 } }
        // Most logos are white: a soft shadow keeps them readable on light themes and bright art.
        layer.enabled: status === Image.Ready && GraphicsInfo.api !== GraphicsInfo.Software
        layer.effect: MultiEffect {
            shadowEnabled: true
            // A black logo on the dark stage: in white when it is all black, else with a light behind it.
            brightness: lt.lettering.dark === "all" ? 1 : 0
            shadowColor: lt.lettering.dark === "most" ? "white" : "black"
            // On a light theme the shadow is wider and darker, a soft dark halo the white letters sit on.
            shadowOpacity: lt.lettering.dark === "most" ? 0.8 : 0.55
            shadowBlur: lt.lettering.dark === "most" ? 0.7 : 0.35
            blurMax: 24
            shadowScale: 1.03
            shadowVerticalOffset: 2
            autoPaddingEnabled: true
        }
    }
    Text {
        id: text
        visible: !lt.hasLogo
        width: lt.maxWidth
        text: lt.title
        color: lt.color
        font.pixelSize: lt.pixelSize
        font.family: lt.family
        font.weight: Font.Black
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        elide: Text.ElideRight
    }
}
