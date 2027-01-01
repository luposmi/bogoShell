import QtQuick
import QtTest
import Quickshell
import qs
import qs.modules.common
import qs.modules.ii.overlay
import qs.services

// test_overlay_ui.py --lifecycle, in the nested compositor only.
ShellRoot {
    id: root
    Overlay {}
    Window { id: target; title: "Overlay focus target"; width: 400; height: 300; visible: true }
    Window { id: other; title: "Overlay previous window"; width: 400; height: 300 }
    TestCase { id: driver; when: false; name: "OverlayLifecycle" }

    property int step: 0
    property var original
    readonly property var processes: OverlayContext.widget("processes")
    function check(ok, message) {
        if (!ok) {
            console.error("FAIL: " + message);
            Qt.quit();
            throw new Error(message);
        }
    }

    Component.onCompleted: Persistent.states.overlay.open = ["processes"]

    Timer {
        interval: 800 // Longer than the keyboard handover and window retention timers
        running: true
        repeat: true
        onTriggered: {
            if (root.step === 0) {
                other.visible = true;
            } else if (root.step === 1) {
                root.check(other.active, "the previous window has focus");
                GlobalStates.overlayOpen = true;
            } else if (root.step === 2) {
                root.original = root.processes;
                root.check(root.original && MenuFocus.topActive, "the overlay has focus");
                driver.parent = MenuFocus.top.contentItem;
                driver.keyClick(Qt.Key_Escape);
                root.check(!GlobalStates.overlayOpen && root.processes === root.original, "Esc retains the same widgets");
                GlobalStates.overlayOpen = true;
            } else if (root.step === 3) {
                root.check(root.original && root.processes === root.original && MenuFocus.topActive, "rapid reopen cancels unload");
                driver.keyClick(Qt.Key_P);
                root.check(root.processes.pinned, "processes pinned");
                const win = HyprlandData.windowList.find(w => w.title === target.title);
                root.check(win, "found the target window");
                // Select a synthetic group so this test doesn't depend on CPU ranking or PID grouping.
                root.processes.groups = [{ key: "target", address: win.address, name: win.title, windowClass: "", rss: 0, cpu: 0 }];
                driver.keyClick(Qt.Key_Return);
                root.check(!GlobalStates.overlayOpen && WindowFocus.pendingLayer === "", "focus does not wait for overlay removal");
            } else if (root.step === 4) {
                root.check(target.active && !MenuFocus.yielding && !WindowFocus.pendingAddress, "target got the keyboard");
                root.check(root.original && root.processes === root.original && root.processes.visible, "pin survives closing");
                GlobalStates.overlayOpen = true;
            } else if (root.step === 5) {
                driver.keyClick(Qt.Key_P);
                driver.keyClick(Qt.Key_Escape);
                root.check(!GlobalStates.overlayOpen && !root.processes.pinned, "unpinned and closed");
            } else {
                root.check(!root.processes && !MenuFocus.top, "unloaded after handover");
                console.log("PASS: overlay reuse, rapid reopening, pinned process focus and unload");
                Qt.quit();
            }
            root.step++;
        }
    }
}
