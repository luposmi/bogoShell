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

    buttonRadius: Appearance.rounding.small
    horizontalPadding: 10
    verticalPadding: 8

    colBackground: root.selected ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.84) : "transparent"
    colBackgroundHover: root.selected ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.78) : Appearance.colors.colLayer1Hover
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
        const safeName = name || Translation.tr("Unknown");
        if (!query || query.length === 0)
            return StringUtils.escapeHtml(safeName);

        let norm = "";
        let origIdx = [];
        for (let i = 0; i < safeName.length; i++) {
            const ch = safeName[i];
            if (!/\s/.test(ch)) {
                norm += ch.toLowerCase();
                origIdx.push(i);
            }
        }

        const pos = norm.indexOf(query);
        if (pos === -1)
            return StringUtils.escapeHtml(safeName);

        const start = origIdx[pos];
        const end = origIdx[pos + query.length - 1] + 1;
        const before = StringUtils.escapeHtml(safeName.slice(0, start));
        const matched = StringUtils.escapeHtml(safeName.slice(start, end));
        const after = StringUtils.escapeHtml(safeName.slice(end));
        return `${before}<font color="${Appearance.colors.colPrimaryContainer}"><b><u>${matched}</u></b></font>${after}`;
    }

    // Left accent strip on selected item
    Rectangle {
        visible: root.selected
        anchors {
            left: parent.left
            top: parent.top
            bottom: parent.bottom
            topMargin: 4
            bottomMargin: 4
        }
        width: 3
        radius: 2
        color: Appearance.colors.colPrimaryContainer
        z: 2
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
            color: (root.selected || root.isCurrentDefault) ? Appearance.colors.colPrimary : root.fgColor
        }

        ColumnLayout {
            spacing: 2
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter

            StyledText {
                Layout.fillWidth: true
                color: root.fgColor
                font.weight: root.selected ? Font.Bold : Font.Normal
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
