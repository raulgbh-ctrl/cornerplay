import QtQuick
import QtMultimedia

// TV mode's calm background loop (Settings > Appearance, off by default): an original piece
// made by packaging/make-ambient.py; the desktop's background sound uses it too, with the rain
// and fire loops from packaging/make-ambience.py, and so do the places on a game's page (themes.SOUNDS). It fades in and out instead of starting or stopping, and
// stays quiet whenever "playing" is false (a trailer, a game, the window in the background).
// Loaded through a Loader only where Qt Multimedia exists.
Item {
    id: music
    property bool playing: false
    property string track: "ambient"   // a file in sounds/; "" for silence
    property string now: track         // the one loaded: another waits until this has faded out
    property real loud: track === "ambient" ? 0.32 : 0.4
    property real level: playing && now !== "" && now === track ? loud : 0.0
    Component.onCompleted: now = track
    onTrackChanged: if (level === 0) now = track
    Behavior on level { NumberAnimation { duration: 1800; easing.type: Easing.InOutQuad } }

    AudioOutput { id: out; volume: music.level }
    MediaPlayer {
        id: player
        source: music.now ? Qt.resolvedUrl("../sounds/" + music.now + ".ogg") : ""
        loops: MediaPlayer.Infinite
        audioOutput: out
    }
    // Play while it can be heard; pause once faded out (no work for a silent player).
    onLevelChanged: {
        if (level > 0 && player.playbackState !== MediaPlayer.PlayingState) player.play()
        else if (level === 0) {
            if (player.playbackState === MediaPlayer.PlayingState) player.pause()
            if (now !== track) now = track
        }
    }
}
