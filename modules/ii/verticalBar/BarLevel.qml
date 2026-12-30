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
    }
    Rectangle { // Cuts the ring out around the badge
        visible: root.badge !== ""
        anchors {
            horizontalCenter: ring.right
            verticalCenter: ring.top
            horizontalCenterOffset: -4
            verticalCenterOffset: 4
        }
        width: 13
        height: 13
        radius: width / 2
        color: Appearance.colors.colBarBackground

        MaterialSymbol {
            anchors.centerIn: parent
            text: root.badge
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
