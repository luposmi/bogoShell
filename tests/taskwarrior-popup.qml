import QtQuick
import QtTest
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.clockPopup
import qs.modules.ii.verticalBar
ShellRoot {
    id: root
    property int phase: -1
    property int sidebarPresses: 0
    property int ticks: 0
    property var controller: null
    property string activeUuid: "cccccccc-cccc-cccc-cccc-cccccccccccc"
    property string savedBreadDue: ""
    property string savedStartStamp: ""
    property var list: null
    property int scrollStep: 0
    property int settle: 0
    property real placeBefore: 0
    // Where the selected row is in the list's visible part, 0 being its top and 1 its bottom
    function selectedPlace() {
        const row = list.currentItem;
        return { top: (row.y - list.contentY) / list.height, bottom: (row.y + row.height - list.contentY) / list.height };
    }
    ClockPopup { id: popup }
    PanelWindow {
        id: testBar
        implicitWidth: 40
        implicitHeight: 120
        anchors { top: true; left: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "quickshell:test-clock"
        MouseArea {
            anchors.fill: parent
            onPressed: root.sidebarPresses++
            VerticalClockWidget {
                id: clockWidget
                width: parent.width
                height: implicitHeight
            }
        }
    }
    TestCase { id: driver; when: false; name: "ClockPopup" }
    function type(text) {
        for (const letter of text)
            driver.keyClick(letter);
    }
    // Local date n days from now, as in "2027-01-14"
    function dayAfter(days) {
        const now = new Date();
        return Qt.formatDate(new Date(now.getFullYear(), now.getMonth(), now.getDate() + days), "yyyy-MM-dd");
    }
    property var dayView: null
    readonly property var calendarNames: ["undated", "one", "pair-a", "pair-b"].concat(Array.from({ length: 12 }, (_, i) => "full-" + i))
    function calendarUuid(name) { return "33333333-3333-3333-3333-" + String(calendarNames.indexOf(name)).padStart(12, "0"); }
    // One task tomorrow, two in 8 days, twelve in 9 days
    function calendarTasks() {
        return calendarNames.map((name, i) => {
            const days = name === "one" ? 1 : name.startsWith("pair") ? 8 : name.startsWith("full") ? 9 : 0;
            return { uuid: calendarUuid(name), id: i + 1, description: name, status: "pending", urgency: 50 - i,
                due: days > 0 ? dayAfter(days) + "T12:00:00" : undefined };
        });
    }
    // Far apart, on both sides of a month's and a clock change
    readonly property var fixedDays: ["2027-01-04", "2027-01-07", "2027-01-10", "2027-02-03", "2027-03-28", "2027-04-05"]
    function pressTo(key, day, message) {
        driver.keyClick(key);
        const calendar = driver.qtest_results.findChild(controller, "clockTaskCalendar");
        const now = Qt.formatDate(controller.calendarDay, "yyyy-MM-dd");
        check(now === day, message + ": " + now + " instead of " + day);
        check(calendar.firstDay.getDay() === 1 && controller.calendarDay >= calendar.addDays(calendar.firstDay, 7)
            && controller.calendarDay < calendar.addDays(calendar.lastDay, -6), "the first and last week only scroll: " + day + " from " + calendar.firstDay);
        check(calendar.month.getMonth() === controller.calendarDay.getMonth(), "the title names the cursor's month");
    }
    function listRow(name) {
        const item = list.itemAtIndex(controller.rows.findIndex(row => row.type === "task" && row.task.description === name))?.item;
        check(item, "row of " + name);
        return item;
    }
    function checkDay(days, message) {
        const day = controller.calendarDay ? Qt.formatDate(controller.calendarDay, "yyyy-MM-dd") : "none";
        check(day === dayAfter(days), message + ": " + day + " instead of " + dayAfter(days));
    }
    function check(value, message) {
        if (!value) { console.error("FAIL: " + message); Qt.quit(); throw new Error(message); }
    }
    Component.onCompleted: {
        Config.blockWrites = true;
    }
    Timer {
        interval: 100; running: true; repeat: true
        onTriggered: {
            root.ticks++;
            root.check(root.ticks < 260, "UI timeout phase " + root.phase);
            if (root.phase === -1) {
                driver.parent = clockWidget;
                driver.mouseClick(clockWidget, clockWidget.width / 2, clockWidget.height / 2);
                root.check(GlobalStates.clockPopupOpen, "clock click opens popup");
                root.check(root.sidebarPresses === 0 && !GlobalStates.sidebarRightOpen, "clock press is consumed before sidebar");
                // Finish the synthetic click before opening the keyboard-test
                // window: QtTest otherwise reactivates the old bar on release.
                GlobalStates.clockPopupOpen = false;
                root.phase = -2;
            } else if (root.phase === -2) {
                testBar.visible = false;
                popup.open();
                root.phase = 0;
            } else if (root.phase === 0) {
                // Bypass QtTest's visual lookup: Scope.children is a custom list.
                root.controller = driver.qtest_results.findChild(popup, "clockTaskController");
                if (!root.controller || root.controller.taskRows.length !== 4) return;
                driver.parent = root.controller;
                if (!root.controller.activeFocus) return;
                root.check(root.controller.activeFocus, "keyboard focus on open");
                root.list = driver.qtest_results.findChild(root.controller, "clockTaskList");
                root.check(root.controller.selectedUuid === root.activeUuid, "active task selected first");
                driver.keyClick(Qt.Key_Down);
                root.check(root.controller.selectedUuid.indexOf("aaaa") === 0, "down skips headers: " + root.controller.selectedUuid + " order=" + root.controller.taskRows.map(r => r.task.uuid));
                driver.keyClick(Qt.Key_Up);
                root.check(root.controller.selectedUuid === root.activeUuid, "up skips headers");
                driver.keyClick(Qt.Key_Tab);
                driver.keyClick(Qt.Key_Backtab);
                root.check(root.controller.selectedUuid === root.activeUuid, "tab and backtab");
                driver.keyClick(Qt.Key_N, Qt.ControlModifier);
                driver.keyClick(Qt.Key_P, Qt.ControlModifier);
                root.check(root.controller.selectedUuid === root.activeUuid, "Ctrl N/P");
                driver.keyClick(Qt.Key_J);
                driver.keyClick(Qt.Key_K);
                root.check(root.controller.selectedUuid === root.activeUuid && !root.controller.searchQuery && !root.controller.searching, "plain J/K move selection");
                driver.keyClick(Qt.Key_Up);
                root.check(root.controller.selectedUuid.indexOf("dddd") === 0, "selection wraps backwards");
                driver.keyClick(Qt.Key_Down);
                root.check(root.controller.selectedUuid === root.activeUuid, "selection wraps forwards");
                driver.keyClick(Qt.Key_S);
                root.check(!root.controller.searchQuery && Taskwarrior.pendingStates[root.activeUuid] === "stopping", "plain S stops task");
                root.phase = 1;
            } else if (root.phase === 1 && !Taskwarrior.pendingStates[root.activeUuid] && Taskwarrior.currentJob === null) {
                root.check(root.controller.selectedUuid.indexOf("aaaa") === 0
                    && root.controller.selectedPosition === 0 && Taskwarrior.activeTasks.length === 0, "stop keeps selection at its row instead of following the task");
                root.controller.selectTask(root.activeUuid);
                root.check(root.controller.selectedPosition === 2, "stopped task is now the third task");
                driver.keyClick(Qt.Key_S);
                root.phase = 2;
            } else if (root.phase === 2 && !Taskwarrior.pendingStates[root.activeUuid] && Taskwarrior.currentJob === null) {
                root.check(root.controller.selectedUuid.indexOf("bbbb") === 0
                    && root.controller.selectedPosition === 2 && Taskwarrior.activeTasks.length === 1, "start keeps selection at its row when the task moves to the top");
                root.controller.selectTask(root.activeUuid);
                driver.keyClick(Qt.Key_Return);
                root.phase = 3;
            } else if (root.phase === 3 && !Taskwarrior.tasks.some(t => t.uuid === root.activeUuid) && Taskwarrior.currentJob === null) {
                root.check(root.controller.selectedUuid.indexOf("aaaa") === 0, "completion selects next task");
                driver.keyClick(Qt.Key_E);
                root.check(!root.controller.searchQuery && !root.controller.searching && root.controller.taskRows.length === 3, "plain letter does not search outside / mode");
                root.type("/");
                root.check(root.controller.searching && !root.controller.searchQuery, "/ enters search mode");
                driver.keyClick(Qt.Key_E);
                root.check(root.controller.searchQuery === "e" && root.controller.taskRows.length === 1, "project search in / mode");
                driver.keyClick(Qt.Key_Return);
                root.check(!root.controller.searching && root.controller.searchQuery === "e" && root.controller.taskRows.length === 1, "Enter keeps the filter and leaves search mode");
                driver.keyClick(Qt.Key_Escape);
                root.check(!root.controller.searchQuery && GlobalStates.clockPopupOpen, "Escape clears search first");
                root.type("/z");
                root.check(root.controller.searching && root.controller.taskRows.length === 0, "empty search result");
                driver.keyClick(Qt.Key_Backspace);
                root.check(root.controller.searching && root.controller.taskRows.length === 3, "Backspace restores rows");
                driver.keyClick(Qt.Key_Backspace);
                root.check(!root.controller.searching, "Backspace on empty search exits search mode");
                root.type("/a");
                driver.keyClick(Qt.Key_U, Qt.ControlModifier);
                root.check(root.controller.searching && !root.controller.searchQuery, "Ctrl U clears query inside search");
                driver.keyClick(Qt.Key_Escape);
                root.check(!root.controller.searching && !root.controller.searchQuery && GlobalStates.clockPopupOpen, "Escape cancels search mode");
                // t: the name comes first, Tab goes on to the other fields, each opened by its letter
                driver.keyClick(Qt.Key_T);
                root.check(root.controller.formMode === "new" && root.controller.field === "description", "t starts with the name");
                root.check(root.controller.draft.due === root.dayAfter(0) + "T23:59:59", "a new task is due today");
                driver.keyClick(Qt.Key_Return);
                root.check(root.controller.formMode === "new" && Boolean(root.controller.inputError), "Enter without a name adds nothing");
                root.type("buy milk");
                root.check(root.controller.input === "buy milk", "the name is typed: " + root.controller.input);
                driver.keyClick(Qt.Key_Tab);
                root.check(root.controller.field === "" && root.controller.draft.description === "buy milk", "Tab keeps the name");
                driver.keyClick(Qt.Key_P);
                driver.keyClick(Qt.Key_H);
                root.check(root.controller.field === "" && root.controller.draft.priority === "H", "P H sets the priority");
                driver.keyClick(Qt.Key_P, Qt.ShiftModifier);
                root.type("u");
                root.check(root.controller.projectMatch === "uni", "u completes to the historical project uni");
                driver.keyClick(Qt.Key_Backspace);
                root.type("s");
                root.check(root.controller.projectMatch === "server", "s completes to server");
                driver.keyClick(Qt.Key_Tab);
                root.check(root.controller.projectMatch === "server.ha", "Tab goes to the next match");
                driver.keyClick(Qt.Key_Backtab);
                driver.keyClick(Qt.Key_Space);
                root.check(root.controller.field === "" && root.controller.draft.project === "server", "Space takes the project");
                driver.keyClick(Qt.Key_Return, Qt.ShiftModifier);
                root.check(root.controller.formMode === "new" && root.controller.field === "description" && !root.controller.input
                    && root.controller.draft.priority === "H" && root.controller.draft.project === "server",
                    "Shift+Enter adds the task and keeps all but its name");
                root.type("bread");
                driver.keyClick(Qt.Key_Return);
                root.check(!root.controller.formMode, "Enter adds the task and closes the fields");
                // A date Taskwarrior knows; Enter comes before it has answered
                driver.keyClick(Qt.Key_T);
                root.type("exam");
                driver.keyClick(Qt.Key_Tab);
                driver.keyClick(Qt.Key_D);
                root.type("tomorrow");
                driver.keyClick(Qt.Key_Return);
                root.phase = 30;
            } else if (root.phase === 30 && root.controller.field === "") {
                root.check(root.controller.draft.due === root.dayAfter(1) + "T00:00:00", "tomorrow is resolved: " + root.controller.draft.due);
                driver.keyClick(Qt.Key_Return);
                // Wrong dates and names are refused
                driver.keyClick(Qt.Key_T);
                root.type("rep");
                driver.keyClick(Qt.Key_Tab);
                driver.keyClick(Qt.Key_D);
                root.type("nonsense");
                driver.keyClick(Qt.Key_Return);
                root.phase = 31;
            } else if (root.phase === 31 && root.controller.inputError) {
                root.check(root.controller.field === "due", "a wrong date keeps its field open");
                driver.keyClick(Qt.Key_U, Qt.ControlModifier);
                root.type("10d");
                root.check(!root.controller.inputError, "typing clears the error");
                root.phase = 32;
            } else if (root.phase === 32 && root.controller.typedDate) {
                const calendar = driver.qtest_results.findChild(root.controller, "clockTaskCalendar");
                root.check(Qt.formatDate(calendar.targetDate, "yyyy-MM-dd") === root.dayAfter(10), "the calendar shows the typed date");
                driver.keyClick(Qt.Key_Return);
                root.check(root.controller.field === "" && root.controller.draft.due === root.dayAfter(10) + "T23:59:59", "10d counts to the end of the day");
                driver.keyClick(Qt.Key_T);
                root.type("er u");
                driver.keyClick(Qt.Key_Return);
                root.check(root.controller.draft.tags.join(",") === "er,u", "tags are separated by spaces");
                driver.keyClick(Qt.Key_R);
                root.type("wk");
                driver.keyClick(Qt.Key_Return);
                root.check(root.controller.draft.recur === "wk", "R sets the repeat");
                driver.keyClick(Qt.Key_W);
                root.type("5");
                driver.keyClick(Qt.Key_Escape);
                root.check(root.controller.formMode === "new" && root.controller.field === "" && !root.controller.draft.wait, "Esc leaves a field as it was");
                driver.keyClick(Qt.Key_Return);
                root.check(!root.controller.formMode, "Enter between the fields adds the task");
                // No due date, a scheduled one, and dependencies marked in the list
                driver.keyClick(Qt.Key_T);
                root.type("lat");
                driver.keyClick(Qt.Key_Tab);
                driver.keyClick(Qt.Key_D);
                driver.keyClick(Qt.Key_Return);
                root.check(Boolean(root.controller.draft.due), "Enter in an untouched field keeps its value");
                driver.keyClick(Qt.Key_D);
                driver.keyClick(Qt.Key_U, Qt.ControlModifier);
                driver.keyClick(Qt.Key_Return);
                root.check(!root.controller.draft.due, "Ctrl+U and Enter clear it");
                driver.keyClick(Qt.Key_D, Qt.ShiftModifier);
                root.check(root.controller.pickingDepends, "Shift+D marks tasks in the list");
                root.type("ser");
                root.phase = 33;
            } else if (root.phase === 33 && Taskwarrior.currentJob === null) {
                root.check(root.controller.activeListQuery === "ser" && root.controller.taskRows.length > 0
                    && root.controller.taskRows.every(row => row.task.project === "server"), "typing searches the list");
                root.controller.selectTask("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa");
                driver.keyClick(Qt.Key_Space);
                root.check(root.controller.pickedDepends.join() === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" && !root.controller.input, "Space marks the task and clears the search");
                root.type("b");
                root.phase = 34;
            } else if (root.phase === 34 && Taskwarrior.currentJob === null) {
                root.phase = 45;
                root.controller.selectTask("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb");
                driver.keyClick(Qt.Key_Return);
                root.check(root.controller.field === "" && root.controller.draft.depends.length === 2, "Enter also takes the task that was searched for");
                driver.keyClick(Qt.Key_D, Qt.ShiftModifier);
                driver.keyClick(Qt.Key_Space);
                driver.keyClick(Qt.Key_Escape);
                root.check(root.controller.draft.depends.length === 2, "Esc leaves the dependencies as they were");
                driver.keyClick(Qt.Key_S);
                root.type("2w");
                driver.keyClick(Qt.Key_Return);
                root.phase = 35;
            } else if (root.phase === 35 && root.controller.field === "") {
                root.check(root.controller.draft.scheduled === root.dayAfter(14) + "T00:00:00", "scheduled counts from the start of the day");
                driver.keyClick(Qt.Key_Return);
                driver.keyClick(Qt.Key_T);
                driver.keyClick(Qt.Key_C, Qt.ControlModifier);
                root.check(!root.controller.formMode, "Ctrl+C cancels at once");
                root.phase = 4;
            } else if (root.phase === 4
                && Taskwarrior.todayTasks.some(t => t.description === "buy milk")
                && Taskwarrior.todayTasks.some(t => t.description === "bread")
                && Taskwarrior.generalTasks.some(t => t.description === "exam")
                && Taskwarrior.generalTasks.some(t => t.description === "rep")
                && Taskwarrior.generalTasks.some(t => t.description === "lat")
                && Taskwarrior.currentJob === null) {
                const milk = Taskwarrior.todayTasks.find(t => t.description === "buy milk");
                const bread = Taskwarrior.todayTasks.find(t => t.description === "bread");
                const exam = Taskwarrior.generalTasks.find(t => t.description === "exam");
                const rep = Taskwarrior.generalTasks.find(t => t.description === "rep");
                const lat = Taskwarrior.generalTasks.find(t => t.description === "lat");
                root.check(milk.priority === "H" && milk.project === "server", "first task has priority H, project server, due today");
                root.check(bread.priority === "H" && bread.project === "server", "Shift+Enter second task kept priority H, project server, due today");
                root.check(!exam.isOverdue && !exam.project, "task added for tomorrow is in General");
                root.check(rep.recur === "wk" && (rep.tags || []).join(",") === "er,u", "tags and repeat are saved");
                root.check(!lat.due && lat.scheduled === root.dayAfter(14) + "T00:00:00"
                    && lat.depends === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa,bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
                    "scheduled date and both dependencies are saved, without a due date: " + JSON.stringify(lat));
                // Test b push back on a Today task (buy milk -> due+3d) keeps cursor at row 0 (bread)
                root.controller.selectTask(milk.uuid);
                root.check(root.controller.selectedPosition === 0, "buy milk is at row 0 before push back");
                driver.keyClick(Qt.Key_B);
                root.check(root.controller.field === "postpone" && root.controller.selectedUuid === milk.uuid, "b asks how far");
                driver.keyClick(Qt.Key_Escape);
                root.check(!root.controller.field, "Esc cancels pushing back");
                driver.keyClick(Qt.Key_B);
                driver.keyClick(Qt.Key_3);
                driver.keyClick(Qt.Key_D);
                root.check(!root.controller.field, "3d pushes back at once");
                root.phase = 5;
            } else if (root.phase === 5
                && Taskwarrior.generalTasks.some(t => t.description === "buy milk" && t.due_raw === "due+3d")
                && Taskwarrior.currentJob === null) {
                const bread = Taskwarrior.todayTasks.find(t => t.description === "bread");
                root.check(root.controller.selectedPosition === 0 && root.controller.selectedUuid === bread.uuid,
                    "push back keeps selection at row 0 instead of following the pushed-back task");
                root.check(root.controller.landed && root.controller.landed.description === "buy milk" && root.controller.landed.amount === "3d"
                    && root.controller.landed.fromRow === 1 && root.controller.landed.toRow > 1, "it is shown where the task landed: " + JSON.stringify(root.controller.landed));
                driver.keyClick(Qt.Key_Down);
                root.check(!root.controller.landed, "the next key ends that");
                // Also test b on a no-due task (a -> eod+2w)
                root.controller.selectTask("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa");
                driver.keyClick(Qt.Key_B);
                driver.keyClick(Qt.Key_2);
                driver.keyClick(Qt.Key_W);
                root.phase = 6;
            } else if (root.phase === 6
                && Taskwarrior.generalTasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" && t.due_raw === "eod+2w")
                && Taskwarrior.currentJob === null) {
                // Undo postpone on no-due task a -> due cleared
                root.check(Taskwarrior.canUndo, "canUndo is true after postpone");
                driver.keyClick(Qt.Key_U);
                root.check(!Taskwarrior.canUndo && !root.controller.searchQuery, "u consumes undo and does not pollute search");
                root.phase = 7;
            } else if (root.phase === 7
                && Taskwarrior.generalTasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" && !t.due)
                && Taskwarrior.currentJob === null) {
                // Second u when nothing to undo is a safe no-op and reserved
                driver.keyClick(Qt.Key_U);
                root.check(!root.controller.searchQuery && !Taskwarrior.canUndo, "u with no lastAction is reserved no-op");
                // Postpone task with existing due (bread), then u restores exact due
                const bread = Taskwarrior.todayTasks.find(t => t.description === "bread");
                root.savedBreadDue = bread.due;
                root.controller.selectTask(bread.uuid);
                driver.keyClick(Qt.Key_B);
                driver.keyClick(Qt.Key_2);
                driver.keyClick(Qt.Key_D);
                root.phase = 8;
            } else if (root.phase === 8
                && Taskwarrior.generalTasks.some(t => t.description === "bread" && t.due_raw === "due+2d")
                && Taskwarrior.currentJob === null) {
                driver.keyClick(Qt.Key_U);
                root.phase = 9;
            } else if (root.phase === 9
                && Taskwarrior.todayTasks.some(t => t.description === "bread" && t.due === root.savedBreadDue)
                && Taskwarrior.currentJob === null) {
                // Add task, then u deletes it
                driver.keyClick(Qt.Key_T);
                root.type("tmp");
                driver.keyClick(Qt.Key_Return);
                root.phase = 10;
            } else if (root.phase === 10
                && Taskwarrior.todayTasks.some(t => t.description === "tmp")
                && Taskwarrior.currentJob === null) {
                root.check(Taskwarrior.canUndo && Taskwarrior.lastAction.kind === "add", "canUndo records added task uuid");
                driver.keyClick(Qt.Key_U);
                root.phase = 11;
            } else if (root.phase === 11
                && !Taskwarrior.tasks.some(t => t.description === "tmp")
                && Taskwarrior.currentJob === null) {
                // Start task a, then u stops it
                root.controller.selectTask("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa");
                driver.keyClick(Qt.Key_S);
                root.phase = 12;
            } else if (root.phase === 12
                && Taskwarrior.activeTasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
                && Taskwarrior.currentJob === null) {
                driver.keyClick(Qt.Key_U);
                root.phase = 13;
            } else if (root.phase === 13
                && !Taskwarrior.activeTasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
                && Taskwarrior.currentJob === null) {
                // Start task a again, stop it, then u restarts it with original start stamp
                root.controller.selectTask("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa");
                driver.keyClick(Qt.Key_S);
                root.phase = 14;
            } else if (root.phase === 14
                && Taskwarrior.activeTasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
                && Taskwarrior.currentJob === null) {
                const taskA = Taskwarrior.activeTasks.find(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa");
                root.savedStartStamp = taskA.start;
                root.controller.selectTask(taskA.uuid);
                driver.keyClick(Qt.Key_S);
                root.phase = 15;
            } else if (root.phase === 15
                && !Taskwarrior.activeTasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
                && Taskwarrior.currentJob === null) {
                driver.keyClick(Qt.Key_U);
                root.phase = 16;
            } else if (root.phase === 16
                && Taskwarrior.activeTasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" && t.start === root.savedStartStamp)
                && Taskwarrior.currentJob === null) {
                // Finish active task a, then u restores it to active with original start stamp
                root.controller.selectTask("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa");
                driver.keyClick(Qt.Key_Return);
                root.phase = 17;
            } else if (root.phase === 17
                && !Taskwarrior.tasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
                && Taskwarrior.currentJob === null) {
                driver.keyClick(Qt.Key_U);
                root.phase = 18;
            } else if (root.phase === 18
                && Taskwarrior.activeTasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" && t.start === root.savedStartStamp)
                && Taskwarrior.currentJob === null) {
                // Test f toggle to last 15 finished tasks, restore with Enter, undo restore with u, toggle back
                driver.keyClick(Qt.Key_F);
                root.check(root.controller.finishedMode && !root.controller.searchQuery, "f enters finished tasks view");
                root.phase = 19;
            } else if (root.phase === 19
                && Taskwarrior.completedTasks.length === 15
                && Taskwarrior.currentJob === null) {
                // c was completed in phase 2 (today), followed by done-17..done-04 (15 total, excluding done-01..done-03)
                root.check(root.controller.taskRows.length === 15, "finished view caps at 15 tasks");
                root.check(Taskwarrior.completedTasks[0].uuid === root.activeUuid, "most recently completed task c is first");
                root.check(Taskwarrior.completedTasks[1].description === "done-17"
                    && Taskwarrior.completedTasks[14].description === "done-04",
                    "remaining finished tasks are sorted newest-first and capped at 15");
                root.check(root.controller.selectedUuid === root.activeUuid, "first finished task is selected");
                // Restore selected finished task (c) with Enter
                driver.keyClick(Qt.Key_Return);
                root.phase = 20;
            } else if (root.phase === 20
                && Taskwarrior.tasks.some(t => t.uuid === root.activeUuid)
                && !Taskwarrior.completedTasks.some(t => t.uuid === root.activeUuid)
                && Taskwarrior.currentJob === null) {
                root.check(Taskwarrior.completedTasks.length === 15 && Taskwarrior.completedTasks[0].description === "done-17",
                    "restored task leaves finished view and next oldest backfills to 15");
                // u undoes restore and marks c finished again
                driver.keyClick(Qt.Key_U);
                root.phase = 21;
            } else if (root.phase === 21
                && !Taskwarrior.tasks.some(t => t.uuid === root.activeUuid)
                && Taskwarrior.completedTasks.some(t => t.uuid === root.activeUuid)
                && Taskwarrior.currentJob === null) {
                // f toggles back to normal view
                driver.keyClick(Qt.Key_F);
                root.check(!root.controller.finishedMode, "f toggles back to normal view");
                // Esc from finished mode returns to normal view instead of closing popup
                driver.keyClick(Qt.Key_F);
                root.check(root.controller.finishedMode, "f re-enters finished view");
                driver.keyClick(Qt.Key_G);
                root.check(!root.controller.urgencyLens, "g is ignored in finished view");
                driver.keyClick(Qt.Key_Escape);
                root.check(!root.controller.finishedMode && GlobalStates.clockPopupOpen, "Esc exits finished view before closing popup");
                // g toggles urgency bar lens; Esc clears it before closing popup; always-on spine marks cliffs
                const urgencyAxis = driver.qtest_results.findChild(root.controller, "clockUrgencyAxis");
                root.check(urgencyAxis && !urgencyAxis.visible, "urgency axis starts hidden");
                driver.keyClick(Qt.Key_G);
                root.check(root.controller.urgencyLens && root.controller.urgencyLensActive && urgencyAxis.visible, "g enables urgency lens and shows axis");
                driver.keyClick(Qt.Key_G);
                root.check(!root.controller.urgencyLens && !urgencyAxis.visible, "g toggles urgency lens back off");
                driver.keyClick(Qt.Key_G);
                driver.keyClick(Qt.Key_Escape);
                root.check(!root.controller.urgencyLens && GlobalStates.clockPopupOpen, "Esc hides urgency lens before closing popup");
                root.phase = 39;
            } else if (root.phase === 39 && !Taskwarrior.syncNeeded && Taskwarrior.currentJob === null && Taskwarrior.jobs.length === 0) {
                // From here on with made-up tasks; the refresh after the last sync would have replaced them
                Taskwarrior.tasks = root.fixedDays.map((day, i) => ({ uuid: "44444444-4444-4444-4444-" + String(i).padStart(12, "0"), id: i + 1,
                    description: day, status: "pending", urgency: 50 - i, due: day + "T12:00:00" }));
                root.phase = 46;
            } else if (root.phase === 46 && root.controller.taskRows.length === root.fixedDays.length && root.controller.taskRows[0].task.description === root.fixedDays[0]) {
                root.phase = 45;
                const days = root.fixedDays;
                root.controller.selectTask("44444444-4444-4444-4444-000000000001");
                driver.keyClick(Qt.Key_C);
                root.pressTo(Qt.Key_J, days[3], "J goes to the next week with a task, to the closest weekday");
                root.pressTo(Qt.Key_K, days[1], "K goes back to the same weekday");
                root.pressTo(Qt.Key_L, days[2], "L goes to the next day with a task");
                root.pressTo(Qt.Key_J, days[3], "J from a Sunday");
                root.pressTo(Qt.Key_J, days[4], "J keeps to its weekday");
                root.pressTo(Qt.Key_J, days[5], "J to the last week");
                root.pressTo(Qt.Key_J, days[5], "J at the end");
                root.pressTo(Qt.Key_L, days[5], "L at the end");
                root.pressTo(Qt.Key_K, days[4], "K over the clock change");
                root.pressTo(Qt.Key_H, days[3], "H goes to the day with a task before");
                root.pressTo(Qt.Key_PageUp, days[0], "PageUp goes to the task closest to a month before");
                root.pressTo(Qt.Key_H, days[0], "H at the start");
                root.pressTo(Qt.Key_K, days[0], "K at the start");
                root.pressTo(Qt.Key_PageDown, days[3], "PageDown goes about a month on");
                driver.keyClick(Qt.Key_Escape);
                Taskwarrior.tasks = root.calendarTasks();
                root.phase = 40;
            } else if (root.phase === 40 && root.controller.taskRows.length === 16) {
                root.phase = 45; // Key presses let the timer run: these take longer than its interval
                // c: the keyboard moves through the calendar's days
                const calendar = driver.qtest_results.findChild(root.controller, "clockTaskCalendar");
                const details = driver.qtest_results.findChild(root.controller, "clockTaskDetails");
                const before = JSON.stringify(Taskwarrior.tasks);
                root.dayView = driver.qtest_results.findChild(root.controller, "clockTaskDay");
                root.controller.selectTask(root.calendarUuid("undated"));
                driver.keyClick(Qt.Key_C);
                root.checkDay(1, "c starts on the next day with a task for a task without a date");
                root.check(calendar.hasKeyboard && details.visible && !root.dayView.visible && details.task.description === "one", "a single task shows its details");
                driver.keyClick(Qt.Key_J);
                root.checkDay(8, "J goes to the next week");
                driver.keyClick(Qt.Key_K);
                root.checkDay(1, "K goes to the week before");
                driver.keyClick(Qt.Key_L);
                root.checkDay(8, "L skips the days without a task");
                driver.keyClick(Qt.Key_H);
                root.checkDay(1, "H goes back");
                driver.keyClick(Qt.Key_Down);
                driver.keyClick(Qt.Key_Right);
                root.checkDay(9, "the arrow keys do the same");
                driver.keyClick(Qt.Key_Left);
                driver.keyClick(Qt.Key_Up);
                root.checkDay(1, "and back");
                calendar.dayClicked(calendar.addDays(new Date(), 3));
                root.checkDay(3, "a click also goes to a day without tasks");
                root.check(root.controller.dayTasks.length === 0 && root.dayView.visible && !details.visible, "which says so");
                driver.keyClick(Qt.Key_Return);
                driver.keyClick(Qt.Key_Tab);
                root.checkDay(3, "Enter and Tab do nothing there");
                driver.keyClick(Qt.Key_L);
                root.checkDay(8, "and L goes on from it");
                driver.keyClick(Qt.Key_Escape);
                root.check(!root.controller.calendarDay && !calendar.hasKeyboard && GlobalStates.clockPopupOpen
                    && root.controller.selectedUuid === root.calendarUuid("undated"), "Esc goes back to the list's old cursor");
                for (const modifier of [Qt.NoModifier, Qt.ControlModifier]) {
                    driver.keyClick(Qt.Key_C);
                    driver.keyClick(Qt.Key_L);
                    driver.keyClick(Qt.Key_C, modifier);
                    root.check(!root.controller.calendarDay && GlobalStates.clockPopupOpen
                        && root.controller.selectedUuid === root.calendarUuid("undated"), "c and Ctrl+C go back, too");
                }
                // Several tasks on a day
                root.controller.selectTask(root.calendarUuid("pair-b"));
                driver.keyClick(Qt.Key_C);
                root.checkDay(8, "the cursor starts on the selected task's day");
                root.check(root.controller.dayTasks.length === 2 && root.dayView.visible && root.controller.dayTask.description === "pair-b", "with that task highlighted");
                root.check(root.listRow("pair-a").ofDay && !root.listRow("pair-a").selected && root.listRow("pair-b").ofDay && root.listRow("pair-b").selected
                    && !root.listRow("one").ofDay && !root.listRow("one").selected, "the list marks the day's tasks");
                driver.keyClick(Qt.Key_Tab);
                root.check(root.controller.dayTask.description === "pair-a", "Tab goes round");
                driver.keyClick(Qt.Key_Backtab);
                driver.keyClick(Qt.Key_Backtab);
                root.check(root.controller.dayTask.description === "pair-a" && root.controller.selectedUuid === root.calendarUuid("pair-b"), "Shift+Tab goes back; the list's cursor stays");
                driver.keyClick(Qt.Key_Return);
                root.check(!root.controller.calendarDay && root.controller.selectedUuid === root.calendarUuid("pair-a"), "Enter shows the task in the list");
                // A filter stays, and no key changes it or a task
                root.type("/pair");
                driver.keyClick(Qt.Key_Return);
                driver.keyClick(Qt.Key_C);
                for (const key of [Qt.Key_S, Qt.Key_B, Qt.Key_P, Qt.Key_T, Qt.Key_F, Qt.Key_G, Qt.Key_U, Qt.Key_R])
                    driver.keyClick(key);
                root.type("aex /");
                driver.keyClick(Qt.Key_Backspace);
                driver.keyClick(Qt.Key_U, Qt.ControlModifier);
                root.checkDay(8, "other keys do not move the cursor");
                root.check(root.controller.searchQuery === "pair" && !root.controller.searching && !root.controller.picking && !root.controller.formMode && !root.controller.field && !root.controller.finishedMode && !root.controller.urgencyLens, "other keys do nothing");
                driver.keyClick(Qt.Key_L);
                root.checkDay(8, "the filter holds for the calendar's days");
                driver.keyClick(Qt.Key_Escape);
                root.check(root.controller.searchQuery === "pair", "Esc keeps the filter");
                driver.keyClick(Qt.Key_Escape);
                root.check(JSON.stringify(Taskwarrior.tasks) === before && Taskwarrior.currentJob === null
                    && Object.keys(Taskwarrior.pendingStates).length === 0, "no task is changed");
                // More tasks than fit
                driver.keyClick(Qt.Key_C);
                driver.keyClick(Qt.Key_L);
                root.check(root.controller.dayTasks.length === 12, "a full day");
                root.settle = 3;
                root.phase = 41;
            } else if (root.phase === 41 && --root.settle === 0) {
                root.check(root.dayView.paged && root.dayView.first === 0 && root.dayView.last > 0 && root.dayView.last < 11, "only whole tasks are shown: " + root.dayView.last);
                for (let i = 0; i < 11; i++)
                    driver.keyClick(Qt.Key_Tab);
                root.settle = 3;
                root.phase = 42;
            } else if (root.phase === 42 && --root.settle === 0) {
                root.check(root.dayView.highlighted === 11 && root.dayView.first > 0 && root.dayView.last === 11, "the highlighted task is in view");
                // Changes from elsewhere
                driver.keyClick(Qt.Key_H);
                driver.keyClick(Qt.Key_Tab);
                root.check(root.controller.dayTask.description === "pair-b", "the second task before the change");
                Taskwarrior.tasks = Taskwarrior.tasks.filter(task => task.description !== "pair-b");
                root.checkDay(8, "the day stays when tasks change");
                root.check(root.controller.dayTask.description === "pair-a", "another task takes the place of one that is gone");
                Taskwarrior.tasks = [];
                root.settle = 3;
                root.phase = 43;
            } else if (root.phase === 43 && --root.settle === 0) {
                root.checkDay(8, "the calendar works without any task");
                driver.keyClick(Qt.Key_L);
                root.checkDay(8, "and has nowhere to go");
                GlobalStates.clockPopupOpen = false;
                popup.open();
                root.phase = 44;
            } else if (root.phase === 44 && root.controller.activeFocus && Taskwarrior.currentJob === null && Taskwarrior.jobs.length === 0) {
                root.check(!root.controller.calendarDay, "the menu opens in the list");
                const cal = driver.qtest_results.findChild(root.controller, "clockTaskCalendar");
                const currentWeek = cal.weekOf(Taskwarrior.now);
                // No tasks before current week: calendar trims empty leading rows up to current week, still showing 8 weeks
                Taskwarrior.tasks = [{
                    uuid: "55555555-5555-5555-5555-000000000001", id: 1,
                    description: "future", status: "pending", urgency: 5,
                    due: root.dayAfter(10) + "T12:00:00"
                }];
                root.check(cal.firstDay.getTime() === currentWeek.getTime(),
                    "leading empty rows trimmed to current week: " + Qt.formatDate(cal.firstDay, "yyyy-MM-dd") + " vs " + Qt.formatDate(currentWeek, "yyyy-MM-dd"));
                root.check(Math.round((cal.lastDay - cal.firstDay) / 86400000) + 1 === cal.weeks * 7,
                    "trimmed calendar still shows all 8 weeks");
                // Task in the week before current week: calendar keeps that week at the top
                const prevWeekDay = Qt.formatDate(cal.addDays(currentWeek, -3), "yyyy-MM-dd");
                Taskwarrior.tasks = [{
                    uuid: "55555555-5555-5555-5555-000000000002", id: 2,
                    description: "overdue", status: "pending", urgency: 10,
                    due: prevWeekDay + "T12:00:00"
                }];
                root.check(cal.firstDay.getTime() === cal.addDays(currentWeek, -7).getTime(),
                    "earlier week with a task is kept at top: " + Qt.formatDate(cal.firstDay, "yyyy-MM-dd"));
                // A long list: the cursor stays in the middle two thirds, except near the list's ends
                Taskwarrior.tasks = Array.from({ length: 40 }, (_, i) => ({
                    uuid: "22222222-2222-2222-2222-" + String(i).padStart(12, "0"),
                    id: i + 1, description: "long-" + i, status: "pending", urgency: 100 - i
                }));
                root.phase = 22;
            } else if (root.phase === 22 && root.controller.taskRows.length === 40) {
                const headers = root.controller.rows.filter(row => row.type === "header");
                root.check(headers.length === 1 && headers[0].count === 40, "sections without tasks are hidden");
                const firstRow = root.controller.taskRows[0];
                const lastRow = root.controller.taskRows[39];
                root.check(firstRow.hasSpine && firstRow.spineFirst && !firstRow.spineLast && !firstRow.cliffAbove
                    && lastRow.hasSpine && !lastRow.spineFirst && lastRow.spineLast, "urgency spine spans section cleanly");
                root.controller.selectTask(root.controller.taskRows[0].task.uuid);
                root.settle = 4;
                root.phase = 25;
            } else if (root.phase === 23) {
                const place = root.selectedPlace();
                if (root.scrollStep === 0)
                    root.check(root.list.contentY <= root.list.originY, "the first task shows its section title: " + root.list.contentY);
                else if (root.scrollStep < 30 && root.list.contentY > root.list.originY)
                    root.check(place.top >= 1 / 6 - 0.01 && place.bottom <= 5 / 6 + 0.01,
                        "cursor stays in the middle two thirds at step " + root.scrollStep + ": " + JSON.stringify(place));
                if (root.scrollStep === 25) {
                    // Changed rows must not throw the list back to its top
                    root.placeBefore = place.top;
                    Taskwarrior.tasks = Taskwarrior.tasks.map(task => Object.assign({}, task, { project: "changed" }));
                    root.settle = 4;
                    root.phase = 24;
                    return;
                }
                for (let i = 0; i < 5; ++i)
                    driver.keyClick(Qt.Key_Down);
                root.scrollStep += 5;
                root.settle = 4;
                root.phase = 25;
            } else if (root.phase === 25) {
                if (--root.settle === 0)
                    root.phase = 23;
            } else if (root.phase === 24 && --root.settle === 0) {
                root.check(Math.abs(root.selectedPlace().top - root.placeBefore) < 0.01,
                    "the list stays where it was when tasks change: " + root.placeBefore + " " + root.selectedPlace().top);
                driver.keyClick(Qt.Key_Escape);
                root.check(!GlobalStates.clockPopupOpen, "Second Escape closes popup");
                console.log("PASS: focus, keyboard navigation, / search, selection stays on its row after start/stop, completion, t with all fields, b push back and where it landed, u undo, f finished view, and c calendar keys");
                Qt.quit();
            }
        }
    }
}
