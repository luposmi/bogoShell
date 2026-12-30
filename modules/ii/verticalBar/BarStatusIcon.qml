import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/**
 * A status icon in the bar: small and grey, dimmed when idle or off, in the primary colour when it
 * stands out (Bluetooth connected).
 */
Item {
    id: root
    property string icon: ""
    property bool filled: false
    property bool dimmed: false
    property bool highlighted: false
    property color colText: Appearance.colors.colOnSurfaceVariant

    implicitWidth: 28
    implicitHeight: 17

    MaterialSymbol {
        anchors.centerIn: parent
        text: root.icon
        fill: root.filled && !root.dimmed ? 1 : 0
        iconSize: 17
        color: root.highlighted ? Appearance.colors.colPrimary
            : root.dimmed ? Appearance.colors.colOutline : root.colText
    }
}
