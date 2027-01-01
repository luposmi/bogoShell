import qs.modules.common
import qs.modules.common.functions
import qs.services
import QtQuick
import Quickshell

/**
 * Thin frame around the section of a menu that the keys go to, on top of the section's content.
 */
Rectangle {
    id: root
    property bool focused: false
    readonly property bool shown: root.focused && !MenuFocus.withoutKeyboard(root.QsWindow.window)

    anchors.fill: parent
    z: 50
    opacity: root.shown ? 1 : 0
    visible: opacity > 0.005
    color: "transparent"
    border.width: 1.5
    border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.35)

    Behavior on opacity {
        NumberAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Appearance.animation.elementMoveFast.type
            easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
        }
    }
}
