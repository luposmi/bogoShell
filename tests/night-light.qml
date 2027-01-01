import QtQuick
import QtTest
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.sidebarRight.nightLight

// Driven by test_night_light_ui.py: the night light panel's keyboard and mouse control, and how the schedule
// acts on the light. The script replaces hyprsunset, so the light is never the real one. Brightness and gamma
// get no keys that act.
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
        TestCase { // Real events, for the mouse and for keys that others see first
            id: input
            when: false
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
    function digits(text) {
        for (const digit of text)
            root.check(root.key(Qt.Key_0 + Number(digit)), "the digit " + digit + " is taken");
    }
    function equal(actual, expected, message) {
        root.check(actual === expected, `${message}: ${actual}, not ${expected}`);
    }
    // A full hour, so many hours from now
    readonly property int startHour: new Date().getHours()
    function hour(offset) {
        return String((root.startHour + offset + 48) % 24).padStart(2, "0") + ":00";
    }
    function checkMarked(row, message) {
        const top = row.mapToItem(dialog.marker.parent, 0, 0).y;
        root.check(dialog.selectedItem === row && Math.abs(dialog.marker.y + 2 - top) < 1 && Math.abs(dialog.marker.height - 4 - row.height) < 1,
            `${message}: marker at ${dialog.marker.y}, row at ${top}`);
    }
    function shot(name) {
        dialog.grabToImage(r => r.saveToFile(Quickshell.env("TEST_OUT_DIR") + `/night-light-${name}.png`));
    }

    Timer {
        running: true
        interval: 500
        repeat: true
        onTriggered: {
            const night = Config.options.light.night;
            if (root.phase === 0) {
                if (!Config.ready)
                    return;
                root.check(!Hyprsunset.temperatureActive, "night light is off on this screen (the test would change it otherwise)");
                night.automatic = false;
                night.from = root.hour(3); // Never around now, before "Automatic" goes on
                night.to = root.hour(5);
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
                // The times come with "Automatic" (off until here)
                root.equal(dialog.rows.length, 6, "no times while automatic is off");
                for (let i = 0; i < 6; i++)
                    root.key(Qt.Key_K);
                root.key(Qt.Key_J);
                root.key(Qt.Key_Space);
                root.equal(dialog.rows.length, 8, "the times appear with automatic");
                root.equal(dialog.selectedRow, 1, "Automatic stays selected");
                root.phase = 6;
            } else if (root.phase === 6) {
                root.check(!Hyprsunset.temperatureActive, "the light stays off outside the window");
                root.key(Qt.Key_J);
                night.from = "19:00";
                night.to = "06:30";
                root.key(Qt.Key_L);
                root.equal(night.from, "19:15", "l is a quarter later");
                root.key(Qt.Key_H);
                root.equal(night.from, "19:00", "h is a quarter earlier");
                root.key(Qt.Key_L, Qt.ShiftModifier);
                root.equal(night.from, "20:00", "Shift+l is an hour later");
                root.digits("2130");
                root.equal(night.from, "21:30", "four digits");
                root.digits("730");
                root.equal(night.from, "07:30", "three digits");
                root.digits("9");
                root.equal(night.from, "07:30", "not saved while typing");
                root.key(Qt.Key_Return);
                root.equal(night.from, "09:00", "the hour and Enter");
                root.digits("2");
                root.key(Qt.Key_Space);
                root.equal(night.from, "02:00", "one digit and Space");
                root.digits("29"); // The 9 cannot follow
                root.equal(dialog.selectedItem.typed, "2", "impossible hours are left out");
                root.key(Qt.Key_Backspace);
                root.digits("19607");
                root.equal(night.from, "19:07", "impossible minutes are left out");
                root.key(Qt.Key_L);
                root.equal(night.from, "19:15", "l goes to the next full quarter");
                root.digits("12");
                root.check(dialog.activeFocus, "the panel has the keyboard");
                input.keyClick(Qt.Key_Escape);
                root.equal(dialog.selectedItem.typed, "", "Esc forgets the digits");
                root.equal(night.from, "19:15", "and saves nothing");
                root.check(!root.dismissed, "and leaves the panel open");
                root.digits("0630");
                root.equal(night.from, "19:15", "both times cannot be the same");
                root.digits("0615");
                root.key(Qt.Key_L);
                root.equal(night.from, "06:45", "l steps over the other time");
                root.key(Qt.Key_H);
                root.equal(night.from, "06:15", "h as well");
                root.digits("2345");
                root.key(Qt.Key_L);
                root.equal(night.from, "00:00", "l goes past midnight");
                root.key(Qt.Key_H);
                root.equal(night.from, "23:45", "h goes back");
                root.digits("21");
                root.key(Qt.Key_J);
                root.equal(night.from, "21:00", "j saves what was typed");
                root.equal(dialog.selectedRow, 3, "and selects the end");
                root.digits("06");
                root.phase = 7;
            } else if (root.phase === 7) {
                root.checkMarked(dialog.rows[3], "the end is marked while it is typed");
                root.equal(dialog.rows[3].typed, "06", "its digits are kept");
                root.shot("typing-end");
                root.phase = 8;
            } else if (root.phase === 8) {
                root.key(Qt.Key_Escape);
                root.key(Qt.Key_K);
                root.digits("19");
                root.phase = 9;
            } else if (root.phase === 9) {
                root.checkMarked(dialog.rows[2], "the start is marked while it is typed");
                root.shot("typing-start");
                root.phase = 10;
            } else if (root.phase === 10) {
                root.key(Qt.Key_Return);
                root.equal(night.from, "19:00", "the start is saved");
                root.check(dialog.rows[4].mapToItem(dialog.rows[3], 0, 0).y >= dialog.rows[3].height + 4, "the slider keeps its distance");

                // Mouse: the buttons are left and right of the time
                const from = dialog.rows[2], to = dialog.rows[3], middle = from.height / 2;
                const plus = from.width - 22, time = from.width - 74, minus = from.width - 126;
                root.key(Qt.Key_K);
                input.mouseClick(from, plus, middle);
                root.equal(night.from, "19:15", "the + button");
                root.equal(dialog.selectedRow, 2, "a click selects the row");
                input.mouseClick(from, minus, middle);
                root.equal(night.from, "19:00", "the - button");
                input.mouseWheel(to, time, middle, 0, 120);
                root.equal(night.to, "06:45", "the wheel over the time");
                root.equal(dialog.selectedRow, 3, "the wheel selects the row");
                input.mouseWheel(to, time, middle, 0, -120);
                root.equal(night.to, "06:30", "the wheel back");
                input.mouseClick(from, time, middle);
                root.equal(dialog.selectedRow, 2, "a click on the time selects it");
                root.digits("21");
                input.mouseClick(to, 60, middle);
                root.equal(night.from, "21:00", "a click on another row saves what was typed");
                root.equal(from.typed, "", "nothing is left typed");
                root.key(Qt.Key_L);
                root.equal(night.to, "06:45", "keys go on after a click");

                // Closing in the middle of a time
                root.digits("1");
                dialog.show = false;
                dialog.show = true;
                root.equal(night.to, "06:45", "half a time is forgotten when the panel closes");
                root.equal(dialog.selectedRow, 0, "the first row is selected again");

                night.from = root.hour(3);
                night.to = root.hour(5);
                root.phase = 11;
            } else if (root.phase === 11) {
                root.check(!Hyprsunset.temperatureActive, "off outside the window");
                root.check(!dialog.rows[0].checked, "and so is the switch");
                night.from = root.hour(-1);
                root.phase = 12;
            } else if (root.phase === 12) {
                root.check(Hyprsunset.temperatureActive, "a start before now turns the light on at once");
                root.check(Hyprsunset.manualActive === undefined, "that is not taken for a manual choice");
                root.check(dialog.rows[0].checked, "the switch follows");
                root.key(Qt.Key_Space);
                root.check(!Hyprsunset.temperatureActive && Hyprsunset.manualActive === false, "Enable now turns it off by hand");
                night.from = root.hour(-2);
                root.phase = 13;
            } else if (root.phase === 13) {
                root.check(!Hyprsunset.temperatureActive, "a change that does not matter now leaves the manual choice");
                night.from = root.hour(3);
                root.phase = 14;
            } else if (root.phase === 14) {
                root.check(!Hyprsunset.temperatureActive, "off outside the window again");
                night.from = root.hour(-1);
                root.phase = 15;
            } else if (root.phase === 15) {
                root.check(Hyprsunset.temperatureActive, "the schedule works again after the manual choice");
                root.check(dialog.rows[0].checked, "the switch still follows after it was flipped");
                night.from = root.hour(-3);
                night.to = root.hour(-1);
                root.phase = 16;
            } else if (root.phase === 16) {
                root.check(!Hyprsunset.temperatureActive, "an end before now turns the light off at once");
                root.key(Qt.Key_J);
                root.key(Qt.Key_Space);
                root.equal(dialog.rows.length, 6, "the times go with automatic");
                root.check(dialog.selectedItem === dialog.rows[1] && !night.automatic, "Automatic is still selected");
                root.check(!root.dismissed, "nothing closed the panel so far");
                input.keyClick(Qt.Key_Escape);
                root.check(root.dismissed, "Esc closes the panel");
                console.log("PASS: night light panel keyboard (select, switch, adjust, scroll, Esc), schedule (type, step, mouse, acts at once)");
                Qt.quit();
            }
        }
    }

    Timer {
        running: true
        interval: 40000
        onTriggered: root.check(false, "timed out in phase " + root.phase)
    }
}
