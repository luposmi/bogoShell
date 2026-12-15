pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "calendar_inspect.js" as Inspect
import "calendar_goto.js" as Goto

/**
 * Reusable 08:00–24:00 Day / Week calendar timeline backed by `services/Calendar.qml`.
 * - Fixed 16-hour viewport (08:00–24:00) on normal days with scrolling disabled.
 * - Automatically expands upward (keeping hourHeight fixed) and enables 1.5x scrolling
 *   when any visible day has an appointment before 08:00.
 * - Supports Week mode starting Monday: shows Mon–Fri unless Saturday or Sunday
 *   has calendar events or visible due tasks, in which case it shows Mon–Sun.
 * - Inspect mode (`toggleInspect`): select appointments and due tasks of the selected day,
 *   move with `inspectMove`, and show their details over the calendar.
 */
Item {
    id: root

    property date selectedDate: new Date()
    property bool showBackButton: false
    property bool showWeekToggle: false
    property bool weekMode: false
    property bool showDueTasks: false
    property int defaultStartHour: 8
    property int endHour: 24
    readonly property int visibleWindowHours: Math.max(1, endHour - defaultStartHour)
    property real timelineTopPadding: 10
    property real timelineBottomPadding: 10
    property real timeGutterWidth: 44

    signal backRequested()
    signal dateSelected(date newDate)

    property date nowDate: new Date()
    readonly property string selectedDateKey: Calendar.dateKey(selectedDate)
    readonly property string todayDateKey: Calendar.dateKey(nowDate)
    readonly property bool isToday: selectedDateKey === todayDateKey

    readonly property date weekStartDate: {
        const d = root.selectedDate;
        const offset = (d.getDay() + 6) % 7; // Monday = 0 .. Sunday = 6
        return Calendar.addDays(d, -offset);
    }

    function toggleDueTasks() {
        root.showDueTasks = !root.showDueTasks;
    }

    // Inspect mode: the inspected day is always the selected day; `inspectPos` remembers
    // the vertical position so moving across days lands on the item at the same height.
    property bool inspectMode: false

    // Shortcut hints ("?" in the sidebar): the keys that work right now
    property bool showShortcutHints: false
    readonly property var shortcutHints: root.gotoMode ? [
        { keys: ["0-9"], label: Translation.tr("Month and day (MMDD, or MDD for months 2-9)") },
        { keys: ["↵"], label: Translation.tr("After 1-2 digits: next day with that number") },
        { keys: ["T"], label: Translation.tr("Today") },
        { keys: ["⌫"], label: Translation.tr("Delete digit") },
        { keys: ["Esc"], label: Translation.tr("Cancel") },
    ] : root.inspectMode ? [
        { keys: ["J", "K"], label: Translation.tr("Previous / next item") },
        { keys: ["H", "L"], label: root.weekMode ? Translation.tr("Day left / right") : Translation.tr("Previous / next day") },
        { keys: ["⇧J", "⇧K"], label: Translation.tr("Scroll details") },
        { keys: ["S", "Esc"], label: Translation.tr("Stop inspecting") },
        { keys: ["G"], label: Translation.tr("Go to day") },
    ] : [
        { keys: ["H", "L"], label: root.weekMode ? Translation.tr("Previous / next week") : Translation.tr("Previous / next day") },
        { keys: ["S"], label: Translation.tr("Inspect appointments") },
        { keys: ["G"], label: Translation.tr("Go to day (MMDD)") },
        { keys: ["T"], label: root.showDueTasks ? Translation.tr("Hide due tasks") : Translation.tr("Show due tasks") },
        { keys: ["Esc"], label: Translation.tr("Close calendar") },
    ]
    property string inspectKey: ""
    property real inspectPos: root.defaultStartHour * 60
    readonly property var inspectItems: root.inspectMode
        ? Inspect.dayItems(Calendar.eventsForDate(root.selectedDate), root.dueTasksByDay[root.selectedDateKey] ?? [])
        : []
    readonly property var inspectedItem: {
        const index = Inspect.indexOfKey(root.inspectItems, root.inspectKey);
        return index === -1 ? null : root.inspectItems[index];
    }
    readonly property int inspectedDayIndex: Math.max(0, root.visibleDays.findIndex(day => day.dateKey === root.selectedDateKey))

    function isInspected(key, dateKey) {
        return root.inspectMode && root.inspectKey === key && dateKey === root.selectedDateKey;
    }

    function selectInspectKey(key) {
        root.inspectKey = key;
        const index = Inspect.indexOfKey(root.inspectItems, key);
        if (index !== -1)
            root.inspectPos = root.inspectItems[index].pos;
        Qt.callLater(() => { if (root) root.scrollInspectedIntoView(); });
    }

    function toggleInspect() {
        if (root.inspectMode) {
            root.exitInspect();
            return;
        }
        root.inspectMode = true;
        const now = new Date();
        const nowMin = root.isToday ? now.getHours() * 60 + now.getMinutes() : -1;
        root.selectInspectKey(Inspect.initialKey(root.inspectItems, nowMin));
    }

    function exitInspect() {
        root.inspectMode = false;
        root.inspectKey = "";
    }

    // Click on a card: inspect it directly.
    function inspectAt(date, key) {
        if (Calendar.dateKey(date) !== root.selectedDateKey) {
            root.selectedDate = date;
            root.dateSelected(date);
        }
        root.inspectMode = true;
        root.selectInspectKey(key);
    }

    function selectDay(date) {
        root.selectedDate = date;
        root.dateSelected(date);
    }

    function inspectMove(dx, dy) {
        if (!root.inspectMode)
            return;
        if (dy !== 0) {
            root.selectInspectKey(Inspect.moveVertical(root.inspectItems, root.inspectKey, dy));
            return;
        }
        if (!root.weekMode) {
            root.shiftPeriod(dx);
            return;
        }
        const next = root.inspectedDayIndex + dx;
        if (next >= 0 && next < root.visibleDays.length) {
            root.selectDay(root.visibleDays[next].date);
            return;
        }
        // Past the edge of the week: continue at the facing edge of the neighbouring week
        root.shiftPeriod(dx);
        const days = root.visibleDays;
        root.selectDay((dx < 0 ? days[days.length - 1] : days[0]).date);
    }

    function scrollInspectedDetails(direction) {
        inspectDetails.scrollBy(direction);
    }

    function scrollInspectedIntoView() {
        const item = root.inspectedItem;
        if (!item || item.kind !== "event" || !root.scrollable)
            return;
        const top = root.timelineTopPadding + ((item.data.displayStartMin - root.startHour * 60) / 60) * root.hourHeight;
        const bottom = root.timelineTopPadding + ((item.data.displayEndMin - root.startHour * 60) / 60) * root.hourHeight;
        const maxY = Math.max(0, timelineFlickable.contentHeight - timelineFlickable.height);
        if (top < timelineFlickable.contentY)
            timelineFlickable.contentY = Math.max(0, top - 8);
        else if (Math.min(bottom, top + timelineFlickable.height - 16) > timelineFlickable.contentY + timelineFlickable.height)
            timelineFlickable.contentY = Math.min(maxY, Math.min(bottom, top + timelineFlickable.height - 16) - timelineFlickable.height + 8);
    }

    // Keep a valid selection when the day, the due tasks or the synced events change
    onInspectItemsChanged: {
        if (!root.inspectMode)
            return;
        const key = Inspect.resolveKey(root.inspectItems, root.inspectKey, root.inspectPos);
        if (key !== root.inspectKey) {
            root.inspectKey = key;
            Qt.callLater(() => { if (root) root.scrollInspectedIntoView(); });
        }
    }

    readonly property var dueTasksByDay: {
        const byDay = {};
        if (!root.showDueTasks)
            return byDay;
        for (const task of Taskwarrior.tasks) {
            if (!task?.uuid || (task.status && task.status !== "pending"))
                continue;
            const key = Calendar.dateKey(Taskwarrior.parseTaskDate(task.due));
            if (!key)
                continue;
            if (!byDay[key])
                byDay[key] = [];
            byDay[key].push(task);
        }
        for (const tasks of Object.values(byDay))
            tasks.sort((a, b) => Taskwarrior.dueMs(a) - Taskwarrior.dueMs(b) || Taskwarrior.compareTasks(a, b));
        return byDay;
    }

    readonly property bool hasWeekendItems: {
        void Calendar.revision;
        for (const offset of [5, 6]) {
            const date = Calendar.addDays(root.weekStartDate, offset);
            const events = Calendar.eventsForDate(date);
            if (events.allDay.length || events.timed.length || root.dueTasksByDay[Calendar.dateKey(date)]?.length)
                return true;
        }
        return false;
    }

    // Once a 7-day week has been viewed during this Week-view session, keep 7 columns
    // until Week view is closed so stepping across weeks never causes layout jumps.
    property bool stickySevenDayWeek: false
    readonly property bool showSevenDays: root.weekMode && (root.hasWeekendItems || root.stickySevenDayWeek)
    readonly property int visibleDayCount: root.weekMode ? (root.showSevenDays ? 7 : 5) : 1

    function syncStickyWeekLayout() {
        if (!root.weekMode) {
            root.stickySevenDayWeek = false;
            return;
        }
        if (root.hasWeekendItems)
            root.stickySevenDayWeek = true;
    }

    readonly property var visibleDays: {
        void Calendar.revision;
        const days = [];
        if (!root.weekMode) {
            const d = new Date(root.selectedDate.getFullYear(), root.selectedDate.getMonth(), root.selectedDate.getDate());
            const key = Calendar.dateKey(d);
            days.push({
                date: d,
                dateKey: key,
                isToday: key === root.todayDateKey,
                isSelected: true,
                events: Calendar.eventsForDate(d)
            });
            return days;
        }
        const count = root.visibleDayCount;
        for (let i = 0; i < count; i++) {
            const d = Calendar.addDays(root.weekStartDate, i);
            const key = Calendar.dateKey(d);
            days.push({
                date: d,
                dateKey: key,
                isToday: key === root.todayDateKey,
                isSelected: key === root.selectedDateKey,
                events: Calendar.eventsForDate(d)
            });
        }
        return days;
    }

    readonly property bool todayInVisibleRange: {
        for (let i = 0; i < root.visibleDays.length; i++) {
            if (root.visibleDays[i].isToday)
                return true;
        }
        return false;
    }

    readonly property bool anyAllDayEvents: {
        for (let i = 0; i < root.visibleDays.length; i++) {
            if ((root.visibleDays[i].events?.allDay?.length ?? 0) > 0)
                return true;
        }
        return false;
    }

    // Build connected multi-day spanning bars for Week view with greedy lane packing.
    readonly property var weekAllDayLayout: {
        if (!root.weekMode || root.visibleDays.length === 0)
            return { laneCount: 0, spans: [] };

        const days = root.visibleDays;
        const firstKey = days[0].dateKey;
        const lastKey = days[days.length - 1].dateKey;
        const colByKey = {};
        for (let i = 0; i < days.length; i++)
            colByKey[days[i].dateKey] = i;

        const seen = {};
        const spans = [];
        for (let i = 0; i < days.length; i++) {
            const list = days[i].events?.allDay ?? [];
            for (let j = 0; j < list.length; j++) {
                const ev = list[j];
                if (!ev || seen[ev.id])
                    continue;
                seen[ev.id] = true;

                const startDateStr = ev.startDate || firstKey;
                const endDateStr = ev.endDate || startDateStr;
                const continuesLeft = startDateStr < firstKey;
                const continuesRight = endDateStr > lastKey;
                const startCol = continuesLeft ? 0 : (colByKey[startDateStr] !== undefined ? colByKey[startDateStr] : i);
                const endCol = continuesRight ? (days.length - 1) : (colByKey[endDateStr] !== undefined ? colByKey[endDateStr] : startCol);

                let endLabel = "";
                if (continuesRight) {
                    const endDateObj = Calendar.parseDateKey(endDateStr);
                    if (!isNaN(endDateObj.getTime()))
                        endLabel = "→ " + endDateObj.toLocaleDateString(Qt.locale(), "MMM d");
                }

                spans.push({
                    event: ev,
                    startCol: startCol,
                    endCol: Math.max(startCol, endCol),
                    continuesLeft: continuesLeft,
                    continuesRight: continuesRight,
                    endLabel: endLabel,
                    lane: 0
                });
            }
        }

        spans.sort((a, b) => {
            if (a.startCol !== b.startCol)
                return a.startCol - b.startCol;
            const spanDiff = (b.endCol - b.startCol) - (a.endCol - a.startCol);
            if (spanDiff !== 0)
                return spanDiff;
            return String(a.event.title || "").localeCompare(String(b.event.title || ""));
        });

        const laneEndCols = [];
        for (let i = 0; i < spans.length; i++) {
            const sp = spans[i];
            let placed = -1;
            for (let l = 0; l < laneEndCols.length; l++) {
                if (laneEndCols[l] < sp.startCol) {
                    placed = l;
                    laneEndCols[l] = sp.endCol;
                    break;
                }
            }
            if (placed === -1) {
                placed = laneEndCols.length;
                laneEndCols.push(sp.endCol);
            }
            sp.lane = placed;
        }

        return {
            laneCount: laneEndCols.length,
            spans: spans
        };
    }

    readonly property int startHour: {
        let earliest = root.defaultStartHour;
        for (let d = 0; d < root.visibleDays.length; d++) {
            const timed = root.visibleDays[d].events?.timed ?? [];
            for (let i = 0; i < timed.length; i++) {
                const h = Math.floor((timed[i].displayStartMin || 0) / 60);
                if (h < earliest)
                    earliest = h;
            }
        }
        return Math.max(0, Math.min(root.defaultStartHour, earliest));
    }

    readonly property int totalHours: Math.max(root.visibleWindowHours, root.endHour - root.startHour)
    readonly property bool scrollable: root.totalHours > root.visibleWindowHours
    readonly property real hourHeight: timelineFlickable.height > 80
        ? (timelineFlickable.height - root.timelineTopPadding - root.timelineBottomPadding) / root.visibleWindowHours
        : 44

    function pad2(n) {
        return n < 10 ? ("0" + n) : String(n);
    }

    function formatTimeRange(ev) {
        if (!ev)
            return "";
        const s = new Date(ev.startMs);
        const e = new Date(ev.endMs);
        const startStr = ev.continuesBefore ? "00:00" : (pad2(s.getHours()) + ":" + pad2(s.getMinutes()));
        const endStr = ev.continuesAfter ? "24:00" : (pad2(e.getHours()) + ":" + pad2(e.getMinutes()));
        return startStr + " – " + endStr;
    }

    function headerTitleText() {
        if (!root.weekMode)
            return root.selectedDate.toLocaleDateString(Qt.locale(), "ddd, MMM d");
        const first = root.weekStartDate;
        const last = Calendar.addDays(first, root.visibleDayCount - 1);
        if (first.getMonth() === last.getMonth())
            return first.toLocaleDateString(Qt.locale(), "MMM d") + " – " + last.getDate();
        return first.toLocaleDateString(Qt.locale(), "MMM d") + " – " + last.toLocaleDateString(Qt.locale(), "MMM d");
    }

    function shiftPeriod(delta) {
        const step = root.weekMode ? (delta * 7) : delta;
        const next = Calendar.addDays(root.selectedDate, step);
        root.selectedDate = next;
        root.dateSelected(next);
    }

    function shiftDay(delta) {
        shiftPeriod(delta);
    }

    // G, then MMDD (or MDD for months 2-9): jump to that day within two months back and nine ahead
    property bool gotoMode: false
    property string gotoDigits: ""
    property string gotoError: ""
    function startGoto() {
        root.gotoMode = true;
        root.gotoDigits = "";
        root.gotoError = "";
    }
    function cancelGoto() {
        root.gotoMode = false;
        root.gotoDigits = "";
    }
    function gotoBackspace() {
        root.gotoDigits = root.gotoDigits.slice(0, -1);
    }
    // Enter/Space after one or two digits: the next day with that day of month
    function gotoConfirm() {
        const digits = root.gotoDigits;
        if (digits.length === 0 || digits.length > 2)
            return;
        root.cancelGoto();
        const date = Goto.nextDayOfMonth(digits, new Date());
        if (!date) {
            root.gotoError = Translation.tr("No such day: %1").arg(digits);
            gotoErrorTimer.restart();
            return;
        }
        root.selectedDate = date;
        root.dateSelected(date);
    }
    function gotoDigit(digit) {
        const digits = root.gotoDigits + digit;
        const result = Goto.parse(digits, new Date());
        if (!result.complete) {
            root.gotoDigits = digits;
            return;
        }
        root.cancelGoto();
        if (!result.date) {
            root.gotoError = Translation.tr("No such day: %1").arg(digits);
            gotoErrorTimer.restart();
            return;
        }
        root.selectedDate = result.date;
        root.dateSelected(result.date);
    }
    Timer {
        id: gotoErrorTimer
        interval: 2500
        onTriggered: root.gotoError = ""
    }

    function jumpToToday() {
        const today = new Date();
        root.selectedDate = new Date(today.getFullYear(), today.getMonth(), today.getDate());
        root.dateSelected(root.selectedDate);
    }

    function ensureVisibleRangeLoaded() {
        if (root.weekMode) {
            Calendar.ensureDateInRange(root.weekStartDate);
            Calendar.ensureDateInRange(Calendar.addDays(root.weekStartDate, 6));
        } else {
            Calendar.ensureDateInRange(root.selectedDate);
        }
    }

    function scrollToRelevantHour() {
        if (timelineFlickable.height <= 0)
            return;
        if (!root.scrollable) {
            timelineFlickable.contentY = 0;
            return;
        }
        const maxY = Math.max(0, timelineFlickable.contentHeight - timelineFlickable.height);
        timelineFlickable.contentY = Math.max(0, Math.min(maxY, 0));
    }

    onHasWeekendItemsChanged: {
        syncStickyWeekLayout();
    }

    onSelectedDateChanged: {
        ensureVisibleRangeLoaded();
        syncStickyWeekLayout();
        Qt.callLater(() => { if (root) root.scrollToRelevantHour(); });
    }

    onWeekModeChanged: {
        ensureVisibleRangeLoaded();
        syncStickyWeekLayout();
        Qt.callLater(() => { if (root) root.scrollToRelevantHour(); });
    }

    Component.onCompleted: {
        ensureVisibleRangeLoaded();
        syncStickyWeekLayout();
        Qt.callLater(() => { if (root) root.scrollToRelevantHour(); });
    }

    Timer {
        interval: 60000
        repeat: true
        running: root.visible
        onTriggered: root.nowDate = new Date()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        // Header bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            RippleButton {
                visible: root.showBackButton
                implicitWidth: 32
                implicitHeight: 32
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colMenuChromeOverlay
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colRipple: Appearance.colors.colLayer2Active
                onClicked: root.backRequested()
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "arrow_back"
                    iconSize: Appearance.font.pixelSize.larger
                    color: Appearance.colors.colOnLayer0
                }
                StyledToolTip {
                    text: Translation.tr("Back to calendar (Esc)")
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer0
                    text: root.headerTitleText()
                }
                Row { // Go to day: one underlined position per digit, grey M/D until it is typed
                    visible: root.gotoMode
                    spacing: 3
                    StyledText {
                        id: gotoLabel
                        rightPadding: 3
                        text: Translation.tr("Go to")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colPrimary
                    }
                    Repeater {
                        model: Goto.fields(root.gotoDigits)
                        delegate: Item {
                            required property var modelData
                            required property int index
                            readonly property bool current: index === root.gotoDigits.length
                            // On the baseline of "Go to" (the monospace font sits differently);
                            // the underscore hangs just below it
                            anchors.baseline: gotoLabel.baseline
                            baselineOffset: fieldText.baselineOffset
                            implicitWidth: fieldText.implicitWidth + 2
                            implicitHeight: fieldText.implicitHeight
                            StyledText {
                                id: fieldText
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: modelData.digit || modelData.placeholder
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                font.family: Appearance.font.family.monospace
                                color: modelData.digit ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext
                                opacity: modelData.digit ? 1 : 0.6
                            }
                            Rectangle { // Underscore; coloured where the next digit goes
                                y: fieldText.baselineOffset + 2
                                width: parent.width
                                height: parent.current ? 2 : 1
                                radius: height / 2
                                color: parent.current ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                opacity: parent.current ? 1 : 0.5
                            }
                        }
                    }
                }
                StyledText {
                    visible: !root.gotoMode && (root.gotoError !== "" || root.weekMode
                        || root.selectedDate.getFullYear() !== root.nowDate.getFullYear() || root.isToday)
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: root.gotoError !== "" ? Appearance.m3colors.m3error
                        : (!root.weekMode && root.isToday) ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                    text: root.gotoError !== "" ? root.gotoError
                        : root.weekMode
                        ? (root.showSevenDays ? Translation.tr("Mon – Sun") : Translation.tr("Mon – Fri"))
                        : (root.isToday ? Translation.tr("Today") : String(root.selectedDate.getFullYear()))
                }
            }

            RippleButton {
                visible: !root.todayInVisibleRange
                implicitHeight: 28
                implicitWidth: todayLabel.implicitWidth + 16
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colMenuChromeOverlay
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colRipple: Appearance.colors.colLayer2Active
                onClicked: root.jumpToToday()
                contentItem: StyledText {
                    id: todayLabel
                    anchors.centerIn: parent
                    text: root.weekMode ? Translation.tr("Current") : Translation.tr("Today")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colPrimary
                }
            }

            // Week / Day toggle button right next to Today
            RippleButton {
                visible: root.showWeekToggle
                implicitHeight: 28
                implicitWidth: weekToggleRow.implicitWidth + 16
                buttonRadius: Appearance.rounding.full
                toggled: root.weekMode
                colBackground: Appearance.colors.colMenuChromeOverlay
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colRipple: Appearance.colors.colLayer2Active
                colBackgroundToggled: Appearance.colors.colPrimaryContainer
                colBackgroundToggledHover: Appearance.colors.colPrimaryContainerHover
                colRippleToggled: Appearance.colors.colPrimaryContainerActive
                onClicked: root.weekMode = !root.weekMode
                contentItem: Row {
                    id: weekToggleRow
                    anchors.centerIn: parent
                    spacing: 4
                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.weekMode ? "calendar_view_day" : "calendar_view_week"
                        iconSize: 16
                        color: root.weekMode ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer1
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.weekMode ? Translation.tr("Day") : Translation.tr("Week")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: root.weekMode ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer0
                    }
                }
                StyledToolTip {
                    text: root.weekMode ? Translation.tr("Switch to day view") : Translation.tr("Expand to week view")
                }
            }

            RippleButton {
                implicitWidth: root.showDueTasks ? taskToggleContent.implicitWidth + 16 : 30
                implicitHeight: 30
                buttonRadius: Appearance.rounding.full
                toggled: root.showDueTasks
                colBackground: Appearance.colors.colMenuChromeOverlay
                colBackgroundToggled: Appearance.colors.colPrimaryContainer
                colBackgroundToggledHover: Appearance.colors.colPrimaryContainerHover
                Accessible.name: Translation.tr("Toggle due tasks")
                onClicked: root.toggleDueTasks()
                contentItem: Row {
                    id: taskToggleContent
                    anchors.centerIn: parent
                    spacing: 4
                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "task_alt"
                        iconSize: Appearance.font.pixelSize.normal
                        color: root.showDueTasks ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer1
                    }
                    StyledText {
                        visible: root.showDueTasks
                        anchors.verticalCenter: parent.verticalCenter
                        text: Translation.tr("Tasks")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnPrimaryContainer
                    }
                }
                StyledToolTip {
                    text: Translation.tr("Toggle due tasks (T)")
                }
                // Same key badge as the sidebar's other hinted buttons
                StyledText {
                    visible: root.showShortcutHints
                    anchors {
                        right: parent.right
                        bottom: parent.bottom
                        rightMargin: 5
                        bottomMargin: 1
                    }
                    z: 5
                    font.pixelSize: 9
                    font.weight: Font.DemiBold
                    color: root.showDueTasks ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer1
                    opacity: 0.8
                    text: "<u>T</u>"
                    textFormat: Text.StyledText
                }
            }

            RippleButton {
                implicitWidth: 30
                implicitHeight: 30
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colMenuChromeOverlay
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colRipple: Appearance.colors.colLayer2Active
                onClicked: root.shiftPeriod(-1)
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "chevron_left"
                    iconSize: Appearance.font.pixelSize.larger
                    color: Appearance.colors.colOnLayer1
                }
                StyledToolTip {
                    text: root.weekMode ? Translation.tr("Previous week") : Translation.tr("Previous day")
                }
            }

            RippleButton {
                implicitWidth: 30
                implicitHeight: 30
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colMenuChromeOverlay
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colRipple: Appearance.colors.colLayer2Active
                onClicked: root.shiftPeriod(1)
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "chevron_right"
                    iconSize: Appearance.font.pixelSize.larger
                    color: Appearance.colors.colOnLayer1
                }
                StyledToolTip {
                    text: root.weekMode ? Translation.tr("Next week") : Translation.tr("Next day")
                }
            }

            RippleButton {
                implicitWidth: 30
                implicitHeight: 30
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colMenuChromeOverlay
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colRipple: Appearance.colors.colLayer2Active
                enabled: !Calendar.loading
                opacity: Calendar.loading ? 0.55 : 1.0
                onClicked: Calendar.refresh(true)
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "refresh"
                    iconSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnLayer1
                }
                StyledToolTip {
                    text: Calendar.loading ? Translation.tr("Syncing calendars...") : Translation.tr("Refresh calendars")
                }
            }
        }

        // Subtle info / error notice when unconfigured or sync failed
        Rectangle {
            visible: !Calendar.hasConfiguredCalendars || Calendar.error.length > 0
            Layout.fillWidth: true
            implicitHeight: noticeText.implicitHeight + 12
            radius: Appearance.rounding.small
            color: Calendar.error.length > 0
                ? ColorUtils.transparentize(Appearance.colors.colErrorContainer, 0.35)
                : Appearance.colors.colMenuChromeOverlay
            border.width: 1
            border.color: Calendar.error.length > 0
                ? ColorUtils.transparentize(Appearance.colors.colError, 0.5)
                : Appearance.colors.colOutlineVariant

            StyledText {
                id: noticeText
                anchors {
                    fill: parent
                    margins: 6
                }
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.smallest
                color: Calendar.error.length > 0 ? Appearance.colors.colError : Appearance.colors.colSubtext
                text: Calendar.error.length > 0
                    ? Calendar.error
                    : Translation.tr("Add webcal URLs in ~/.config/illogical-impulse/calendars.json")
            }
        }

        // Weekday column headers (Week mode only)
        Row {
            id: weekHeaderRow
            visible: root.weekMode
            Layout.fillWidth: true
            height: 30

            Item {
                width: root.timeGutterWidth + 4
                height: parent.height
            }

            Row {
                id: weekHeaderCols
                width: Math.max(40, parent.width - root.timeGutterWidth - 10)
                height: parent.height

                Repeater {
                    model: root.visibleDays
                    delegate: Item {
                        id: dayHeaderCell
                        required property var modelData
                        width: weekHeaderCols.width / Math.max(1, root.visibleDayCount)
                        height: parent.height

                        Rectangle {
                            anchors.centerIn: parent
                            height: 26
                            width: Math.min(parent.width - 6, dayHeaderRow.implicitWidth + 14)
                            radius: Appearance.rounding.full
                            color: dayHeaderCell.modelData.isToday
                                ? Appearance.colors.colPrimary
                                : (dayHeaderMouse.containsMouse ? Appearance.colors.colMenuChromeOverlay : "transparent")
                            border.width: root.inspectMode && dayHeaderCell.modelData.isSelected ? 2 : 0
                            border.color: Appearance.colors.colSecondary

                            Row {
                                id: dayHeaderRow
                                anchors.centerIn: parent
                                spacing: 5

                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: dayHeaderCell.modelData.isToday ? Font.DemiBold : Font.Normal
                                    color: dayHeaderCell.modelData.isToday ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer1
                                    text: dayHeaderCell.modelData.date.toLocaleDateString(Qt.locale(), "ddd")
                                }

                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: Font.DemiBold
                                    color: dayHeaderCell.modelData.isToday ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer0
                                    text: String(dayHeaderCell.modelData.date.getDate())
                                }
                            }

                            MouseArea {
                                id: dayHeaderMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.selectedDate = dayHeaderCell.modelData.date;
                                    root.dateSelected(dayHeaderCell.modelData.date);
                                    root.weekMode = false;
                                }
                            }
                        }
                    }
                }
            }
        }

        // Pinned All-Day events strip (aligned per column in Week mode)
        Item {
            visible: root.anyAllDayEvents
            Layout.fillWidth: true
            implicitHeight: root.weekMode ? weekAllDayRow.implicitHeight : dayAllDayCol.implicitHeight

            // Day mode all-day chips
            ColumnLayout {
                id: dayAllDayCol
                visible: !root.weekMode
                anchors {
                    left: parent.left
                    right: parent.right
                }
                spacing: 4

                Repeater {
                    model: (!root.weekMode && root.visibleDays.length > 0) ? (root.visibleDays[0].events?.allDay ?? []) : []
                    delegate: Rectangle {
                        id: dayAllDayChip
                        required property var modelData
                        readonly property color calColor: Appearance.resolveColor(modelData.color, Appearance.colors.colPrimary)
                        Layout.fillWidth: true
                        implicitHeight: dayAllDayRow.implicitHeight + 8
                        radius: Appearance.rounding.verysmall
                        color: ColorUtils.transparentize(
                            ColorUtils.mix(calColor, Appearance.m3colors.m3surfaceContainerLowest, 0.22),
                            0.14
                        )
                        border.width: 1
                        border.color: ColorUtils.transparentize(calColor, 0.55)

                        Rectangle {
                            anchors {
                                left: parent.left
                                top: parent.top
                                bottom: parent.bottom
                                margins: 2
                            }
                            width: 3
                            radius: 2
                            color: dayAllDayChip.calColor
                        }

                        InspectOutline {
                            shown: root.isInspected("event:" + dayAllDayChip.modelData.id, root.selectedDateKey)
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.inspectAt(root.selectedDate, "event:" + dayAllDayChip.modelData.id)
                        }

                        RowLayout {
                            id: dayAllDayRow
                            anchors {
                                left: parent.left
                                right: parent.right
                                verticalCenter: parent.verticalCenter
                                leftMargin: 9
                                rightMargin: 6
                            }
                            spacing: 6

                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Medium
                                color: Appearance.colors.colOnLayer0
                                text: dayAllDayChip.modelData.title
                            }

                            StyledText {
                                font.pixelSize: Appearance.font.pixelSize.smallest
                                color: (dayAllDayChip.modelData.endDate && dayAllDayChip.modelData.endDate > root.selectedDateKey)
                                    ? dayAllDayChip.calColor
                                    : Appearance.colors.colSubtext
                                text: {
                                    const endStr = dayAllDayChip.modelData.endDate;
                                    if (endStr && endStr > root.selectedDateKey) {
                                        const endObj = Calendar.parseDateKey(endStr);
                                        if (!isNaN(endObj.getTime()))
                                            return "→ " + endObj.toLocaleDateString(Qt.locale(), "MMM d");
                                    }
                                    return Translation.tr("All day");
                                }
                            }
                        }
                    }
                }
            }

            // Week mode spanning multi-day all-day bars
            Row {
                id: weekAllDayRow
                visible: root.weekMode
                width: parent.width

                Item {
                    width: root.timeGutterWidth + 4
                    height: 1
                }

                Item {
                    id: weekAllDayGrid
                    readonly property real laneHeight: 24
                    readonly property real laneGap: 3
                    readonly property int laneCount: root.weekAllDayLayout.laneCount
                    width: Math.max(40, parent.width - root.timeGutterWidth - 10)
                    height: laneCount > 0 ? (laneCount * laneHeight + (laneCount - 1) * laneGap) : 0
                    implicitHeight: height

                    Repeater {
                        model: root.weekMode ? root.weekAllDayLayout.spans : []
                        delegate: Rectangle {
                            id: spanBar
                            required property var modelData
                            readonly property var ev: modelData.event
                            readonly property color calColor: Appearance.resolveColor(ev.color, Appearance.colors.colPrimary)
                            readonly property real colWidth: weekAllDayGrid.width / Math.max(1, root.visibleDayCount)
                            readonly property real leftInset: modelData.continuesLeft ? 0 : 2
                            readonly property real rightInset: modelData.continuesRight ? 0 : 2

                            x: modelData.startCol * colWidth + leftInset
                            y: modelData.lane * (weekAllDayGrid.laneHeight + weekAllDayGrid.laneGap)
                            width: Math.max(20, (modelData.endCol - modelData.startCol + 1) * colWidth - leftInset - rightInset)
                            height: weekAllDayGrid.laneHeight

                            topLeftRadius: modelData.continuesLeft ? 2 : Appearance.rounding.verysmall
                            bottomLeftRadius: modelData.continuesLeft ? 2 : Appearance.rounding.verysmall
                            topRightRadius: modelData.continuesRight ? 2 : Appearance.rounding.verysmall
                            bottomRightRadius: modelData.continuesRight ? 2 : Appearance.rounding.verysmall

                            color: ColorUtils.transparentize(
                                ColorUtils.mix(calColor, Appearance.m3colors.m3surfaceContainerLowest, 0.22),
                                0.14
                            )
                            border.width: 1
                            border.color: ColorUtils.transparentize(calColor, 0.55)

                            Rectangle {
                                visible: !spanBar.modelData.continuesLeft
                                anchors {
                                    left: parent.left
                                    top: parent.top
                                    bottom: parent.bottom
                                    margins: 2
                                }
                                width: 3
                                radius: 2
                                color: spanBar.calColor
                            }

                            InspectOutline {
                                shown: root.inspectMode && root.inspectKey === "event:" + spanBar.ev.id
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mouse => {
                                    const column = Math.max(spanBar.modelData.startCol, Math.min(spanBar.modelData.endCol,
                                        spanBar.modelData.startCol + Math.floor((mouse.x + spanBar.leftInset) / spanBar.colWidth)));
                                    root.inspectAt(root.visibleDays[column].date, "event:" + spanBar.ev.id);
                                }
                            }

                            RowLayout {
                                anchors {
                                    fill: parent
                                    leftMargin: spanBar.modelData.continuesLeft ? 7 : 10
                                    rightMargin: 7
                                }
                                spacing: 6

                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: Font.Medium
                                    color: Appearance.colors.colOnLayer0
                                    text: spanBar.ev.title
                                }

                                StyledText {
                                    visible: spanBar.modelData.continuesRight && spanBar.modelData.endLabel.length > 0
                                    Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: Font.Medium
                                    color: spanBar.calColor
                                    text: spanBar.modelData.endLabel
                                }
                            }
                        }
                    }
                }
            }
        }

        // Fixed 08:00–24:00 timeline (becomes scrollable only when earlier appointments exist)
        Flickable {
            id: timelineFlickable
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            interactive: root.scrollable
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: root.timelineTopPadding + root.totalHours * root.hourHeight + root.timelineBottomPadding

            onHeightChanged: {
                if (height > 0)
                    Qt.callLater(() => root.scrollToRelevantHour());
            }

            ScrollBar.vertical: ScrollBar {
                id: timelineScrollBar
                policy: root.scrollable ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                visible: root.scrollable
                width: 6
                padding: 0
                background: Rectangle {
                    implicitWidth: 6
                    radius: 3
                    color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.72)
                }
                contentItem: Rectangle {
                    implicitWidth: 6
                    radius: 3
                    color: timelineScrollBar.pressed
                        ? Appearance.colors.colPrimary
                        : (timelineScrollBar.hovered
                            ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.25)
                            : ColorUtils.transparentize(Appearance.colors.colOutline, 0.35))
                }
            }

            MouseArea {
                anchors.fill: parent
                enabled: root.scrollable
                acceptedButtons: Qt.NoButton
                z: 20
                onWheel: wheel => {
                    if (!root.scrollable)
                        return;
                    const maxY = Math.max(0, timelineFlickable.contentHeight - timelineFlickable.height);
                    let step = 0;
                    if (wheel.pixelDelta && wheel.pixelDelta.y !== 0) {
                        step = wheel.pixelDelta.y * 1.5;
                    } else {
                        step = (wheel.angleDelta.y / 120.0) * 90.0;
                    }
                    timelineFlickable.contentY = Math.max(0, Math.min(maxY, timelineFlickable.contentY - step));
                    wheel.accepted = true;
                }
            }

            // Parent to the viewport so task scrolling is independent of appointment times.
            Item {
                id: taskOverlay
                objectName: "calendarTaskOverlay"
                parent: timelineFlickable
                visible: root.showDueTasks
                z: 30
                anchors {
                    fill: parent
                    leftMargin: root.timeGutterWidth + 4
                    rightMargin: 6
                }

                Repeater {
                    model: root.showDueTasks ? root.visibleDays : []
                    delegate: Item {
                        id: taskDay
                        required property int index
                        required property var modelData
                        readonly property var tasks: root.dueTasksByDay[modelData.dateKey] ?? []
                        width: taskOverlay.width / root.visibleDayCount
                        x: index * width
                        height: tasks.length ? Math.min(taskOverlay.height * 0.65,
                            taskItems.implicitHeight + (root.weekMode ? 6 : 0)) : 0

                        Flickable {
                            id: taskList
                            objectName: "calendarTaskList"
                            visible: taskDay.tasks.length > 0
                            anchors.fill: parent
                            anchors.margins: root.weekMode ? 3 : 0
                            contentWidth: width
                            contentHeight: taskItems.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: ScrollBar {
                                policy: ScrollBar.AsNeeded
                                width: 4
                            }

                            Column {
                                id: taskItems
                                width: taskList.width - (taskList.contentHeight > taskList.height ? 6 : 0)
                                spacing: 4

                                Repeater {
                                    model: taskDay.tasks
                                    delegate: Rectangle {
                                        id: taskCard
                                        required property int index
                                        required property var modelData
                                        readonly property color accent: Appearance.colors.colSecondary
                                        width: taskItems.width
                                        height: taskDescription.implicitHeight + 12
                                        radius: Appearance.rounding.verysmall
                                        topLeftRadius: index === 0 ? 2 : 0
                                        bottomLeftRadius: index === taskDay.tasks.length - 1 ? 2 : 0
                                        clip: true
                                        color: ColorUtils.transparentize(
                                            ColorUtils.mix(accent, Appearance.m3colors.m3surfaceContainerLowest, 0.20),
                                            0.12
                                        )
                                        border.width: 1
                                        border.color: ColorUtils.transparentize(accent, 0.50)
                                        readonly property bool inspected: root.isInspected("task:" + modelData.uuid, taskDay.modelData.dateKey)
                                        onInspectedChanged: {
                                            if (!inspected)
                                                return;
                                            if (y < taskList.contentY)
                                                taskList.contentY = y;
                                            else if (y + height > taskList.contentY + taskList.height)
                                                taskList.contentY = Math.max(0, y + height - taskList.height);
                                        }

                                        InspectOutline {
                                            shown: taskCard.inspected
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.inspectAt(taskDay.modelData.date, "task:" + taskCard.modelData.uuid)
                                        }

                                        StyledText {
                                            id: taskDescription
                                            anchors {
                                                top: parent.top
                                                left: parent.left
                                                right: parent.right
                                                topMargin: 6
                                                leftMargin: 9
                                                rightMargin: 2
                                            }
                                            text: taskCard.modelData.description ?? ""
                                            textFormat: Text.PlainText
                                            wrapMode: Text.Wrap
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.weight: Font.Normal
                                            color: Appearance.colors.colOnLayer0
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                x: 0
                                y: 0
                                z: 1
                                width: 3
                                height: taskItems.implicitHeight
                                radius: 2
                                color: Appearance.colors.colSecondary
                            }
                        }
                    }
                }
            }

            Item {
                id: timelineCanvas
                width: timelineFlickable.width
                height: timelineFlickable.contentHeight

                // Hour rows & horizontal gridlines
                Repeater {
                    model: root.totalHours
                    delegate: Item {
                        required property int index
                        readonly property int hourValue: root.startHour + index
                        y: root.timelineTopPadding + index * root.hourHeight
                        width: timelineCanvas.width
                        height: root.hourHeight

                        StyledText {
                            anchors {
                                left: parent.left
                                top: parent.top
                                topMargin: -7
                            }
                            width: root.timeGutterWidth - 6
                            horizontalAlignment: Text.AlignRight
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: 11
                            color: ColorUtils.transparentize(Appearance.colors.colOnLayer1, 0.15)
                            text: root.pad2(hourValue) + ":00"
                        }

                        // Full-hour hairline
                        Rectangle {
                            anchors {
                                left: parent.left
                                leftMargin: root.timeGutterWidth
                                right: parent.right
                                rightMargin: 4
                                top: parent.top
                            }
                            height: 1
                            color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.25)
                        }

                        // Half-hour subtle guide
                        Rectangle {
                            anchors {
                                left: parent.left
                                leftMargin: root.timeGutterWidth
                                right: parent.right
                                rightMargin: 4
                                top: parent.top
                                topMargin: root.hourHeight / 2
                            }
                            height: 1
                            color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.60)
                        }
                    }
                }

                // Bottom 24:00 closing hairline & label
                StyledText {
                    y: root.timelineTopPadding + root.totalHours * root.hourHeight - 7
                    width: root.timeGutterWidth - 6
                    horizontalAlignment: Text.AlignRight
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: 11
                    color: ColorUtils.transparentize(Appearance.colors.colOnLayer1, 0.15)
                    text: root.pad2(root.endHour) + ":00"
                }
                Rectangle {
                    y: root.timelineTopPadding + root.totalHours * root.hourHeight
                    x: root.timeGutterWidth
                    width: timelineCanvas.width - root.timeGutterWidth - 4
                    height: 1
                    color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.25)
                }

                // Multi-column day tracks (1 column in Day mode, 5 or 7 in Week mode)
                Item {
                    id: eventsTrack
                    x: root.timeGutterWidth + 4
                    y: root.timelineTopPadding
                    width: Math.max(40, timelineCanvas.width - root.timeGutterWidth - 10)
                    height: root.totalHours * root.hourHeight

                    Repeater {
                        model: root.visibleDays
                        delegate: Item {
                            id: dayCol
                            required property int index
                            required property var modelData
                            readonly property real colWidth: eventsTrack.width / Math.max(1, root.visibleDayCount)
                            readonly property real innerPad: root.weekMode ? 3 : 0
                            readonly property real nowMins: root.nowDate.getHours() * 60 + root.nowDate.getMinutes()

                            x: index * colWidth
                            y: 0
                            width: colWidth
                            height: eventsTrack.height

                            // Subtle tint behind Today's column in Week mode
                            Rectangle {
                                visible: root.weekMode && dayCol.modelData.isToday
                                anchors.fill: parent
                                color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.94)
                            }

                            // The inspected day in Week mode
                            Rectangle {
                                visible: root.inspectMode && root.weekMode && dayCol.modelData.isSelected
                                anchors.fill: parent
                                color: ColorUtils.transparentize(Appearance.colors.colSecondary, 0.94)
                            }

                            // Vertical day column divider (Week mode)
                            Rectangle {
                                visible: root.weekMode && dayCol.index > 0
                                anchors {
                                    left: parent.left
                                    top: parent.top
                                    bottom: parent.bottom
                                }
                                width: 1
                                color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.45)
                            }

                            // Timed events for this day
                            Item {
                                id: dayEventsArea
                                anchors {
                                    fill: parent
                                    leftMargin: dayCol.innerPad
                                    rightMargin: dayCol.innerPad
                                }

                                Repeater {
                                    model: dayCol.modelData.events?.timed ?? []
                                    delegate: Rectangle {
                                        id: eventCard
                                        required property var modelData
                                        readonly property color calColor: Appearance.resolveColor(modelData.color, Appearance.colors.colPrimary)
                                        readonly property int colCount: Math.max(1, modelData.columnCount || 1)
                                        readonly property int colIdx: modelData.column || 0
                                        readonly property real colGap: colCount > 1 ? 3 : 0
                                        readonly property real rawHeight: ((modelData.displayEndMin - modelData.displayStartMin) / 60) * root.hourHeight - 2
                                        readonly property bool inspected: root.isInspected("event:" + modelData.id, dayCol.modelData.dateKey)
                                        z: inspected ? 5 : 0

                                        x: (dayEventsArea.width / colCount) * colIdx
                                        y: ((modelData.displayStartMin - root.startHour * 60) / 60) * root.hourHeight + 1
                                        width: Math.max(20, (dayEventsArea.width / colCount) - colGap)
                                        height: Math.max(20, rawHeight)
                                        radius: Appearance.rounding.verysmall
                                        clip: true
                                        color: ColorUtils.transparentize(
                                            ColorUtils.mix(calColor, Appearance.m3colors.m3surfaceContainerLowest, 0.20),
                                            0.12
                                        )
                                        border.width: 1
                                        border.color: ColorUtils.transparentize(calColor, 0.50)

                                        Rectangle {
                                            anchors {
                                                left: parent.left
                                                top: parent.top
                                                bottom: parent.bottom
                                                margins: 2
                                            }
                                            width: 3
                                            radius: 2
                                            color: eventCard.calColor
                                        }

                                        InspectOutline {
                                            shown: eventCard.inspected
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.inspectAt(dayCol.modelData.date, "event:" + eventCard.modelData.id)
                                        }

                                        ColumnLayout {
                                            anchors {
                                                fill: parent
                                                leftMargin: 8
                                                rightMargin: 5
                                                topMargin: 2
                                                bottomMargin: 2
                                            }
                                            spacing: 1

                                            StyledText {
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                                maximumLineCount: eventCard.height >= 48 ? 2 : 1
                                                wrapMode: eventCard.height >= 48 ? Text.Wrap : Text.NoWrap
                                                font.pixelSize: root.weekMode ? Appearance.font.pixelSize.smallest : Appearance.font.pixelSize.smaller
                                                font.weight: Font.DemiBold
                                                color: Appearance.colors.colOnLayer0
                                                text: eventCard.modelData.title
                                            }

                                            StyledText {
                                                visible: eventCard.height >= 32
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                                font.pixelSize: root.weekMode ? 10 : Appearance.font.pixelSize.smallest
                                                color: Appearance.colors.colOnLayer1
                                                text: {
                                                    const timeStr = root.formatTimeRange(eventCard.modelData);
                                                    const loc = eventCard.modelData.location;
                                                    return (!root.weekMode && loc && loc.length > 0) ? (timeStr + " · " + loc) : timeStr;
                                                }
                                            }

                                            Item { Layout.fillHeight: true }
                                        }
                                    }
                                }
                            }

                            // Current time indicator line inside Today's column
                            Item {
                                visible: dayCol.modelData.isToday && dayCol.nowMins >= root.startHour * 60 && dayCol.nowMins <= root.endHour * 60
                                z: 10
                                x: root.weekMode ? -4 : -7
                                y: ((dayCol.nowMins - root.startHour * 60) / 60) * root.hourHeight - 4
                                width: dayCol.width + (root.weekMode ? 4 : 7)
                                height: 8

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 8
                                    height: 8
                                    radius: 4
                                    color: Appearance.colors.colPrimary
                                }

                                Rectangle {
                                    anchors {
                                        left: parent.left
                                        leftMargin: 6
                                        right: parent.right
                                        verticalCenter: parent.verticalCenter
                                    }
                                    height: 2
                                    color: Appearance.colors.colPrimary
                                }
                            }
                        }
                    }
                }
            }
        }

        // Keyboard shortcuts of the current mode, shown while the sidebar's "?" hints are on
        Rectangle {
            visible: root.showShortcutHints
            Layout.fillWidth: true
            implicitHeight: shortcutFlow.implicitHeight + 12
            radius: Appearance.rounding.small
            color: Appearance.colors.colMenuChromeOverlay

            Flow {
                id: shortcutFlow
                anchors {
                    fill: parent
                    margins: 6
                }
                spacing: 12
                Repeater {
                    model: root.shortcutHints
                    delegate: Row {
                        required property var modelData
                        spacing: 4
                        Repeater {
                            model: modelData.keys
                            delegate: KeyboardKey {
                                required property string modelData
                                anchors.verticalCenter: parent.verticalCenter
                                key: modelData
                                pixelSize: Appearance.font.pixelSize.smallest
                            }
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            leftPadding: 2
                            text: modelData.label
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer1
                        }
                    }
                }
            }
        }
    }

    // Details of the inspected item. Week mode: over the days on the far side of the inspected
    // day, level with the appointment's top. Day mode: over the timeline, directly beneath the
    // appointment (above it when there is no room below). Items without a time (tasks, all-day)
    // use the old placement.
    CalendarItemDetails {
        id: inspectDetails
        visible: root.inspectMode
        z: 200
        item: root.inspectedItem
        dayDate: root.selectedDate
        nowDate: root.nowDate

        readonly property point flickPos: {
            void root.width;
            void root.height;
            void timelineFlickable.y;
            void timelineFlickable.height;
            void root.anyAllDayEvents;
            void root.weekMode;
            return timelineFlickable.mapToItem(root, 0, 0);
        }
        readonly property real weekTop: {
            void root.height;
            void weekHeaderRow.y;
            void root.weekMode;
            return weekHeaderRow.mapToItem(root, 0, 0).y;
        }
        readonly property real trackX: flickPos.x + root.timeGutterWidth + 4
        readonly property real trackWidth: Math.max(40, timelineFlickable.width - root.timeGutterWidth - 10)
        readonly property real colWidth: trackWidth / Math.max(1, root.visibleDayCount)
        readonly property int dayIndex: root.inspectedDayIndex
        readonly property bool onRightSide: (root.visibleDayCount - 1 - dayIndex) >= dayIndex
        readonly property real selectedTop: {
            const item = root.inspectedItem;
            if (!item || item.kind !== "event")
                return 0;
            return flickPos.y + root.timelineTopPadding - timelineFlickable.contentY
                + ((item.data.displayStartMin - root.startHour * 60) / 60) * root.hourHeight;
        }
        readonly property real selectedBottom: {
            const item = root.inspectedItem;
            if (!item || item.kind !== "event")
                return 0;
            return flickPos.y + root.timelineTopPadding - timelineFlickable.contentY
                + ((item.data.displayEndMin - root.startHour * 60) / 60) * root.hourHeight;
        }
        readonly property bool selectionInLowerHalf: selectedTop > flickPos.y + timelineFlickable.height / 2
        readonly property bool timed: root.inspectedItem?.kind === "event" && isFinite(selectedTop) && isFinite(selectedBottom)
        // Room for the card: the timeline (day) or the area beside the day (week)
        readonly property real areaTop: (root.weekMode ? weekTop : flickPos.y) + 4
        readonly property real areaBottom: flickPos.y + timelineFlickable.height - 4
        readonly property real gap: 4
        readonly property bool fitsBelow: selectedBottom + gap + height <= areaBottom
        readonly property bool fitsAbove: selectedTop - gap - height >= areaTop
        readonly property real anchoredY: root.weekMode
            // Beside the day: level with the appointment, moved up as far as needed to fit
            ? Math.max(areaTop, Math.min(selectedTop, areaBottom - height))
            : fitsBelow ? selectedBottom + gap
            : selectedTop - gap - height

        // Week mode: the free area beside the inspected day; the card keeps a readable
        // width next to that day and sits in the vertical middle of the area.
        readonly property real freeLeft: onRightSide ? trackX + (dayIndex + 1) * colWidth + 2 : flickPos.x
        readonly property real freeRight: onRightSide ? trackX + trackWidth : trackX + dayIndex * colWidth - 2
        readonly property real freeBottom: flickPos.y + timelineFlickable.height
        readonly property real weekMaxWidth: 380

        x: !root.weekMode ? flickPos.x + 4
            : onRightSide ? freeLeft
            : freeRight - width
        width: !root.weekMode ? timelineFlickable.width - 8
            : Math.min(weekMaxWidth, freeRight - freeLeft)
        maxHeight: root.weekMode
            ? (freeBottom - weekTop) * 0.85
            : timelineFlickable.height * 0.62
        y: timed && (root.weekMode || fitsBelow || fitsAbove) ? anchoredY
            : root.weekMode ? weekTop + (freeBottom - weekTop - height) / 2
            : selectionInLowerHalf ? flickPos.y + 4
            : flickPos.y + timelineFlickable.height - height - 4
    }

    component InspectOutline: Rectangle {
        property bool shown: false
        visible: shown
        anchors.fill: parent
        z: 10
        radius: Appearance.rounding.verysmall
        color: "transparent"
        border.width: 2
        border.color: Appearance.colors.colOnLayer0
    }
}
