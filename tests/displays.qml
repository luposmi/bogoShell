import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.overlay

// Driven by test_displays_ui.py, which adds the virtual monitor BOGOTEST-1 right of the real ones.
// Only BOGOTEST-1 is changed: the real monitors keep their settings (no rule is sent for them).
ShellRoot {
    id: root
    property int phase: 0
    property string step: ""
    readonly property string testName: "BOGOTEST-1"

    PanelWindow {
        id: window
        screen: Quickshell.screens.find(screen => screen.name !== root.testName) ?? Quickshell.screens[0]
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "quickshell:displays-test"
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        mask: Region {}
        OverlayContent {
            id: content
            anchors.fill: parent
        }
    }

    function check(value, message) {
        if (!value) {
            console.error("FAIL: " + message);
            Qt.quit();
            throw new Error(message);
        }
    }
    function key(code, modifiers = Qt.NoModifier) {
        const event = { key: code, modifiers: modifiers, text: "", accepted: true, isAutoRepeat: false };
        content.handleKey(event);
        return event.accepted;
    }
    readonly property var widget: OverlayContext.widget("displays")
    function live(name) { // As Hyprland reports it
        return DisplayConfig.entries.find(entry => entry.name === name);
    }
    function drafted(name) {
        return root.widget.draft.find(entry => entry.name === name);
    }
    function selectTest() {
        while (root.widget.selected.name !== root.testName)
            root.key(Qt.Key_N);
    }
    function shot(name) {
        content.grabToImage(r => r.saveToFile(Quickshell.env("TEST_OUT_DIR") + `/displays-${name}.png`));
    }
    property var realBefore: null

    Component.onCompleted: {
        Persistent.states.overlay.open = ["displays"];
        Persistent.states.overlay.displays.x = 600;
        Persistent.states.overlay.displays.y = 200;
        GlobalStates.overlayOpen = true;
    }

    Timer {
        running: true
        interval: 1200
        repeat: true
        onTriggered: {
            const test = root.live(root.testName);
            if (root.phase === 0) { // The virtual monitor is there, beside the others
                if (!root.widget || !test || DisplayConfig.applying)
                    return;
                root.realBefore = JSON.stringify(DisplayConfig.entries.filter(entry => entry.name !== root.testName));
                root.check(OverlayContext.focusedWidget === "displays", "the only open widget has the keyboard");
                root.selectTest();
                root.check(!root.widget.edited, "nothing edited yet");

                // Edits stay in the draft
                root.key(Qt.Key_S);
                root.check(root.drafted(root.testName).scale === 1.25, "s scales the selected monitor");
                root.check(root.widget.edited && root.live(root.testName).scale === 1, "the draft is not applied");
                root.key(Qt.Key_6);
                root.check(Persistent.states.overlay.open.includes("displays") && content.notice !== "", "6 again does not close it with changes: " + content.notice);
                root.key(Qt.Key_Escape);
                root.check(!root.widget.edited && root.drafted(root.testName).scale === 1, "Esc discards the draft");
                root.check(GlobalStates.overlayOpen, "and keeps the overlay open");

                // j: down the right side (centered, bottom aligned), then below the real monitors
                const trail = [];
                for (let i = 0; i < 4 && root.drafted(root.testName).x >= test.x; i++) {
                    root.key(Qt.Key_J);
                    trail.push(`${root.drafted(root.testName).x},${root.drafted(root.testName).y}`);
                }
                const placed = root.drafted(root.testName);
                root.check(trail.length >= 2 && Number(trail[0].split(",")[1]) > 0, "the first j goes down the side: " + trail);
                root.check(placed.y > 0 && placed.x < test.x, `j ends below: ${trail}`);
                root.key(Qt.Key_T);
                root.check(root.drafted(root.testName).transform === 1, "t rotates");
                root.key(Qt.Key_T);
                root.key(Qt.Key_T);
                root.key(Qt.Key_T);
                root.check(root.drafted(root.testName).transform === 0, "four rotations are none");
                root.shot("draft");
                root.step = JSON.stringify({ x: root.drafted(root.testName).x, y: root.drafted(root.testName).y });
                root.key(Qt.Key_Return);
                root.check(DisplayConfig.confirming, "Enter applies and asks to keep it");
                root.phase = 1;
            } else if (root.phase === 1) { // Applied; Esc reverts
                const wanted = JSON.parse(root.step);
                if (DisplayConfig.applying || test.x !== wanted.x || test.y !== wanted.y)
                    return;
                root.check(JSON.stringify(DisplayConfig.entries.filter(entry => entry.name !== root.testName)) === root.realBefore,
                    "the real monitors are unchanged");
                root.shot("confirm");
                root.check(DisplayConfig.secondsLeft > 0 && DisplayConfig.secondsLeft <= 15, "the countdown runs: " + DisplayConfig.secondsLeft);
                root.key(Qt.Key_Escape);
                root.check(!DisplayConfig.confirming, "Esc reverts");
                root.phase = 2;
            } else if (root.phase === 2) { // Back beside the others; apply again and keep
                if (DisplayConfig.applying || test.y !== 0 || test.x === 0)
                    return;
                root.check(!DisplayConfig.hasProfile, "nothing saved after reverting");
                root.selectTest();
                root.key(Qt.Key_S);
                root.key(Qt.Key_Return);
                root.phase = 3;
            } else if (root.phase === 3) {
                if (DisplayConfig.applying || test.scale !== 1.25)
                    return;
                root.key(Qt.Key_Return);
                root.check(!DisplayConfig.confirming, "Enter keeps it");
                root.phase = 4;
            } else if (root.phase === 4) { // Saved as the profile of these monitors
                if (!DisplayConfig.hasProfile)
                    return;
                const saved = DisplayConfig.profiles[DisplayConfig.key].find(item => item.id === test.id);
                root.check(saved && saved.scale === 1.25, "the profile has the kept scale");
                root.check(DisplayConfig.profiles[DisplayConfig.key].length === DisplayConfig.entries.length, "and every monitor");
                // The countdown reverts by itself
                root.selectTest();
                root.key(Qt.Key_S, Qt.ShiftModifier);
                root.check(root.drafted(root.testName).scale === 1, "S scales back");
                root.key(Qt.Key_Return);
                root.phase = 5;
            } else if (root.phase === 5) {
                if (DisplayConfig.confirming || DisplayConfig.applying || test.scale !== 1.25)
                    return;
                console.log("PASS: displays widget (draft, keys, apply, revert, keep, profile, countdown)");
                Qt.quit();
            }
        }
    }

    Timer {
        running: true
        interval: 60000
        onTriggered: root.check(false, "timed out in phase " + root.phase)
    }
}
