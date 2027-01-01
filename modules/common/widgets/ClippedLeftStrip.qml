pragma ComponentBehavior: Bound

import qs.modules.common
import QtQuick
import QtQuick.Shapes

/**
 * Flush left accent strip whose outer arc follows the card's rounded corners while its inner edge stays straight.
 */
Item {
    id: root
    property real cardRadius: Appearance.rounding.verysmall
    property real stripWidth: 4
    property color accent: Appearance.colors.colPrimary

    readonly property real r: Math.max(0.01, Math.min(cardRadius, height / 2))
    readonly property real w: Math.min(stripWidth, parent ? parent.width : stripWidth)
    readonly property real arcX: Math.min(w, r)
    readonly property real dx: r - arcX
    readonly property real topY: r - Math.sqrt(Math.max(0, r * r - dx * dx))

    width: w
    height: parent ? parent.height : 0

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            fillColor: root.accent
            startX: root.w
            startY: root.topY
            PathLine { x: root.arcX; y: root.topY }
            PathArc {
                x: 0
                y: root.r
                radiusX: root.r
                radiusY: root.r
                direction: PathArc.Counterclockwise
            }
            PathLine { x: 0; y: root.height - root.r }
            PathArc {
                x: root.arcX
                y: root.height - root.topY
                radiusX: root.r
                radiusY: root.r
                direction: PathArc.Counterclockwise
            }
            PathLine { x: root.w; y: root.height - root.topY }
            PathLine { x: root.w; y: root.topY }
        }
    }
}
