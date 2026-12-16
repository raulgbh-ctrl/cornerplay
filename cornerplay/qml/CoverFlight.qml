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
    readonly property bool on: !app.light && GraphicsInfo.api !== GraphicsInfo.Software
    // Where the game page shows its cover (it is the first thing on the page).
    function pageRect() {
        // (the page's x reads 0 until it has opened: it always sits right of the sidebar)
        const d = win.needPage()
        return Qt.rect(sidebar.width + d.leftPadding, d.topPadding + d.pageTop - d.flick.contentY, 220, 320)
    }
    // inset: a grid card's cover sits 8 px inside it; any other cover (Continue playing) is the item.
    // owner: the delegate the cover belongs to (a grid card, a Continue playing tile); a view
    // may hand that delegate to another game meanwhile, so its game is checked on the way back.
    property var fromItem: null
    property var fromOwner: null
    property int fromInset: 8
    function ownerKey(o) {
        try { return o ? (o.key !== undefined ? o.key : (o.modelData ? o.modelData.key : "")) : "" } catch (e) { return "" }
    }
    function from(key, card, inset, owner) {
        if (!on || !card) return
        fromInset = inset === undefined ? 8 : inset
        const r = card.mapToItem(null, fromInset, fromInset, card.width - 2 * fromInset, card.height - 2 * fromInset)
        gridRect = r; flyer.key = key; fromItem = card; fromOwner = owner || card
        covers = app.game(key).covers || []
        fromRadius = card.cornerRadius || 14
        fly(r, pageRect(), true)
    }
    function back() {
        if (!on || !key || key !== win.selectedKey) return
        // Back where it came from: the same cover if it still shows this game, else the grid's card.
        let card = fromItem, inset = fromInset
        try { if (!card || !card.visible || !card.parent || ownerKey(fromOwner) !== key) card = null } catch (e) { card = null }
        if (!card) {
            card = grid.itemAtIndex(grid.currentIndex); inset = 8
            if (!card || card.key !== key) return
        }
        const r = card.mapToItem(null, inset, inset, card.width - 2 * inset, card.height - 2 * inset)
        if (r.y + r.height < 0 || r.y > win.height || r.width <= 0) return  // scrolled out of sight
        fly(pageRect(), r, false)
    }
    function fly(a, b, opening) {
        flight.stop()
        x = a.x; y = a.y; width = a.width; height = a.height
        ax.to = b.x; ay.to = b.y; aw.to = b.width; ah.to = b.height
        flight.opening = opening
        win.needPage().coverBox.opacity = 0
        visible = true
        flight.start()
    }
    ParallelAnimation {
        id: flight
        property bool opening: true
        NumberAnimation { id: ax; target: flyer; property: "x"; duration: 380; easing.type: Easing.OutCubic }
        NumberAnimation { id: ay; target: flyer; property: "y"; duration: 380; easing.type: Easing.OutCubic }
        NumberAnimation { id: aw; target: flyer; property: "width"; duration: 380; easing.type: Easing.OutCubic }
        NumberAnimation { id: ah; target: flyer; property: "height"; duration: 380; easing.type: Easing.OutCubic }
        onFinished: { flyer.visible = false; if (win.detail) win.detail.coverBox.opacity = 1; if (!flight.opening) flyer.key = "" }
    }
    RectangularShadow {
        anchors.fill: parent
        radius: 14; blur: 34; offset.y: 14
        color: Qt.alpha("black", 0.5)
    }
    RoundedArt {
        anchors.fill: parent
        radius: 14
        Rectangle { anchors.fill: parent; color: theme.surfaceContainerHigh }
        ArtImage { anchors.fill: parent; sources: flyer.covers; sourceSize.width: 400 }
    }
}
