pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

/**
 * Shared Quiet Material all-day event pill for the Today preview, Day view, and Week view.
 */
Rectangle {
    id: root

    property string title: ""
    property color calColor: Appearance.colors.colPrimary
    property bool isPast: false
    property bool inspected: false
    property bool dimmed: false
    property bool continuesLeft: false
    property bool continuesRight: false
    property string trailingText: ""
    property color trailingColor: calColor
    property bool clickable: false

    signal activated(real clickX)

    topLeftRadius: continuesLeft ? 2 : Appearance.rounding.verysmall
    bottomLeftRadius: continuesLeft ? 2 : Appearance.rounding.verysmall
    topRightRadius: continuesRight ? 2 : Appearance.rounding.verysmall
    bottomRightRadius: continuesRight ? 2 : Appearance.rounding.verysmall
    clip: true
    opacity: root.dimmed ? 0.62 : 1
    Behavior on opacity {
        NumberAnimation { duration: 110 }
    }
    color: root.inspected
        ? ColorUtils.transparentize(ColorUtils.mix(root.calColor, Appearance.m3colors.m3surfaceContainerLowest, 0.38), 0.04)
        : root.isPast
            ? ColorUtils.transparentize(ColorUtils.mix(root.calColor, Appearance.m3colors.m3surfaceContainer, 0.05), 0.14)
            : ColorUtils.transparentize(root.calColor, 0.82)
    border.width: 0

    Rectangle {
        visible: !root.continuesLeft
        z: 2
        x: 8
        anchors.verticalCenter: parent.verticalCenter
        width: 6
        height: 6
        radius: 3
        color: root.isPast && !root.inspected ? ColorUtils.transparentize(root.calColor, 0.18) : root.calColor
    }

    Rectangle {
        visible: root.inspected
        anchors.fill: parent
        z: 10
        radius: root.topLeftRadius
        color: "transparent"
        border.width: 1.5
        border.color: root.calColor
    }

    MouseArea {
        visible: root.clickable
        anchors.fill: parent
        z: 6
        cursorShape: Qt.PointingHandCursor
        onClicked: mouse => root.activated(mouse.x)
    }

    RowLayout {
        z: 5
        anchors {
            fill: parent
            leftMargin: root.continuesLeft ? 8 : 20
            rightMargin: 8
        }
        spacing: 6

        StyledText {
            Layout.fillWidth: true
            elide: Text.ElideRight
            textFormat: Text.PlainText
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: root.isPast && !root.inspected
                ? ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.36)
                : Appearance.colors.colOnLayer0
            text: root.title
        }

        StyledText {
            visible: root.trailingText.length > 0
            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
            textFormat: Text.PlainText
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: root.trailingColor
            text: root.trailingText
        }
    }
}
