import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick

Item {
    id: root
    required property string iconName
    required property double percentage
    property int warningThreshold: 100
    implicitHeight: resourceProgress.implicitHeight
    implicitWidth: Appearance.sizes.verticalBarWidth

    property bool warning: percentage * 100 >= warningThreshold

    BarRing {
        id: resourceProgress
        anchors.centerIn: parent
        value: root.percentage
        icon: root.iconName
        colArc: root.warning ? Appearance.colors.colError : Appearance.colors.colOnSurfaceVariant
        colIcon: root.warning ? Appearance.colors.colError : Appearance.colors.colOnSurface
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        enabled: root.visible
    }
}
