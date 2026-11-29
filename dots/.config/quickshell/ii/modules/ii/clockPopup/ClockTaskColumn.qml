import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

StyledText {
    required property int columnWidth
    Layout.minimumWidth: columnWidth
    Layout.maximumWidth: columnWidth
    textFormat: Text.PlainText
    elide: Text.ElideRight
    font.pixelSize: Appearance.font.pixelSize.smaller
    color: Appearance.colors.colSubtext
}
