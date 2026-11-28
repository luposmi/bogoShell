import qs
import qs.services
import qs.modules.common
import QtQuick
import Quickshell.Io
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root
    property int sidebarWidth: Appearance.sizes.sidebarWidth
    property bool instantOpen: false

    PanelWindow {
        id: panelWindow
        visible: GlobalStates.sidebarRightOpen

        function hide() {
            GlobalStates.sidebarRightOpen = false;
        }

        exclusiveZone: 0
        implicitWidth: sidebarWidth
        WlrLayershell.namespace: root.instantOpen ? "quickshell:sidebarRightInstant" : "quickshell:sidebarRight"
        WlrLayershell.keyboardFocus: GlobalStates.sidebarRightOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: "transparent"

        anchors {
            top: true
            right: true
            bottom: true
        }

        onVisibleChanged: {
            if (visible) {
                GlobalFocusGrab.addDismissable(panelWindow);
            } else {
                GlobalFocusGrab.removeDismissable(panelWindow);
                root.instantOpen = false;
            }
        }
        Connections {
            target: GlobalFocusGrab
            function onDismissed() {
                panelWindow.hide();
            }
        }

        Loader {
            id: sidebarContentLoader
            active: GlobalStates.sidebarRightOpen || Config?.options.sidebar.keepRightSidebarLoaded
            anchors {
                fill: parent
                margins: Appearance.sizes.hyprlandGapsOut
                leftMargin: Appearance.sizes.elevationMargin
            }
            width: sidebarWidth - Appearance.sizes.hyprlandGapsOut - Appearance.sizes.elevationMargin
            height: parent.height - Appearance.sizes.hyprlandGapsOut * 2

            focus: GlobalStates.sidebarRightOpen
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    panelWindow.hide();
                }
            }

            sourceComponent: SidebarRightContent {}
        }
    }

    function toggleDialog(propName) {
        const content = sidebarContentLoader.item;
        if (GlobalStates.sidebarRightOpen && content && content[propName]) {
            content[propName] = false;
            content.closeSidebarOnDialogDismiss = false;
            GlobalStates.sidebarRightOpen = false;
        } else {
            const shouldCloseBoth = !GlobalStates.sidebarRightOpen || !!(content && content.closeSidebarOnDialogDismiss);
            if (!GlobalStates.sidebarRightOpen)
                root.instantOpen = true;
            GlobalStates.sidebarRightOpen = true;
            Qt.callLater(() => {
                const c = sidebarContentLoader.item;
                if (!c) return;
                c.closeSidebarOnDialogDismiss = shouldCloseBoth;
                c.showWifiDialog = false;
                c.showBluetoothDialog = false;
                c.showAudioOutputDialog = false;
                c.showAudioInputDialog = false;
                c.showNightLightDialog = false;
                c[propName] = true;
            });
        }
    }

    IpcHandler {
        target: "sidebarRight"

        function toggle(): void {
            GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
        }

        function close(): void {
            GlobalStates.sidebarRightOpen = false;
        }

        function open(): void {
            GlobalStates.sidebarRightOpen = true;
        }

        function bluetoothToggle(): void {
            root.toggleDialog("showBluetoothDialog");
        }

        function audioOutputToggle(): void {
            root.toggleDialog("showAudioOutputDialog");
        }
    }

    GlobalShortcut {
        name: "sidebarRightToggle"
        description: "Toggles right sidebar on press"

        onPressed: {
            GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
        }
    }
    GlobalShortcut {
        name: "bluetoothToggle"
        description: "Toggles Bluetooth devices dialog on press"

        onPressed: {
            root.toggleDialog("showBluetoothDialog");
        }
    }
    GlobalShortcut {
        name: "audioOutputToggle"
        description: "Toggles audio output mixer dialog on press"

        onPressed: {
            root.toggleDialog("showAudioOutputDialog");
        }
    }
    GlobalShortcut {
        name: "sidebarRightOpen"
        description: "Opens right sidebar on press"

        onPressed: {
            GlobalStates.sidebarRightOpen = true;
        }
    }
    GlobalShortcut {
        name: "sidebarRightClose"
        description: "Closes right sidebar on press"

        onPressed: {
            GlobalStates.sidebarRightOpen = false;
        }
    }
}
