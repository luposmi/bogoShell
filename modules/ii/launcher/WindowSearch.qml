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

    readonly property var monitor: HyprlandData.monitors.find(m => m.name === Hyprland.focusedMonitor?.name)
    readonly property string workspaceName: root.monitor?.specialWorkspace?.name
        || root.monitor?.activeWorkspace?.name
        || Hyprland.focusedMonitor?.activeWorkspace?.name || ""
    readonly property bool allWorkspaces: GlobalStates.windowSearchAllWorkspaces
    // All workspaces: regular ones only (special workspaces have negative ids), by workspace, then position
    readonly property var windows: HyprlandData.windowList
        .filter(win => win.mapped && !win.hidden
            && (root.allWorkspaces ? (win.workspace?.id ?? -1) > 0 : win.workspace?.name === root.workspaceName))
        .sort((a, b) => (root.allWorkspaces ? (a.workspace.id - b.workspace.id) : 0) || (a.at[0] - b.at[0]) || (a.at[1] - b.at[1]))

    // The same shortcut closes its own mode and switches from the other one
    function toggleMode(all) {
        if (GlobalStates.windowSearchOpen && GlobalStates.windowSearchAllWorkspaces === all) {
            if (MenuFocus.focusIfBackground(menu.menuWindow))
                return;
            GlobalStates.windowSearchOpen = false;
            return;
        }
        GlobalStates.windowSearchAllWorkspaces = all;
        if (GlobalStates.windowSearchOpen)
            MenuFocus.raise(menu.menuWindow);
        GlobalStates.windowSearchOpen = true;
    }

    function normalizeForSearch(value) {
        return (value || "").replace(/\s+/g, "").toLowerCase();
    }

    function activateSingleMatch() {
        if (menu.open && root.normalizeForSearch(menu.searchText).length > 0 && menu.items.length === 1)
            root.activateWindow(menu.items[0].data);
    }

    function activateWindow(address) {
        const win = HyprlandData.windowByAddress[address];
        if (!win?.mapped || win.hidden || (!root.allWorkspaces && win.workspace?.name !== root.workspaceName))
            return;
        WindowFocus.focusAfterClose(address, "quickshell:windowSearch");
        GlobalStates.windowSearchOpen = false;
    }

    Connections {
        target: GlobalStates

        function onWindowSearchOpenChanged() {
            if (GlobalStates.windowSearchOpen) {
                WindowFocus.cancel();
                GlobalStates.searchOpen = false;
                HyprlandData.updateWindowList();
                HyprlandData.updateMonitors();
            }
        }

        function onSearchOpenChanged() {
            if (GlobalStates.searchOpen)
                GlobalStates.windowSearchOpen = false;
        }
    }

    CenteredPopupMenu {
        id: menu
        objectName: "windowSearchMenu"
        open: GlobalStates.windowSearchOpen
        layerNamespace: "quickshell:windowSearch"
        placeholderText: root.allWorkspaces ? Translation.tr("Search windows on all workspaces...")
            : Translation.tr("Search windows on this workspace...")
        headerIcon: "window"
        showSelectionIndicator: true
        emptyText: menu.searchText.trim().length > 0
            ? Translation.tr("No matching windows")
            : root.allWorkspaces ? Translation.tr("No windows") : Translation.tr("No windows on this workspace")

        items: {
            const query = root.normalizeForSearch(menu.searchText);
            const matches = query.length === 0 ? root.windows
                : root.windows.filter(win => [win.title || win.initialTitle, win.class || win.initialClass]
                    .some(value => root.normalizeForSearch(value).includes(query)));
            return matches.map(win => ({
                title: win.title || win.initialTitle || win.class || Translation.tr("Untitled window"),
                subtitle: win.class || win.initialClass || "",
                icon: Quickshell.iconPath(AppSearch.guessIcon(win.class || win.initialClass), "application-x-executable"),
                badge: [root.allWorkspaces ? Translation.tr("WS %1").arg(win.workspace?.name ?? "") : "",
                        win.floating ? Translation.tr("Floating") : ""].filter(part => part).join(" · "),
                data: win.address
            }));
        }

        onItemActivated: item => root.activateWindow(item?.data)
        onSearchTextChanged: Qt.callLater(root.activateSingleMatch)
        onItemsChanged: Qt.callLater(root.activateSingleMatch)

        onDismissed: GlobalStates.windowSearchOpen = false
    }

    IpcHandler {
        target: "windowSearch"

        function toggle(): void {
            root.toggleMode(false);
        }

        function open(): void {
            GlobalStates.windowSearchAllWorkspaces = false;
            GlobalStates.windowSearchOpen = true;
        }

        function toggleAll(): void {
            root.toggleMode(true);
        }

        function openAll(): void {
            GlobalStates.windowSearchAllWorkspaces = true;
            GlobalStates.windowSearchOpen = true;
        }

        function close(): void {
            GlobalStates.windowSearchOpen = false;
        }

        function activate(address: string): void {
            root.activateWindow(address);
        }
    }

    GlobalShortcut {
        name: "windowSearchToggle"
        description: "Search windows on the current workspace"
        onPressed: root.toggleMode(false)
    }

    GlobalShortcut {
        name: "windowSearchAllToggle"
        description: "Search windows on all workspaces"
        onPressed: root.toggleMode(true)
    }
}
