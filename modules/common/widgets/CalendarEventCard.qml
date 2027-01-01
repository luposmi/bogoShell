pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick

/**
 * Shared Quiet Material timed event card for the Today preview, Day view, and Week view.
 * Uses ClippedLeftStrip (4 px flush strip matching the card corners) and dims past events.
 */
Rectangle {
    id: root

    required property var eventData
    property real rawHeight: height
    property bool isPast: false
    property bool inspected: false
    property bool dimmed: false
    property bool weekMode: false
    property bool inlineWhenTight: false
    property string timeRangeText: ""
    property bool clickable: true

    signal activated()

    readonly property color calColor: Appearance.resolveColor(eventData?.color, Appearance.colors.colPrimary)
    readonly property bool tiny: rawHeight < 16
    readonly property bool narrow: width < 96
    readonly property bool tight: height < 31

    radius: tiny ? 4 : Appearance.rounding.verysmall
    clip: true
    opacity: root.dimmed ? 0.62 : 1
    Behavior on opacity {
        NumberAnimation { duration: 110 }
    }
    color: root.inspected
        ? ColorUtils.transparentize(ColorUtils.mix(root.calColor, Appearance.m3colors.m3surfaceContainerLowest, 0.38), 0.04)
        : root.isPast
            ? ColorUtils.transparentize(ColorUtils.mix(root.calColor, Appearance.m3colors.m3surfaceContainer, 0.05), 0.14)
            : ColorUtils.transparentize(ColorUtils.mix(root.calColor, Appearance.m3colors.m3surfaceContainerLowest, 0.28), 0.06)
    border.width: root.inspected ? 0 : 1
    border.color: root.isPast
        ? ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.58)
        : ColorUtils.transparentize(root.calColor, root.tiny ? 0.54 : 0.42)

    ClippedLeftStrip {
        z: 2
        cardRadius: root.radius
        stripWidth: 4
        accent: root.isPast && !root.inspected
            ? ColorUtils.transparentize(root.calColor, 0.14)
            : root.calColor
    }

    Rectangle {
        visible: root.inspected
        anchors.fill: parent
        z: 10
        radius: root.radius
        color: "transparent"
        border.width: 1.5
        border.color: root.calColor
    }

    MouseArea {
        visible: root.clickable
        anchors.fill: parent
        z: 6
        cursorShape: Qt.PointingHandCursor
        onClicked: root.activated()
    }

    Item {
        z: 5
        anchors {
            fill: parent
            leftMargin: root.narrow ? 7 : 9
            rightMargin: root.narrow ? 3 : 6
        }

        readonly property bool singleLineWithTime: root.inlineWhenTight && root.tight && root.timeRangeText.length > 0
        readonly property color titleColor: root.isPast && !root.inspected
            ? ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.36)
            : Appearance.colors.colOnLayer0
        readonly property color metaColor: root.isPast && !root.inspected
            ? ColorUtils.transparentize(Appearance.colors.colSubtext, 0.32)
            : ColorUtils.mix(Appearance.colors.colOnLayer0, Appearance.colors.colSubtext, 0.35)

        StyledText {
            id: caption
            width: parent.width
            y: root.tight ? Math.round((parent.height - height) / 2) : (parent.height < 40 ? 2 : 4)
            elide: Text.ElideRight
            maximumLineCount: !parent.singleLineWithTime && root.height >= 56 ? 2 : 1
            wrapMode: !parent.singleLineWithTime && root.height >= 56 ? Text.Wrap : Text.NoWrap
            textFormat: parent.singleLineWithTime ? Text.StyledText : Text.PlainText
            text: parent.singleLineWithTime
                ? `<b>${StringUtils.escapeHtml(root.eventData?.title ?? "")}</b> <font color="${parent.metaColor}">${StringUtils.escapeHtml(root.timeRangeText)}</font>`
                : (root.eventData?.title ?? "")
            font.pixelSize: root.tiny ? Appearance.font.pixelSize.smallest
                : (root.narrow ? 11 : Appearance.font.pixelSize.smaller)
            font.weight: parent.singleLineWithTime ? Font.Normal : Font.Bold
            color: parent.titleColor
        }

        StyledText {
            y: caption.y + caption.height + 1
            width: parent.width
            visible: !root.tight && (y + height <= parent.height + 1) && (root.weekMode ? implicitWidth <= width : true)
            elide: Text.ElideRight
            font.pixelSize: root.narrow || parent.height < 40 ? Appearance.font.pixelSize.smallest : 11
            color: parent.metaColor
            text: {
                const loc = root.eventData?.location ?? "";
                if (!root.weekMode && loc.length > 0)
                    return root.timeRangeText + " · " + loc;
                return parent.width < 84 ? root.timeRangeText.slice(0, 5) : root.timeRangeText;
            }
        }
    }
}
