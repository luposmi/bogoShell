import QtQuick
import QtTest
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.sidebarRight
import qs.modules.ii.sidebarRight.calendar

// Driven by test_calendar_inspect_ui.py with a fixture calendar in the week after next Monday.
ShellRoot {
    id: root
    property int phase: 0
    property int ticks: 0
    property var timeline: null
    property var details: null
    readonly property string outDir: Quickshell.env("TEST_OUT_DIR")
    readonly property date monday: {
        const parts = Quickshell.env("TEST_MONDAY").split("-").map(Number);
        return new Date(parts[0], parts[1] - 1, parts[2]);
    }

    FloatingWindow {
        id: window
        implicitWidth: 460
        implicitHeight: 820
        color: "black"
        BottomWidgetGroup {
            id: group
            anchors.fill: parent
        }
        CalendarWidget {
            id: calendar
            visible: root.phase === 0
            width: parent.width
            monthHeight: 316
            extraHeight: 200
            height: monthHeight + extraHeight
        }
    }

    TestCase { id: driver; when: false; name: "CalendarInspect" }

    function check(value, message) {
        if (!value) {
            console.error("FAIL: " + message);
            Qt.quit();
            throw new Error(message);
        }
    }

    function key(k, modifiers) {
        return group.handleExpandedCalendarKey({ key: k, modifiers: modifiers ?? Qt.NoModifier, isAutoRepeat: false });
    }

    function title() {
        const item = root.timeline.inspectedItem;
        return item ? (item.kind === "task" ? item.data.description : item.data.title) : "";
    }

    function rect(item) {
        const p = item.mapToItem(window.contentItem, 0, 0);
        return { x: p.x, y: p.y, w: item.width, h: item.height };
    }

    function shot(name) {
        const started = group.grabToImage(result => {
            console.log("SHOT " + name + " saved=" + result.saveToFile(root.outDir + "/" + name + ".png"));
        });
        console.log("SHOT " + name + " started=" + started);
    }

    Component.onCompleted: Config.blockWrites = true

    Timer {
        interval: 150
        running: true
        repeat: true
        onTriggered: {
            root.ticks++;
            root.check(root.ticks < 200, "UI timeout in phase " + root.phase);
            const t = root.timeline;
            if (root.phase === 0) {
                // Wheel events that Today cannot scroll must not reach the month below.
                driver.mouseWheel(calendar, 100, calendar.extraHeight - 1, 0, -120);
                root.check(calendar.monthShift === 0, "scrolling down over Today keeps the month");
                driver.mouseWheel(calendar, 100, 10, 0, 120);
                root.check(calendar.monthShift === 0, "scrolling up over Today keeps the month");
                driver.mouseWheel(calendar, 100, calendar.extraHeight + 1, 0, -120);
                root.check(calendar.monthShift === 1, "scrolling over the month still changes it");
                group.openWeekView(root.monday);
                root.phase = 1;
            } else if (root.phase === 1) {
                root.timeline = driver.qtest_results.findChild(group, "expandedCalendarTimeline");
                if (!root.timeline || (root.timeline.visibleDays[0]?.events?.timed?.length ?? 0) < 2)
                    return;
                root.check(root.key(Qt.Key_T), "t toggles due tasks");
                root.phase = 2;
            } else if (root.phase === 2) {
                if ((t.dueTasksByDay[t.visibleDays[0].dateKey] ?? []).length < 1)
                    return;
                group.showCalendarShortcutHints = true;
                root.check(t.showShortcutHints && t.shortcutHints[1].keys[0] === "s", "hints list the normal keys");
                root.check(root.key(Qt.Key_S) && t.inspectMode, "s enters inspect mode");
                root.check(t.shortcutHints[0].label === "Previous / next item", "hints switch to inspect keys");
                root.check(root.title() === "Holiday", "starts on the first item of a day that is not today: " + root.title());
                root.key(Qt.Key_J);
                root.check(root.title() === "Pay rent", "j reaches the due task: " + root.title());
                root.key(Qt.Key_J);
                root.check(root.title() === "Standup", "j reaches the first appointment: " + root.title());
                const standup = t.inspectedItem.data;
                root.check(standup.recurrence === "Weekly, 2 times", "recurrence text: " + standup.recurrence);
                root.check(standup.organizer?.name === "Jane Doe" && standup.attendees.length === 2, "organizer and attendees");
                root.check(standup.conferenceUrl === "https://meet.example.com/abc", "conference link");
                root.key(Qt.Key_J);
                root.check(root.title() === "Review", "j reaches the last appointment");
                root.key(Qt.Key_J);
                root.check(root.title() === "Review", "j stops at the end of the day");
                root.key(Qt.Key_K);
                root.key(Qt.Key_K);
                root.key(Qt.Key_K);
                root.key(Qt.Key_K);
                root.check(root.title() === "Holiday", "k stops at the start of the day");
                root.key(Qt.Key_J);
                root.key(Qt.Key_J);
                root.key(Qt.Key_J);
                root.phase = 3;
            } else if (root.phase === 3) {
                root.shot("week-monday");  // asynchronous: change nothing until the next phase
                root.phase = 31;
            } else if (root.phase === 31) {
                // Popup sits right of Monday, over the rest of the week
                const d = root.findDetails();
                const track = t.visibleDays.length;
                root.check(track === 5, "five-day week without weekend items");
                root.check(d.visible && d.x >= d.trackX + d.colWidth, "week popup right of Monday: x=" + d.x);
                root.check(d.x + d.width <= d.trackX + 5 * d.colWidth + 1, "week popup stays inside the week");
                root.check(d.width <= d.weekMaxWidth, "week popup width is limited: " + d.width);
                root.checkAnchored(d, "week, Monday review");
                root.key(Qt.Key_L);
                root.check(root.title() === "Lunch talk", "l keeps the height (14:00 -> 13:30): " + root.title());
                root.key(Qt.Key_L);
                root.check(t.inspectedItem === null && t.inspectedDayIndex === 2, "empty Wednesday selects the day");
                root.key(Qt.Key_L);
                root.key(Qt.Key_L);
                root.check(root.title() === "Retro" && t.inspectedDayIndex === 4, "Friday retro: " + root.title());
                root.phase = 4;
            } else if (root.phase === 4) {
                root.shot("week-friday");
                root.phase = 41;
            } else if (root.phase === 41) {
                const d = root.findDetails();
                const fridayLeft = d.trackX + 4 * d.colWidth;
                root.check(d.x + d.width <= fridayLeft, "week popup left of Friday: right=" + (d.x + d.width) + " friday=" + fridayLeft);
                root.checkAnchored(d, "week, Friday retro");
                root.key(Qt.Key_L);
                root.check(Calendar.dateKey(t.selectedDate) === Calendar.dateKey(Calendar.addDays(root.monday, 7)),
                    "l past Friday opens next Monday: " + Calendar.dateKey(t.selectedDate));
                root.phase = 5;
            } else if (root.phase === 5) {
                root.check(root.title() === "Standup", "next week's standup by height: " + root.title());
                root.key(Qt.Key_H);
                root.check(root.title() === "Retro" && t.inspectedDayIndex === 4, "h before Monday returns to Friday");
                root.check(group.exitCalendarInspect() && !t.inspectMode, "Esc leaves inspect mode first");
                root.check(!group.exitCalendarInspect() && group.dayViewOpen, "a second Esc goes to the calendar");
                t.weekMode = false;
                root.phase = 6;
            } else if (root.phase === 6) {
                root.key(Qt.Key_S);
                root.check(root.title() === "Retro", "day view inspects Friday's retro");
                root.key(Qt.Key_J, Qt.ShiftModifier);
                root.check(root.title() === "Retro", "shift+j scrolls instead of moving");
                root.phase = 7;
            } else if (root.phase === 7) {
                root.shot("day-friday");
                root.phase = 71;
            } else if (root.phase === 71) {
                const d = root.findDetails();
                root.checkAnchored(d, "day, Friday retro");
                root.check(d.y >= d.selectedBottom, "day popup beneath the morning retro, not over it: y=" + d.y);
                root.key(Qt.Key_S);
                root.check(!t.inspectMode && !d.visible, "s leaves inspect mode");
                root.phase = 8;
            } else if (root.phase === 8) {
                // G, then MMDD: Wednesday of the fixture week, typed through the real key routing
                const target = Calendar.addDays(root.monday, 2);
                const mm = String(target.getMonth() + 1).padStart(2, "0");
                const digits = mm + String(target.getDate()).padStart(2, "0");
                root.key(Qt.Key_G);
                root.check(t.gotoMode, "g starts go-to-day");
                for (const c of digits.slice(0, -1))
                    root.key(Qt.Key_0 + Number(c));
                root.check(t.gotoMode && t.gotoDigits === digits.slice(0, -1), "digits are collected: " + t.gotoDigits);
                root.key(Qt.Key_Backspace);
                root.shot("goto");
                root.phase = 81;
            } else if (root.phase === 81) {
                const target = Calendar.addDays(root.monday, 2);
                const digits = String(target.getMonth() + 1).padStart(2, "0") + String(target.getDate()).padStart(2, "0");
                root.key(Qt.Key_0 + Number(digits[digits.length - 2]));
                root.key(Qt.Key_0 + Number(digits[digits.length - 1]));
                root.check(!t.gotoMode && Calendar.dateKey(t.selectedDate) === Calendar.dateKey(target),
                    "g" + digits + " goes to " + Calendar.dateKey(target) + ": " + Calendar.dateKey(t.selectedDate));
                // Not a day: stays, shows an error
                root.key(Qt.Key_G);
                for (const c of "231")
                    root.key(Qt.Key_0 + Number(c));
                root.check(!t.gotoMode && t.gotoError !== "" && Calendar.dateKey(t.selectedDate) === Calendar.dateKey(target),
                    "g231 is no day: " + t.gotoError);
                // Esc cancels before it closes anything
                root.key(Qt.Key_G);
                root.key(Qt.Key_1);
                root.check(group.exitCalendarInspect() && !t.gotoMode && group.dayViewOpen, "Esc cancels go-to-day");
                // G, today's day of month, Enter: today (the next day with that number)
                const today = new Date();
                root.key(Qt.Key_G);
                for (const c of String(today.getDate()))
                    root.key(Qt.Key_0 + Number(c));
                root.key(Qt.Key_Return);
                root.check(!t.gotoMode && Calendar.dateKey(t.selectedDate) === Calendar.dateKey(today),
                    "g" + today.getDate() + " Enter goes to today: " + Calendar.dateKey(t.selectedDate));
                // gt: today, without toggling the due tasks
                t.selectedDate = Calendar.addDays(today, 40);
                const tasksShown = t.showDueTasks;
                root.key(Qt.Key_G);
                root.key(Qt.Key_T);
                root.check(!t.gotoMode && Calendar.dateKey(t.selectedDate) === Calendar.dateKey(today) && t.showDueTasks === tasksShown,
                    "gt goes to today and leaves the due tasks alone: " + Calendar.dateKey(t.selectedDate));
                root.phase = 9;
            } else if (root.phase === 9) {
                console.log("PASS: calendar inspect navigation, details data, popup placement and go to day");
                Qt.quit();
            }
        }
    }

    // Week: the details popup is level with the inspected appointment's top (moved up only to fit).
    // Day: directly beneath the appointment, or directly above it.
    function checkAnchored(d, label) {
        const level = Math.abs(d.y - d.selectedTop) < 1 || Math.abs(d.y + d.height - d.areaBottom) < 1;
        const below = Math.abs(d.y - (d.selectedBottom + d.gap)) < 1;
        const above = Math.abs(d.y + d.height - (d.selectedTop - d.gap)) < 1;
        root.check(d.visible && d.timed && (root.timeline.weekMode ? level : (below || above)),
            `${label}: popup next to the appointment (y=${d.y}, h=${d.height}, appointment ${d.selectedTop}..${d.selectedBottom})`);
    }

    function findDetails() {
        const found = [];
        const visit = item => {
            if (!item)
                return;
            if (item.toString().indexOf("CalendarItemDetails") === 0)
                found.push(item);
            for (const child of item.children)
                visit(child);
        };
        visit(root.timeline);
        root.check(found.length === 1, "one details card");
        return found[0];
    }
}
