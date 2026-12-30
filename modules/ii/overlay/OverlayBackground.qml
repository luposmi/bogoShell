import QtQuick
import qs
import qs.modules.common

Rectangle {
    id: contentItem
    property bool solid: false // Not see-through, for a widget that overlaps another (set by StyledOverlayWidget)
    anchors.fill: parent
    color: GlobalStates.overlayOpen ? "transparent" : (solid ? Appearance.m3colors.m3surfaceContainerLow : Appearance.colors.colMenuBackground)
    border.width: GlobalStates.overlayOpen ? 0 : 1
    border.color: Appearance.colors.colMenuBorder
}
