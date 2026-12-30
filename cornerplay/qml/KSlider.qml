import QtQuick
import QtQuick.Controls.Basic

// A thin slider: the filled part in the accent, a small square knob that swells a little under the
// pointer, and a small bubble with the value while it is dragged.
Slider {
    id: s
    required property var theme
    property string unit: ""                                  // shown after the value ("px", "%")
    property var format: v => Math.round(v) + s.unit           // the bubble's text
    readonly property bool lively: s.hovered || s.pressed || s.visualFocus
    implicitHeight: 34
    topPadding: 6; bottomPadding: 6
    leftPadding: 10; rightPadding: 10

    background: Item {
        x: s.leftPadding
        y: s.topPadding + s.availableHeight / 2 - height / 2
        width: s.availableWidth
        height: s.lively ? 6 : 4
        Behavior on height { enabled: !app.still; NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

        Rectangle {  // the empty track, a little sunk in
            anchors.fill: parent
            radius: height / 2
            color: Qt.alpha(s.theme.onSurface, 0.10)
            border.width: 1
            border.color: Qt.alpha(s.theme.onSurface, 0.05)
        }
        Rectangle {  // the filled part
            width: Math.max(parent.height, s.visualPosition * parent.width)
            height: parent.height
            radius: height / 2
            opacity: s.enabled ? 1 : 0.4
            color: s.theme.primary
        }
    }

    handle: Item {
        x: s.leftPadding + s.visualPosition * (s.availableWidth - width)
        y: s.topPadding + s.availableHeight / 2 - height / 2
        width: 22; height: 22

        Rectangle {  // a soft shadow under the knob
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 1.5
            width: knob.width + 4; height: width; radius: 7
            color: Qt.alpha("black", 0.35)
            scale: knob.scale
        }
        Rectangle {  // a halo while it is held or has the keyboard
            anchors.centerIn: parent
            width: 30; height: 30; radius: 9
            color: Qt.alpha(s.theme.primary, 0.16)
            opacity: s.pressed || s.visualFocus ? 1 : 0
            scale: s.pressed || s.visualFocus ? 1 : 0.6
            Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 180 } }
            Behavior on scale { enabled: !app.still; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        }
        Rectangle {
            id: knob
            anchors.centerIn: parent
            width: 16; height: 16; radius: 5
            color: s.enabled ? s.theme.onSurface : s.theme.outline
            scale: s.pressed ? 1.15 : s.hovered ? 1.08 : 1
            Behavior on scale { enabled: !app.still; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        }

        Rectangle {  // the value, shown while dragging
            id: bubble
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.top
            anchors.bottomMargin: 8
            width: bubbleText.implicitWidth + 16; height: 24; radius: 6
            color: s.theme.primary
            opacity: s.pressed ? 1 : 0
            scale: s.pressed ? 1 : 0.7
            transformOrigin: Item.Bottom
            Behavior on opacity { enabled: !app.still; NumberAnimation { duration: 120 } }
            Behavior on scale { enabled: !app.still; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
            Text {
                id: bubbleText
                anchors.centerIn: parent
                text: s.format(s.value)
                color: s.theme.onPrimary
                font.pixelSize: 12; font.weight: Font.DemiBold
            }
            Rectangle {  // its little tail
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.bottom
                width: 8; height: 8; rotation: 45
                color: parent.color
                z: -1
            }
        }
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
}
