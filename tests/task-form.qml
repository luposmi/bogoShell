import QtQuick
import QtTest
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.clockPopup

// Each step waits until its condition holds and the queue is empty, then checks and types on
ShellRoot {
    id: root
    property var menu: null
    property var calendar: null
    property int step: 0
    property int ticks: 0
    property string firstUuid: ""
    ClockPopup { id: popup }
    TestCase { id: driver; when: false; name: "TaskForm" }

    function check(value, message) {
        if (!value) { console.error("FAIL: step " + root.step + ": " + message); Qt.quit(); throw new Error(message); }
    }
    function task(name) { return Taskwarrior.tasks.find(task => task.description === name) || null; }
    function day(value) { return Qt.formatDate(Taskwarrior.parseTaskDate(value), "yyyy-MM-dd"); }
    function dayAfter(days) {
        const now = new Date();
        return Qt.formatDate(new Date(now.getFullYear(), now.getMonth(), now.getDate() + days), "yyyy-MM-dd");
    }
    function type(text) {
        for (const letter of text)
            driver.keyClick(letter);
    }
    function key(code, modifiers) { driver.keyClick(code, modifiers || Qt.NoModifier); }
    function fill(letter, shift, text) {
        root.key(letter, shift ? Qt.ShiftModifier : Qt.NoModifier);
        root.type(text);
        root.key(Qt.Key_Return);
    }

    readonly property var steps: [
        [() => Taskwarrior.tasks.length === 4 && root.menu.activeFocus, () => {
            root.menu.selectTask(root.task("Alpha").uuid);
            root.key(Qt.Key_Space);
            root.check(root.menu.formMode === "edit" && root.menu.formTask.description === "Alpha", "Space edits the task under the cursor");
            root.fill(Qt.Key_N, false, " two");
        }],
        [() => root.task("Alpha two"), () => {
            root.fill(Qt.Key_D, false, "50d");
        }],
        [() => root.day(root.task("Alpha two").due) === root.dayAfter(50), () => {
            root.check(root.menu.selectedTask.description === "Alpha two", "the cursor stays on the edited task");
            root.check(root.day(root.menu.selectedTask.due) === Qt.formatDate(root.calendar.selectedDate, "yyyy-MM-dd"), "the calendar follows");
            root.key(Qt.Key_U, Qt.ShiftModifier);
        }],
        [() => root.day(root.task("Alpha two").due) === root.dayAfter(3), () => {
            // Several edits at once wait for each other
            root.fill(Qt.Key_T, false, "one two");
            root.key(Qt.Key_P);
            root.key(Qt.Key_L);
            root.fill(Qt.Key_A, false, "first note");
            root.fill(Qt.Key_P, true, "ho");
        }],
        [() => root.task("Alpha two").project === "home", () => {
            const task = root.task("Alpha two");
            root.check(task.tags.join() === "one,two" && task.priority === "L" && task.annotations.length === 1
                && task.annotations[0].description === "first note", "all edits are saved: " + JSON.stringify(task));
            root.fill(Qt.Key_A, false, " more");
        }],
        [() => Taskwarrior.latestNote(root.task("Alpha two")) === "first note more", () => {
            root.check(root.task("Alpha two").annotations.length === 1, "a changed note replaces the old one");
            root.key(Qt.Key_U, Qt.ShiftModifier);
        }],
        [() => Taskwarrior.latestNote(root.task("Alpha two")) === "first note", () => {
            root.key(Qt.Key_T);
            root.key(Qt.Key_U, Qt.ControlModifier);
            root.key(Qt.Key_Return);
        }],
        [() => !root.task("Alpha two").tags, () => {
            root.fill(Qt.Key_U, false, "2020-01-01");
        }],
        [() => root.menu.inputError, () => {
            root.check(root.menu.field === "until" && root.task("Alpha two"), "a past until date would delete the task and is refused");
            root.key(Qt.Key_Escape);
            root.firstUuid = root.menu.editUuid;
            root.fill(Qt.Key_R, false, "2w");
        }],
        [() => root.task("Alpha two") && root.task("Alpha two").recur === "2w", () => {
            const task = root.task("Alpha two");
            root.check(Taskwarrior.tasks.length === 4 && Object.keys(Taskwarrior.series).length === 1, "the repeat replaces the task");
            root.check(root.menu.formTask && root.menu.editUuid === task.uuid && task.uuid !== root.firstUuid, "the fields follow to the new task");
            root.check(root.day(task.due) === root.dayAfter(3) && task.priority === "L" && Taskwarrior.latestNote(task) === "first note", "it keeps its values");
            root.check(Qt.formatDate(Taskwarrior.nextInstance(task), "yyyy-MM-dd") === root.dayAfter(17), "the next one is in two weeks more");
            root.key(Qt.Key_D);
            root.key(Qt.Key_U, Qt.ControlModifier);
            root.key(Qt.Key_Return);
            root.check(root.menu.inputError, "a repeating task keeps its due date");
            root.key(Qt.Key_Escape);
            root.fill(Qt.Key_R, false, "monthly");
        }],
        [() => root.task("Alpha two") && root.task("Alpha two").recur === "monthly", () => {
            root.check(Taskwarrior.tasks.length === 4 && Object.keys(Taskwarrior.series).length === 1, "the old series is gone");
            root.key(Qt.Key_U, Qt.ShiftModifier);
        }],
        [() => root.task("Alpha two") && root.task("Alpha two").recur === "2w", () => {
            root.check(Taskwarrior.tasks.length === 4 && Object.keys(Taskwarrior.series).length === 1, "undo brings the old series back");
            root.check(root.menu.formMode === "edit" && root.menu.formTask, "the fields stay open");
            root.key(Qt.Key_R);
            root.key(Qt.Key_U, Qt.ControlModifier);
            root.key(Qt.Key_Return);
        }],
        [() => root.task("Alpha two") && !root.task("Alpha two").recur, () => {
            root.check(Taskwarrior.tasks.length === 4 && Object.keys(Taskwarrior.series).length === 0, "the task no longer repeats");
            root.key(Qt.Key_Escape);
            root.check(!root.menu.formMode && root.menu.activeFocus, "Esc goes back to the details");
            // Delta depends on Gamma: a repeat would break that
            root.menu.selectTask(root.task("Gamma").uuid);
            root.key(Qt.Key_Space);
            root.fill(Qt.Key_D, false, "5d");
        }],
        [() => root.task("Gamma").due, () => {
            root.fill(Qt.Key_R, false, "1w");
            root.check(root.menu.inputError.includes("Delta"), "a task others depend on cannot become a series");
            root.key(Qt.Key_Escape);
            root.key(Qt.Key_Escape);
            root.menu.selectTask(root.task("Delta").uuid);
            root.key(Qt.Key_Space);
            root.key(Qt.Key_D, Qt.ShiftModifier);
            root.check(!root.menu.taskRows.some(row => row.task.description === "Delta"), "a task cannot depend on itself");
            root.key(Qt.Key_U, Qt.ControlModifier);
            root.type("beta");
        }],
        [() => root.menu.selectedTask && root.menu.selectedTask.description === "Beta", () => {
            root.key(Qt.Key_Return);
        }],
        [() => TaskText.dependsOn(root.task("Delta")).length === 2, () => {
            root.check(root.menu.selectedTask.description === "Delta", "the cursor is back on the edited task");
            root.fill(Qt.Key_W, false, "3d");
        }],
        [() => !root.task("Delta") && !root.menu.formMode, () => {
            root.key(Qt.Key_U, Qt.ShiftModifier);
        }],
        [() => root.task("Delta"), () => {
            // Filtering: only days with a match stay lit, and the arrow names a match elsewhere
            root.menu.selectTask(root.task("Delta").uuid);
            root.type("home");
        }],
        [() => root.menu.taskRows.length === 2, () => {
            root.check(root.calendar.filtered && root.calendar.entries.length === 2, "the calendar has only the matches");
            root.check(root.menu.selectedUuid === root.menu.taskRows[0].task.uuid, "the first match gets the cursor");
            root.menu.selectTask(root.task("Alpha two").uuid);
            root.calendar.firstDay = root.calendar.monthView(new Date());
            root.check(root.calendar.later && Qt.formatDate(root.calendar.later, "yyyy-MM-dd") === root.dayAfter(60), "the arrow names the match in another month");
            root.calendar.showMonth(1);
            root.check(!root.calendar.later, "and goes there");
            root.key(Qt.Key_Escape);
            root.check(!root.calendar.filtered && GlobalStates.clockPopupOpen, "Esc clears the filter first");
            // A new repeating task with a note, and undoing it
            root.key(Qt.Key_T, Qt.ShiftModifier);
            root.type("Echo");
            root.key(Qt.Key_Tab);
            root.fill(Qt.Key_R, false, "weekly");
            root.fill(Qt.Key_A, false, "remember");
            root.key(Qt.Key_Return);
        }],
        [() => root.task("Echo"), () => {
            root.check(root.task("Echo").recur === "weekly" && Taskwarrior.latestNote(root.task("Echo")) === "remember", "added with repeat and note");
            root.key(Qt.Key_U, Qt.ShiftModifier);
        }],
        [() => !root.task("Echo"), () => {
            root.check(Object.keys(Taskwarrior.series).length === 0, "undo removes the series, too");
            console.log("PASS: every field, repeats, notes, undo, filter in the calendar");
            Qt.quit();
        }]
    ]

    Component.onCompleted: Config.blockWrites = true
    Timer {
        interval: 60; running: true; repeat: true
        property bool busy: false // Key presses let the timer run, and the next step must not begin while one still types
        onTriggered: {
            if (busy)
                return;
            if (++root.ticks > 350)
                root.check(false, "timeout: " + Taskwarrior.error + " " + JSON.stringify(Taskwarrior.tasks));
            if (!root.menu) {
                if (!GlobalStates.clockPopupOpen)
                    popup.open();
                root.menu = driver.qtest_results.findChild(popup, "clockTaskController");
                if (!root.menu)
                    return;
                driver.parent = root.menu;
                root.calendar = driver.qtest_results.findChild(root.menu, "clockTaskCalendar");
            }
            if (Taskwarrior.currentJob !== null || Taskwarrior.jobs.length > 0 || !root.steps[root.step][0]())
                return;
            const actions = root.steps[root.step][1];
            root.step++;
            busy = true;
            actions();
            busy = false;
        }
    }
}
