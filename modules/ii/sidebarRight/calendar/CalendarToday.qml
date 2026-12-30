pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

/**
 * The rest of today above the month: a timeline from now, or from the start of the appointment
 * running now, to midnight. One line with the next appointment when today has nothing left.
 */
Item {
    id: root
    property real availableHeight: 0 // Room for the whole item
    signal openDay()

    readonly property color quietColor: ColorUtils.transparentize(Appearance.colors.colOnLayer1, 0.3)

    readonly property date nowDate: DateTime.clock.date
    readonly property var today: Calendar.eventsForDate(root.nowDate)
    readonly property real nowMinute: root.nowDate.getHours() * 60 + root.nowDate.getMinutes()
    readonly property list<var> remaining: root.today.timed.filter(event => event.displayEndMin > root.nowMinute)
    readonly property bool hasTimeline: root.remaining.length > 0
    readonly property var next: root.hasTimeline ? null : Calendar.nextAppointment(root.nowDate)
    // An appointment running since yesterday would start the timeline at midnight
    readonly property real startMinute: Math.min(root.nowMinute, ...root.remaining.filter(event => !event.continuesBefore).map(event => event.displayStartMin))
    readonly property real hours: (1440 - root.startMinute) / 60

    readonly property real minHourHeight: 34
    readonly property real maxHourHeight: 56
    readonly property real timelinePadding: 8
    readonly property real hourHeight: Math.max(root.minHourHeight, Math.min(root.maxHourHeight, (timeline.height - root.timelinePadding * 2) / root.hours))

    // The height it would like to have; 0 without calendars
    readonly property real wantedHeight: !Calendar.hasConfiguredCalendars ? 0
        : Math.ceil(column.spacing + header.implicitHeight + column.anchors.topMargin + column.anchors.bottomMargin
            + (root.today.allDay.length > 0 ? allDayRow.implicitHeight + column.spacing : 0)
            + (root.hasTimeline ? root.hours * root.maxHourHeight + root.timelinePadding * 2 : nothingLeft.implicitHeight))

    function yFor(minute) {
        return root.timelinePadding + (minute - root.startMinute) / 60 * root.hourHeight;
    }
    function timeText(minute) {
        const total = Math.round(minute) % 1440;
        return Calendar.pad2(Math.floor(total / 60)) + ":" + Calendar.pad2(total % 60);
    }
    function scrollBy(delta) {
        timeline.contentY = Math.max(0, Math.min(timeline.contentHeight - timeline.height, timeline.contentY + delta));
    }

    ColumnLayout {
        id: column
        anchors {
            fill: parent
            topMargin: 8
            bottomMargin: 4
            leftMargin: 4
        }
        spacing: 4

        RowLayout {
            id: header
            Layout.fillWidth: true
            spacing: 8
            StyledText {
                Layout.leftMargin: 6
                text: Translation.tr("Today")
                font.weight: Font.Bold
                color: Appearance.colors.colOnLayer1
            }
            StyledText {
                Layout.fillWidth: true
                text: root.nowDate.toLocaleDateString(Qt.locale(), "ddd, d MMM")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: root.quietColor
            }
            StyledText {
                visible: root.hasTimeline
                Layout.rightMargin: 4
                text: Translation.tr("%1 left").arg(root.remaining.length)
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: root.quietColor
            }
        }

        RowLayout { // All-day appointments share one line
            id: allDayRow
            visible: root.today.allDay.length > 0
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: root.today.allDay.slice(0, 3)
                delegate: Rectangle {
                    id: allDayChip
                    required property var modelData
                    readonly property color calColor: Appearance.resolveColor(modelData.color, Appearance.colors.colPrimary)
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 22
                    radius: Appearance.rounding.verysmall
                    color: ColorUtils.transparentize(allDayChip.calColor, 0.82)
                    StyledText {
                        anchors {
                            fill: parent
                            leftMargin: 8
                            rightMargin: 8
                        }
                        text: allDayChip.modelData.title
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnLayer1
                    }
                }
            }
        }

        StyledText {
            id: nothingLeft
            visible: !root.hasTimeline
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: 6
            verticalAlignment: Text.AlignTop
            text: {
                const nothing = Translation.tr("Nothing more today");
                if (!root.next)
                    return nothing;
                const start = new Date(root.next.startMs);
                const when = start.toLocaleDateString(Qt.locale(), "ddd, d MMM")
                    + (root.next.allDay ? "" : " " + root.timeText(start.getHours() * 60 + start.getMinutes()));
                return `${nothing} · ${when} ${root.next.title}`;
            }
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: root.quietColor
        }

        Flickable {
            id: timeline
            visible: root.hasTimeline
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: root.hours * root.hourHeight + root.timelinePadding * 2
            interactive: contentHeight > height + 1
            boundsBehavior: Flickable.StopAtBounds

            readonly property real gutter: 42

            MouseArea {
                width: timeline.width
                height: timeline.contentHeight
                cursorShape: Qt.PointingHandCursor
                onClicked: root.openDay()
            }

            Repeater { // Full hours
                model: 24 - Math.ceil(root.startMinute / 60) + 1
                delegate: Item {
                    id: hourLine
                    required property int index
                    readonly property int minute: (Math.ceil(root.startMinute / 60) + hourLine.index) * 60
                    y: root.yFor(hourLine.minute)
                    width: timeline.width
                    StyledText {
                        // Not under the label of the current time
                        visible: Math.abs(hourLine.minute - root.nowMinute) / 60 * root.hourHeight > 12
                        anchors.verticalCenter: parent.top
                        width: timeline.gutter - 6
                        horizontalAlignment: Text.AlignRight
                        text: root.timeText(hourLine.minute)
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: root.quietColor
                    }
                    Rectangle {
                        x: timeline.gutter
                        width: parent.width - x
                        height: 1
                        color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.35)
                    }
                }
            }

            Item {
                id: track
                x: timeline.gutter + 4
                width: timeline.width - x
                height: timeline.contentHeight

                Repeater {
                    model: root.remaining
                    delegate: Rectangle {
                        id: card
                        required property var modelData
                        readonly property color calColor: Appearance.resolveColor(modelData.color, Appearance.colors.colPrimary)
                        readonly property int columns: Math.max(1, modelData.columnCount || 1)
                        readonly property real fromMinute: Math.max(root.startMinute, modelData.displayStartMin)
                        readonly property bool twoLines: height >= 36
                        x: track.width / card.columns * (modelData.column || 0)
                        y: root.yFor(card.fromMinute) + 1
                        width: track.width / card.columns - (card.columns > 1 ? 3 : 0)
                        height: Math.max(20, (modelData.displayEndMin - card.fromMinute) / 60 * root.hourHeight - 2)
                        radius: Appearance.rounding.verysmall
                        color: ColorUtils.transparentize(ColorUtils.mix(card.calColor, Appearance.m3colors.m3surfaceContainerLowest, 0.20), 0.12)
                        border.width: 1
                        border.color: ColorUtils.transparentize(card.calColor, 0.50)

                        Rectangle { // As in the day view
                            anchors {
                                left: parent.left
                                top: parent.top
                                bottom: parent.bottom
                                margins: 2
                            }
                            width: 3
                            radius: 2
                            color: card.calColor
                        }

                        StyledText {
                            anchors {
                                left: parent.left
                                right: parent.right
                                top: parent.top
                                leftMargin: 9
                                rightMargin: 6
                                topMargin: card.twoLines ? 3 : Math.max(0, (card.height - height) / 2)
                            }
                            readonly property string time: `${root.timeText(card.modelData.displayStartMin)}–${root.timeText(card.modelData.displayEndMin)}`
                            readonly property string details: card.modelData.location ? `${time} · ${card.modelData.location}` : time
                            text: card.twoLines ? `<b>${StringUtils.escapeHtml(card.modelData.title)}</b><br><font color="${Appearance.colors.colSubtext}">${StringUtils.escapeHtml(details)}</font>`
                                : `<b>${StringUtils.escapeHtml(card.modelData.title)}</b> <font color="${Appearance.colors.colSubtext}">${time}</font>`
                            textFormat: Text.StyledText
                            maximumLineCount: card.twoLines ? 2 : 1
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer0
                        }
                    }
                }
            }

            Item { // Now
                y: root.yFor(root.nowMinute)
                width: timeline.width
                StyledText {
                    anchors.verticalCenter: parent.top
                    width: timeline.gutter - 6
                    horizontalAlignment: Text.AlignRight
                    text: root.timeText(root.nowMinute)
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Bold
                    color: Appearance.colors.colPrimary
                }
                Rectangle {
                    x: timeline.gutter
                    y: -1
                    width: parent.width - x
                    height: 2
                    color: Appearance.colors.colPrimary
                }
            }
        }
    }
}
