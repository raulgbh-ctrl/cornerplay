import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
Item {
    id: backdrop
    anchors.fill: parent
    visible: win.backdropOn && !win.tv
    Image {
        id: wallImage
        anchors.fill: parent
        source: win.wallOn && !win.bgOn ? win.fileUrl(app.wallpaperPath) : ""
        sourceSize.width: Math.ceil(Screen.width * app.dpr)  // a 6K wallpaper is held at the screen's size, not its own
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        smooth: true
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 400 } }
    }
    Image {
        id: bgImage
        anchors.fill: parent
        source: win.fullart && win.fullartShown ? win.fileUrl(win.fullartShown)
                : win.bgPicture !== "" ? win.fileUrl(win.bgPicture) : win.glassPicture !== "" ? win.fileUrl(win.glassPicture) : ""
        sourceSize.width: win.fullart ? 1920 : 96   // tiny, then stretched smoothly: soft as a blur, at no cost (sharp for the window as art)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        smooth: true
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 600 } }
    }
    // The moving gradient: drawn once, small (160 x 100), in the theme's colours, then
    // stretched smoothly over the window; it drifts slowly.
    Canvas {
        id: bgCanvas
        width: 160; height: 100
        visible: false
        property color a: theme.primary
        property color b: theme.primaryContainer
        property color c: theme.background
        onAChanged: requestPaint()
        onBChanged: requestPaint()
        onCChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.fillStyle = c; ctx.fillRect(0, 0, 160, 100)
            const blob = (x, y, r, col, alpha) => {
                const g = ctx.createRadialGradient(x, y, 0, x, y, r)
                g.addColorStop(0, Qt.alpha(col, alpha)); g.addColorStop(1, Qt.alpha(col, 0))
                ctx.fillStyle = g; ctx.fillRect(0, 0, 160, 100)
            }
            blob(40, 30, 70, a, 0.55); blob(125, 75, 65, b, 0.6); blob(95, 15, 45, a, 0.25)
        }
    }
    ShaderEffectSource {
        id: bgGradient
        visible: win.bgMode === "gradient" && win.bgPicture === "" && win.glassPicture === "" && !(win.fullart && win.fullartShown)
        sourceItem: visible ? bgCanvas : null
        width: parent.width * 1.4; height: parent.height * 1.4
        smooth: true
        live: true
        SequentialAnimation on x {
            running: bgGradient.visible && !app.still && !win.tv; loops: Animation.Infinite
            NumberAnimation { from: 0; to: -backdrop.width * 0.35; duration: 60000; easing.type: Easing.InOutSine }
            NumberAnimation { from: -backdrop.width * 0.35; to: 0; duration: 60000; easing.type: Easing.InOutSine }
        }
        SequentialAnimation on y {
            running: bgGradient.visible && !app.still && !win.tv; loops: Animation.Infinite
            NumberAnimation { from: 0; to: -backdrop.height * 0.3; duration: 47000; easing.type: Easing.InOutSine }
            NumberAnimation { from: -backdrop.height * 0.3; to: 0; duration: 47000; easing.type: Easing.InOutSine }
        }
    }
    Rectangle { anchors.fill: parent; color: Qt.alpha(theme.background, win.fullart && win.fullartShown ? 0.42 : win.bgOn ? (win.bgMode === "gradient" && win.bgPicture === "" && win.glassPicture === "" ? 0.35 : (win.glass ? 0.55 : 0.72)) : 0.78) }
}
