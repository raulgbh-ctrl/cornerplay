import QtQuick

// A collection's own picture behind the library: loaded tiny and stretched, soft as a blur at no
// cost, and dark enough for the room. Names such as win and theme resolve through Main's context.
Item {
    anchors.fill: parent
    visible: win.shelfPicture !== "" && !win.tv
    Image {
        anchors.fill: parent
        source: win.shelfPicture !== "" ? win.fileUrl(win.shelfPicture) : ""
        sourceSize.width: 96
        fillMode: Image.PreserveAspectCrop
        asynchronous: true; smooth: true
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 600 } }
    }
    Rectangle { anchors.fill: parent; color: Qt.alpha(theme.background, 0.8) }
}
