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
            root.check(root.ticks < 120, "UI timeout phase " + root.phase);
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
                root.check(root.controller.selectedUuid === root.activeUuid && Taskwarrior.activeTasks.length === 0, "UUID selection follows stop");
                driver.keyClick(Qt.Key_S, Qt.ShiftModifier);
                root.phase = 2;
            } else if (root.phase === 2 && !Taskwarrior.pendingStates[root.activeUuid] && Taskwarrior.currentJob === null) {
                root.check(root.controller.selectedUuid === root.activeUuid && Taskwarrior.activeTasks.length === 1, "UUID selection follows start");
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
                driver.keyClick(Qt.Key_Escape);
                root.check(!GlobalStates.clockPopupOpen, "Escape closes popup");
                console.log("PASS: focus, keyboard navigation, search, UUID selection and completion");
                Qt.quit();
            }
        }
    }
}
