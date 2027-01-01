import qs.modules.common
import qs.services
import QtQuick
import QtQuick.Shapes
import Quickshell

/**
 * The selected row or tile, the same in every menu: a light tint that fades to the right and a 3 px accent
 * along the left edge that follows the corners. Grey while the keyboard is somewhere else.
 * Put it into the row (it fills it, below the content) and make the row's own background transparent:
 *     SelectionHighlight { visible: root.selected }
 */
Item {
    id: root
    property bool focused: true // False when another part of the same menu has the keyboard
    property real radius: Appearance.rounding.verysmall
    property color accent: Appearance.colors.colPrimary
    readonly property bool hasKeyboard: root.focused && !MenuFocus.withoutKeyboard(root.QsWindow.window)
    property color shownAccent: root.hasKeyboard ? root.accent : Appearance.colors.colOutline

    Behavior on shownAccent {
        enabled: root.visible
        ColorAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Appearance.animation.elementMoveFast.type
            easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
        }
    }

    anchors.fill: parent
    z: -0.5 // Above a button's background, below its content

    SectionTint {
        radius: root.radius
        accent: root.shownAccent
        fromLeft: true
        strength: 0.25
        endStrength: 0.07
        reach: width
    }

    Shape { // Between the left edge and the same edge moved 3 px to the right
        id: edge
        readonly property real r: Math.max(0.01, Math.min(root.radius, root.height / 2))
        readonly property real inset: 3
        width: edge.r + edge.inset
        height: root.height
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            fillColor: root.shownAccent
            startX: edge.r
            startY: 0
            PathArc { x: 0; y: edge.r; radiusX: edge.r; radiusY: edge.r; direction: PathArc.Counterclockwise }
            PathLine { x: 0; y: edge.height - edge.r }
            PathArc { x: edge.r; y: edge.height; radiusX: edge.r; radiusY: edge.r; direction: PathArc.Counterclockwise }
            PathLine { x: edge.r + edge.inset; y: edge.height }
            PathArc { x: edge.inset; y: edge.height - edge.r; radiusX: edge.r; radiusY: edge.r }
            PathLine { x: edge.inset; y: edge.r }
            PathArc { x: edge.r + edge.inset; y: 0; radiusX: edge.r; radiusY: edge.r }
        }
    }
}
