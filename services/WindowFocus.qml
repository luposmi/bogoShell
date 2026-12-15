pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

/**
 * Focuses a window picked in a menu (window search, overview) and scrolls it into view, while
 * the other open menus (such as the right sidebar) stay open.
 *
 * Hyprland ignores focus changes while a layer holds exclusive keyboard focus. So the open menus
 * yield the keyboard (MenuFocus), the menu that was picked from is waited for until its layer is
 * gone, and the focus is checked and retried until Hyprland took it. Then the top menu that is
 * still open gets the keyboard back; the window stays the active one beneath it.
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
        root.checksLeft = 30;
        MenuFocus.yieldKeyboard();
        retry.restart();
    }

    // Focus a window while the menu stays open (the menu gets the keyboard back afterwards)
    function focus(address) {
        root.focusAfterClose(address, "");
    }

    // A menu opened again before the focus happened
    function cancel() {
        if (root.pendingAddress)
            root.finish();
    }

    function finish() {
        root.pendingAddress = "";
        retry.stop();
        MenuFocus.restoreKeyboard();
    }

    function tryAgain(reason) {
        if (--root.checksLeft > 0) {
            retry.restart();
        } else {
            console.warn(`[WindowFocus] Could not focus ${root.pendingAddress}: ${reason}`);
            root.finish();
        }
    }

    Timer { // Also gives the menus a frame to drop their keyboard focus
        id: retry
        interval: 16
        onTriggered: {
            if (root.pendingLayer)
                layerProbe.running = true;
            else
                focusWindow.focus();
        }
    }

    Process {
        id: layerProbe
        command: ["hyprctl", "-j", "layers"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.pendingAddress)
                    return;
                if (text.includes(`"${root.pendingLayer}"`)) {
                    root.tryAgain(`${root.pendingLayer} stayed open`);
                    return;
                }
                root.pendingLayer = "";
                focusWindow.focus();
            }
        }
    }

    Process {
        id: focusWindow
        function focus() {
            const address = root.pendingAddress;
            focusWindow.command = ["hyprctl", "repl", `
                hl.dispatch(hl.dsp.focus({ window = "address:${address}" }))
                local window = hl.get_active_window()
                if not window or window.address ~= "${address}" then
                    return "unfocused"
                end
                if not window.floating and window.workspace.tiled_layout == "scrolling" then
                    hl.dispatch(hl.dsp.layout("fit_into_view"))
                end
                return "focused"
            `];
            focusWindow.running = true;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.pendingAddress)
                    return;
                if (text.trim() === "focused")
                    root.finish();
                else
                    root.tryAgain(text.trim() || "no answer from hyprctl");
            }
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) console.warn("[WindowFocus]", text.trim())
        }
    }
}
