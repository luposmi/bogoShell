import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import "transit.js" as TransitData

// A line number on its colour (KVV's for its lines, else by mode)
Rectangle {
    id: chip
    required property string line
    required property string mode
    property real pixelSize: Appearance.font.pixelSize.smaller
    readonly property var colors: TransitData.lineColor(line, mode)
    implicitWidth: Math.max(chipText.implicitWidth + 10, 24)
    implicitHeight: chipText.implicitHeight + 4
    radius: 4
    color: colors.background
    StyledText {
        id: chipText
        anchors.centerIn: parent
        width: Math.max(0, chip.width - 4)
        horizontalAlignment: Text.AlignHCenter
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 8
        elide: Text.ElideRight
        text: chip.line
        font.pixelSize: chip.pixelSize
        font.weight: Font.Bold
        color: chip.colors.text
    }
}
