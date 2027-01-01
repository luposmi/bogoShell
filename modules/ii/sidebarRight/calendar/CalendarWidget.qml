import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "calendar_layout.js" as CalendarLayout
import QtQuick
import QtQuick.Layouts

Item {
    id: root
    property int monthShift: 0
    property var viewingDate: CalendarLayout.getDateInXMonthsTime(monthShift)
    property var calendarLayout: CalendarLayout.getCalendarLayout(viewingDate, monthShift === 0)
    readonly property var visibleRows: calendarLayout.filter(row => row.some(cell => cell.today !== -1))
    readonly property int dayCellHeight: visibleRows.length > 5 ? 32 : 38
    signal daySelected(date selectedDate)
    signal weekSelected(date referenceDate)
    // Room above the month, given by the sidebar when the notifications leave some: the rest of today goes there
    property real extraHeight: 0
    property real monthHeight: height // Without the extra room
    property real railWidth: 0 // The tabs beside the month; the extra room goes over them
    readonly property real wantedExtraHeight: today.wantedHeight
    implicitHeight: calendarColumn.implicitHeight + 16

    Component.onCompleted: {
        // Pre-warm Calendar singleton so events are cached before a day is clicked.
        void Calendar.revision;
    }

    function handleKey(event) {
        // As in the rest of the sidebar: Ctrl+C the day, Shift+C the week
        if (event.key === Qt.Key_C && event.modifiers === Qt.ControlModifier) {
            root.daySelected(new Date());
            return true;
        }
        if (event.key === Qt.Key_C && event.modifiers === Qt.ShiftModifier) {
            root.weekSelected(new Date());
            return true;
        }
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return false;
        if (event.key === Qt.Key_PageDown || event.key === Qt.Key_Right || event.key === Qt.Key_L) {
            monthShift++;
            return true;
        }
        if (event.key === Qt.Key_PageUp || event.key === Qt.Key_Left || event.key === Qt.Key_H) {
            monthShift--;
            return true;
        }
        if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
            today.scrollBy(60);
            return true;
        }
        if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
            today.scrollBy(-60);
            return true;
        }
        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.daySelected(new Date());
            return true;
        }
        return false;
    }

    Keys.onPressed: (event) => {
        if ((event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp)
            && event.modifiers === Qt.NoModifier) {
            if (event.key === Qt.Key_PageDown) {
                monthShift++;
            } else if (event.key === Qt.Key_PageUp) {
                monthShift--;
            }
            event.accepted = true;
        }
    }
    MouseArea {
        // Today can pass wheel events through when its timeline reaches either end.
        anchors.fill: monthArea
        onWheel: (event) => {
            if (event.angleDelta.y > 0) {
                monthShift--;
            } else if (event.angleDelta.y < 0) {
                monthShift++;
            }
        }
    }

    // It has its final height at once; the growing sidebar section uncovers it from below
    Item {
        anchors {
            left: parent.left
            leftMargin: -root.railWidth
            right: parent.right
            rightMargin: -8
            top: parent.top
            bottom: monthArea.top
        }
        clip: true
        visible: root.extraHeight > 0
        CalendarToday {
            id: today
            anchors {
                left: parent.left
                right: parent.right
                rightMargin: 8
                bottom: parent.bottom
            }
            height: root.extraHeight
            onOpenDay: root.daySelected(new Date())
        }
        Rectangle {
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
            }
            height: 1
            color: Appearance.colors.colOutlineVariant
        }
    }

    Item { // The month keeps its place at the bottom
        id: monthArea
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
        }
        height: Math.min(parent.height, root.monthHeight)
    }

    ColumnLayout {
        id: calendarColumn
        anchors {
            left: parent.left
            right: parent.right
            verticalCenter: monthArea.verticalCenter
            leftMargin: 4
            rightMargin: 4
        }
        spacing: 5

        // Calendar header
        RowLayout {
            Layout.fillWidth: true
            spacing: 5
            CalendarHeaderButton {
                clip: true
                buttonText: `${monthShift != 0 ? "• " : ""}${viewingDate.toLocaleDateString(Qt.locale(), "MMMM yyyy")}`
                tooltipText: (monthShift === 0)
                    ? Translation.tr("Open week view")
                    : Translation.tr("Open week view (Right-click: current month)")
                downAction: () => {
                    root.weekSelected(monthShift === 0 ? new Date() : viewingDate);
                }
                altAction: () => {
                    monthShift = 0;
                }
            }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: false
            }
            CalendarHeaderButton {
                forceCircle: true
                downAction: () => {
                    monthShift--;
                }
                contentItem: MaterialSymbol {
                    text: "chevron_left"
                    iconSize: Appearance.font.pixelSize.larger
                    horizontalAlignment: Text.AlignHCenter
                    color: Appearance.colors.colOnLayer1
                }
            }
            CalendarHeaderButton {
                forceCircle: true
                downAction: () => {
                    monthShift++;
                }
                contentItem: MaterialSymbol {
                    text: "chevron_right"
                    iconSize: Appearance.font.pixelSize.larger
                    horizontalAlignment: Text.AlignHCenter
                    color: Appearance.colors.colOnLayer1
                }
            }
        }

        // Week days row
        RowLayout {
            id: weekDaysRow
            Layout.fillWidth: true
            Layout.fillHeight: false
            spacing: 4
            Repeater {
                model: CalendarLayout.weekDays
                delegate: CalendarDayButton {
                    implicitHeight: 26
                    day: Translation.tr(modelData.day)
                    isToday: -1
                    bold: true
                    quietColor: Appearance.colors.colSubtext
                    enabled: false
                    opacity: 1 // Only a heading, not a switched-off button
                }
            }
        }

        // Real week rows (hide 6th row when it contains only next-month days)
        Repeater {
            id: calendarRows
            model: root.visibleRows
            delegate: RowLayout {
                id: weekRow
                required property var modelData
                Layout.fillWidth: true
                Layout.fillHeight: false
                spacing: 4
                Repeater {
                    model: weekRow.modelData
                    delegate: CalendarDayButton {
                        required property var modelData
                        implicitHeight: root.dayCellHeight
                        day: modelData.day
                        isToday: modelData.today
                        cellDate: modelData.date
                        onDayClicked: clickedDate => root.daySelected(clickedDate)
                    }
                }
            }
        }
    }
}
