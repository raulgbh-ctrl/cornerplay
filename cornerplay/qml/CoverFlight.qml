import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// Moved out of Main.qml; names such as win, app and theme resolve through Main's context.
Item {
    id: flyer
    parent: Overlay.overlay
    z: 1000
    visible: false
    property var covers: []
    property real fromRadius: 14
    property rect gridRect: Qt.rect(0, 0, 0, 0)
    property string key: ""
    readonly property bool on: !app.still && GraphicsInfo.api !== GraphicsInfo.Software
    // Where the game page shows its cover (it is the first thing on the page).
    function pageRect() {
        const r = win.needPage().frontRect(flyer.key); return Qt.rect(r.x, r.y - win.needPage().flick.contentY, r.width, r.height)
    }
    // Of a grid card only its cover flies, not the lines under it; any other item is the cover.
    // owner: the delegate the cover belongs to (a grid card, a Continue playing tile); a view
    // may hand that delegate to another game meanwhile, so its game is checked on the way back.
    property var fromItem: null
    property var fromOwner: null
    function coverRect(card) { const c = card.coverItem || card; return c.mapToItem(null, 0, 0, c.width, c.height) }
    function ownerKey(o) {
        try { return o ? (o.key !== undefined ? o.key : (o.modelData ? o.modelData.key : "")) : "" } catch (e) { return "" }
    }
    function from(key, card, owner) {
        if (!on || !card) return
        const r = coverRect(card)
        gridRect = r; flyer.key = key; fromItem = card; fromOwner = owner || card
        covers = app.game(key).covers || []
        fromRadius = card.cornerRadius || 14
        fly(r, pageRect(), true)
    }
    function back() {
        if (!on || !key || key !== win.selectedKey) return
        // Back where it came from: the same cover if it still shows this game, else the grid's card.
        let card = fromItem
        try { if (!card || !card.visible || !card.parent || ownerKey(fromOwner) !== key) card = null } catch (e) { card = null }
        if (!card) {
            card = grid.itemAtIndex(grid.currentIndex)
            if (!card || card.key !== key) return
        }
        if (win.needPage().flick.contentY > 60) return  // the cover on the stage is out of sight
        const r = coverRect(card)
        if (r.y + r.height < 0 || r.y > win.height || r.width <= 0) return  // scrolled out of sight
        fly(pageRect(), r, false)
    }
    readonly property string awayKey: visible && !melt.running ? key : ""   // its card in the grid is empty meanwhile: there is one cover
    property real t: 0            // the cover rises and glows on its way
    transform: Translate { y: -Math.sin(flyer.t * Math.PI) * 40}
    function fly(a, b, opening) {
        flight.stop(); melt.stop(); opacity = 1
        flight.ms = opening ? win.needPage().growMs : win.needPage().foldMs
        x = a.x; y = a.y; width = a.width; height = a.height
        ax.to = b.x; ay.to = b.y; aw.to = b.width; ah.to = b.height
        flight.opening = opening
        win.needPage().flying = true
        visible = true
        flight.start()
    }
    // Down on its card, which may be dimmed or badged: one melts into the other.
    NumberAnimation { id: melt; target: flyer; property: "opacity"; to: 0; duration: 140; onFinished: { flyer.visible = false; flyer.opacity = 1; flyer.key = "" } }
    ParallelAnimation {
        id: flight
        property bool opening: true
        property int ms: 380
        Glide { target: flyer; property: "t"; from: 0; to: 1; duration: flight.ms }
        Glide { id: ax; target: flyer; property: "x"; duration: flight.ms }
        Glide { id: ay; target: flyer; property: "y"; duration: flight.ms }
        Glide { id: aw; target: flyer; property: "width"; duration: flight.ms }
        Glide { id: ah; target: flyer; property: "height"; duration: flight.ms }
        onFinished: { if (win.detail) win.detail.flying = false; if (flight.opening) flyer.visible = false; else melt.start() }
    }
    RectangularShadow {
        anchors.fill: parent
        radius: 8; blur: 34; offset.y: 14
        color: Qt.alpha("black", 0.5)
    }
    RectangularShadow {
        anchors.fill: parent
        radius: 6; blur: 44; spread: 4
        color: win.lamp.glow; opacity: Math.sin(flyer.t * Math.PI) * .8
    }
    RoundedArt {
        anchors.fill: parent
        radius: 6
        Rectangle { anchors.fill: parent; color: theme.surfaceContainerHigh }
        ArtImage { anchors.fill: parent; sources: flyer.covers; sourceSize.width: 400 }
    }
}
