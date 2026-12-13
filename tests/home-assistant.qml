import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.sidebarRight.home

// Driven by test_home_assistant_ui.py against fake_home_assistant.py
ShellRoot {
    id: root
    property int phase: 0
    property int ticks: 0
    property real groupSetAt: 0
    property int slowStep: 0
    property real slowOffAt: 0

    FloatingWindow {
        id: window
        implicitWidth: 420
        implicitHeight: 420
        color: Appearance.colors.colLayer1
        Loader {
            id: widgetLoader
            anchors.fill: parent
            active: false
            sourceComponent: HomeWidget {
                sectionFocused: true
            }
        }
    }

    function check(value, message) {
        if (!value) {
            console.error("FAIL: " + message);
            Qt.quit();
            throw new Error(message);
        }
    }
    function key(k, modifiers = Qt.NoModifier) {
        return widgetLoader.item.handleKey({ key: k, modifiers: modifiers });
    }
    function light(id) {
        return HomeAssistant.lights[id] ?? {};
    }

    Component.onCompleted: {
        Config.blockWrites = true;
        Config.options.homeAssistant.url = Quickshell.env("TEST_HA_URL");
        Config.options.homeAssistant.lights = ["light.bedroom_lights", "light.bed_dimmable_light", "light.kitchen_dimmable_light", "light.test_group", "light.slow_light"];
        Config.options.homeAssistant.brightnessDelays = { "light.slow_light": 300 };
        // Never touch the real keyring: inject the token and mark the keyring as loaded
        KeyringStorage.loaded = true;
        widgetLoader.active = true;
        // Like at login: the token arrives from the keyring after the widget started
        Qt.callLater(() => KeyringStorage.keyringData = { homeAssistant: { token: "test-token" } });
    }

    Timer {
        interval: 150
        running: true
        repeat: true
        onTriggered: {
            root.ticks++;
            root.check(root.ticks < 150, "timeout in phase " + root.phase + ", status " + HomeAssistant.status);
            const w = widgetLoader.item;
            if (root.phase === 0) {
                if (HomeAssistant.status !== "connected" || Object.keys(HomeAssistant.lights).length < 3)
                    return;
                root.check(!root.light("light.bedroom_lights").dimmable, "on/off light is not dimmable");
                root.check(Math.abs(root.light("light.bed_dimmable_light").brightness - 128 / 255) < 0.01, "brightness read");
                root.check(!root.light("light.kitchen_dimmable_light").available, "unavailable light");
                root.check(HomeAssistant.lightList.map(l => l.id).join() === Config.options.homeAssistant.lights.join(), "config order");
                // Reopening the sidebar recreates the widget: the connection must stay as it is
                widgetLoader.active = false;
                widgetLoader.active = true;
                root.check(HomeAssistant.status === "connected", "reopening keeps the connection");
                root.key(Qt.Key_Space); // bedroom on
                root.phase = 1;
            } else if (root.phase === 1) {
                if (root.light("light.bedroom_lights").state !== "on")
                    return;
                root.check(HomeAssistant.status === "connected", "still connected after reopening");
                root.key(Qt.Key_J);
                root.check(w.selectedIndex === 1, "j selects the next light");
                root.key(Qt.Key_L); // 50 % -> 60 %
                root.phase = 2;
            } else if (root.phase === 2) {
                if (Math.abs(root.light("light.bed_dimmable_light").brightness - 0.6) > 0.01)
                    return;
                root.key(Qt.Key_L, Qt.ControlModifier); // 60 % -> 61 %
                root.phase = 21;
            } else if (root.phase === 21) {
                if (Math.abs(root.light("light.bed_dimmable_light").brightness - 0.61) > 0.001)
                    return;
                root.check(!root.key(Qt.Key_J, Qt.ControlModifier), "other Ctrl keys are left to the sidebar");
                root.key(Qt.Key_0); // 100 %, after the throttle window
                root.phase = 3;
            } else if (root.phase === 3) {
                if (root.light("light.bed_dimmable_light").brightness < 0.99)
                    return;
                window.contentItem.children[0].grabToImage(r => r.saveToFile(Quickshell.env("TEST_OUT_DIR") + "/home.png"));
                for (let i = 0; i < 4; i++)
                    root.key(Qt.Key_J);
                root.check(w.selectedIndex === 4, "j stops at the last light");
                root.key(Qt.Key_K);
                root.key(Qt.Key_K);
                root.key(Qt.Key_Space); // unavailable: nothing is sent
                root.key(Qt.Key_K);
                root.key(Qt.Key_Space); // bed light off
                root.phase = 4;
            } else if (root.phase === 4) {
                if (root.light("light.bed_dimmable_light").state !== "off")
                    return;
                root.check(root.light("light.bed_dimmable_light").brightness === 0, "off means brightness 0");
                root.check(root.light("light.test_group").isGroup, "group detected");
                HomeAssistant.setBrightness("light.test_group", 0.3, false); // dragging: shown, not sent
                HomeAssistant.setBrightness("light.test_group", 0.6, true); // released
                root.groupSetAt = Date.now();
                root.phase = 41;
            } else if (root.phase === 41) {
                // In-between reports (13/255 first, then the average) must not move the shown value yet
                if (Date.now() - root.groupSetAt < 1500) {
                    root.check(Math.abs(root.light("light.test_group").brightness - 0.6) < 0.01, "group keeps the set value while settling");
                    return;
                }
                root.phase = 42;
            } else if (root.phase === 42) {
                // Afterwards it shows what Home Assistant reports (the fake group's average: 90 % of the command)
                if (Math.abs(root.light("light.test_group").brightness - Math.round(153 * 0.9) / 255) > 0.01)
                    return;
                HomeAssistant.setBrightness("light.bed_dimmable_light", 0.3);
                root.phase = 43;
            } else if (root.phase === 43) {
                if (Math.abs((HomeAssistant.reported["light.bed_dimmable_light"]?.brightness ?? 0) - 0.3) > 0.01)
                    return;
                HomeAssistant.toggle("light.bed_dimmable_light"); // off
                root.phase = 44;
            } else if (root.phase === 44) {
                if (HomeAssistant.reported["light.bed_dimmable_light"]?.state !== "off")
                    return;
                HomeAssistant.toggle("light.bed_dimmable_light"); // on again
                root.check(Math.abs(root.light("light.bed_dimmable_light").brightness - 0.3) < 0.01,
                    "turning on shows the previous brightness, not 100 %: " + root.light("light.bed_dimmable_light").brightness);
                root.phase = 45;
            } else if (root.phase === 45) {
                if (HomeAssistant.reported["light.bed_dimmable_light"]?.state !== "on")
                    return;
                root.check(Math.abs(HomeAssistant.reported["light.bed_dimmable_light"].brightness - 0.3) < 0.01, "fake comes back at 30 %");
                // Delayed light: steps 20 % .. 90 %, 100 ms apart (faster than its 300 ms delay)
                root.slowStep = 2;
                root.phase = 46;
            } else if (root.phase === 46) {
                if (root.slowStep <= 9) {
                    HomeAssistant.setBrightness("light.slow_light", root.slowStep / 10);
                    root.check(Math.abs(root.light("light.slow_light").brightness - root.slowStep / 10) < 0.01, "delayed light shows each step at once");
                    root.slowStep++;
                    return;
                }
                root.phase = 47;
            } else if (root.phase === 47) {
                if (Math.abs((HomeAssistant.reported["light.slow_light"]?.brightness ?? 0) - 0.9) > 0.01)
                    return;
                // A change and a quick toggle: the waiting change must not turn the light back on
                HomeAssistant.setBrightness("light.slow_light", 0.5);
                HomeAssistant.toggle("light.slow_light");
                root.phase = 48;
            } else if (root.phase === 48) {
                if (HomeAssistant.reported["light.slow_light"]?.state !== "off")
                    return;
                root.slowOffAt = root.slowOffAt || Date.now();
                if (Date.now() - root.slowOffAt < 800)
                    return;
                root.check(HomeAssistant.reported["light.slow_light"].state === "off", "toggle cancels the waiting change");
                // A rejected token shows the setup form again
                KeyringStorage.keyringData = { homeAssistant: { token: "wrong" } };
                root.phase = 5;
            } else if (root.phase === 5) {
                if (HomeAssistant.status !== "authFailed")
                    return;
                root.check(w.needsSetup, "rejected token asks for a new one");
                console.log("PASS: Home Assistant widget");
                Qt.quit();
            }
        }
    }
}
