import QtQuick

// Its children, cut to a rounded rectangle. (Qt's clip is always square, so a cover inside
// a rounded box pokes out at the corners.) Cheap enough to stay on in Light mode too.
Item {
    id: r
    property real radius: 8
    default property alias content: inner.data

    Item {
        id: inner
        anchors.fill: parent
        layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
        layer.smooth: true
        layer.effect: RoundCut { radius: r.radius }
    }
}
