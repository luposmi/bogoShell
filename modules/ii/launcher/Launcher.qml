pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Scope {
    id: root

    property var pathCommands: []
    property bool stacked: false
    property var pendingLaunch: null
    property bool pendingStacked: false
    property string launchAnchor: ""
    property string pendingAnchor: ""
    readonly property var activeWindow: HyprlandData.windowList.find(window => window.focusHistoryID === 0)
    property int closeChecksLeft: 0

    function open(stackedMode = false) {
        root.stacked = stackedMode;
        root.launchAnchor = root.activeWindow?.address || "";
        if (GlobalStates.searchOpen)
            MenuFocus.raise(menu.menuWindow);
        GlobalStates.searchOpen = true;
    }

    function toggle(stackedMode = false) {
        if (GlobalStates.searchOpen && root.stacked === stackedMode) {
            if (MenuFocus.focusIfBackground(menu.menuWindow))
                return;
            GlobalStates.searchOpen = false;
        } else {
            root.open(stackedMode);
        }
    }

    function executePendingLaunch() {
        const item = root.pendingLaunch;
        root.pendingLaunch = null;
        if (item?.data)
            item.data.execute();
        else if (item?.command)
            Quickshell.execDetached(["bash", "-c", `PATH="$HOME/.local/bin:$HOME/.config/scripts:$PATH" ${item.command}`]);
    }

    Timer {
        id: retryPopupClose
        interval: 16
        onTriggered: popupCloseProbe.running = true
    }

    Process {
        id: popupCloseProbe
        command: ["hyprctl", "-j", "layers"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.pendingLaunch)
                    return;
                if (!text.includes('"quickshell:launcher"')) {
                    const className = root.pendingLaunch.data?.startupClass || "";
                    prepareLaunch.command = ["hyprctl", "repl",
                        `bogoShellPrepareLaunch(${root.pendingStacked ? JSON.stringify(className) : "false"}, ${JSON.stringify(root.pendingAnchor)})`];
                    prepareLaunch.running = true;
                } else if (--root.closeChecksLeft > 0) {
                    retryPopupClose.restart();
                } else {
                    console.warn("[Launcher] Popup did not release its keyboard focus");
                    root.pendingLaunch = null;
                }
            }
        }
    }

    Process {
        id: prepareLaunch
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0)
                console.warn("[Launcher] Could not prepare stacked placement; using normal placement");
            root.executePendingLaunch();
        }
    }

    Process {
        id: loadCommandsProc
        command: ["bash", "-c", "PATH=\"$HOME/.local/bin:$HOME/.config/scripts:$PATH\" compgen -c | grep -E '^[A-Za-z0-9][A-Za-z0-9._+-]*$' | sort -u"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").filter(s => s.length > 0);
                root.pathCommands = lines;
            }
        }
    }

    Component.onCompleted: {
        loadCommandsProc.running = true;
    }

    Connections {
        target: GlobalStates
        function onSearchOpenChanged() {
            if (GlobalStates.searchOpen && root.pathCommands.length === 0)
                loadCommandsProc.running = true;
            if (!GlobalStates.searchOpen)
                root.stacked = false;
        }
        function onLauncherRequested(stacked, anchor) {
            root.stacked = stacked;
            root.launchAnchor = anchor;
            GlobalStates.searchOpen = true;
        }
    }

    readonly property var sortedApps: {
        const list = Array.from(AppSearch.list);
        list.sort((a, b) => (a.name || "").localeCompare(b.name || ""));
        return list;
    }

    function matchCommands(prefix) {
        const cmds = root.pathCommands;
        const limit = 60;
        if (prefix.length === 0)
            return cmds.slice(0, limit);

        const lower = prefix.toLowerCase();
        const starts = [];
        const contains = [];
        for (let i = 0; i < cmds.length; i++) {
            const c = cmds[i];
            const cl = c.toLowerCase();
            if (cl.startsWith(lower)) {
                starts.push(c);
                if (starts.length >= limit)
                    break;
            } else if (contains.length < limit && cl.includes(lower)) {
                contains.push(c);
            }
        }
        return starts.concat(contains).slice(0, limit);
    }

    CenteredPopupMenu {
        id: menu
        objectName: "applicationLauncherMenu"
        open: GlobalStates.searchOpen
        layerNamespace: "quickshell:launcher"
        placeholderText: root.stacked ? Translation.tr("Launch app stacked in current column ($cmd)...")
            : Translation.tr("Launch app or run command ($cmd)...")
        headerIcon: menu.searchText.trim().startsWith("$") ? "terminal" : root.stacked ? "view_agenda" : "search"
        emptyText: menu.searchText.trim().startsWith("$")
            ? Translation.tr("No matching commands")
            : Translation.tr("No matching applications")

        items: {
            const q = menu.searchText.trim();

            // Shell command mode with leading '$' and PATH autocompletion
            if (q.startsWith("$")) {
                const raw = q.slice(1).replace(/^\s+/, "");

                // User is already typing command arguments -> show direct run entry
                if (raw.includes(" ")) {
                    return [{
                        title: raw,
                        subtitle: Translation.tr("Run shell command"),
                        icon: "",
                        materialIcon: "terminal",
                        badge: "Run",
                        completeText: "",
                        command: raw,
                        data: null
                    }];
                }

                const matched = root.matchCommands(raw);
                const results = matched.map(cmd => ({
                    title: cmd,
                    subtitle: Translation.tr("Run command"),
                    icon: "",
                    materialIcon: "terminal",
                    badge: "Run",
                    completeText: `$${cmd} `,
                    command: cmd,
                    data: null
                }));

                // If typed text doesn't exactly match a discovered command, still allow running it
                if (raw.length > 0 && !matched.includes(raw)) {
                    results.push({
                        title: raw,
                        subtitle: Translation.tr("Run custom shell command"),
                        icon: "",
                        materialIcon: "terminal",
                        badge: "Run",
                        completeText: `$${raw} `,
                        command: raw,
                        data: null
                    });
                }
                return results;
            }

            const entries = q.length === 0 ? root.sortedApps : AppSearch.fuzzyQuery(q);
            const results = entries.map(entry => ({
                title: entry.name || entry.id || "",
                subtitle: entry.comment || entry.genericName || "",
                icon: Quickshell.iconPath(entry.icon, "application-x-executable"),
                materialIcon: "",
                badge: "",
                completeText: "",
                command: "",
                data: entry
            }));

            // Always offer running the typed query as a shell command (becomes #1 if no apps match)
            if (q.length > 0) {
                results.push({
                    title: q,
                    subtitle: Translation.tr("Run shell command"),
                    icon: "",
                    materialIcon: "terminal",
                    badge: "Run",
                    completeText: `$${q} `,
                    command: q,
                    data: null
                });
            }

            return results;
        }

        onItemActivated: item => {
            if (root.pendingLaunch || (!item?.data && !item?.command))
                return;
            root.pendingLaunch = item;
            root.pendingStacked = root.stacked;
            root.pendingAnchor = root.launchAnchor;
            GlobalStates.searchOpen = false;
            root.closeChecksLeft = 30;
            popupCloseProbe.running = true;
        }

        onDismissed: {
            GlobalStates.searchOpen = false;
        }
    }

    IpcHandler {
        target: "launcher"

        function toggle(): void {
            root.toggle();
        }

        function open(): void {
            root.open();
        }

        function openStacked(): void {
            root.open(true);
        }

        function close(): void {
            GlobalStates.searchOpen = false;
        }
    }

    GlobalShortcut {
        name: "launcherToggle"
        description: "Toggles centered application launcher"

        onPressed: root.toggle()
    }

    GlobalShortcut {
        name: "launcherStackToggle"
        description: "Launch a window stacked in the current scrolling column"
        onPressed: root.toggle(true)
    }
}
