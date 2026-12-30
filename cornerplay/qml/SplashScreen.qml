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
        OpacityAnimator { target: splashIcon; from: 0; to: 1; duration: 360 }
        OpacityAnimator { target: splashName; from: 0; to: 1; duration: 600 }
    }
    Column {
        anchors.centerIn: parent
        spacing: 24
        BrandMark {
            id: splashIcon
            objectName: "splashIcon"
            anchors.horizontalCenter: parent.horizontalCenter
            size: 108
            opacity: app.light ? 1 : 0  // faded in by splashIn
        }
        Text {
            id: splashName
            anchors.horizontalCenter: parent.horizontalCenter
            opacity: app.light ? 1 : 0
            text: "CORNERPLAY"
            color: theme.onSurface
            font.family: app.titleFamily; font.pixelSize: 26; font.weight: Font.DemiBold
            font.letterSpacing: 4
        }
    }
}
