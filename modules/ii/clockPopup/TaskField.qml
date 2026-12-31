import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

/**
 * One line of a task's details, from TaskText.fields().
 */
RowLayout {
    id: root
    required property var entry
    spacing: 0

    StyledText {
        Layout.preferredWidth: 82
        Layout.alignment: Qt.AlignTop
        text: root.entry.label
        font.pixelSize: Appearance.font.pixelSize.smallie
        color: Appearance.colors.colSubtext
    }
    StyledText {
        Layout.fillWidth: true
        text: StringUtils.escapeHtml(root.entry.value).replace(/\n/g, "<br>")
            + (root.entry.note ? `&nbsp; <font color="${Appearance.colors.colSubtext}">${StringUtils.escapeHtml(root.entry.note)}</font>` : "")
        textFormat: Text.StyledText
        wrapMode: Text.Wrap
        font.pixelSize: Appearance.font.pixelSize.smallie
        color: root.entry.color
    }
}
