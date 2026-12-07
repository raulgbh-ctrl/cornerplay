import QtQuick

// Achievements as a ring: how many of them, filled in gold once all are done.
Item {
    id: ar
    property int done: 0
    property int total: 0
    property int size: 40
    implicitWidth: size; implicitHeight: size
    Canvas {
        anchors.fill: parent
        property real p: ar.total > 0 ? ar.done / ar.total : 0
        onPChanged: requestPaint()
        onPaint: {
            const x = getContext("2d"), c = width / 2; x.reset(); x.lineWidth = Math.max(3, width * 0.1); x.lineCap = "round"
            x.strokeStyle = Qt.alpha(app.theme.onSurface, 0.15); x.beginPath(); x.arc(c, c, c - x.lineWidth, 0, Math.PI * 2); x.stroke()
            if (p > 0) { x.strokeStyle = p >= 1 ? "#f2c230" : app.theme.primary; x.beginPath(); x.arc(c, c, c - x.lineWidth, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * p); x.stroke() }
        }
    }
    Text { anchors.centerIn: parent; text: Math.round(ar.total > 0 ? ar.done / ar.total * 100 : 0) + "%"; color: app.theme.onSurface
           font.pixelSize: Math.max(9, Math.round(ar.size * 0.26)); font.weight: Font.Bold }
}
