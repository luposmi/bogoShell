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
    property real unfilteredWidth: 0
    property string activeUuid: "cccccccc-cccc-cccc-cccc-cccccccccccc"
    property string savedBreadDue: ""
    property string savedStartStamp: ""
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
            root.check(root.ticks < 180, "UI timeout phase " + root.phase);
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
                root.check(root.controller.width < 800, "short task data compacts the window");
                root.check(root.controller.width <= popup.availablePopupWidth, "window fits its screen");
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
                driver.keyClick(Qt.Key_J, Qt.ShiftModifier);
                driver.keyClick(Qt.Key_K, Qt.ShiftModifier);
                root.check(root.controller.selectedUuid === root.activeUuid && !root.controller.searchQuery, "Shift J/K reserved");
                driver.keyClick(Qt.Key_Up);
                root.check(root.controller.selectedUuid.indexOf("dddd") === 0, "selection wraps backwards");
                driver.keyClick(Qt.Key_Down);
                root.check(root.controller.selectedUuid === root.activeUuid, "selection wraps forwards");
                driver.keyClick(Qt.Key_S, Qt.ShiftModifier);
                root.check(!root.controller.searchQuery && Taskwarrior.pendingStates[root.activeUuid] === "stopping", "Shift S reserved and optimistic stop");
                root.phase = 1;
            } else if (root.phase === 1 && !Taskwarrior.pendingStates[root.activeUuid] && Taskwarrior.currentJob === null) {
                root.check(root.controller.selectedUuid.indexOf("aaaa") === 0
                    && root.controller.selectedPosition === 0 && Taskwarrior.activeTasks.length === 0, "stop keeps selection at its row instead of following the task");
                root.controller.selectTask(root.activeUuid);
                root.check(root.controller.selectedPosition === 2, "stopped task is now the third task");
                driver.keyClick(Qt.Key_S, Qt.ShiftModifier);
                root.phase = 2;
            } else if (root.phase === 2 && !Taskwarrior.pendingStates[root.activeUuid] && Taskwarrior.currentJob === null) {
                root.check(root.controller.selectedUuid.indexOf("bbbb") === 0
                    && root.controller.selectedPosition === 2 && Taskwarrior.activeTasks.length === 1, "start keeps selection at its row when the task moves to the top");
                root.controller.selectTask(root.activeUuid);
                driver.keyClick(Qt.Key_Return);
                root.phase = 3;
            } else if (root.phase === 3 && !Taskwarrior.tasks.some(t => t.uuid === root.activeUuid) && Taskwarrior.currentJob === null) {
                root.check(root.controller.selectedUuid.indexOf("aaaa") === 0, "completion selects next task");
                root.unfilteredWidth = root.controller.width;
                root.check(root.controller.showTags, "tag column is present before filtering");
                driver.keyClick(Qt.Key_E);
                root.check(root.controller.searchQuery === "e" && root.controller.taskRows.length === 1, "project search");
                root.check(root.controller.showTags && root.controller.width === root.unfilteredWidth, "filter preserves columns and window width");
                driver.keyClick(Qt.Key_Escape);
                root.check(!root.controller.searchQuery && GlobalStates.clockPopupOpen, "Escape clears search first");
                driver.keyClick(Qt.Key_Z);
                root.check(root.controller.taskRows.length === 0, "empty search result");
                root.check(root.controller.width === root.unfilteredWidth, "empty search keeps window width");
                driver.keyClick(Qt.Key_Backspace);
                root.check(root.controller.taskRows.length === 3, "Backspace restores rows");
                driver.keyClick(Qt.Key_A);
                driver.keyClick(Qt.Key_U, Qt.ControlModifier);
                root.check(!root.controller.searchQuery, "Ctrl U clears query");
                // Test Shift+T quick-add: N cycles Today -> Tomorrow -> +2..+4 -> Today, Shift+Enter keeps config
                driver.keyClick(Qt.Key_T, Qt.ShiftModifier);
                root.check(root.controller.addMode && root.controller.addStep === "priority" && root.controller.addDueDayOffset === 0, "Shift T opens add mode at priority/today");
                for (let step = 1; step <= 4; ++step) {
                    driver.keyClick(Qt.Key_N);
                    root.check(root.controller.addDueDayOffset === step, "N cycles due day offset to " + step);
                }
                driver.keyClick(Qt.Key_N);
                root.check(root.controller.addDueDayOffset === 0, "N wraps due day offset back to today");
                driver.keyClick(Qt.Key_N, Qt.ShiftModifier);
                root.check(root.controller.addDueDayOffset === 4, "Shift+N wraps back to +4d");
                driver.keyClick(Qt.Key_N, Qt.ShiftModifier);
                root.check(root.controller.addDueDayOffset === 3, "Shift+N steps one day back");
                driver.keyClick(Qt.Key_N);
                driver.keyClick(Qt.Key_N);
                root.check(root.controller.addDueDayOffset === 0, "N returns to today");
                driver.keyClick(Qt.Key_H);
                root.check(root.controller.addPriority === "H" && root.controller.addStep === "project", "H selects priority and moves to project");
                driver.keyClick(Qt.Key_Z);
                root.check(root.controller.addProjectTyped === "" && root.controller.addProjectMatch === "", "typo in project does nothing");
                driver.keyClick(Qt.Key_U);
                root.check(root.controller.addProjectTyped === "u" && root.controller.addProjectMatch === "uni", "u autocompletes historical project uni");
                driver.keyClick(Qt.Key_Backspace);
                driver.keyClick(Qt.Key_S);
                root.check(root.controller.addProjectTyped === "s" && root.controller.addProjectMatch === "server", "s autocompletes to server");
                driver.keyClick(Qt.Key_Z);
                root.check(root.controller.addProjectTyped === "s" && root.controller.addProjectMatch === "server", "typo after prefix does nothing");
                driver.keyClick(Qt.Key_Space);
                root.check(root.controller.addStep === "description" && root.controller.addProjectMatch === "server", "space advances to description");
                driver.keyClick(Qt.Key_B);
                driver.keyClick(Qt.Key_U);
                driver.keyClick(Qt.Key_Y);
                driver.keyClick(Qt.Key_Space);
                driver.keyClick(Qt.Key_M);
                driver.keyClick(Qt.Key_I);
                driver.keyClick(Qt.Key_L);
                driver.keyClick(Qt.Key_K);
                root.check(root.controller.addDescription === "buy milk", "description accepts spaces and text");
                driver.keyClick(Qt.Key_Return, Qt.ShiftModifier);
                root.check(root.controller.addMode && root.controller.addStep === "description"
                    && root.controller.addDescription === "" && root.controller.addPriority === "H"
                    && root.controller.addProjectMatch === "server" && root.controller.addDueDayOffset === 0,
                    "Shift+Enter keeps add mode config and clears only description");
                driver.keyClick(Qt.Key_B);
                driver.keyClick(Qt.Key_R);
                driver.keyClick(Qt.Key_E);
                driver.keyClick(Qt.Key_A);
                driver.keyClick(Qt.Key_D);
                driver.keyClick(Qt.Key_Return);
                root.check(!root.controller.addMode, "Enter submits second task and closes add mode");
                // Also verify adding a task for Tomorrow via N
                driver.keyClick(Qt.Key_T, Qt.ShiftModifier);
                driver.keyClick(Qt.Key_N);
                driver.keyClick(Qt.Key_M);
                driver.keyClick(Qt.Key_U);
                driver.keyClick(Qt.Key_Space);
                driver.keyClick(Qt.Key_E);
                driver.keyClick(Qt.Key_X);
                driver.keyClick(Qt.Key_A);
                driver.keyClick(Qt.Key_M);
                driver.keyClick(Qt.Key_Return);
                // Test Normal mode leading duration (10d) + priority + project
                driver.keyClick(Qt.Key_T, Qt.ShiftModifier);
                driver.keyClick(Qt.Key_1);
                driver.keyClick(Qt.Key_0);
                root.check(!root.controller.addAdvanced && root.controller.addDueDigits === "10", "leading digits accumulate in Normal mode");
                driver.keyClick(Qt.Key_D);
                root.check(!root.controller.addAdvanced && root.controller.addDueCustom === "10d" && root.controller.addStep === "priority", "10d commits custom due and stays in Normal priority step");
                driver.keyClick(Qt.Key_M);
                driver.keyClick(Qt.Key_H);
                driver.keyClick(Qt.Key_Space);
                driver.keyClick(Qt.Key_P);
                driver.keyClick(Qt.Key_A);
                driver.keyClick(Qt.Key_S);
                driver.keyClick(Qt.Key_S);
                driver.keyClick(Qt.Key_Return);
                // Test Normal -> Advanced promotion: d10d, pm (lowercase), P autocomplete, t tags, r recur
                driver.keyClick(Qt.Key_T, Qt.ShiftModifier);
                driver.keyClick(Qt.Key_D);
                root.check(root.controller.addAdvanced && root.controller.addStep === "due" && !root.controller.addDueExplicit, "d promotes to Advanced mode and clears implicit Today due");
                driver.keyClick(Qt.Key_1);
                driver.keyClick(Qt.Key_0);
                driver.keyClick(Qt.Key_D);
                root.check(root.controller.addStep === "options" && root.controller.addDueCustom === "10d", "d10d auto-commits due and returns to options");
                driver.keyClick(Qt.Key_P);
                root.check(root.controller.addStep === "priority", "p opens priority in Advanced mode");
                driver.keyClick(Qt.Key_M);
                root.check(root.controller.addStep === "options" && root.controller.addPriority === "M", "lowercase m sets priority M and returns to options");
                driver.keyClick(Qt.Key_P, Qt.ShiftModifier);
                root.check(root.controller.addStep === "project", "Shift+P opens project autocomplete");
                driver.keyClick(Qt.Key_H);
                root.check(root.controller.addProjectMatch === "home", "P autocompletes h -> home");
                driver.keyClick(Qt.Key_Space);
                root.check(root.controller.addStep === "options" && root.controller.addProjectMatch === "home", "Space commits project and returns to options");
                driver.keyClick(Qt.Key_T);
                driver.keyClick(Qt.Key_E);
                driver.keyClick(Qt.Key_R);
                driver.keyClick(Qt.Key_Space);
                driver.keyClick(Qt.Key_U);
                driver.keyClick(Qt.Key_Return);
                root.check(root.controller.addStep === "options" && root.controller.addTags.length === 2, "t sets tags and returns to options");
                driver.keyClick(Qt.Key_R);
                driver.keyClick(Qt.Key_W);
                driver.keyClick(Qt.Key_K);
                driver.keyClick(Qt.Key_Return);
                root.check(root.controller.addStep === "options" && root.controller.addFields.recur === "wk", "r sets recur and returns to options");
                // Esc from field returns to options; Space opens description
                driver.keyClick(Qt.Key_W);
                driver.keyClick(Qt.Key_Escape);
                root.check(root.controller.addMode && root.controller.addStep === "options", "Esc in field returns to options");
                driver.keyClick(Qt.Key_Space);
                driver.keyClick(Qt.Key_R);
                driver.keyClick(Qt.Key_E);
                driver.keyClick(Qt.Key_P);
                driver.keyClick(Qt.Key_Return);
                // Test Advanced mode without due (s2w) + interactive Depends picker (multi-select via Space + Enter)
                driver.keyClick(Qt.Key_T, Qt.ShiftModifier);
                driver.keyClick(Qt.Key_S);
                root.check(root.controller.addAdvanced && root.controller.addStep === "scheduled" && !root.controller.addDueExplicit, "s promotes to Advanced mode with no default due");
                driver.keyClick(Qt.Key_2);
                driver.keyClick(Qt.Key_W);
                root.check(root.controller.addStep === "options" && root.controller.addFields.scheduled === "2w" && root.controller.addDueArg() === "", "s2w sets scheduled without implicit due");
                driver.keyClick(Qt.Key_D, Qt.ShiftModifier);
                root.check(root.controller.pickingDepends && root.controller.addStep === "depends", "Shift+D opens interactive Depends task picker");
                driver.keyClick(Qt.Key_S);
                driver.keyClick(Qt.Key_E);
                driver.keyClick(Qt.Key_R);
                root.check(root.controller.activeListQuery === "ser" && root.controller.taskRows.length === 1, "Depends search filters task list live");
                driver.keyClick(Qt.Key_Space);
                root.check(root.controller.addDepends.length === 1 && root.controller.addDepends[0].uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" && root.controller.addFieldInput === "", "Space toggles highlighted task into depends and clears filter");
                driver.keyClick(Qt.Key_B);
                driver.keyClick(Qt.Key_Return);
                root.check(root.controller.addStep === "options" && root.controller.addDepends.length === 2, "Enter adds filtered match and returns to options");
                // Esc inside Depends restores previous depends list
                driver.keyClick(Qt.Key_D, Qt.ShiftModifier);
                driver.keyClick(Qt.Key_S);
                driver.keyClick(Qt.Key_E);
                driver.keyClick(Qt.Key_R);
                driver.keyClick(Qt.Key_Space);
                root.check(root.controller.addDepends.length === 1, "Space unchecks existing dependency");
                driver.keyClick(Qt.Key_Escape);
                root.check(root.controller.addStep === "options" && root.controller.addDepends.length === 2, "Esc in Depends restores previous selection");
                driver.keyClick(Qt.Key_Space);
                driver.keyClick(Qt.Key_L);
                driver.keyClick(Qt.Key_A);
                driver.keyClick(Qt.Key_T);
                driver.keyClick(Qt.Key_Return);
                // Test Ctrl+C cancels immediately from inside a field
                driver.keyClick(Qt.Key_T, Qt.ShiftModifier);
                driver.keyClick(Qt.Key_D);
                driver.keyClick(Qt.Key_C, Qt.ControlModifier);
                root.check(!root.controller.addMode, "Ctrl+C cancels add mode immediately");
                root.phase = 4;
            } else if (root.phase === 4
                && Taskwarrior.todayTasks.some(t => t.description === "buy milk")
                && Taskwarrior.todayTasks.some(t => t.description === "bread")
                && Taskwarrior.generalTasks.some(t => t.description === "exam")
                && Taskwarrior.generalTasks.some(t => t.description === "pass")
                && Taskwarrior.generalTasks.some(t => t.description === "rep")
                && Taskwarrior.generalTasks.some(t => t.description === "lat")
                && Taskwarrior.currentJob === null) {
                const milk = Taskwarrior.todayTasks.find(t => t.description === "buy milk");
                const bread = Taskwarrior.todayTasks.find(t => t.description === "bread");
                const exam = Taskwarrior.generalTasks.find(t => t.description === "exam");
                const pass = Taskwarrior.generalTasks.find(t => t.description === "pass");
                const rep = Taskwarrior.generalTasks.find(t => t.description === "rep");
                const lat = Taskwarrior.generalTasks.find(t => t.description === "lat");
                root.check(milk.priority === "H" && milk.project === "server", "first task has priority H, project server, due today");
                root.check(bread.priority === "H" && bread.project === "server", "Shift+Enter second task kept priority H, project server, due today");
                root.check(exam.priority === "M" && exam.project === "uni" && !exam.isOverdue, "N-cycled task added for tomorrow in General");
                root.check(pass.priority === "M" && pass.project === "home" && pass.due_raw === "10d", "Normal 10d task has due:10d, priority M, project home");
                root.check(rep.priority === "M" && rep.project === "home" && rep.due_raw === "10d"
                    && rep.recur === "wk" && (rep.tags || []).join(",") === "er,u",
                    "Advanced task saved due, priority, project, tags, and recur");
                root.check(!lat.due && lat.scheduled === "2w"
                    && lat.depends === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa,bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
                    "Advanced s2w + D task has scheduled:2w, both picked depends UUIDs, and no default due");
                // Test Shift+P push back on a Today task (buy milk -> due+3d) keeps cursor at row 0 (bread)
                root.controller.selectTask(milk.uuid);
                root.check(root.controller.selectedPosition === 0, "buy milk is at row 0 before push back");
                driver.keyClick(Qt.Key_P, Qt.ShiftModifier);
                root.check(root.controller.postponeMode && root.controller.postponeTaskObj.uuid === milk.uuid, "Shift+P opens postpone mode for selected task");
                driver.keyClick(Qt.Key_Escape);
                root.check(!root.controller.postponeMode, "Esc cancels postpone mode");
                driver.keyClick(Qt.Key_P, Qt.ShiftModifier);
                driver.keyClick(Qt.Key_3);
                driver.keyClick(Qt.Key_D);
                root.check(!root.controller.postponeMode, "3d auto-commits push back and exits postpone mode");
                root.phase = 5;
            } else if (root.phase === 5
                && Taskwarrior.generalTasks.some(t => t.description === "buy milk" && t.due_raw === "due+3d")
                && Taskwarrior.currentJob === null) {
                const bread = Taskwarrior.todayTasks.find(t => t.description === "bread");
                root.check(root.controller.selectedPosition === 0 && root.controller.selectedUuid === bread.uuid,
                    "push back keeps selection at row 0 instead of following the pushed-back task");
                // Also test Shift+P on a no-due task (a -> eod+2w)
                root.controller.selectTask("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa");
                driver.keyClick(Qt.Key_P, Qt.ShiftModifier);
                driver.keyClick(Qt.Key_2);
                driver.keyClick(Qt.Key_W);
                root.phase = 6;
            } else if (root.phase === 6
                && Taskwarrior.generalTasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" && t.due_raw === "eod+2w")
                && Taskwarrior.currentJob === null) {
                // Undo postpone on no-due task a -> due cleared
                root.check(Taskwarrior.canUndo, "canUndo is true after postpone");
                driver.keyClick(Qt.Key_U, Qt.ShiftModifier);
                root.check(!Taskwarrior.canUndo && !root.controller.searchQuery, "Shift+U consumes undo and does not pollute search");
                root.phase = 7;
            } else if (root.phase === 7
                && Taskwarrior.generalTasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" && !t.due)
                && Taskwarrior.currentJob === null) {
                // Second Shift+U when nothing to undo is a safe no-op and reserved
                driver.keyClick(Qt.Key_U, Qt.ShiftModifier);
                root.check(!root.controller.searchQuery && !Taskwarrior.canUndo, "Shift+U with no lastAction is reserved no-op");
                // Postpone task with existing due (bread), then Shift+U restores exact due
                const bread = Taskwarrior.todayTasks.find(t => t.description === "bread");
                root.savedBreadDue = bread.due;
                root.controller.selectTask(bread.uuid);
                driver.keyClick(Qt.Key_P, Qt.ShiftModifier);
                driver.keyClick(Qt.Key_2);
                driver.keyClick(Qt.Key_D);
                root.phase = 8;
            } else if (root.phase === 8
                && Taskwarrior.generalTasks.some(t => t.description === "bread" && t.due_raw === "due+2d")
                && Taskwarrior.currentJob === null) {
                driver.keyClick(Qt.Key_U, Qt.ShiftModifier);
                root.phase = 9;
            } else if (root.phase === 9
                && Taskwarrior.todayTasks.some(t => t.description === "bread" && t.due === root.savedBreadDue)
                && Taskwarrior.currentJob === null) {
                // Add task, then Shift+U deletes it
                driver.keyClick(Qt.Key_T, Qt.ShiftModifier);
                driver.keyClick(Qt.Key_L);
                driver.keyClick(Qt.Key_Space);
                driver.keyClick(Qt.Key_T);
                driver.keyClick(Qt.Key_M);
                driver.keyClick(Qt.Key_P);
                driver.keyClick(Qt.Key_Return);
                root.phase = 10;
            } else if (root.phase === 10
                && Taskwarrior.todayTasks.some(t => t.description === "tmp")
                && Taskwarrior.currentJob === null) {
                root.check(Taskwarrior.canUndo && Taskwarrior.lastAction.kind === "add", "canUndo records added task uuid");
                driver.keyClick(Qt.Key_U, Qt.ShiftModifier);
                root.phase = 11;
            } else if (root.phase === 11
                && !Taskwarrior.tasks.some(t => t.description === "tmp")
                && Taskwarrior.currentJob === null) {
                // Start task a, then Shift+U stops it
                root.controller.selectTask("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa");
                driver.keyClick(Qt.Key_S, Qt.ShiftModifier);
                root.phase = 12;
            } else if (root.phase === 12
                && Taskwarrior.activeTasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
                && Taskwarrior.currentJob === null) {
                driver.keyClick(Qt.Key_U, Qt.ShiftModifier);
                root.phase = 13;
            } else if (root.phase === 13
                && !Taskwarrior.activeTasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
                && Taskwarrior.currentJob === null) {
                // Start task a again, stop it, then Shift+U restarts it with original start stamp
                root.controller.selectTask("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa");
                driver.keyClick(Qt.Key_S, Qt.ShiftModifier);
                root.phase = 14;
            } else if (root.phase === 14
                && Taskwarrior.activeTasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
                && Taskwarrior.currentJob === null) {
                const taskA = Taskwarrior.activeTasks.find(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa");
                root.savedStartStamp = taskA.start;
                root.controller.selectTask(taskA.uuid);
                driver.keyClick(Qt.Key_S, Qt.ShiftModifier);
                root.phase = 15;
            } else if (root.phase === 15
                && !Taskwarrior.activeTasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
                && Taskwarrior.currentJob === null) {
                driver.keyClick(Qt.Key_U, Qt.ShiftModifier);
                root.phase = 16;
            } else if (root.phase === 16
                && Taskwarrior.activeTasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" && t.start === root.savedStartStamp)
                && Taskwarrior.currentJob === null) {
                // Finish active task a, then Shift+U restores it to active with original start stamp
                root.controller.selectTask("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa");
                driver.keyClick(Qt.Key_Return);
                root.phase = 17;
            } else if (root.phase === 17
                && !Taskwarrior.tasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
                && Taskwarrior.currentJob === null) {
                driver.keyClick(Qt.Key_U, Qt.ShiftModifier);
                root.phase = 18;
            } else if (root.phase === 18
                && Taskwarrior.activeTasks.some(t => t.uuid === "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" && t.start === root.savedStartStamp)
                && Taskwarrior.currentJob === null) {
                // Test Shift+F toggle to last 15 finished tasks, restore with Enter, undo restore with Shift+U, toggle back
                driver.keyClick(Qt.Key_F, Qt.ShiftModifier);
                root.check(root.controller.finishedMode && !root.controller.searchQuery, "Shift+F enters finished tasks view");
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
                // Shift+U undoes restore and marks c finished again
                driver.keyClick(Qt.Key_U, Qt.ShiftModifier);
                root.phase = 21;
            } else if (root.phase === 21
                && !Taskwarrior.tasks.some(t => t.uuid === root.activeUuid)
                && Taskwarrior.completedTasks.some(t => t.uuid === root.activeUuid)
                && Taskwarrior.currentJob === null) {
                // Shift+F toggles back to normal view
                driver.keyClick(Qt.Key_F, Qt.ShiftModifier);
                root.check(!root.controller.finishedMode, "Shift+F toggles back to normal view");
                // Esc from finished mode returns to normal view instead of closing popup
                driver.keyClick(Qt.Key_F, Qt.ShiftModifier);
                root.check(root.controller.finishedMode, "Shift+F re-enters finished view");
                driver.keyClick(Qt.Key_Escape);
                root.check(!root.controller.finishedMode && GlobalStates.clockPopupOpen, "Esc exits finished view before closing popup");
                driver.keyClick(Qt.Key_Escape);
                root.check(!GlobalStates.clockPopupOpen, "Second Escape closes popup");
                console.log("PASS: focus, keyboard navigation, search, selection stays on its row after start/stop, completion, Shift+T quick-add, Advanced composer, Shift+P push back, Shift+U undo, and Shift+F finished view");
                Qt.quit();
            }
        }
    }
}
