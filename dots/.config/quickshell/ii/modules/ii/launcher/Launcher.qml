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
        open: GlobalStates.searchOpen
        layerNamespace: "quickshell:launcher"
        placeholderText: Translation.tr("Launch app or run command ($cmd)...")
        headerIcon: menu.searchText.trim().startsWith("$") ? "terminal" : "search"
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
            GlobalStates.searchOpen = false;
            if (item?.data) {
                item.data.execute();
            } else if (item?.command) {
                Quickshell.execDetached(["bash", "-c", `PATH="$HOME/.local/bin:$HOME/.config/scripts:$PATH" ${item.command}`]);
            }
        }

        onDismissed: {
            GlobalStates.searchOpen = false;
        }
    }

    IpcHandler {
        target: "launcher"

        function toggle(): void {
            GlobalStates.searchOpen = !GlobalStates.searchOpen;
        }

        function open(): void {
            GlobalStates.searchOpen = true;
        }

        function close(): void {
            GlobalStates.searchOpen = false;
        }
    }

    GlobalShortcut {
        name: "launcherToggle"
        description: "Toggles centered application launcher"

        onPressed: {
            GlobalStates.searchOpen = !GlobalStates.searchOpen;
        }
    }
}
