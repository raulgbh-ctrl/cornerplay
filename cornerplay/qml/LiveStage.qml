import QtQuick

// The stage, whatever it fills: the banner, a game's page, TV mode, the launch. A new game comes
// in over the one before in its own way; only the game showing is kept in memory.
Item {
    id: ls
    property var sources: []
    property string title: ""
    property point look: Qt.point(0, 0)
    property real dive: 0
    property string side: ""
    property real scrim: 1
    property real warmth: 0
    property bool alive: true
    property bool moving: true          // false while something covers it
    property bool entrance: true
    property var lettering: ({})        // the logo's typeface and colour, for the title inside the picture
    readonly property var front: aFront ? slotA.item : slotB.item
    // what the words around it need to know
    readonly property bool staged: !!front && front.staged
    readonly property bool awake: !!front && front.awake
    readonly property string style: staged ? front.style : ""
    readonly property string base: staged ? front.base : ""
    readonly property string emblem: staged ? front.facts.emblem || "" : ""   // its own, a picture in white (identity.py)
    readonly property var props: staged ? front.facts.propList || [] : []
    readonly property int seed: staged ? front.facts.seed || 0 : 0
    readonly property int moves: staged ? front.facts.moves ?? -1 : -1
    readonly property string words: front ? front.words : "left"
    readonly property real rise: front && front.facts.rise || .56   // how far down the calm place for them is
    readonly property bool aside: !!front && !!front.facts.aside     // the middle is taken: a face, the thing itself
    readonly property bool mono: staged && front.mono
    readonly property color key: staged ? front.key : app.theme.primary
    readonly property string sound: staged ? front.facts.sound || "" : ""   // what is heard there (themes.SOUNDS)
    readonly property color deep: staged ? front.deep : app.theme.background
    readonly property real reveal: front ? front.reveal : 0
    readonly property bool failed: !!front && front.failed
    readonly property string shown: front ? front.shown : ""   // the picture's address, once it is up
    property bool aFront: true
    // Its picture is slow to come (a large one, the first time): the game before must not stand there in
    // its place, and the words don't wait any longer.
    property bool late: false
    Timer { id: patience; interval: 900; onTriggered: if (!ls.staged) ls.late = true }
    property string sig: ""
    property string sigTitle: ""
    property bool built: false
    onSourcesChanged: Qt.callLater(change)
    Component.onCompleted: { built = true; change() }
    function change() {
        if (!built) return
        const s = JSON.stringify(sources || [])
        if (s === sig && title === sigTitle) return
        // The same game with its list in another order (better art was found meanwhile): the picture
        // that is up stays. Only a stand-in, the last of the list, gives way to real art.
        const same = title !== "" && title === sigTitle && shown !== "" && sources.indexOf(shown) >= 0 && sources.indexOf(shown) < Math.max(1, sources.length - 1)
        sig = s; sigTitle = title
        if (same) return
        if (!(sources || []).length && title === "") { slotA.list = []; slotB.list = []; return }
        // The old one stays under the new until that has come in all the way. Changed again before
        // then: the new one had hardly shown, so its slot is used again.
        late = false; patience.restart()
        const old = aFront ? slotA : slotB, next = aFront ? slotB : slotA
        const over = old.item && old.item.reveal > .3 ? next : old
        over.list = []; over.name = title; over.list = (sources || []).length ? sources : [""]
        aFront = over === slotA
        // A picture that was loaded already stands there at once: it said so before it was the front one, and the
        // game before stayed under it, unseen, drawn and kept in memory.
        if (front && front.reveal >= 1) (aFront ? slotB : slotA).list = []
    }
    onTitleChanged: Qt.callLater(change)
    function leave() { if (front) front.leave() }   // it closes the way it opened
    function settle(ms) { if (front) front.settle(ms) }   // no time left to come in as it was going to
    component Slot: Loader {
        id: slot
        property var list: []
        property string name: ""
        readonly property bool on: (slot === slotA) === ls.aFront
        anchors.fill: parent
        active: list.length > 0
        z: on ? 1 : 0
        opacity: ls.late && !on ? 0 : 1
        Behavior on opacity { enabled: ls.late; NumberAnimation { duration: app.still ? 0 : 350 } }
        onOpacityChanged: if (opacity === 0 && !on) list = []
        sourceComponent: LiveArt {
            sources: slot.list; title: slot.name; lettering: slot.on ? ls.lettering : ({})
            look: ls.look; dive: ls.dive; side: ls.side; scrim: ls.scrim; warmth: ls.warmth; alive: ls.alive; moving: ls.moving; entrance: ls.entrance
            onArrived: if (slot.on) (slot === slotA ? slotB : slotA).list = []   // the old one may still be coming in: it must not clear the new
        }
    }
    Slot { id: slotA }
    Slot { id: slotB }
}
