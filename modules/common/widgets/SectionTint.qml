import qs.modules.common
import qs.modules.common.functions
import QtQuick

/**
 * A colour that fades out over a section of a menu, from the top or from the left.
 * First in the section, so that it stays below the content:
 *     SectionTint { radius: root.radius }
 */
Rectangle {
    id: root
    property color accent: Appearance.colors.colPrimary
    property bool fromLeft: false
    property real strength: root.fromLeft ? 0.13 : 0.09
    property real endStrength: 0
    property real reach: root.fromLeft ? root.width * 0.85 : 172 // Where it ends, in px
    property bool shown: true

    anchors.fill: parent
    color: "transparent"
    opacity: root.shown ? 1 : 0
    visible: opacity > 0.005

    Behavior on opacity {
        NumberAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Appearance.animation.elementMoveFast.type
            easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
        }
    }

    gradient: Gradient {
        orientation: root.fromLeft ? Gradient.Horizontal : Gradient.Vertical
        GradientStop { position: 0; color: ColorUtils.transparentize(root.accent, 1 - root.strength) }
        GradientStop { position: Math.min(1, root.reach / Math.max(1, root.fromLeft ? root.width : root.height)); color: ColorUtils.transparentize(root.accent, 1 - root.endStrength) }
    }
}
