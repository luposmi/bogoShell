pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import "../../../common/widgets/calendar_inspect.js" as Inspect
import "today_layout.js" as TodayLayout

/**
 * The rest of today above the month: a timeline from now, or from the start of the appointment
 * running now, through the end of the last appointment today. One line with the next appointment
 * when today has nothing left.
 */
Item {
    id: root
    property real availableHeight: 0 // Room for the whole item
    property date displayDate: DateTime.clock.date
    signal openDay()

    readonly property color quietColor: ColorUtils.transparentize(Appearance.colors.colOnLayer1, 0.3)

    readonly property date nowDate: DateTime.clock.date
    readonly property string displayKey: Calendar.dateKey(root.displayDate)
    readonly property string todayKey: Calendar.dateKey(root.nowDate)
    readonly property bool isToday: root.displayKey === root.todayKey
    readonly property bool isPastDay: root.displayKey < root.todayKey
    readonly property var today: Calendar.eventsForDate(root.displayDate)
    readonly property real nowMinute: root.nowDate.getHours() * 60 + root.nowDate.getMinutes()
    readonly property list<var> remaining: root.isToday
        ? root.today.timed.filter(event => event.displayEndMin > root.nowMinute)
        : root.today.timed
    readonly property bool hasTimeline: root.remaining.length > 0
    readonly property var next: root.isToday && !root.hasTimeline ? Calendar.nextAppointment(root.nowDate) : null
    // For today, start at now (or an ongoing event's start); for other days, start at the day's first event
    readonly property real startMinute: {
        const starts = root.remaining.filter(event => !event.continuesBefore).map(event => event.displayStartMin);
        if (root.isToday)
            return Math.min(root.nowMinute, ...starts);
        if (starts.length > 0)
            return Math.min(...starts);
        return root.remaining.length > 0 ? Math.min(...root.remaining.map(event => event.displayStartMin)) : 0;
    }

    readonly property real minHourHeight: 34
    readonly property real maxHourHeight: 56
    readonly property real minCardHeight: 20
    readonly property real timelinePadding: 8
    readonly property var dayLayout: TodayLayout.layout(root.startMinute, root.remaining, root.minHourHeight, root.minCardHeight)
    readonly property real fixedHeight: root.timelinePadding * 2 + root.dayLayout.fixedHeight
    readonly property real hourHeight: Math.max(root.minHourHeight, Math.min(root.maxHourHeight, (timeline.height - root.fixedHeight) / Math.max(1 / 60, root.dayLayout.hours)))

    // The height it would like to have; 0 without calendars
    readonly property real wantedHeight: !Calendar.hasConfiguredCalendars ? 0
        : Math.ceil(column.spacing + header.implicitHeight + column.anchors.topMargin + column.anchors.bottomMargin
            + (root.today.allDay.length > 0 ? allDayRow.implicitHeight + column.spacing : 0)
            + (root.hasTimeline ? root.dayLayout.hours * root.maxHourHeight + root.fixedHeight
                : (root.today.allDay.length === 0 || root.isToday ? nothingLeft.implicitHeight : 0)))

    function yFor(minute) {
        return root.timelinePadding + TodayLayout.offsetFor(root.dayLayout, minute, root.hourHeight);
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
                text: root.isToday ? Translation.tr("Today") : root.displayDate.toLocaleDateString(Qt.locale(), "dddd")
                font.weight: Font.Bold
                color: Appearance.colors.colOnLayer1
            }
            StyledText {
                Layout.fillWidth: true
                text: root.displayDate.toLocaleDateString(Qt.locale(), root.isToday ? "ddd, d MMM" : "d MMM")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: root.quietColor
            }
            StyledText {
                visible: root.hasTimeline
                Layout.rightMargin: 4
                text: root.isToday
                    ? Translation.tr("%1 left").arg(root.remaining.length)
                    : Translation.tr("%1 events").arg(root.remaining.length)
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
                delegate: CalendarAllDayChip {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 22
                    title: modelData.title
                    calColor: Appearance.resolveColor(modelData.color, Appearance.colors.colPrimary)
                }
            }
        }

        StyledText {
            id: nothingLeft
            visible: !root.hasTimeline && (root.isToday || root.today.allDay.length === 0)
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: 6
            verticalAlignment: Text.AlignTop
            text: {
                if (!root.isToday)
                    return Translation.tr("No events");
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

        Item {
            visible: !root.hasTimeline && !nothingLeft.visible
            Layout.fillHeight: true
        }

        Flickable {
            id: timeline
            visible: root.hasTimeline
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: root.dayLayout.hours * root.hourHeight + root.fixedHeight
            interactive: contentHeight > height + 1
            boundsBehavior: Flickable.StopAtBounds

            readonly property real gutter: 42

            MouseArea {
                width: timeline.width
                height: timeline.contentHeight
                cursorShape: Qt.PointingHandCursor
                onClicked: root.openDay()
            }

            Repeater { // Full hours through the last appointment today
                readonly property int firstHour: Math.ceil(root.startMinute / 60)
                readonly property int lastHour: Math.floor(root.dayLayout.endMinute / 60)
                model: Math.max(0, lastHour - firstHour + 1)
                delegate: Item {
                    id: hourLine
                    required property int index
                    readonly property int minute: (Math.ceil(root.startMinute / 60) + hourLine.index) * 60
                    visible: !root.dayLayout.gaps.some(gap => hourLine.minute > gap.start && hourLine.minute < gap.end)
                    y: root.yFor(hourLine.minute)
                    width: timeline.width
                    StyledText {
                        // Not under the label of the current time
                        visible: !root.isToday || Math.abs(hourLine.y - root.yFor(root.nowMinute)) > 12
                        anchors.verticalCenter: parent.top
                        width: timeline.gutter - 6
                        horizontalAlignment: Text.AlignRight
                        text: root.timeText(hourLine.minute)
                        font.family: Appearance.font.family.numbers
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: ColorUtils.transparentize(Appearance.colors.colOnLayer1, (hourLine.minute / 60) % 3 === 0 ? 0.24 : 0.48)
                    }
                    Rectangle {
                        x: timeline.gutter
                        width: parent.width - x
                        height: 1
                        color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.48)
                    }
                }
            }

            Repeater {
                model: root.dayLayout.gaps
                delegate: RowLayout {
                    id: gap
                    required property var modelData
                    x: timeline.gutter + 4
                    y: root.yFor(modelData.start) + modelData.clearance
                    width: timeline.width - x
                    height: modelData.height
                    spacing: 8
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.48)
                    }
                    StyledText {
                        text: Translation.tr("%1 free").arg(Inspect.formatDuration((gap.modelData.end - gap.modelData.start) * 60000))
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: root.quietColor
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 1
                        color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.48)
                    }
                }
            }

            // Current-time horizontal line behind cards so it never crosses titles
            Rectangle {
                visible: root.isToday
                z: 8
                x: timeline.gutter + 4
                y: root.yFor(root.nowMinute) - 0.75
                width: timeline.width - x
                height: 1.5
                color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.10)
            }

            Item {
                id: track
                z: 15
                x: timeline.gutter + 4
                width: timeline.width - x
                height: timeline.contentHeight

                Repeater {
                    model: root.remaining
                    delegate: CalendarEventCard {
                        id: card
                        required property var modelData
                        readonly property int columns: Math.max(1, modelData.columnCount || 1)
                        readonly property real fromMinute: Math.max(root.startMinute, modelData.displayStartMin)

                        eventData: modelData
                        rawHeight: (modelData.displayEndMin - card.fromMinute) / 60 * root.hourHeight - 2
                        timeRangeText: `${root.timeText(modelData.displayStartMin)}–${root.timeText(modelData.displayEndMin)}`
                        isPast: root.isPastDay
                        inlineWhenTight: true
                        clickable: false

                        x: track.width / card.columns * (modelData.column || 0)
                        y: root.yFor(card.fromMinute) + 1
                        width: track.width / card.columns - (card.columns > 1 ? 3 : 0)
                        height: Math.max(root.minCardHeight, rawHeight)
                    }
                }
            }

            // Current-time gutter readout & leading dot above cards
            Item {
                visible: root.isToday
                z: 20
                y: root.yFor(root.nowMinute)
                width: timeline.width
                StyledText {
                    anchors.verticalCenter: parent.top
                    width: timeline.gutter - 6
                    horizontalAlignment: Text.AlignRight
                    text: root.timeText(root.nowMinute)
                    font.family: Appearance.font.family.numbers
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    font.weight: Font.Bold
                    color: Appearance.colors.colPrimary
                }
                Rectangle {
                    x: timeline.gutter + 0.5
                    y: -3.5
                    width: 7
                    height: 7
                    radius: 3.5
                    color: Appearance.colors.colPrimary
                }
            }
        }
    }
}
