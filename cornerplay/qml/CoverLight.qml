import QtQuick

// The window's light on the library's covers: their edges catch it, the ones further away step back.
// One rectangle over the whole grid (see covers.frag), whatever the number of games.
ShaderEffect {
    id: cl
    required property var view     // the GridView
    required property var lamp     // LivingLight
    function here() { return cl.mapToItem(null, 0, 0) }
    enabled: false                 // never takes a click
    opacity: view.opacity
    visible: lamp.strength > 0 && view.visible && view.count > 0
    property real lit: lamp.strength
    property real reach: 300 + 700 * lamp.surge
    property real shade: .20
    property real radius: 8
    property real gap: 8
    property real foot: gap
    property real columns: view.columns
    property real count: view.count
    property real skip: view.hoverIndex >= 0 ? view.hoverIndex : view.keyed && view.activeFocus ? view.currentIndex : -1
    property size size: Qt.size(width, height)
    property point light: { const p = here(); return Qt.point(lamp.x - p.x, lamp.y - p.y) }
    property size cell: Qt.size(view.cellWidth, view.cellHeight)
    property point origin: Qt.point(-view.contentX, view.originY + (view.headerItem ? view.headerItem.height : 0) - view.contentY)
    property color glow: lamp.glow
    fragmentShader: "shaders/covers.frag.qsb"
}
