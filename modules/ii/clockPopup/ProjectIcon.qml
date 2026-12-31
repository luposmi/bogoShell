import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick

/**
 * A project as a coloured square: its icon, or its first letter if it has none.
 */
Rectangle {
    id: root
    property string project: ""
    readonly property color accent: TaskText.projectColor(root.project)
    readonly property string icon: root.project ? TaskText.projectIcon(root.project) : "remove"

    implicitWidth: 22
    implicitHeight: 22
    radius: Appearance.rounding.unsharpenmore
    color: ColorUtils.transparentize(root.accent, root.project ? 0.86 : 0.93)

    MaterialSymbol {
        anchors.centerIn: parent
        visible: Boolean(root.icon)
        text: root.icon
        iconSize: 15
        color: root.accent
    }
    StyledText {
        anchors.centerIn: parent
        visible: !root.icon
        text: root.project.charAt(0).toUpperCase()
        textFormat: Text.PlainText
        font.pixelSize: Appearance.font.pixelSize.smallie
        font.weight: Font.Bold
        color: root.accent
    }
}
