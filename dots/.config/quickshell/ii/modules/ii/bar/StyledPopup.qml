import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland

LazyLoader {
    id: root

    property Item hoverTarget
    default property Item contentItem
    property real popupBackgroundMargin: 0

    active: hoverTarget && hoverTarget.containsMouse

    component: PanelWindow {
        id: popupWindow
        screen: root.hoverTarget?.QsWindow?.window?.screen ?? null
        color: "transparent"

        anchors.left: !Config.options.bar.bottom
        anchors.right: Config.options.bar.bottom
        anchors.top: true

        implicitWidth: popupBackground.implicitWidth + Appearance.sizes.elevationMargin * 2 + root.popupBackgroundMargin
        implicitHeight: popupBackground.implicitHeight + Appearance.sizes.elevationMargin * 2 + root.popupBackgroundMargin

        mask: Region {
            item: popupBackground
        }

        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        margins {
            left: Appearance.sizes.verticalBarWidth
            top: {
                const rawY = root.QsWindow?.mapFromItem(
                    root.hoverTarget,
                    0, (root.hoverTarget.height - popupWindow.implicitHeight) / 2
                )?.y ?? 0;
                const screenH = popupWindow.screen?.height ?? 0;
                if (screenH <= 0) return Math.max(0, rawY);
                return Math.max(0, Math.min(rawY, Math.max(0, screenH - popupWindow.implicitHeight)));
            }
            right: Appearance.sizes.verticalBarWidth
        }
        WlrLayershell.namespace: "quickshell:popup"
        WlrLayershell.layer: WlrLayer.Overlay

        Rectangle {
            id: popupBackground
            readonly property real margin: 10
            anchors {
                fill: parent
                leftMargin: Appearance.sizes.elevationMargin + root.popupBackgroundMargin * (!popupWindow.anchors.left)
                rightMargin: Appearance.sizes.elevationMargin + root.popupBackgroundMargin * (!popupWindow.anchors.right)
                topMargin: Appearance.sizes.elevationMargin + root.popupBackgroundMargin * (!popupWindow.anchors.top)
                bottomMargin: Appearance.sizes.elevationMargin + root.popupBackgroundMargin * (!popupWindow.anchors.bottom)
            }
            implicitWidth: root.contentItem.implicitWidth + margin * 2
            implicitHeight: root.contentItem.implicitHeight + margin * 2
            color: Appearance.colors.colMenuChrome
            radius: Appearance.rounding.small
            children: [root.contentItem]

            border.width: 1
            border.color: Appearance.colors.colMenuBorder
        }
    }
}
