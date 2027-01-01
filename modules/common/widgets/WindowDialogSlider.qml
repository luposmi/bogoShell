pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Widgets

Column {
    id: root

    property alias text: sliderName.text
    property string valueText: ""
    property alias from: sliderWidget.from
    property alias to: sliderWidget.to
    property alias value: sliderWidget.value
    property alias pressed: sliderWidget.pressed
    property alias tooltipContent: sliderWidget.tooltipContent
    property alias stopIndicatorValues: sliderWidget.stopIndicatorValues

    signal moved()
    
    spacing: -2
    RowLayout {
        visible: root.text.length > 0 || root.valueText.length > 0
        anchors {
            left: parent.left
            right: parent.right
        }
        spacing: 8
        ContentSubsectionLabel {
            id: sliderName
            Layout.fillWidth: true
            text: ""
        }
        StyledText {
            visible: root.valueText.length > 0
            text: root.valueText
            font.family: Appearance.font.family.numbers
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.Medium
            color: Appearance.colors.colSubtext
        }
    }
    StyledSlider {
        id: sliderWidget
        anchors {
            left: parent.left
            right: parent.right
            leftMargin: 4
            rightMargin: 4
        }
        configuration: StyledSlider.Configuration.S
        onMoved: root.moved()
    }
}
