import Qt5Compat.GraphicalEffects
import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/**
 * A level in the bar that can be scrolled and clicked (brightness, volume). The number takes the
 * icon's place while pointing at it, and shortly after scrolling (the pointer may have left already).
 */
MouseArea {
    id: root
    property real value: 0 // 0-1, more when the volume is boosted
    readonly property int percent: Math.round(root.value * 100)
    readonly property bool showsNumber: root.containsMouse || scrolledTimer.running
    property alias icon: ring.icon
    property string badge: "" // A small icon at the ring's top right, also shown with the number
    property string shownBadge: ""
    property real badgeProgress: root.badge !== "" ? 1 : 0
    onBadgeChanged: if (root.badge !== "") root.shownBadge = root.badge
    Component.onCompleted: if (root.badge !== "") root.shownBadge = root.badge
    Behavior on badgeProgress {
        NumberAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Appearance.animation.elementMoveFast.type
            easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
        }
    }
    property alias arcValue: ring.value
    property alias colArc: ring.colArc
    property alias colTrack: ring.colTrack
    property color colIcon: root.percent > 0 || root.showsNumber ? Appearance.colors.colOnSurface : Appearance.colors.colOutline

    function showNumber() {
        scrolledTimer.restart();
    }

    implicitHeight: ring.implicitHeight
    implicitWidth: Appearance.sizes.verticalBarWidth
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton

    BarRing {
        id: ring
        anchors.centerIn: parent
        value: root.value
        colIcon: root.colIcon
        number: root.showsNumber ? String(root.percent) : ""
        layer.enabled: root.badgeProgress > 0.005
        layer.effect: OpacityMask { // Cuts the ring out around the badge
            invert: true
            maskSource: Item {
                width: ring.width
                height: ring.height
                Rectangle {
                    x: badgeSpot.x - ring.x
                    y: badgeSpot.y - ring.y
                    width: badgeSpot.width
                    height: width
                    radius: width / 2
                    opacity: root.badgeProgress
                }
            }
        }
    }
    Item {
        id: badgeSpot
        visible: root.badgeProgress > 0.005
        opacity: root.badgeProgress
        anchors {
            horizontalCenter: ring.right
            verticalCenter: ring.top
            horizontalCenterOffset: -4
            verticalCenterOffset: 4
        }
        width: 13
        height: 13

        MaterialSymbol {
            anchors.centerIn: parent
            text: root.shownBadge
            fill: 1
            iconSize: 11
            color: Appearance.colors.colPrimary
        }
    }
    Timer {
        id: scrolledTimer
        interval: 1500
    }
}
