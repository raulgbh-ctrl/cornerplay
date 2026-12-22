import QtQuick

// As an item's layer.effect: cuts it to a rounded rectangle (shaders/round.frag).
ShaderEffect {
    property var source
    property real radius: 8
    property real px: app.dpr   // real pixels in one of ours: the edge stays one of them soft
    readonly property size size: Qt.size(width, height)
    fragmentShader: "shaders/round.frag.qsb"
}
