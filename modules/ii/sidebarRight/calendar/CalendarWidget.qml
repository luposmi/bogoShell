import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "calendar_layout.js" as CalendarLayout
import QtQuick
import QtQuick.Layouts

Item {
    id: root
    property int monthShift: 0
    property bool sectionFocused: false
    property date selectedDate: Calendar.addDays(new Date(), 0)
    property var viewingDate: CalendarLayout.getDateInXMonthsTime(monthShift)
    property var calendarLayout: CalendarLayout.getCalendarLayout(viewingDate, monthShift === 0)
    readonly property var visibleRows: calendarLayout.filter(row => row.some(cell => cell.today !== -1))
    readonly property int dayCellHeight: visibleRows.length > 5 ? 34 : 38
    signal daySelected(date selectedDate)
    signal weekSelected(date referenceDate)
    // Room above the month, given by the sidebar when the notifications leave some: the rest of today goes there
    property real extraHeight: 0
    property real monthHeight: height // Without the extra room
    property real railWidth: 0 // The tabs beside the month; the extra room goes over them
    readonly property real wantedExtraHeight: today.wantedHeight
    readonly property bool fillSpareHeight: root.sectionFocused && Calendar.hasConfiguredCalendars
    implicitHeight: calendarColumn.implicitHeight + 16

    Component.onCompleted: {
        // Pre-warm Calendar singleton so events are cached before a day is clicked.
        void Calendar.revision;
    }

    function monthDiffFromToday(date) {
        const now = new Date();
        return (date.getFullYear() - now.getFullYear()) * 12 + (date.getMonth() - now.getMonth());
    }

    function moveDay(delta) {
        const next = Calendar.addDays(root.selectedDate, delta);
        root.selectedDate = next;
        root.monthShift = root.monthDiffFromToday(next);
        Calendar.ensureDateInRange(next);
    }

    function shiftMonth(delta) {
        const nextShift = root.monthShift + delta;
        root.monthShift = nextShift;
        const targetMonthDate = CalendarLayout.getDateInXMonthsTime(nextShift);
        const daysInMonth = new Date(targetMonthDate.getFullYear(), targetMonthDate.getMonth() + 1, 0).getDate();
        const next = nextShift === 0
            ? Calendar.addDays(new Date(), 0)
            : new Date(targetMonthDate.getFullYear(), targetMonthDate.getMonth(), Math.min(root.selectedDate.getDate(), daysInMonth));
        root.selectedDate = next;
        Calendar.ensureDateInRange(next);
    }

    function exitFocusMode() {
        root.monthShift = 0;
        root.selectedDate = Calendar.addDays(new Date(), 0);
    }

    function handleKey(event) {
        // As in the rest of the sidebar: Ctrl+C the day, Shift+C the week
        if (event.key === Qt.Key_C && event.modifiers === Qt.ControlModifier) {
            root.daySelected(root.selectedDate);
            return true;
        }
        if (event.key === Qt.Key_C && event.modifiers === Qt.ShiftModifier) {
            root.weekSelected(root.selectedDate);
            return true;
        }
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return false;

        const shifted = Boolean(event.modifiers & Qt.ShiftModifier);
        if (event.key === Qt.Key_PageDown || (shifted && (event.key === Qt.Key_Right || event.key === Qt.Key_L))) {
            root.shiftMonth(1);
            return true;
        }
        if (event.key === Qt.Key_PageUp || (shifted && (event.key === Qt.Key_Left || event.key === Qt.Key_H))) {
            root.shiftMonth(-1);
            return true;
        }
        if (shifted && (event.key === Qt.Key_Down || event.key === Qt.Key_J)) {
            today.scrollBy(60);
            return true;
        }
        if (shifted && (event.key === Qt.Key_Up || event.key === Qt.Key_K)) {
            today.scrollBy(-60);
            return true;
        }
        if (shifted)
            return false;

        if (event.key === Qt.Key_Right || event.key === Qt.Key_L) {
            root.moveDay(1);
            return true;
        }
        if (event.key === Qt.Key_Left || event.key === Qt.Key_H) {
            root.moveDay(-1);
            return true;
        }
        if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
            root.moveDay(7);
            return true;
        }
        if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
            root.moveDay(-7);
            return true;
        }
        if (event.key === Qt.Key_T) {
            root.monthShift = 0;
            root.selectedDate = Calendar.addDays(new Date(), 0);
            return true;
        }
        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.daySelected(root.selectedDate);
            return true;
        }
        return false;
    }

    Keys.onPressed: (event) => {
        if ((event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp)
            && event.modifiers === Qt.NoModifier) {
            root.shiftMonth(event.key === Qt.Key_PageDown ? 1 : -1);
            event.accepted = true;
        }
    }
    MouseArea {
        // Today can pass wheel events through when its timeline reaches either end.
        anchors.fill: monthArea
        onWheel: (event) => {
            if (event.angleDelta.y > 0) {
                root.shiftMonth(-1);
            } else if (event.angleDelta.y < 0) {
                root.shiftMonth(1);
            }
        }
    }

    // Rides smoothly with the growing/shrinking sidebar section from its top edge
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
        visible: height > 1
        CalendarToday {
            id: today
            anchors {
                left: parent.left
                right: parent.right
                rightMargin: 8
                top: parent.top
                bottom: parent.bottom
            }
            displayDate: root.selectedDate
            onOpenDay: root.daySelected(root.selectedDate)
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

        // Calendar header (matches ClockTaskCalendar's unboxed bold title + clean chevrons)
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            spacing: 2
            Rectangle {
                id: monthTitleButton
                implicitWidth: monthTitleText.implicitWidth + 10
                implicitHeight: 26
                radius: Appearance.rounding.verysmall
                color: monthTitleMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"

                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }

                StyledText {
                    id: monthTitleText
                    anchors.centerIn: parent
                    text: `${monthShift != 0 ? "• " : ""}${viewingDate.toLocaleDateString(Qt.locale(), "MMMM yyyy")}`
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnLayer0
                }
                MouseArea {
                    id: monthTitleMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton) {
                            root.monthShift = 0;
                            root.selectedDate = Calendar.addDays(new Date(), 0);
                        } else {
                            root.weekSelected(root.selectedDate);
                        }
                    }
                }
                StyledToolTip {
                    extraVisibleCondition: monthTitleMouse.containsMouse
                    text: (monthShift === 0)
                        ? Translation.tr("Open week view")
                        : Translation.tr("Open week view (Right-click: current month)")
                }
            }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: false
            }
            Rectangle {
                implicitWidth: 26
                implicitHeight: 26
                radius: Appearance.rounding.verysmall
                color: prevMonthMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "chevron_left"
                    iconSize: 18
                    color: prevMonthMouse.containsMouse ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext
                }
                MouseArea {
                    id: prevMonthMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.shiftMonth(-1)
                }
            }
            Rectangle {
                implicitWidth: 26
                implicitHeight: 26
                radius: Appearance.rounding.verysmall
                color: nextMonthMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "chevron_right"
                    iconSize: 18
                    color: nextMonthMouse.containsMouse ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext
                }
                MouseArea {
                    id: nextMonthMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.shiftMonth(1)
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
                delegate: StyledText {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 20
                    text: Translation.tr(modelData.day)
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.Bold
                    color: Appearance.colors.colSubtext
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
                        readonly property bool selectedCell: Boolean(modelData.date)
                            && Calendar.dateKey(modelData.date) === Calendar.dateKey(root.selectedDate)
                        implicitHeight: root.dayCellHeight
                        day: modelData.day
                        isToday: modelData.today
                        isSelected: selectedCell
                        isCursor: selectedCell && root.sectionFocused
                        cellDate: modelData.date
                        dots: {
                            void Calendar.revision;
                            return modelData.date
                                ? Calendar.calendarColorsForDate(modelData.date).slice(0, 4).map(c => Appearance.resolveColor(c, Appearance.colors.colPrimary))
                                : [];
                        }
                        onDayClicked: clickedDate => {
                            root.selectedDate = clickedDate;
                            root.daySelected(clickedDate);
                        }
                    }
                }
            }
        }
    }
}
