.pragma library
// The icons' drawings (Icon.qml), asked for once each: Python may be busy with something else, and
// a page with a hundred icons waited for it a hundred times.
const known = {}
function svg(app, name) {
    if (!(name in known)) known[name] = app.uiIcon(name)
    return known[name]
}
