import QtQuick
import QtQuick.Shapes
import qs.modules.common
import qs.modules.common.widgets

/**
 * A level in the bar: an open ring with its icon in the middle, clear of the arc.
 * While number is not empty it takes the icon's place.
 */
Item {
    id: root
    property real value: 0 // 0-1
    property string icon: ""
    property string number: ""
    property color colArc: Appearance.colors.colOnSurfaceVariant
    property color colTrack: Appearance.m3colors.m3surfaceContainerHighest
    property color colIcon: Appearance.colors.colOnSurface
    property real iconSize: 14
    property real lineWidth: 3

    implicitWidth: 26
    implicitHeight: 26

    readonly property real center: width / 2
    readonly property real arcRadius: (width - lineWidth) / 2

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: root.colTrack
            strokeWidth: root.lineWidth
            fillColor: "transparent"
            PathAngleArc {
                centerX: root.center
                centerY: root.center
                radiusX: root.arcRadius
                radiusY: root.arcRadius
                startAngle: 0
                sweepAngle: 360
            }
        }
        ShapePath {
            strokeColor: root.value > 0 ? root.colArc : "transparent" // The round cap would leave a dot at 0
            strokeWidth: root.lineWidth
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: root.center
                centerY: root.center
                radiusX: root.arcRadius
                radiusY: root.arcRadius
                startAngle: -90
                sweepAngle: 360 * Math.max(0, Math.min(1, root.value))
            }
        }
    }

    MaterialSymbol {
        anchors.centerIn: parent
        visible: root.number === ""
        text: root.icon
        fill: 1
        iconSize: root.iconSize
        color: root.colIcon
    }
    StyledText {
        anchors.centerIn: parent
        visible: root.number !== ""
        text: root.number
        color: root.colIcon
        font {
            pixelSize: root.number.length > 2 ? 9 : 11
            weight: Font.Bold
        }
    }
}
