pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import "transit.js" as TransitData

// The same ticket previews a selection, summarizes a pin and appears above the bar.
Rectangle {
    id: root
    required property var departure
    property bool pinned: true
    readonly property int minutes: departure ? TransitData.minutesLeft(departure, Transit.now) : 0
    readonly property color accent: departure ? Transit.statusColor(departure) : Appearance.colors.colSubtext
    readonly property string notice: departure?.notices?.[0]?.title ?? ""
    implicitWidth: 430
    implicitHeight: 100 + (note.visible ? note.implicitHeight + 10 : 0)
    radius: Appearance.rounding.small
    color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.92)
    border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.76)

    ColumnLayout {
        anchors {
            left: parent.left
            leftMargin: 14
            right: divider.left
            rightMargin: 12
            top: parent.top
            topMargin: 10
        }
        height: 80
        spacing: 5

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            LineChip {
                line: root.departure?.line ?? ""
                mode: root.departure?.mode ?? "train"
                pixelSize: Appearance.font.pixelSize.smallie
            }
            StyledText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.departure?.destination ?? ""
                font.pixelSize: Appearance.font.pixelSize.large
                font.weight: Font.Bold
                font.strikeout: !!root.departure?.cancelled
            }
            MaterialSymbol {
                visible: root.pinned
                text: "keep"
                fill: 1
                iconSize: 16
                color: Appearance.colors.colPrimary
            }
            StyledText {
                visible: root.pinned
                text: Translation.tr("Pinned")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colPrimary
            }
        }
        StyledText {
            Layout.fillWidth: true
            elide: Text.ElideRight
            text: root.departure ? Transit.stopText(root.departure) : ""
            color: root.departure?.platformChanged ? Appearance.colors.colError : Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smallie
        }
        RowLayout {
            spacing: 13
            StyledText {
                text: root.departure ? Transit.timeText(root.departure) : ""
                font.family: Appearance.font.family.numbers
                font.weight: Font.Bold
            }
            StyledText {
                text: root.departure ? Transit.statusText(root.departure) : ""
                color: root.accent
                font.weight: Font.Bold
                font.pixelSize: Appearance.font.pixelSize.smallie
            }
        }
    }

    Column {
        id: divider
        x: root.width - Math.round(root.width * 0.27)
        y: 8
        spacing: 4
        Repeater {
            model: 11
            Rectangle {
                width: 1
                height: 4
                color: ColorUtils.transparentize(Appearance.colors.colSubtext, 0.6)
            }
        }
    }
    Column {
        anchors {
            left: divider.right
            right: parent.right
            verticalCenter: divider.verticalCenter
        }
        StyledText {
            objectName: "ticketCountdown"
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.departure?.cancelled ? "×" : root.minutes ? String(root.minutes) : Translation.tr("Now")
            color: root.accent
            font.family: Appearance.font.family.numbers
            font.pixelSize: root.minutes > 999 || !root.minutes ? 26 : 36
            font.weight: Font.Bold
        }
        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: !!root.departure?.cancelled || root.minutes > 0
            text: root.departure?.cancelled ? Translation.tr("Cancelled") : Translation.tr("min left")
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.smallie
        }
    }
    StyledText {
        id: note
        visible: root.notice !== ""
        x: 14
        y: 100
        width: parent.width - 28
        text: root.notice
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colSubtext
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
    }
}
