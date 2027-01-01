import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root

    property Component regionComponent: Component {
        Region {}
    }
    
    // After closing, the window stays a little while its keyboard focus goes from exclusive to on demand
    // (MenuFocus.keyboardFocus): Hyprland then focuses the window under the pointer. Dropping straight to
    // none, or destroying the window, makes Hyprland refocus the last focused window instead, which is
    // on the workspace where the overlay was opened.
    // Keep the same window through the handover. Binding the loader directly to overlayOpen
    // would unload it before its close handler could start the timer.
    property bool keepLoaded: false
    Component.onCompleted: root.keepLoaded = GlobalStates.overlayOpen
    Connections {
        target: GlobalStates
        function onOverlayOpenChanged() {
            if (GlobalStates.overlayOpen) {
                closingTimer.stop();
                root.keepLoaded = true;
            } else {
                closingTimer.restart();
            }
        }
    }
    Timer {
        id: closingTimer
        interval: 600 // Longer than MenuFocus keeps a closed menu on demand
        onTriggered: root.keepLoaded = false
    }

    Loader {
        id: overlayLoader
        active: root.keepLoaded || OverlayContext.hasPinnedWidgets
        sourceComponent: PanelWindow {
            id: overlayWindow
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "quickshell:overlay"
            WlrLayershell.layer: WlrLayer.Overlay
            // Use OnDemand for pinned widgets to allow focus switching with mouse clicks
            WlrLayershell.keyboardFocus: GlobalStates.overlayOpen || MenuFocus.closing.includes(overlayWindow) ? MenuFocus.keyboardFocus(overlayWindow)
                : (OverlayContext.clickableWidgets.length > 0 ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None)
            visible: true
            color: "transparent"
            Component.onCompleted: MenuFocus.track(overlayWindow, GlobalStates.overlayOpen)
            Component.onDestruction: MenuFocus.remove(overlayWindow)

            mask: Region {
                item: GlobalStates.overlayOpen ? overlayContent : null
                regions: OverlayContext.clickableWidgets.map((widget) => regionComponent.createObject(this, {
                    item: widget
                }));
            }

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            HyprlandFocusGrab {
                id: grab
                windows: [overlayWindow]
                active: false
                onCleared: () => {
                    if (active)
                        return;
                    GlobalFocusGrab.afterCleared(() => {
                        // A click on another monitor. A menu opened over the overlay also ends its grab.
                        if (GlobalStates.overlayOpen && MenuFocus.top === overlayWindow)
                            MenuFocus.clickAway();
                    }, () => {
                        // Take the grab again (also when it did not report itself inactive)
                        grab.active = false;
                        delayedGrabTimer.restart();
                    });
                }
            }

            Connections {
                target: GlobalStates
                function onOverlayOpenChanged() {
                    MenuFocus.track(overlayWindow, GlobalStates.overlayOpen);
                    if (GlobalStates.overlayOpen)
                        delayedGrabTimer.restart();
                    else
                        grab.active = false;
                }
            }

            Timer {
                id: delayedGrabTimer
                interval: Appearance.animation.elementMoveFast.duration
                onTriggered: {
                    grab.active = GlobalStates.overlayOpen;
                }
            }

            OverlayContent {
                id: overlayContent
                anchors.fill: parent
            }
        }
    }

    IpcHandler {
        target: "overlay"

        function toggle(): void {
            GlobalStates.overlayOpen = !GlobalStates.overlayOpen;
        }
    }

    GlobalShortcut {
        name: "overlayToggle"
        description: "Toggles overlay on press"

        onPressed: {
            GlobalStates.overlayOpen = !GlobalStates.overlayOpen;
        }
    }
}
