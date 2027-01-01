import qs.modules.common
import qs.services
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
pragma Singleton
pragma ComponentBehavior: Bound

Singleton {
    id: root
    signal lockRequested()
    // Open the application launcher (Super+D) from another menu, e.g. the overview, which stays open.
    // anchor: address of the window a stacked launch joins
    signal launcherRequested(bool stacked, string anchor)
    // Open or close a panel of the right sidebar, by its property in SidebarRightContent ("showNightLightDialog")
    signal sidebarDialogRequested(string dialog)

    property bool barOpen: true
    property bool clockPopupOpen: false
    property var clockPopupScreen: null
    property bool sidebarRightOpen: false
    property bool mediaControlsOpen: false
    property bool musicPlayerOpen: false
    property var musicPlayerScreen: null
    property bool osdBrightnessOpen: false
    property bool osdVolumeOpen: false
    property bool oskOpen: false
    property bool overlayOpen: false
    property bool overviewOpen: false
    property bool regionSelectorOpen: false
    property bool searchOpen: false
    property bool windowSearchOpen: false
    property bool windowSearchAllWorkspaces: false // Super+Shift+W: windows of every workspace
    property bool screenLocked: false
    property bool screenLockContainsCharacters: false
    property bool screenUnlockFailed: false
    property bool sessionOpen: false
    property bool superDown: false
    property bool superReleaseMightTrigger: true
    property bool workspaceShowNumbers: false

    onSidebarRightOpenChanged: {
        if (GlobalStates.sidebarRightOpen) {
            Notifications.timeoutAll();
            Notifications.markAllRead();
        }
    }

    GlobalShortcut {
        name: "workspaceNumber"
        description: "Hold to show workspace numbers, release to show icons"

        onPressed: {
            root.superDown = true
        }
        onReleased: {
            root.superDown = false
        }
    }
}
