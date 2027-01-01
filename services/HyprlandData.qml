pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "../modules/common/functions/window_cover.js" as WindowCover

/**
 * Provides access to some Hyprland data not available in Quickshell.Hyprland.
 */
Singleton {
    id: root
    property var windowList: []
    property var addresses: []
    property var windowByAddress: ({})
    property var workspaces: []
    property var workspaceIds: []
    property var workspaceById: ({})
    property var activeWorkspace: null
    property var monitors: []
    property var layers: ({})
    property bool pendingWindowListUpdate: false

    // Convenient stuff

    function toplevelsForWorkspace(workspace) {
        return ToplevelManager.toplevels.values.filter(toplevel => {
            const address = `0x${toplevel.HyprlandToplevel?.address}`;
            var win = HyprlandData.windowByAddress[address];
            return win?.workspace?.id === workspace;
        })
    }

    function hyprlandClientsForWorkspace(workspace) {
        return root.windowList.filter(win => win.workspace.id === workspace);
    }

    function clientForToplevel(toplevel) {
        if (!toplevel || !toplevel.HyprlandToplevel) {
            return null;
        }
        const address = `0x${toplevel?.HyprlandToplevel?.address}`;
        return root.windowByAddress[address];
    }

    // Internals

    function updateWindowList() {
        if (getClients.running) {
            root.pendingWindowListUpdate = true;
        } else {
            getClients.running = true;
        }
    }

    function updateLayers() {
        getLayers.running = true;
    }

    function updateMonitors() {
        getMonitors.running = true;
    }

    function updateWorkspaces() {
        getWorkspaces.running = true;
        getActiveWorkspace.running = true;
    }

    // Workspaces that do not exist (no windows, not shown) are not reported by Hyprland; their
    // layout comes from the config: bogoShellScrollingWorkspaces in hyprland.lua, else general:layout
    property list<int> configScrollingWorkspaces: []
    property string defaultLayout: "dwindle"
    function tiledLayout(workspaceId) {
        return root.workspaceById[workspaceId]?.tiledLayout
            ?? (root.configScrollingWorkspaces.includes(workspaceId) ? "scrolling" : root.defaultLayout);
    }

    function updateAll() {
        updateWindowList();
        updateMonitors();
        updateLayers();
        updateWorkspaces();
    }

    function biggestWindowForWorkspace(workspaceId) {
        const windowsInThisWorkspace = HyprlandData.windowList.filter(w => w.workspace.id == workspaceId);
        return windowsInThisWorkspace.reduce((maxWin, win) => {
            const maxArea = (maxWin?.size?.[0] ?? 0) * (maxWin?.size?.[1] ?? 0);
            const winArea = (win?.size?.[0] ?? 0) * (win?.size?.[1] ?? 0);
            return winArea > maxArea ? win : maxWin;
        }, null);
    }

    function firstWindowForWorkspace(workspaceId) {
        const windowsInThisWorkspace = HyprlandData.windowList.filter(w => w.workspace.id == workspaceId);
        const tiledWindows = windowsInThisWorkspace.filter(w => !w.floating);
        const candidates = tiledWindows.length > 0 ? tiledWindows : windowsInThisWorkspace;
        return candidates.reduce((firstWin, win) => {
            if (!firstWin)
                return win;
            const dx = (win?.at?.[0] ?? 0) - (firstWin?.at?.[0] ?? 0);
            const dy = (win?.at?.[1] ?? 0) - (firstWin?.at?.[1] ?? 0);
            return (dx < 0 || (dx === 0 && dy < 0)) ? win : firstWin;
        }, null);
    }

    // Fullscreen state: 0 = none, 1 = maximized, 2 = fullscreen, 3 = both.
    // The dotfiles' workspace fullscreen on scrolling layouts enlarges every tiled
    // window at once, and navigation moves between them; the visible one is the
    // workspace's last focused window, so prefer that.
    function fullscreenWindowForWorkspace(workspaceId) {
        const fullscreenWindows = HyprlandData.windowList
            .filter(w => w.workspace.id == workspaceId && (w.fullscreen ?? 0) > 0);
        const lastWindow = root.workspaceById[workspaceId]?.lastwindow;
        const focused = fullscreenWindows.find(w => w.address === lastWindow);
        if (focused)
            return focused;
        return fullscreenWindows.reduce((best, win) => (!best || win.fullscreen > best.fullscreen) ? win : best, null);
    }

    // A fullscreen window takes priority; otherwise scrolling workspaces are
    // previewed by their first (leftmost, then topmost) window
    function previewWindowForWorkspace(workspaceId) {
        const fullscreenWindow = root.fullscreenWindowForWorkspace(workspaceId);
        if (fullscreenWindow)
            return fullscreenWindow;
        if (root.workspaceById[workspaceId]?.tiledLayout === "scrolling")
            return root.firstWindowForWorkspace(workspaceId);
        return root.biggestWindowForWorkspace(workspaceId);
    }

    function monitorSize(monitor) {
        const turned = (monitor.transform ?? 0) % 2 === 1;
        return { width: (turned ? monitor.height : monitor.width) / monitor.scale, height: (turned ? monitor.width : monitor.height) / monitor.scale };
    }

    // Where two workspaces meet while they slide past each other, by the monitor's name: { y, active, other, drawn }, with the
    // active one y px below its place, and the addresses of both ("" for a new one). y is 0 once it has arrived. From the scroll-limiter plugin,
    // and drawn is whether it draws the bar's background meanwhile.
    property var workspaceSlides: ({})
    signal barColorsWanted() // By that plugin, when it is loaded

    // The functions below are about the active workspace of a monitor, or another one, by its address
    function shownWindows(monitor, workspace) {
        const shown = [workspace ?? monitor.activeWorkspace?.address, monitor.specialWorkspace?.address].filter(Boolean);
        return root.windowList.filter(w => w.mapped && !w.hidden && shown.includes(w.workspace?.address));
    }

    // Whether the bar at a side of a monitor cuts off a window, as it does with columns scrolled partly out of view.
    // Scrolling itself sends no event; the dotfiles' scroll-limiter plugin sends one ("scrollcut") when this changes.
    function barCutsWindow(monitor, right, workspace) {
        const width = monitor?.reserved?.[right ? 2 : 0] ?? 0;
        if (!width)
            return false;
        return WindowCover.crosses(root.shownWindows(monitor, workspace).filter(w => (w.fullscreen ?? 0) < 2),
            monitor.x + (right ? root.monitorSize(monitor).width - width : width));
    }

    // Whether the wallpaper shows somewhere on a monitor (an entry of monitors), beside or between the
    // windows. Floating windows are only on top of it, unless they are maximized or fullscreen.
    function wallpaperVisible(monitor, workspace) {
        if (!monitor)
            return true;
        const windows = root.shownWindows(monitor, workspace).filter(w => !w.floating || (w.fullscreen ?? 0) > 0);
        const size = root.monitorSize(monitor);
        const [left, top, right, bottom] = monitor.reserved ?? [0, 0, 0, 0];
        return !WindowCover.covers(windows, {
            x: monitor.x + left,
            y: monitor.y + top,
            width: size.width - left - right,
            height: size.height - top - bottom
        });
    }

    Component.onCompleted: {
        updateAll();
    }

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            // console.log("Hyprland raw event:", event.name);
            if (["openlayer", "closelayer", "screencast"].includes(event.name)) return;
            if (event.name === "workspaceslide") { // With every frame
                const [monitor, y, active, other, drawn] = event.data.split(",");
                root.workspaceSlides = Object.assign({}, root.workspaceSlides, { [monitor]: { y: Number(y), active, other, drawn: drawn === "1" } });
                return;
            }
            if (event.name === "barcolors") {
                root.barColorsWanted();
                return;
            }
            if (event.name === "configreloaded")
                getLayoutConfig.running = true;
            // A workspace switch emits a burst of related events. Refresh once after the burst.
            Qt.callLater(root.updateAll);
        }
    }

    Process {
        id: getClients
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            id: clientsCollector
            onStreamFinished: {
                root.windowList = JSON.parse(clientsCollector.text)
                let tempWinByAddress = {};
                for (var i = 0; i < root.windowList.length; ++i) {
                    var win = root.windowList[i];
                    tempWinByAddress[win.address] = win;
                }
                root.windowByAddress = tempWinByAddress;
                root.addresses = root.windowList.map(win => win.address);
            }
        }
        onExited: {
            if (root.pendingWindowListUpdate) {
                root.pendingWindowListUpdate = false;
                getClients.running = true;
            }
        }
    }

    Process {
        id: getMonitors
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            id: monitorsCollector
            onStreamFinished: {
                root.monitors = JSON.parse(monitorsCollector.text);
            }
        }
    }

    Process {
        id: getLayers
        command: ["hyprctl", "layers", "-j"]
        stdout: StdioCollector {
            id: layersCollector
            onStreamFinished: {
                root.layers = JSON.parse(layersCollector.text);
            }
        }
    }

    Process {
        id: getWorkspaces
        command: ["hyprctl", "workspaces", "-j"]
        stdout: StdioCollector {
            id: workspacesCollector
            onStreamFinished: {
                var rawWorkspaces = JSON.parse(workspacesCollector.text);
                // Filter out invalid workspace ids (e.g. lock-screen temp workspace 2147483647 - N)
                root.workspaces = rawWorkspaces.filter(ws => ws.id >= 1 && ws.id <= 100);
                let tempWorkspaceById = {};
                for (var i = 0; i < root.workspaces.length; ++i) {
                    var ws = root.workspaces[i];
                    tempWorkspaceById[ws.id] = ws;
                }
                root.workspaceById = tempWorkspaceById;
                root.workspaceIds = root.workspaces.map(ws => ws.id);
            }
        }
    }

    Process {
        id: getLayoutConfig
        running: true
        command: ["hyprctl", "repl", `return table.concat(bogoShellScrollingWorkspaces or {}, ",") .. ";" .. tostring(hl.get_config("general:layout"))`]
        stdout: StdioCollector {
            onStreamFinished: {
                const [list, layout] = text.trim().split(";");
                root.configScrollingWorkspaces = (list ?? "").split(",").filter(id => id !== "").map(Number);
                if (layout && layout !== "nil")
                    root.defaultLayout = layout;
            }
        }
    }

    Process {
        id: getActiveWorkspace
        command: ["hyprctl", "activeworkspace", "-j"]
        stdout: StdioCollector {
            id: activeWorkspaceCollector
            onStreamFinished: {
                root.activeWorkspace = JSON.parse(activeWorkspaceCollector.text);
            }
        }
    }
}
