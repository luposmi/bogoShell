import QtQuick
import QtTest
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.sidebarRight

ShellRoot {
    id: root
    property int phase: 0
    property int ticks: 0

    PanelWindow {
        id: window
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "quickshell:timer-notif-test"
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: 460
        implicitHeight: 900
        color: "transparent"

        SidebarRightContent {
            id: sidebar
            anchors.fill: parent
        }
    }

    TestCase { id: driver; when: false; name: "TimerNotification" }

    function check(cond, msg) {
        if (!cond) {
            console.error("FAIL: " + msg);
            Qt.quit();
            throw new Error(msg);
        }
    }

    Component.onCompleted: Config.blockWrites = true

    Timer {
        interval: 150
        running: true
        repeat: true
        onTriggered: {
            root.ticks++;
            root.check(root.ticks < 80, "timeout at phase " + root.phase);
            if (!Persistent.ready)
                return;

            const notice = driver.qtest_results.findChild(sidebar, "activeTimerNotification");
            const remaining = driver.qtest_results.findChild(sidebar, "activeTimerRemainingText");
            const toggleBtn = driver.qtest_results.findChild(sidebar, "activeTimerToggleButton");
            const resetBtn = driver.qtest_results.findChild(sidebar, "activeTimerResetButton");
            if (!notice || !remaining || !toggleBtn || !resetBtn)
                return;

            function switchTab(letter) {
                sidebar.focusSection = "notifications";
                const key = Qt.Key_A + (letter.charCodeAt(0) - 97);
                sidebar.handleShortcutKey({ key: key, modifiers: Qt.NoModifier, text: letter });
            }

            function pressNotifKey(key) {
                sidebar.focusSection = "notifications";
                sidebar.handleShortcutKey({ key: key, modifiers: Qt.NoModifier, text: "" });
            }

            if (root.phase === 0) {
                // Start on Timer tab with timer idle
                TimerService.resetTimer();
                Persistent.states.sidebar.bottomGroup.collapsed = false;
                switchTab("t");
                root.phase = 1;
            } else if (root.phase === 1) {
                root.check(!notice.visible, "idle timer does not show notification");
                TimerService.startTimer(125); // 02:05
                root.phase = 2;
            } else if (root.phase === 2) {
                root.check(TimerService.timerRunning, "timer is running");
                root.check(!notice.visible, "running timer stays hidden while Timer widget is open");
                // Move to Calendar widget
                switchTab("c");
                root.phase = 3;
            } else if (root.phase === 3) {
                root.check(notice.visible, "notification appears after moving to Calendar widget");
                root.check(/^02:0[3-5]$/.test(remaining.text), "remaining time formatted cleanly: " + remaining.text);
                // Return focus to notifications: timer notification should be selected at the top
                sidebar.focusSection = "notifications";
                root.check(notice.selected, "timer notification is selected at the top of notifications");
                // Space pauses the timer while selected
                pressNotifKey(Qt.Key_Space);
                root.phase = 31;
            } else if (root.phase === 31) {
                root.check(!TimerService.timerRunning, "Space pauses selected timer notification");
                root.check(notice.visible && notice.selected, "paused timer notification stays visible and selected");
                // Space again resumes the timer
                pressNotifKey(Qt.Key_Space);
                root.phase = 32;
            } else if (root.phase === 32) {
                root.check(TimerService.timerRunning, "Space resumes selected timer notification");
                // j moves selection down from timer to the first real notification
                pressNotifKey(Qt.Key_J);
                root.check(!notice.selected, "j moves selection down to the regular notification list");
                // k moves selection back up onto the timer notification
                pressNotifKey(Qt.Key_K);
                root.check(notice.selected, "k moves selection back up to the timer notification");
                // x removes/cancels the timer notification without deleting the regular notification
                pressNotifKey(Qt.Key_X);
                root.phase = 33;
            } else if (root.phase === 33) {
                root.check(!TimerService.timerRunning && TimerService.timerAtStart, "x cancels selected timer");
                root.check(!notice.visible, "timer notification hides after x");
                root.check(Notifications.list.length === 1, "regular notification is untouched when canceling timer with x");
                // Restart timer and test tab switches + collapse + mouse controls
                TimerService.startTimer(125);
                switchTab("t");
                root.phase = 4;
            } else if (root.phase === 4) {
                root.check(!notice.visible, "notification hides when returning to Timer widget");
                // Collapse bottom widget while on Timer tab
                Persistent.states.sidebar.bottomGroup.collapsed = true;
                root.phase = 5;
            } else if (root.phase === 5) {
                root.check(notice.visible, "notification appears when bottom widget is collapsed");
                // Expand and switch to Home widget
                switchTab("h");
                root.phase = 6;
            } else if (root.phase === 6) {
                root.check(notice.visible, "notification appears on Home widget");
                // Pause directly from the notification card
                driver.mouseClick(toggleBtn, toggleBtn.width / 2, toggleBtn.height / 2);
                root.phase = 7;
            } else if (root.phase === 7) {
                root.check(!TimerService.timerRunning, "pause button pauses timer");
                root.check(notice.visible, "notification stays visible while paused from the banner");
                // Resume from the notification card
                driver.mouseClick(toggleBtn, toggleBtn.width / 2, toggleBtn.height / 2);
                root.phase = 8;
            } else if (root.phase === 8) {
                root.check(TimerService.timerRunning, "resume button resumes timer");
                // Click the card body to jump back to Timer tab
                driver.mouseClick(notice, 40, notice.height - 10);
                root.phase = 9;
            } else if (root.phase === 9) {
                root.check(Persistent.states.sidebar.bottomGroup.tab === 1, "clicking card opens Timer widget: tab=" + Persistent.states.sidebar.bottomGroup.tab);
                root.check(!notice.visible, "notification hides after jumping to Timer widget");
                // Switch to Calendar and cancel timer from the notification card
                switchTab("c");
                root.phase = 10;
            } else if (root.phase === 10) {
                root.check(notice.visible, "notification reappears on Calendar widget");
                driver.mouseClick(resetBtn, resetBtn.width / 2, resetBtn.height / 2);
                root.phase = 11;
            } else if (root.phase === 11) {
                root.check(!TimerService.timerRunning && TimerService.timerAtStart, "cancel button resets timer");
                root.check(!notice.visible, "notification hides after canceling timer");
                console.log("PASS: active timer notification shows on other widgets/collapse, updates remaining time, pauses/resumes, opens timer on click, and hides on cancel");
                Qt.quit();
            }
        }
    }
}
