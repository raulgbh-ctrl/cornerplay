import QtQuick
import "deadart.js" as DeadArt

// An Image that works through a list of sources, best first, until one loads.
// URLs that already failed this session (in any ArtImage), and the links the server said are
// gone in earlier runs (deadart.py), are skipped.
Image {
    id: art
    property var sources: []
    property int at: 0
    property string sig: ""
    // A model refresh hands over a new but equal list: only start over when it really changed.
    onSourcesChanged: {
        DeadArt.seed(typeof deadArtUrls === "undefined" ? [] : deadArtUrls)
        const s = JSON.stringify(sources || [])
        if (s !== sig) { sig = s; at = DeadArt.first(sources || [], 0) }
    }
    Component.onCompleted: {
        DeadArt.seed(typeof deadArtUrls === "undefined" ? [] : deadArtUrls)
        at = DeadArt.first(sources || [], at)
    }
    source: sources && sources.length > at ? sources[at] : ""
    asynchronous: true
    fillMode: Image.PreserveAspectCrop
    onStatusChanged: {
        if (status !== Image.Error) return
        DeadArt.mark(source)
        if (typeof app !== "undefined" && app) app.artFailed(String(source))  // gone for good? (deadart.py)
        if (sources && at < sources.length - 1) at = DeadArt.first(sources, at + 1)
    }
}
