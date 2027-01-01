pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Gives Alacritty the menus' frosted glass as its background while the wallpaper shows on its workspace, as the bar
 * has it. Its own background returns once windows hide the wallpaper. Only the background is see-through, not the text.
 */
Singleton {
    id: root

    // As Alacritty names its sockets
    readonly property string socketPrefix: `${Quickshell.env("XDG_RUNTIME_DIR")}/Alacritty-${(Quickshell.env("WAYLAND_DISPLAY") ?? "").replace(/\//g, "-")}-`

    // Neutral opacity matching colMenuWindow, keeping Alacritty's own background color (no wallpaper tint).
    readonly property string glassOpacity: Appearance.colors.colMenuWindow.a.toFixed(2)
    readonly property string glass: glassOpacity

    // By process: glass, "" for its own background, or null while its monitor is unknown. The windows of one process
    // share a socket, so they all get glass if one of them should have it.
    readonly property var wanted: {
        const wanted = {};
        for (const window of HyprlandData.windowList) {
            if (window.class !== "Alacritty" || !window.mapped)
                continue;
            const monitor = HyprlandData.monitors.find(m => m.id === window.monitor);
            if (!monitor)
                wanted[window.pid] = wanted[window.pid] ?? null;
            else if (HyprlandData.wallpaperVisible(monitor, window.workspace.address))
                wanted[window.pid] = root.glass;
            else
                wanted[window.pid] = wanted[window.pid] || "";
        }
        return wanted;
    }
    property var sent: ({}) // The same, as last sent
    onWantedChanged: {
        for (const pid in sent) {
            if (!(pid in wanted))
                delete sent[pid];
        }
        sendNext();
    }

    function load() {} // Singletons are created on first use

    function sendNext() {
        if (sender.running)
            return;
        const pid = Object.keys(wanted).find(pid => wanted[pid] !== null && wanted[pid] !== sent[pid]);
        if (!pid)
            return;
        // Not repeated if it fails: the window has just closed, or its config turns the socket off
        sent[pid] = wanted[pid];
        sender.command = ["alacritty", "msg", "-s", `${socketPrefix}${pid}.sock`, "config", "-w", "-1",
            ...(wanted[pid] ? [
                "colors.transparent_background_colors=true",
                `window.opacity=${glassOpacity}`
            ] : ["--reset"])];
        sender.running = true;
    }

    Process {
        id: sender
        onExited: root.sendNext()
    }
}
