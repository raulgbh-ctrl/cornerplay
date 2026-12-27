import QtQuick

// Laid over a panel (the sidebar, a toolbar button, a tile): its edges catch the window's light.
ShaderEffect {
    id: pl
    required property var lamp   // LivingLight
    anchors.fill: parent
    enabled: false               // never takes a click
    visible: lamp.strength > 0
    property real radius: 8
    property real lit: lamp.strength
    property real reach: 300 + 700 * lamp.surge
    property size size: Qt.size(width, height)
    property point light: { if (!visible) return Qt.point(0, 0); const p = pl.mapToItem(null, 0, 0); return Qt.point(lamp.x - p.x, lamp.y - p.y) }
    property color glow: lamp.glow
    fragmentShader: "shaders/panel.frag.qsb"
}
