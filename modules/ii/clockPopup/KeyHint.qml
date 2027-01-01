import qs.modules.common
import qs.modules.common.widgets
import QtQuick

/**
 * A key and what it does. "shift" draws the shift arrow before the key.
 */
Row {
    id: root
    property bool shift: false
    property string key: ""
    property string label: ""
    property color keyColor: Appearance.colors.colOnLayer0
    property color labelColor: Appearance.colors.colSubtext
    spacing: 5

    Row {
        anchors.verticalCenter: parent.verticalCenter
        MaterialSymbol {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.shift
            text: "shift"
            iconSize: 15
            color: root.keyColor
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: root.key
            textFormat: Text.PlainText
            font.pixelSize: Appearance.font.pixelSize.smallie
            font.weight: Font.Bold
            color: root.keyColor
        }
    }
    StyledText {
        anchors.verticalCenter: parent.verticalCenter
        visible: Boolean(root.label)
        text: root.label
        textFormat: Text.PlainText
        font.pixelSize: Appearance.font.pixelSize.smallie
        color: root.labelColor
    }
}
