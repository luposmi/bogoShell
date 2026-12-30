import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Pipewire

DialogListItem {
    id: root
    required property var node
    property bool isSink: true
    property bool isCurrentDefault: false
    property bool selected: false
    property string searchQuery: ""

    readonly property string displayName: Audio.friendlyDeviceName(root.node)

    buttonRadius: Appearance.rounding.verysmall
    horizontalPadding: 10
    verticalPadding: 6

    colBackground: "transparent"
    colBackgroundHover: Appearance.colors.colLayer1Hover
    colRipple: Appearance.colors.colLayer1Active

    readonly property color fgColor: root.selected ? Appearance.colors.colOnLayer0 : Appearance.colors.colOnSurfaceVariant
    readonly property color subFgColor: root.isCurrentDefault ? Appearance.colors.colPrimary : Appearance.colors.colSubtext

    function deviceIconName() {
        if (!root.isSink)
            return "mic";
        const raw = ((root.node?.name || "") + " " + root.displayName).toLowerCase();
        if (raw.includes("bluez") || raw.includes("bluetooth"))
            return "bluetooth_audio";
        if (raw.includes("headphone") || raw.includes("headset") || raw.includes("buds") || raw.includes("ear"))
            return "headphones";
        if (raw.includes("hdmi") || raw.includes("displayport") || raw.includes("monitor"))
            return "tv";
        return "speaker";
    }

    function highlightedName(name, query) {
        return StringUtils.highlightMatch(name || Translation.tr("Unknown"), query, Appearance.colors.colPrimaryContainer);
    }

    SelectionHighlight {
        visible: root.selected
    }

    contentItem: RowLayout {
        anchors {
            fill: parent
            topMargin: root.verticalPadding
            bottomMargin: root.verticalPadding
            leftMargin: root.horizontalPadding
            rightMargin: root.horizontalPadding
        }
        spacing: 10

        MaterialSymbol {
            Layout.alignment: Qt.AlignVCenter
            iconSize: Appearance.font.pixelSize.larger
            text: root.deviceIconName()
            color: root.isCurrentDefault ? Appearance.colors.colPrimary : root.fgColor
        }

        ColumnLayout {
            spacing: 2
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter

            StyledText {
                Layout.fillWidth: true
                color: root.fgColor
                elide: Text.ElideRight
                text: root.highlightedName(root.displayName, root.searchQuery)
                textFormat: Text.StyledText
            }

            StyledText {
                visible: root.isCurrentDefault
                Layout.fillWidth: true
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: root.subFgColor
                elide: Text.ElideRight
                text: Translation.tr("Active")
            }
        }

        MaterialSymbol {
            Layout.alignment: Qt.AlignVCenter
            visible: root.isCurrentDefault
            text: "check"
            iconSize: Appearance.font.pixelSize.larger
            color: Appearance.colors.colPrimary
        }
    }
}
