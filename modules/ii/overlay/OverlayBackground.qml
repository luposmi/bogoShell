import QtQuick
import qs
import qs.modules.common

Rectangle {
    id: contentItem
    anchors.fill: parent
    color: GlobalStates.overlayOpen ? "transparent" : Appearance.colors.colMenuBackground
    border.width: GlobalStates.overlayOpen ? 0 : 1
    border.color: Appearance.colors.colMenuBorder
}
