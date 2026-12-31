import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.overlay

// Driven by test_overlay_ui.py: the Super+G overlay with all widgets on live data, keyboard only.
// It never confirms ending a process or deleting/copying a clipboard entry and never changes
// the power profile: d is always cancelled with Esc, Enter and e are not pressed.
ShellRoot {
    id: root
    property int phase: 0
    property point home

    PanelWindow {
        id: window
        screen: Quickshell.screens[0]
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "quickshell:overlay-test"
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        mask: Region {} // Clicks go through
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
    function widget(identifier) {
        return OverlayContext.widget(identifier);
    }
    // Each open widget is still its own type: when the model updated rows in place after a widget in
    // the middle closed, frames took the next widget's identifier and kept their own content
    function checkWidgetTypes(when) {
        for (const item of OverlayContext.widgetItems) {
            const type = item.identifier.charAt(0).toUpperCase() + item.identifier.slice(1);
            root.check(String(item).startsWith(type + "_"), `${when}: the ${item.identifier} widget is a ${String(item).split("_")[0]}`);
        }
    }
    function shot(name) {
        content.grabToImage(r => r.saveToFile(Quickshell.env("TEST_OUT_DIR") + `/overlay-${name}.png`));
    }

    Component.onCompleted: {
        Persistent.states.overlay.open = ["recorder", "resources", "processes", "clipboard"];
        Persistent.states.overlay.processes.x = 480;
        Persistent.states.overlay.clipboard.x = 940;
        Persistent.states.overlay.resources.x = 1440;
        Persistent.states.overlay.resources.y = 160;
        GlobalStates.overlayOpen = true;
    }

    Timer {
        running: true
        interval: 1500
        repeat: true
        onTriggered: {
            const processes = root.widget("processes");
            const clipboard = root.widget("clipboard");
            const resources = root.widget("resources");
            if (root.phase === 0) { // Data arrives: processes need two top frames
                if (!processes || processes.groups.length === 0 || SystemSensors.diskTotal === 0
                        || !Number.isFinite(SystemSensors.cpuTemp) || clipboard.shown.length === 0)
                    return;
                root.check(OverlayContext.focusedWidget === "recorder", "the first open widget has the keyboard: " + OverlayContext.focusedWidget);
                root.check(processes.x === 480 && clipboard.x === 940, `widgets stay where they were saved: ${processes.x}, ${clipboard.x}`);
                root.check(Number.isFinite(SystemSensors.cpuTemp) && SystemSensors.cpuTemp > 10, "CPU temperature: " + SystemSensors.cpuTemp);
                root.check(Number.isFinite(SystemSensors.gpuTemp), "GPU temperature: " + SystemSensors.gpuTemp);
                root.check(Number.isFinite(SystemSensors.gpuBusy), "GPU load: " + SystemSensors.gpuBusy);
                root.check(processes.groups.some(g => g.windowClass !== ""), "some processes are grouped under their window: windows "
                    + JSON.stringify((HyprlandData.windowList ?? []).map(w => w.pid)) + " groups " + JSON.stringify(processes.groups.slice(0, 5).map(g => [g.pid, g.name])));
                root.check(processes.groups.some(g => g.protected), "protected entries are marked");
                root.check(clipboard.shown.length > 0, "clipboard entries are listed");
                root.shot("start");
                root.phase = 1;
            } else if (root.phase === 1) {
                // Number keys focus widgets; the widget gets its keys
                root.key(Qt.Key_3);
                root.check(OverlayContext.focusedWidget === "processes" && processes.keyboardFocused, "3 focuses the task killer");
                processes.select(0);
                const first = processes.selectedKey;
                root.key(Qt.Key_J);
                root.check(processes.selectedKey !== first && processes.selectedIndex === 1, "j selects the next entry: index " + processes.selectedIndex);
                root.key(Qt.Key_K);
                root.check(processes.selectedKey === first, "k goes back");
                root.key(Qt.Key_S);
                root.check(Persistent.states.overlay.processes.sortBy === "memory", "s sorts by memory");
                root.check(processes.groups.every((g, i) => i === 0 || processes.groups[i - 1].rss >= g.rss), "sorted by memory");
                root.key(Qt.Key_S);
                root.check(Persistent.states.overlay.processes.sortBy === "cpu", "s sorts by CPU again");

                // d arms, Esc cancels, nothing is ended and the overlay stays open
                const unprotected = processes.groups.findIndex(g => !g.protected);
                processes.select(unprotected);
                root.key(Qt.Key_D);
                root.check(processes.armedSignal === "TERM", "d arms ending");
                root.shot("armed");
                root.key(Qt.Key_Escape);
                root.check(processes.armedSignal === "" && GlobalStates.overlayOpen, "Esc cancels only the armed d");
                const guarded = processes.groups.findIndex(g => g.protected);
                processes.select(guarded);
                root.key(Qt.Key_D);
                root.check(processes.armedSignal === "" && processes.status.includes("protected"), "protected entries cannot be armed: " + processes.status);

                // Search: / opens it, the filter matches member processes too, Enter keeps it, Esc clears it
                const all = processes.allGroups.length;
                root.key(Qt.Key_Slash);
                root.check(processes.searching, "/ starts the task search");
                processes.setSearch("isolated web");
                root.check(processes.groups.length > 0 && processes.groups.every(g => g.members.some(m => m.toLowerCase().includes("isolated web"))),
                    "the search finds groups by their processes: " + processes.groups.map(g => g.name));
                processes.endSearch(true);
                root.check(!processes.searching && processes.search === "isolated web", "Enter keeps the filter");
                root.key(Qt.Key_D);
                root.check(processes.armedSignal === "TERM" || processes.selected.protected, "list keys work on the results");
                root.key(Qt.Key_Escape);
                root.check(processes.armedSignal === "" && processes.search === "isolated web", "the first Esc only cancels d");
                root.key(Qt.Key_Escape);
                root.check(processes.search === "" && GlobalStates.overlayOpen && processes.allGroups.length > 0, "the next Esc clears the search");
                root.check(processes.groups.length === Math.min(40, processes.allGroups.length), "all entries are back");
                root.key(Qt.Key_Slash);
                processes.setSearch("zzzz-no-such-process");
                root.check(processes.groups.length === 0, "nothing matches");
                processes.endSearch(false);

                // Clipboard: j, search, d armed and cancelled
                root.key(Qt.Key_4);
                root.check(OverlayContext.focusedWidget === "clipboard", "4 focuses the clipboard");
                root.key(Qt.Key_J);
                root.check(clipboard.selectedIndex === Math.min(1, clipboard.shown.length - 1), "j in the clipboard");
                root.key(Qt.Key_D);
                root.check(clipboard.deleteArmed, "d arms deleting");
                root.key(Qt.Key_Escape);
                root.check(!clipboard.deleteArmed && GlobalStates.overlayOpen, "Esc cancels the delete");
                root.key(Qt.Key_Slash);
                root.check(clipboard.searching, "/ starts the search");
                clipboard.search = "zzzzqqqq-no-such-entry";
                root.check(clipboard.shown.length === 0, "the search filters");
                clipboard.endSearch();
                root.check(!clipboard.searching && clipboard.shown.length > 0, "ending the search shows all again");

                // Resources: h/l switch the graph
                root.key(Qt.Key_2);
                const tab = Persistent.states.overlay.resources.tabIndex;
                root.key(Qt.Key_L);
                root.check(Persistent.states.overlay.resources.tabIndex === (tab + 1) % 4, "l shows the next graph");
                root.check(OverlayContext.widgetItems.every(w => String(w).toLowerCase().startsWith(w.identifier.toLowerCase())),
                    "every widget has its own identifier: " + OverlayContext.widgetItems.map(w => w.identifier + "=" + w));
                while (Persistent.states.overlay.resources.tabIndex !== 3)
                    root.key(Qt.Key_L);

                // f shows all graphs and keeps the widget on the screen; f again goes back
                const resources2 = root.widget("resources");
                // In the corner, so expanding has to move it
                root.home = Qt.point(content.width - resources2.width, 300);
                Persistent.states.overlay.resources.x = root.home.x;
                Persistent.states.overlay.resources.y = root.home.y;
                resources2.keepOnScreen();
                root.key(Qt.Key_F);
                root.check(Persistent.states.overlay.resources.expanded, "f shows all graphs");
                root.key(Qt.Key_H);
                root.check(Persistent.states.overlay.resources.tabIndex === 3, "h/l do nothing with all graphs shown");
                root.phase = 10;
                return;
            } else if (root.phase === 10) {
                // The GPU's history is kept with the others; its sensor may answer later. If it never does, the test times out here.
                if (ResourceUsage.gpuUsageHistory.length < 2 && ResourceUsage.gpuUsageHistory.length !== ResourceUsage.cpuUsageHistory.length)
                    return;
                const resources2 = root.widget("resources");
                root.check(resources2.width >= 620, "the widget is wider: " + resources2.width);
                root.check(resources2.x + resources2.width <= content.width + 1, "it stays on the screen: " + resources2.x + "+" + resources2.width);
                root.check(resources2.x < root.home.x && resources2.x + resources2.width <= content.width, `expanding moves it in from the edge: ${resources2.x}`);
                // Overlapping widgets are not see-through, and the one with the keyboard is on top
                const clipboard2 = root.widget("clipboard");
                root.check(!root.widget("recorder").overlapping, "a widget on its own keeps its see-through background");
                Persistent.states.overlay.clipboard.x = resources2.x - 100;
                Persistent.states.overlay.clipboard.y = resources2.y + 40;
                clipboard2.keepOnScreen();
                root.phase = 13;
                return;
            } else if (root.phase === 13) {
                const resources2 = root.widget("resources");
                const clipboard2 = root.widget("clipboard");
                root.check(resources2.overlapping && clipboard2.overlapping && resources2.contentItem.solid, "overlapping widgets are solid");
                root.check(resources2.z > clipboard2.z, "the focused widget is on top");
                root.shot("expanded");
                Persistent.states.overlay.clipboard.x = 940;
                clipboard2.keepOnScreen();
                root.phase = 11;
                return;
            } else if (root.phase === 11) {
                const resources2 = root.widget("resources");
                root.key(Qt.Key_F);
                root.check(!Persistent.states.overlay.resources.expanded, "f goes back to one graph");
                root.phase = 12;
                return;
            } else if (root.phase === 12) {
                const resources2 = root.widget("resources");
                root.check(resources2.x === root.home.x && resources2.y === root.home.y,
                    `going back to one graph returns it to the corner: ${resources2.x},${resources2.y} vs ${root.home.x},${root.home.y}`);

                // The number of the focused widget again closes it, unless something is armed
                root.key(Qt.Key_3);
                const killer = root.widget("processes");
                killer.select(killer.groups.findIndex(g => !g.protected));
                root.key(Qt.Key_D);
                root.key(Qt.Key_3);
                root.check(Persistent.states.overlay.open.includes("processes") && content.notice.includes("first"),
                    "an armed d keeps it open and says why: " + content.notice);
                root.key(Qt.Key_Escape);
                root.check(GlobalStates.overlayOpen && killer.armedSignal === "", "Esc cancels");
                root.key(Qt.Key_3);
                root.check(!Persistent.states.overlay.open.includes("processes"), "3 again closes the task killer");
                root.checkWidgetTypes("after closing the third of four widgets");
                root.check(OverlayContext.focusedWidget !== "processes", "the keyboard moves on");
                root.key(Qt.Key_3);
                root.check(Persistent.states.overlay.open.includes("processes") && OverlayContext.focusedWidget === "processes", "3 opens it again");
                root.key(Qt.Key_2);

                // Overlay keys: Tab, p, x, ?
                root.key(Qt.Key_Tab);
                root.check(OverlayContext.focusedWidget === "processes", "Tab goes to the next open widget: " + OverlayContext.focusedWidget);
                root.key(Qt.Key_P);
                root.check(Persistent.states.overlay.processes.pinned && root.widget("processes").pinned, "p pins the focused widget");
                root.key(Qt.Key_P);
                root.check(!Persistent.states.overlay.processes.pinned, "p unpins");
                root.key(Qt.Key_1);
                root.key(Qt.Key_X);
                root.check(!Persistent.states.overlay.open.includes("recorder"), "x closes the widget");
                root.check(OverlayContext.focusedWidget !== "recorder", "the keyboard moves on");
                root.key(Qt.Key_1);
                root.check(Persistent.states.overlay.open.includes("recorder") && OverlayContext.focusedWidget === "recorder", "1 opens it again");
                root.key(Qt.Key_2);
                root.phase = 2;
            } else if (root.phase === 2) {
                root.widget("processes").setSearch("fire");
                root.shot("keys");
                root.phase = 3;
            } else if (root.phase === 3) {
                root.widget("processes").setSearch("");
                // Widgets keep out of the hint bar while it is shown, and go back when it is hidden
                const area = OverlayContext.reservedArea;
                root.check(area.width > 300 && area.y > content.height / 2, `the hint bar's area is reserved: ${area}`);
                const resources = root.widget("resources");
                root.home = Qt.point(Math.round((content.width - resources.width) / 2), content.height - resources.height);
                Persistent.states.overlay.resources.x = root.home.x;
                Persistent.states.overlay.resources.y = root.home.y;
                const place = resources.placement();
                resources.keepOnScreen();
                root.check(place.y + resources.height - resources.resizeMargin <= area.y, `a widget on the hint bar moves above it: ${place.y}+${resources.height} vs ${area.y}`);
                const width = area.width;
                root.key(Qt.Key_4);
                root.check(OverlayContext.reservedArea.width === width, "the bar keeps its width when another widget gets the keyboard");
                root.key(Qt.Key_Question);
                root.check(!Persistent.states.overlay.showHints, "? hides the hints");
                root.check(OverlayContext.reservedArea.width === 0, "nothing is reserved without hints");
                root.phase = 4;
                return;
            } else if (root.phase === 4) {
                const resources = root.widget("resources");
                root.check(resources.x === root.home.x && resources.y === root.home.y, `without the hints it goes back: ${resources.x},${resources.y}`);
                root.key(Qt.Key_Question);
                root.key(Qt.Key_Escape);
                root.check(!GlobalStates.overlayOpen, "Esc closes the overlay");
                root.phase = 5;
            } else {
                console.log("PASS: overlay keyboard, task killer, clipboard and sensors");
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
