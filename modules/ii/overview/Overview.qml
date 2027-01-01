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
            WlrLayershell.layer: MenuFocus.layer(panelWindow)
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

    function toggle() {
        if (GlobalStates.overviewOpen) {
            if (MenuFocus.focusIfBackground(overviewWindowLoader.item))
                return;
            GlobalStates.overviewOpen = false;
        } else {
            GlobalStates.overviewOpen = true;
        }
    }

    IpcHandler {
        target: "overview"

        function toggle(): void {
            root.toggle();
        }
        function close(): void {
            GlobalStates.overviewOpen = false;
        }
        function open(): void {
            if (GlobalStates.overviewOpen)
                MenuFocus.raise(overviewWindowLoader.item);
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
            root.toggle();
        }
    }
}
