import QtQuick
import QtQuick.Controls
import QtMultimedia

// A game's trailer, large and with sound, over the window (the game page's "Watch trailer").
// Loaded through a Loader only where Qt Multimedia exists, so the app still starts without it.
// Space or a click pauses, Esc or the close button ends it.
Popup {
    id: tp
    property var theme
    property string title: ""
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: parent ? parent.width : 800
    height: parent ? parent.height : 600
    modal: true
    focus: true
    padding: 0
    closePolicy: Popup.CloseOnEscape
    background: Rectangle { color: "#000000"; opacity: 0.94 }

    function play(url, name) { title = name || ""; player.source = url; open(); player.play() }
    onClosed: { player.stop(); player.source = "" }

    AudioOutput { id: sound; volume: 0.8 }
    MediaPlayer {
        id: player
        videoOutput: video
        audioOutput: sound
        onPlaybackStateChanged: if (playbackState === MediaPlayer.StoppedState && position > 0 && tp.opened && duration > 0
                                     && position >= duration - 500) tp.close()
    }

    contentItem: Item {
        focus: true
        Keys.onSpacePressed: player.playbackState === MediaPlayer.PlayingState ? player.pause() : player.play()
        Keys.onLeftPressed: player.setPosition(Math.max(0, player.position - 5000))
        Keys.onRightPressed: player.setPosition(Math.min(player.duration, player.position + 5000))

        VideoOutput {
            id: video
            anchors { fill: parent; margins: 48; bottomMargin: 76 }
            fillMode: VideoOutput.PreserveAspectFit
        }
        MouseArea {
            anchors.fill: video
            onClicked: player.playbackState === MediaPlayer.PlayingState ? player.pause() : player.play()
        }
        // Loading, or paused
        Text {
            anchors.centerIn: video
            visible: player.playbackState !== MediaPlayer.PlayingState || player.mediaStatus === MediaPlayer.LoadingMedia
                     || player.mediaStatus === MediaPlayer.BufferingMedia
            text: player.error !== MediaPlayer.NoError ? qsTr("The trailer could not be played")
                  : player.playbackState === MediaPlayer.PausedState ? "❚❚" : qsTr("Loading the trailer…")
            color: "#ffffff"; font.pixelSize: 22; opacity: 0.85
        }
        Text {
            anchors { left: parent.left; top: parent.top; margins: 16 }
            text: tp.title; color: "#ffffff"; font.pixelSize: 18; font.weight: Font.DemiBold
            elide: Text.ElideRight; width: parent.width - 120
        }
        Rectangle {
            anchors { right: parent.right; top: parent.top; margins: 10 }
            width: 36; height: 36; radius: 18
            color: closeHover.hovered ? "#33ffffff" : "#1affffff"
            Text { anchors.centerIn: parent; text: "✕"; color: "#ffffff"; font.pixelSize: 16 }
            HoverHandler { id: closeHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: tp.close() }
        }
        // Where it is: a bar to click or drag, the time, and the volume
        Row {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 24 }
            spacing: 14
            Text {
                text: player.playbackState === MediaPlayer.PlayingState ? "❚❚" : "▶"
                color: "#ffffff"; font.pixelSize: 16; anchors.verticalCenter: parent.verticalCenter
                TapHandler { onTapped: player.playbackState === MediaPlayer.PlayingState ? player.pause() : player.play() }
            }
            Rectangle {
                id: bar
                width: parent.width - 220; height: 6; radius: 3; color: "#40ffffff"
                anchors.verticalCenter: parent.verticalCenter
                Rectangle { width: player.duration > 0 ? parent.width * player.position / player.duration : 0; height: parent.height; radius: 3
                            color: tp.theme ? tp.theme.primary : "#f0a868" }
                MouseArea {
                    anchors { fill: parent; margins: -8 }
                    function seek(x) { if (player.duration > 0) player.setPosition(Math.max(0, Math.min(1, x / bar.width)) * player.duration) }
                    onPressed: m => seek(m.x)
                    onPositionChanged: m => { if (pressed) seek(m.x) }
                }
            }
            Text {
                function t(ms) { const s = Math.floor(ms / 1000); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") }
                text: t(player.position) + " / " + t(player.duration)
                color: "#ffffff"; font.pixelSize: 13; anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: sound.muted ? "\u{1F507}" : "\u{1F50A}"
                color: "#ffffff"; font.pixelSize: 15; anchors.verticalCenter: parent.verticalCenter
                TapHandler { onTapped: sound.muted = !sound.muted }
            }
        }
    }
}
