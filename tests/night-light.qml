import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.sidebarRight.nightLight

// Driven by test_night_light_ui.py: the night light panel's keyboard control. Only the rows that change
// the (temporary) config get keys that act; brightness, gamma and "Enable now" act on the real screen.
ShellRoot {
    id: root
    property int phase: 0
    property bool dismissed: false

    PanelWindow {
        id: window
        screen: Quickshell.screens[0]
        anchors {
            top: true
            right: true
        }
        implicitWidth: 420
        implicitHeight: 500 // Shorter than the panel, so it has to scroll
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "quickshell:night-light-test"
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        mask: Region {}
        NightLightDialog {
            id: dialog
            anchors.fill: parent
            backgroundHeight: 480
            show: false
            onDismiss: root.dismissed = true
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
        const event = { key: code, modifiers: modifiers, text: "", accepted: false, isAutoRepeat: false };
        dialog.handleKey(event);
        return event.accepted;
    }
    function shot(name) {
        dialog.grabToImage(r => r.saveToFile(Quickshell.env("TEST_OUT_DIR") + `/night-light-${name}.png`));
    }

    Timer {
        running: true
        interval: 900
        repeat: true
        onTriggered: {
            const night = Config.options.light.night;
            if (root.phase === 0) {
                if (!Config.ready)
                    return;
                root.check(!Hyprsunset.temperatureActive, "night light is off on this screen (the test would change it otherwise)");
                night.automatic = false;
                night.colorTemperature = 5000;
                dialog.show = true;
                root.phase = 1;
            } else if (root.phase === 1) {
                root.check(dialog.selectedRow === 0, "the first row is selected when the panel opens");
                root.key(Qt.Key_K);
                root.check(dialog.selectedRow === 0, "k stops at the first row");
                root.check(root.key(Qt.Key_J) && dialog.selectedRow === 1, "j selects the next row");

                // Automatic: Space flips it, l switches on, h off
                root.key(Qt.Key_Space);
                root.check(night.automatic === true, "Space flips the switch");
                root.key(Qt.Key_Return);
                root.check(night.automatic === false, "Enter flips it back");
                root.key(Qt.Key_L);
                root.check(night.automatic === true, "l switches on");
                root.key(Qt.Key_L);
                root.check(night.automatic === true, "l again keeps it on");
                root.key(Qt.Key_H);
                root.check(night.automatic === false, "h switches off");

                // Intensity runs from 6500K (left) to 1200K (right)
                root.key(Qt.Key_Down);
                root.check(dialog.selectedRow === 2, "Down selects the intensity");
                root.key(Qt.Key_L);
                root.check(night.colorTemperature === 5000 - 265, "l moves the handle right (warmer): " + night.colorTemperature);
                root.key(Qt.Key_Left);
                root.check(night.colorTemperature === 5000, "Left moves it back: " + night.colorTemperature);
                root.key(Qt.Key_H, Qt.ShiftModifier);
                root.check(night.colorTemperature === 6060, "Shift+h is a big step: " + night.colorTemperature);
                root.key(Qt.Key_H, Qt.ShiftModifier);
                root.check(night.colorTemperature === 6500, "it stops at the end: " + night.colorTemperature);
                root.phase = 2;
            } else if (root.phase === 2) {
                root.shot("intensity");
                root.phase = 3;
            } else if (root.phase === 3) {
                for (let i = 0; i < 6; i++)
                    root.key(Qt.Key_J);
                root.check(dialog.selectedRow === dialog.rows.length - 1, "j stops at the last row: " + dialog.selectedRow);
                const flick = dialog.flickable;
                root.check(flick.contentY > 0, "the panel scrolls to the selected row: " + flick.contentY);
                root.key(Qt.Key_Up);
                root.check(dialog.selectedRow === dialog.rows.length - 2, "Up goes back");
                root.check(!root.key(Qt.Key_Q), "other keys are left alone");
                root.phase = 4;
            } else if (root.phase === 4) {
                root.shot("bottom");
                root.phase = 5;
            } else if (root.phase === 5) {
                root.key(Qt.Key_Escape);
                root.check(root.dismissed, "Esc closes the panel");
                console.log("PASS: night light panel keyboard (select, switch, adjust, scroll, Esc)");
                Qt.quit();
            }
        }
    }

    Timer {
        running: true
        interval: 30000
        onTriggered: root.check(false, "timed out in phase " + root.phase)
    }
}
