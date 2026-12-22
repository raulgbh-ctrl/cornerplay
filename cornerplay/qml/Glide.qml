import QtQuick

// How large things move (a page, a cover, a dialog): off at once, then a long soft landing.
NumberAnimation { easing.type: Easing.BezierSpline; easing.bezierCurve: [.2, 0, 0, 1, 1, 1] }
