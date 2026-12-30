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

    anchors.fill: parent
    z: 50
    visible: root.focused && !MenuFocus.withoutKeyboard(root.QsWindow.window)
    color: "transparent"
    border.width: 1.5
    border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.35)
}
