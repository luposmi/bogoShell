import qs.modules.common
import qs.modules.common.functions
import qs.services
import QtQuick
import QtQuick.Effects
import Quickshell

/**
 * Gently desaturates and slightly dims an open menu while a window or a menu opened later has the
 * keyboard. Goes into the menu's frame with the frame's radius. A click gives the menu the keyboard
 * and reaches what is below the shade.
 */
Rectangle {
    id: root
    property Item target: root.parent
    readonly property bool shown: MenuFocus.withoutKeyboard(root.QsWindow.window)
    property real shade: root.shown ? (shadeHover.hovered ? 0.45 : 1.0) : 0.0

    anchors.fill: parent
    z: 1000
    color: ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerLow, 0.88)
    opacity: root.shade
    visible: root.shade > 0.005

    Component {
        id: desaturateEffect
        MultiEffect {
            saturation: -0.42 * root.shade
            brightness: -0.05 * root.shade
        }
    }

    Binding {
        target: root.target
        property: "layer.smooth"
        value: true
        when: root.target !== null
    }
    Binding {
        target: root.target
        property: "layer.effect"
        value: desaturateEffect
        when: root.target !== null
    }
    Binding {
        target: root.target
        property: "layer.enabled"
        value: root.shown || root.shade > 0.005
        when: root.target !== null
    }

    HoverHandler {
        id: shadeHover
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
    Behavior on shade {
        NumberAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Appearance.animation.elementMoveFast.type
            easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
        }
    }
}
