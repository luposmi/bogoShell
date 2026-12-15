import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.overview

// Driven by test_overview_ui.py. Runs the overview on the live Hyprland session's windows and only
// presses keys that select (H/J/K/L): nothing is focused, moved or closed.
ShellRoot {
    id: root
    property int step: 0
    property var trace: []
    readonly property var keys: (Quickshell.env("TEST_KEYS") || "").split("").filter(k => k)

    PanelWindow {
        id: window
        screen: Quickshell.screens[0]
        anchors.top: true
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "quickshell:overview-test"
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        implicitWidth: overview.implicitWidth
        implicitHeight: overview.implicitHeight
        OverviewWidget {
            id: overview
            screen: window.screen
        }
    }

    function check(value, message) {
        if (!value) {
            console.error("FAIL: " + message);
            Qt.quit();
            throw new Error(message);
        }
    }

    // Every window lies inside its tile's scrollable content, and the hidden counts add up
    function checkTiles() {
        let total = 0;
        for (let ws = overview.firstWorkspace; ws < overview.firstWorkspace + overview.workspacesShown; ws++) {
            const tile = overview.tileFor(ws);
            check(tile, `tile for workspace ${ws}`);
            let visible = 0;
            for (const w of tile.windows) {
                const r = overview.windowRect(w);
                const x0 = tile.originX + r.x * tile.contentScale;
                const x1 = x0 + r.w * tile.contentScale;
                check(x0 >= -0.5 && x1 <= Math.max(tile.width, tile.stripWidth) + 0.5,
                    `ws ${ws}: ${w.class} at ${x0.toFixed(1)}..${x1.toFixed(1)} outside content ${Math.max(tile.width, tile.stripWidth).toFixed(1)}`);
                if (x1 > tile.contentX + 2 && x0 < tile.contentX + tile.width - 2)
                    visible++;
            }
            check(visible + tile.hiddenLeft + tile.hiddenRight === tile.windows.length,
                `ws ${ws}: ${visible} visible + ${tile.hiddenLeft} left + ${tile.hiddenRight} right != ${tile.windows.length}`);
            check(tile.contentX >= -0.5 && tile.contentX <= Math.max(0, tile.stripWidth - tile.width) + 0.5, `ws ${ws}: scroll ${tile.contentX} out of range`);
            total += tile.windows.length;
        }
        return total;
    }

    // The selected window is shown: its tile is in the vertical viewport and the window in the tile's
    function checkSelectionVisible() {
        const win = overview.windowByAddress[overview.selectedWindowAddress];
        check(win, `selection ${overview.selectedWindowAddress} exists`);
        const tile = overview.tileFor(win.workspace.id);
        const r = overview.windowRect(win);
        const x0 = tile.originX + r.x * tile.contentScale;
        const x1 = x0 + r.w * tile.contentScale;
        const shown = Math.min(x1, tile.contentX + tile.width) - Math.max(x0, tile.contentX);
        check(shown >= Math.min(x1 - x0, tile.width) - 2, `ws ${win.workspace.id}: ${win.class} not scrolled into view (${shown.toFixed(1)} of ${(x1 - x0).toFixed(1)} px shown)`);
        const flick = tile.parent.parent.parent; // Grid > contentItem > Flickable
        check(tile.y >= flick.contentY - 0.5 && tile.y + tile.height <= flick.contentY + flick.height + 0.5,
            `tile ${win.workspace.id} outside the vertical viewport`);
        return `${win.workspace.id}:${win.class}`;
    }

    Component.onCompleted: {
        Config.blockWrites = true;
        GlobalStates.overviewOpen = true;
    }

    Timer {
        interval: 400 // Scroll animations take 200 ms
        running: true
        repeat: true
        onTriggered: {
            // Each tick checks the previous key's result after its scroll animation, then presses the next
            if (root.step === 0) {
                root.check(root.checkTiles() > 0, "windows in the overview");
                root.trace.push("start " + root.checkSelectionVisible());
                overview.grabToImage(r => r.saveToFile(Quickshell.env("TEST_OUT_DIR") + "/overview-start.png"));
            } else {
                root.checkTiles();
                root.trace.push(root.keys[root.step - 1] + " " + root.checkSelectionVisible());
            }
            if (root.step < root.keys.length) {
                const k = root.keys[root.step];
                const code = { h: Qt.Key_H, j: Qt.Key_J, k: Qt.Key_K, l: Qt.Key_L }[k];
                overview.handleKeyPressed({ key: code, modifiers: Qt.NoModifier, accepted: false, text: k, nativeScanCode: 0 });
                root.step++;
                return;
            }
            running = false;
            overview.grabToImage(r => r.saveToFile(Quickshell.env("TEST_OUT_DIR") + "/overview-end.png"));
            console.log("TRACE: " + root.trace.join(" | "));
            console.log("PASS: overview");
            Qt.callLater(Qt.quit);
        }
    }
}
