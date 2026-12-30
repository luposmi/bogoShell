import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/**
 * The battery in the bar: an angular battery filled from the bottom, with the percentage in it.
 * Cream on battery, primary while charging, red when low.
 * The number keeps to one side of the fill's surface, so the surface never runs through it.
 */
Item {
    id: root
    property int percent: 100
    property bool charging: false
    property bool low: false
    readonly property bool alert: low && !charging

    readonly property real bodyHeight: 28
    readonly property real capHeight: 3
    readonly property real corner: 3
    readonly property real fillHeight: Math.round(bodyHeight * Math.max(0, Math.min(100, percent)) / 100)
    readonly property bool numberOnFill: percent >= 50
    // From the body's top. While charging, the bolt needs room on the other side of the number
    readonly property real numberCenter: numberOnFill ? Math.max(charging ? 20 : 14, bodyHeight - fillHeight + 7)
        : Math.min(charging ? 8 : 14, bodyHeight - fillHeight - 7)

    // As light as the theme's greys, but always warm: those follow the wallpaper's hue, or none at all
    property real warmth: 0.3
    function warm(grey, saturation) {
        return Qt.hsla(38 / 360, saturation, grey.hslLightness, 1);
    }
    readonly property color colCream: warm(Appearance.colors.colOnSurfaceVariant, warmth)
    readonly property color colFill: alert ? Appearance.colors.colError : charging ? Appearance.colors.colPrimary : colCream
    readonly property color colOnFill: alert ? Appearance.colors.colOnError
        : charging ? Appearance.colors.colOnPrimary : Appearance.m3colors.m3surface
    readonly property color colTrack: alert ? Appearance.colors.colErrorContainer : warm(Appearance.m3colors.m3surfaceContainerHighest, warmth / 3)
    readonly property color colOnTrack: alert ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnSurface

    implicitWidth: 24
    implicitHeight: bodyHeight + capHeight

    component Bolt: MaterialSymbol {
        visible: root.charging
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(root.numberCenter + (root.numberOnFill ? -12 : 12) - height / 2)
        text: "bolt"
        fill: 1
        iconSize: 13
    }

    Rectangle { // Cap
        anchors.horizontalCenter: parent.horizontalCenter
        width: 8
        height: root.capHeight + 2 // Reaches under the body
        radius: 1
        color: root.percent >= 98 ? root.colFill : root.colTrack
    }
    Rectangle { // Body
        y: root.capHeight
        width: root.width
        height: root.bodyHeight
        radius: root.corner
        color: root.colTrack
        Bolt { color: root.colOnTrack }
    }
    Item { // Fill: the same body and bolt in other colours, cut off at the level
        clip: true
        y: root.capHeight + root.bodyHeight - height
        width: root.width
        height: root.fillHeight
        Rectangle {
            y: parent.height - height
            width: root.width
            height: root.bodyHeight
            radius: root.corner
            color: root.colFill
            Bolt { color: root.colOnFill }
        }
    }
    StyledText {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(root.capHeight + root.numberCenter - height / 2)
        text: root.percent
        color: root.numberOnFill ? root.colOnFill : root.colOnTrack
        font {
            pixelSize: root.percent >= 100 ? 10 : 13
            weight: Font.Bold
        }
    }
}
