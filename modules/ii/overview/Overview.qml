pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: overviewScope

    Loader {
        id: overviewWindowLoader
        active: GlobalStates.overviewOpen

        sourceComponent: PanelWindow {
            id: panelWindow
            screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? null
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "quickshell:overview"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: MenuFocus.keyboardFocus(panelWindow)
            color: "transparent"

            implicitWidth: overviewWidget.implicitWidth
            implicitHeight: overviewWidget.implicitHeight

            mask: Region {
                item: overviewWidget
            }

            Component.onCompleted: {
                MenuFocus.push(panelWindow);
                GlobalFocusGrab.addDismissable(panelWindow);
                Qt.callLater(() => {
                    keyTarget.forceActiveFocus();
                });
            }

            Component.onDestruction: {
                MenuFocus.remove(panelWindow);
                GlobalFocusGrab.removeDismissable(panelWindow);
            }

            Connections {
                target: GlobalFocusGrab
                function onDismissed() {
                    GlobalStates.overviewOpen = false;
                }
            }

            FocusScope {
                id: keyTarget
                anchors.fill: parent
                focus: true

                Keys.onPressed: event => {
                    overviewWidget.handleKeyPressed(event);
                }

                OverviewWidget {
                    id: overviewWidget
                    anchors.centerIn: parent
                    screen: panelWindow.screen
                }
            }
        }
    }

    Connections {
        target: GlobalStates
        function onOverviewOpenChanged() {
            if (GlobalStates.overviewOpen)
                WindowFocus.cancel(); // Reopened before a picked window got focus
        }
    }

    IpcHandler {
        target: "overview"

        function toggle(): void {
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
        function close(): void {
            GlobalStates.overviewOpen = false;
        }
        function open(): void {
            GlobalStates.overviewOpen = true;
        }
    }

    GlobalShortcut {
        name: "overviewWorkspacesClose"
        description: "Closes overview on press"

        onPressed: {
            GlobalStates.overviewOpen = false;
        }
    }
    GlobalShortcut {
        name: "overviewWorkspacesToggle"
        description: "Toggles overview on press"

        onPressed: {
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
    }
}
