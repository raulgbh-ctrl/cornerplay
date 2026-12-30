import QtQuick
import "icons.js" as Icons

// A line icon from cornerplay/icons/ui (Lucide, ISC licence) drawn in any colour.
Item {
    id: icon
    property string name: ""
    property color color: "white"
    property int size: 16
    implicitWidth: size
    implicitHeight: size
    width: size
    height: size
    visible: svg !== ""

    readonly property string svg: Icons.svg(app, icon.name)
    readonly property string hex: "#" + [icon.color.r, icon.color.g, icon.color.b]
                                  .map(v => Math.round(v * 255).toString(16).padStart(2, "0")).join("")
    Image {
        anchors.fill: parent
        source: icon.svg ? "data:image/svg+xml;utf8," + encodeURIComponent(icon.svg.replace(/currentColor/g, icon.hex)) : ""
        readonly property int px: Math.ceil(icon.size * Math.max(2, app.dpr))
        sourceSize: Qt.size(px, px)
        smooth: true
    }
}
