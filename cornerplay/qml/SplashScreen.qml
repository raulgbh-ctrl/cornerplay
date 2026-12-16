import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
Rectangle {
    id: splash
    objectName: "splash"
    anchors.fill: parent
    z: 1000
    color: theme.background
    Seasonal { anchors.fill: parent; theme: win.theme; count: 22 }
    // Started in TV mode with its intro on: the intro is the welcome, not this.
    visible: !(win.tv && app.settingsMap.tv_intro && !app.light)
    property bool started: false
    property bool ready: false
    property bool leaving: false
    readonly property bool loaded: app.totalCount > 0 || !app.refreshing
    function begin() {
        if (started || !visible) return
        started = true
        if (app.light) { readyTimer.interval = 300; return }
        splashIcon.play()
        splashIn.start()
    }
    function leave() {
        if (leaving) return
        leaving = true
        if (app.light) { visible = false; return }
        splashOut.start()
        goneTimer.start()
    }
    // Animators only move when the compositor asks for frames; a window it does not draw
    // (minimised, on another output) gets none. The splash never stays over the library
    // because of that: shortly after its fade should have ended, it goes regardless.
    Timer { id: goneTimer; interval: 700; onTriggered: splash.visible = false }
    // Ready once the mark has come in (its animation ends on the render thread and says so);
    // the timer only covers an animation that never reports back. Never longer than the cap.
    Connections {
        target: splashIcon
        function onPlayingChanged() { if (!splashIcon.playing && splash.started) splash.ready = true }
    }
    Timer { id: readyTimer; interval: 1500; running: splash.started; onTriggered: splash.ready = true }
    Timer { interval: 2600; running: splash.started; onTriggered: splash.leave() }
    // No frame at all (started minimised, a compositor that never shows the window): never
    // let a late first frame put the splash over a library that is long there.
    Timer { interval: 5000; running: true; onTriggered: if (!splash.started) { splash.started = true; splash.leave() } }
    onReadyChanged: { if (ready) app.startupAnimationDone(); if (ready && loaded) leave() }
    onLoadedChanged: if (ready && loaded) leave()
    SequentialAnimation {
        id: splashOut
        OpacityAnimator { target: splash; from: 1; to: 0; duration: 350; easing.type: Easing.InCubic }
        ScriptAction { script: splash.visible = false }
    }
    ParallelAnimation {
        id: splashIn
        ScaleAnimator { target: splashIcon; from: 0.85; to: 1.0; duration: 520; easing.type: Easing.OutBack }
        OpacityAnimator { target: splashIcon; from: 0; to: 1; duration: 360 }
        OpacityAnimator { target: splashName; from: 0; to: 1; duration: 600 }
        // Slate: the accent line draws itself out under the name
        NumberAnimation { target: slateLine; property: "width"; from: 0; to: 150; duration: 700; easing.type: Easing.OutCubic }
    }
    // Slate: a faint glow of the accent behind the mark
    RectangularShadow {
        visible: win.slate && GraphicsInfo.api !== GraphicsInfo.Software
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -24
        width: 150; height: 150; radius: 75
        blur: 150; spread: 0
        color: Qt.alpha(theme.primary, 0.16)
    }
    Column {
        anchors.centerIn: parent
        spacing: 22
        BrandMark {
            id: splashIcon
            objectName: "splashIcon"
            anchors.horizontalCenter: parent.horizontalCenter
            size: 108
            opacity: app.light ? 1 : 0  // faded in by splashIn
        }
        Item {  // the name: the word mark, or under Slate its condensed, tracked capitals
            id: splashName
            anchors.horizontalCenter: parent.horizontalCenter
            width: win.slate ? slateName.width : wordMark.width
            height: win.slate ? slateName.height : wordMark.height
            opacity: app.light ? 1 : 0
            WordMark {
                id: wordMark
                visible: !win.slate
                showIcon: false; size: 30
            }
            Column {
                id: slateName
                visible: win.slate
                spacing: 10
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "CORNERPLAY"
                    color: theme.onSurface
                    font.family: app.titleFamily; font.pixelSize: 28; font.weight: Font.DemiBold
                    font.letterSpacing: 9
                }
                Rectangle {
                    id: slateLine
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: app.light ? 150 : 0; height: 2; radius: 1
                    color: theme.primary
                }
            }
        }
    }
}
