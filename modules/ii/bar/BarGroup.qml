import qs.modules.common
import QtQuick
import QtQuick.Layouts

Item {
    id: root
    property real padding: 5
    property alias spacing: columnLayout.spacing
    implicitWidth: Appearance.sizes.baseVerticalBarWidth
    implicitHeight: columnLayout.implicitHeight + padding * 2
    default property alias items: columnLayout.children

    ColumnLayout {
        id: columnLayout
        anchors {
            horizontalCenter: parent.horizontalCenter
            top: parent.top
            bottom: parent.bottom
            margins: root.padding
        }
        spacing: 12
    }
}
