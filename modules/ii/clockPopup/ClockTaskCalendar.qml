pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

/**
 * Weeks to scroll through, with the tasks as dots in their projects' colours. They show the date of the task under the
 * cursor. While the keyboard is here, its cursor goes from one day with a task to the next and never enters the first
 * and last row: the weeks scroll instead.
 */
Rectangle {
    id: root
    property var entries: [] // { date, color }, the most important first
    property bool filtered: false // Only days with an entry stay lit
    property var selectedDate: null
    property bool selectedQuiet: false
    property bool hasKeyboard: false // The selected day is then the cursor
    property var targetDate: null // A date being typed, or where a task was pushed to
    property color targetColor: Appearance.colors.colPrimary
    readonly property var shownDate: root.targetDate || root.selectedDate
    signal dayClicked(date day)
    signal cursorMoved(date day) // By a month

    readonly property int weeks: 8 // Always shown; leading empty rows are trimmed above the first task or current week
    readonly property int rowStep: 29
    property bool userScrolled: false
    property date firstDay: root.trimmedView(Taskwarrior.now)
    readonly property date lastDay: root.addDays(root.firstDay, root.weeks * 7 - 1)
    readonly property date month: root.firstOfMonth(root.hasKeyboard && root.selectedDate ? root.selectedDate : root.addDays(root.firstDay, 6))
    readonly property var taskDays: Array.from(new Set(root.entries.map(entry => TaskText.day(entry.date).getTime()))).sort((a, b) => a - b)
    property real shift: 0 // While the weeks move
    property real wheelRest: 0
    readonly property var dots: {
        const days = {};
        for (const entry of root.entries) {
            const key = root.dayKey(entry.date);
            if (!days[key])
                days[key] = [];
            if (days[key].length < 3)
                days[key].push(entry.color);
        }
        return days;
    }
    // The nearest matches outside the shown weeks
    readonly property var earlier: root.nearest(-1)
    readonly property var later: root.nearest(1)

    implicitHeight: column.implicitHeight + 18
    radius: Appearance.rounding.small
    color: Appearance.colors.colMenuSection
    border.width: root.hasKeyboard ? 2 : 0
    border.color: Appearance.colors.colPrimary

    function addDays(date, days) { return new Date(date.getFullYear(), date.getMonth(), date.getDate() + days); }
    function column(date) { return (date.getDay() + 6) % 7; }
    function weekOf(date) { return root.addDays(date, -root.column(date)); }
    function monthView(date) { return root.addDays(root.weekOf(root.firstOfMonth(date)), -7); }
    function firstOfMonth(date) { return new Date(date.getFullYear(), date.getMonth(), 1); }
    function weekHasTask(weekStart) {
        const from = weekStart.getTime();
        const to = root.addDays(weekStart, 7).getTime();
        return root.taskDays.some(day => day >= from && day < to);
    }
    // Trim leading empty rows up to the first week containing a task or the stop week, keeping `weeks` rows
    function trimmedView(date) {
        let start = root.monthView(date);
        const now = Taskwarrior.now;
        const currentWeek = root.weekOf(now);
        const dateWeek = root.weekOf(date);
        const sameMonth = date.getFullYear() === now.getFullYear() && date.getMonth() === now.getMonth();
        const stop = sameMonth && dateWeek >= currentWeek ? currentWeek : dateWeek;
        while (start < stop && !root.weekHasTask(start))
            start = root.addDays(start, 7);
        return start;
    }
    function defaultFirstDay() {
        const base = root.trimmedView(Taskwarrior.now);
        const target = root.shownDate ? TaskText.day(root.shownDate) : null;
        if (target && (target < base || target > root.addDays(base, root.weeks * 7 - 1)))
            return root.trimmedView(target);
        return base;
    }
    function resetView() {
        root.userScrolled = false;
        root.firstDay = root.defaultFirstDay();
    }
    function dayKey(date) { return date.getFullYear() + "-" + date.getMonth() + "-" + date.getDate(); }
    function sameDay(a, b) { return Boolean(a) && Boolean(b) && root.dayKey(a) === root.dayKey(b); }

    function nearest(direction) {
        if (!root.filtered)
            return null;
        let found = null;
        for (const entry of root.entries) {
            const outside = direction < 0 ? entry.date < root.firstDay : TaskText.day(entry.date) > root.lastDay;
            if (outside && (!found || (direction < 0 ? entry.date > found : entry.date < found)))
                found = entry.date;
        }
        return found;
    }

    // The nearest day with a task before or after a day, or null
    function nextDay(date, direction) {
        const from = TaskText.day(date).getTime();
        const day = direction > 0 ? root.taskDays.find(day => day > from) : root.taskDays.filter(day => day < from).pop();
        return day === undefined ? null : new Date(day);
    }

    function closestDay(days, date) {
        return days.length > 0 ? new Date(days.reduce((best, day) => Math.abs(day - date) < Math.abs(best - date) ? day : best)) : null;
    }

    // In the next week that has a task, the day closest to a column
    function nextWeek(date, column, direction) {
        const week = root.weekOf(date);
        const day = root.nextDay(direction > 0 ? root.addDays(week, 6) : week, direction);
        if (!day)
            return null;
        const first = root.weekOf(day);
        return root.closestDay(root.taskDays.filter(day => day >= first.getTime() && day < root.addDays(first, 7).getTime()), root.addDays(first, column));
    }

    // The day with a task that is closest to a month away
    function nextMonth(date, direction) {
        const days = new Date(date.getFullYear(), date.getMonth() + direction + 1, 0).getDate();
        const target = new Date(date.getFullYear(), date.getMonth() + direction, Math.min(date.getDate(), days));
        const from = TaskText.day(date).getTime();
        return root.closestDay(root.taskDays.filter(day => direction > 0 ? day > from : day < from), target);
    }

    function showFrom(day) {
        const moved = Math.round((day - root.firstDay) / 604800000);
        if (moved === 0)
            return;
        const start = Math.max(-root.rowStep, Math.min(root.rowStep, root.shift + moved * root.rowStep));
        root.firstDay = day;
        scrolling.stop();
        root.shift = start;
        scrolling.start();
    }
    NumberAnimation { id: scrolling; target: root; property: "shift"; to: 0; duration: 140; easing.type: Easing.OutCubic }

    function showMonth(direction) {
        if (root.hasKeyboard) {
            const day = root.nextMonth(root.selectedDate, direction);
            if (day)
                root.cursorMoved(day);
            return;
        }
        root.userScrolled = true;
        const match = direction < 0 ? root.earlier : root.later;
        root.showFrom(root.trimmedView(match || new Date(root.month.getFullYear(), root.month.getMonth() + direction, 1)));
    }

    // Without the keyboard, a day that is in view already moves nothing
    function follow() {
        const day = TaskText.day(root.shownDate || Taskwarrior.now);
        if (!root.hasKeyboard) {
            if (day < root.firstDay || day > root.lastDay)
                root.showFrom(root.trimmedView(day));
        } else if (day < root.addDays(root.firstDay, 7)) {
            root.showFrom(root.addDays(root.weekOf(day), -7));
        } else if (day >= root.addDays(root.lastDay, -6)) {
            root.showFrom(root.addDays(root.weekOf(day), -7 * (root.weeks - 2)));
        }
    }
    onTaskDaysChanged: {
        if (!root.hasKeyboard && !root.userScrolled) {
            const target = root.defaultFirstDay();
            if (target.getTime() !== root.firstDay.getTime())
                root.firstDay = target;
        }
    }
    onHasKeyboardChanged: root.follow()
    onShownDateChanged: root.follow()

    component Arrow: Rectangle {
        id: arrow
        property int direction: 1
        readonly property var match: arrow.direction < 0 ? root.earlier : root.later
        implicitWidth: arrowRow.implicitWidth + 6
        implicitHeight: 24
        radius: Appearance.rounding.verysmall
        color: arrowMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
        Row {
            id: arrowRow
            anchors.centerIn: parent
            layoutDirection: arrow.direction < 0 ? Qt.LeftToRight : Qt.RightToLeft
            spacing: 2
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                visible: Boolean(arrow.match)
                text: arrow.match ? Qt.formatDate(arrow.match, "d MMM") : ""
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colPrimary
            }
            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: arrow.direction < 0 ? "chevron_left" : "chevron_right"
                iconSize: 18
                color: arrow.match ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
            }
        }
        MouseArea {
            id: arrowMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.showMonth(arrow.direction)
        }
    }

    MouseArea {
        anchors.fill: parent
        onWheel: event => {
            root.wheelRest -= event.angleDelta.y;
            const moved = Math.trunc(root.wheelRest / 120);
            root.wheelRest -= moved * 120;
            if (moved !== 0) {
                root.userScrolled = true;
                root.showFrom(root.addDays(root.firstDay, moved * 7));
            }
        }
    }

    ColumnLayout {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 9; leftMargin: 11; rightMargin: 11 }
        spacing: 2

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            spacing: 2
            StyledText {
                Layout.fillWidth: true
                text: Qt.formatDate(root.month, "MMMM yyyy")
                font.weight: Font.Bold
                color: Appearance.colors.colOnLayer0
            }
            Arrow { direction: -1 }
            Arrow { direction: 1 }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 0
            Repeater {
                model: 7
                delegate: StyledText {
                    required property int index
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 20
                    text: Translation.tr(["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"][index])
                    horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.Bold
                    color: Appearance.colors.colSubtext
                }
            }
        }

        Item {
            id: weekArea
            Layout.fillWidth: true
            Layout.preferredHeight: root.weeks * root.rowStep - 1
            clip: true
            Repeater {
                model: (root.weeks + 2) * 7 // A row more on either side, to scroll in
                delegate: Item {
                    id: cell
                    required property int index
                    readonly property date date: root.addDays(root.firstDay, cell.index - 7)
                    readonly property var cellDots: root.dots[root.dayKey(cell.date)] || []
                    readonly property bool isTarget: root.sameDay(cell.date, root.targetDate)
                    readonly property bool isSelected: !cell.isTarget && root.sameDay(cell.date, root.selectedDate)
                    readonly property bool isCursor: cell.isSelected && root.hasKeyboard
                    readonly property bool isToday: root.sameDay(cell.date, Taskwarrior.now)
                    readonly property bool isOff: root.filtered && cell.cellDots.length === 0 && !cell.isTarget && !cell.isCursor
                    x: (cell.index % 7) * width
                    y: Math.floor(cell.index / 7 - 1) * root.rowStep + root.shift
                    width: weekArea.width / 7
                    height: 28

                    Rectangle {
                        anchors.centerIn: parent
                        width: 30
                        height: 28
                        radius: Appearance.rounding.verysmall
                        readonly property color accent: cell.isTarget ? root.targetColor : Appearance.colors.colPrimary
                        color: cell.isCursor ? accent
                            : cell.isTarget || (cell.isSelected && !root.selectedQuiet) ? ColorUtils.transparentize(accent, 0.75)
                            : cell.isSelected ? ColorUtils.transparentize(Appearance.colors.colSubtext, 0.84)
                            : dayMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
                        border.width: cell.isTarget || (cell.isSelected && !root.selectedQuiet) ? 1 : 0
                        border.color: accent
                    }
                    StyledText {
                        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 3 }
                        text: cell.date.getDate()
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        font.weight: cell.isTarget || cell.isSelected || cell.isToday || (root.filtered && !cell.isOff) ? Font.Bold : Font.Normal
                        color: cell.isCursor ? Appearance.colors.colOnPrimary
                            : cell.isTarget ? root.targetColor
                            : cell.isToday ? Appearance.colors.colPrimary
                            : cell.isSelected || cell.date.getMonth() === root.month.getMonth() || (root.filtered && !cell.isOff) ? Appearance.colors.colOnLayer0
                            : Appearance.colors.colSubtextDim
                        opacity: cell.isOff ? 0.45 : 1
                    }
                    Row {
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 3 }
                        spacing: 2
                        Repeater {
                            model: cell.cellDots
                            delegate: Rectangle {
                                required property color modelData
                                width: 4
                                height: 4
                                radius: 2
                                color: cell.isCursor ? Appearance.colors.colOnPrimary : modelData
                            }
                        }
                    }
                    MouseArea {
                        id: dayMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.dayClicked(cell.date)
                    }
                }
            }
        }
    }
}
