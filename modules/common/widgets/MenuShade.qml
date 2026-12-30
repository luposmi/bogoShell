import qs.modules.common
import qs.modules.common.functions
import qs.services
import QtQuick
import Quickshell

/**
 * Greys out an open menu while a window or a menu opened later has the keyboard.
 * Goes into the menu's frame as its last child, with the frame's radius. A click gives the menu the
 * keyboard and reaches what is below the shade.
 */
Rectangle {
    id: root
    readonly property bool shown: MenuFocus.withoutKeyboard(root.QsWindow.window)

    anchors.fill: parent
    z: 1000
    color: ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerLow, 0.45)
    opacity: root.shown ? 1 : 0
    visible: opacity > 0
    HoverHandler {
        parent: root.parent // On top of the rows it would keep the hover from them
        enabled: root.shown
        onHoveredChanged: {
            if (hovered)
                MenuFocus.hovered = root.QsWindow.window;
            else if (MenuFocus.hovered === root.QsWindow.window)
                MenuFocus.hovered = null;
        }
    }
    PointHandler { // Only watches: hovering and clicking go on below
        enabled: root.shown
        acceptedButtons: Qt.AllButtons
        onActiveChanged: if (active) MenuFocus.raise(root.QsWindow.window)
    }
    Behavior on opacity {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }
}
