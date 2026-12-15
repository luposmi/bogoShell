pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs

/**
 * Focuses a window picked in a menu (window search, overview) and scrolls it into view.
 * The menu's layer holds exclusive keyboard focus until the compositor has unmapped it, and a
 * focus change before that is lost. So this waits until the layer is gone, then focuses.
 * The right sidebar holds exclusive keyboard focus as well and would keep the window from
 * getting it, so picking a window closes the sidebar too.
 */
Singleton {
    id: root

    property string pendingAddress: ""
    property string pendingLayer: ""
    property int checksLeft: 0

    // Close the menu right after calling this (or before: order does not matter)
    function focusAfterClose(address, layerNamespace) {
        if (!address)
            return;
        root.pendingAddress = address;
        root.pendingLayer = layerNamespace;
        GlobalStates.sidebarRightOpen = false;
        root.checksLeft = 30;
        layerProbe.running = true;
    }

    // The menu opened again before the focus happened
    function cancel() {
        root.pendingAddress = "";
        retry.stop();
    }

    Timer {
        id: retry
        interval: 16
        onTriggered: layerProbe.running = true
    }

    Process {
        id: layerProbe
        command: ["hyprctl", "-j", "layers"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.pendingAddress)
                    return;
                if (!text.includes(`"${root.pendingLayer}"`)) {
                    const address = root.pendingAddress;
                    root.pendingAddress = "";
                    focusWindow.command = ["hyprctl", "repl", `
                        hl.dispatch(hl.dsp.focus({ window = "address:${address}" }))
                        local window = hl.get_active_window()
                        if window and window.address == "${address}" and not window.floating
                            and window.workspace.tiled_layout == "scrolling" then
                            hl.dispatch(hl.dsp.layout("fit_into_view"))
                        end
                    `];
                    focusWindow.running = true;
                } else if (--root.checksLeft > 0) {
                    retry.restart();
                } else {
                    console.warn(`[WindowFocus] ${root.pendingLayer} did not release its keyboard focus`);
                    root.pendingAddress = "";
                }
            }
        }
    }

    Process {
        id: focusWindow
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) console.warn("[WindowFocus]", text.trim())
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0)
                console.warn("[WindowFocus] Could not focus the window (exit " + exitCode + ")");
        }
    }
}
