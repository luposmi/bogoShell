import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

GroupButton {
    id: button
    property string buttonIcon: ""
    property string buttonText: ""
    property string shortcutKey: ""
    property bool showShortcutHints: false

    baseHeight: 36
    baseWidth: buttonText !== "" ? content.implicitWidth + 24 : 36
    clickedWidth: baseWidth

    buttonRadius: Appearance.rounding.verysmall
    buttonRadiusPressed: Appearance.rounding.unsharpenmore
    colBackground: Appearance.colors.colMenuChromeOverlay
    colBackgroundHover: ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerHigh, 0.25)
    colBackgroundActive: ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerHighest, 0.20)
    property color colText: toggled ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer1

    contentItem: Item {
        id: content
        anchors.fill: parent
        implicitWidth: contentRowLayout.implicitWidth
        implicitHeight: contentRowLayout.implicitHeight
        RowLayout {
            id: contentRowLayout
            anchors.centerIn: parent
            spacing: 5
            MaterialSymbol {
                visible: buttonIcon !== ""
                text: buttonIcon
                iconSize: Appearance.font.pixelSize.huge
                color: button.colText
            }
            StyledText {
                visible: buttonText !== ""
                text: buttonText
                font.pixelSize: Appearance.font.pixelSize.small
                color: button.colText
            }
        }
    }

    StyledText {
        visible: button.showShortcutHints && button.shortcutKey.length > 0
        anchors {
            right: parent.right
            bottom: parent.bottom
            rightMargin: 6
            bottomMargin: 3
        }
        font.pixelSize: 10
        font.weight: Font.DemiBold
        color: button.colText
        opacity: 0.72
        text: "<u>" + StringUtils.escapeHtml(button.shortcutKey.toUpperCase()) + "</u>"
        textFormat: Text.StyledText
        z: 5
    }
}