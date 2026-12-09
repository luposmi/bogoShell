import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt.labs.synchronizer
import Quickshell.Io
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Scope { // Scope
    id: root
    property bool open: false
    property bool initialized: false
    property var tabButtonList: [
        {
            "icon": "keyboard",
            "name": Translation.tr("Keybinds")
        },
        {
            "icon": "experiment",
            "name": Translation.tr("Elements")
        },
    ]

    function setOpen(nextOpen) {
        if (nextOpen)
            root.initialized = true;
        root.open = nextOpen;
    }

    LazyLoader {
        id: cheatsheetLoader
        active: root.initialized || root.open

        component: PanelWindow { // Window
            id: cheatsheetRoot
            visible: root.open

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            function hide() {
                root.setOpen(false);
            }
            property string highlightedKeyId: ""
            property string highlightedKeyLabel: ""

            function normalizeKeyEvent(event) {
                const key = event.key;
                if (key === Qt.Key_Super_L || key === Qt.Key_Super_R || key === Qt.Key_Meta || (event.modifiers & Qt.MetaModifier))
                    return null;
                const text = event.text || "";
                if (key === Qt.Key_Slash || key === Qt.Key_Question || text === "/")
                    return { id: "slash", label: "/" };
                if (key >= Qt.Key_A && key <= Qt.Key_Z) {
                    const ch = String.fromCharCode(65 + (key - Qt.Key_A));
                    return { id: ch.toLowerCase(), label: ch };
                }
                if (key >= Qt.Key_0 && key <= Qt.Key_9) {
                    const digit = String.fromCharCode(48 + (key - Qt.Key_0));
                    return { id: "number", label: digit };
                }
                if (key === Qt.Key_Left) return { id: "direction", label: "←" };
                if (key === Qt.Key_Right) return { id: "direction", label: "→" };
                if (key === Qt.Key_Up) return { id: "direction", label: "↑" };
                if (key === Qt.Key_Down) return { id: "direction", label: "↓" };
                if (key >= Qt.Key_F1 && key <= Qt.Key_F12) {
                    const n = 1 + (key - Qt.Key_F1);
                    return { id: "f" + n, label: "F" + n };
                }
                if (key === Qt.Key_Tab || key === Qt.Key_Backtab) return { id: "tab", label: "Tab" };
                if (key === Qt.Key_Space) return { id: "space", label: "Space" };
                if (key === Qt.Key_Return || key === Qt.Key_Enter) return { id: "return", label: "Enter" };
                if (key === Qt.Key_Minus) return { id: "minus", label: "-" };
                if (key === Qt.Key_Equal || key === Qt.Key_Plus) return { id: "equal", label: "=" };
                if (key === Qt.Key_Period) return { id: "period", label: "." };
                if (key === Qt.Key_Comma) return { id: "comma", label: "," };
                if (key === Qt.Key_Delete) return { id: "delete", label: "Del" };
                if (key === Qt.Key_Print) return { id: "print", label: "Print" };
                if (key === Qt.Key_MediaPlay || key === Qt.Key_MediaTogglePlayPause) return { id: "xf86audioplay", label: "Play" };
                if (key === Qt.Key_MediaPrevious) return { id: "xf86audioprev", label: "Prev" };
                if (key === Qt.Key_MediaNext) return { id: "xf86audionext", label: "Next" };
                if (key === Qt.Key_VolumeMute) return { id: "xf86audiomute", label: "Mute" };
                if (key === Qt.Key_VolumeUp) return { id: "xf86audioraisevolume", label: "Vol+" };
                if (key === Qt.Key_VolumeDown) return { id: "xf86audiolowervolume", label: "Vol-" };
                if (key === Qt.Key_MonBrightnessUp) return { id: "xf86monbrightnessup", label: "Bright+" };
                if (key === Qt.Key_MonBrightnessDown) return { id: "xf86monbrightnessdown", label: "Bright-" };
                if (key === Qt.Key_Shift) return { id: "mod:shift", label: "Shift" };
                if (key === Qt.Key_Control) return { id: "mod:ctrl", label: "Ctrl" };
                if (key === Qt.Key_Alt || key === Qt.Key_AltGr) return { id: "mod:alt", label: "Alt" };
                return null;
            }

            exclusiveZone: 0
            implicitWidth: cheatsheetBackground.width + Appearance.sizes.elevationMargin * 2
            implicitHeight: cheatsheetBackground.height + Appearance.sizes.elevationMargin * 2
            WlrLayershell.namespace: "quickshell:cheatsheet"
            WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            color: "transparent"

            mask: Region {
                item: cheatsheetBackground
            }

            function syncVisibilityState() {
                highlightedKeyId = "";
                highlightedKeyLabel = "";
                if (visible) {
                    GlobalFocusGrab.addDismissable(cheatsheetRoot);
                    Qt.callLater(() => cheatsheetBackground.forceActiveFocus());
                } else {
                    GlobalFocusGrab.removeDismissable(cheatsheetRoot);
                }
            }

            Component.onCompleted: syncVisibilityState()
            onVisibleChanged: syncVisibilityState()
            Component.onDestruction: {
                GlobalFocusGrab.removeDismissable(cheatsheetRoot);
            }
            Connections {
                target: GlobalFocusGrab
                function onDismissed() {
                    if (cheatsheetRoot.visible)
                        cheatsheetRoot.hide();
                }
            }

            // Background
            Rectangle {
                id: cheatsheetBackground
                anchors.centerIn: parent
                color: Appearance.colors.colMenuBackground
                border.width: 1
                border.color: Appearance.colors.colMenuBorder
                radius: Appearance.rounding.windowRounding
                property real padding: 20
                implicitWidth: cheatsheetColumnLayout.implicitWidth + padding * 2
                implicitHeight: cheatsheetColumnLayout.implicitHeight + padding * 2
                focus: true

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        cheatsheetRoot.hide();
                        event.accepted = true;
                        return;
                    }
                    if (event.modifiers === Qt.ControlModifier) {
                        if (event.key === Qt.Key_PageDown) {
                            tabBar.incrementCurrentIndex();
                            event.accepted = true;
                            return;
                        } else if (event.key === Qt.Key_PageUp) {
                            tabBar.decrementCurrentIndex();
                            event.accepted = true;
                            return;
                        } else if (event.key === Qt.Key_Tab) {
                            tabBar.setCurrentIndex((tabBar.currentIndex + 1) % root.tabButtonList.length);
                            event.accepted = true;
                            return;
                        } else if (event.key === Qt.Key_Backtab) {
                            tabBar.setCurrentIndex((tabBar.currentIndex - 1 + root.tabButtonList.length) % root.tabButtonList.length);
                            event.accepted = true;
                            return;
                        }
                    }
                    if (tabBar.currentIndex !== 0)
                        return;
                    if (event.key === Qt.Key_Backspace) {
                        cheatsheetRoot.highlightedKeyId = "";
                        cheatsheetRoot.highlightedKeyLabel = "";
                        event.accepted = true;
                        return;
                    }
                    const parsed = cheatsheetRoot.normalizeKeyEvent(event);
                    if (parsed) {
                        if (!event.isAutoRepeat && cheatsheetRoot.highlightedKeyId === parsed.id) {
                            cheatsheetRoot.highlightedKeyId = "";
                            cheatsheetRoot.highlightedKeyLabel = "";
                        } else {
                            cheatsheetRoot.highlightedKeyId = parsed.id;
                            cheatsheetRoot.highlightedKeyLabel = parsed.label;
                        }
                        event.accepted = true;
                    }
                }

                // Active key-highlight badge / hint (top-left)
                Rectangle {
                    visible: tabBar.currentIndex === 0
                    anchors {
                        top: parent.top
                        left: parent.left
                        topMargin: 20
                        leftMargin: 20
                    }
                    implicitHeight: 36
                    implicitWidth: highlightBadgeRow.implicitWidth + 20
                    radius: Appearance.rounding.full
                    color: cheatsheetRoot.highlightedKeyId.length > 0
                        ? Appearance.colors.colMenuChromeOverlay
                        : "transparent"
                    border.width: cheatsheetRoot.highlightedKeyId.length > 0 ? 1 : 0
                    border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.35)

                    MouseArea {
                        anchors.fill: parent
                        enabled: cheatsheetRoot.highlightedKeyId.length > 0
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            cheatsheetRoot.highlightedKeyId = "";
                            cheatsheetRoot.highlightedKeyLabel = "";
                            cheatsheetBackground.forceActiveFocus();
                        }
                    }

                    RowLayout {
                        id: highlightBadgeRow
                        anchors.centerIn: parent
                        spacing: 8

                        StyledText {
                            visible: cheatsheetRoot.highlightedKeyId.length === 0
                            text: Translation.tr("Press any key to highlight")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }

                        KeyboardKey {
                            visible: cheatsheetRoot.highlightedKeyId.length > 0
                            key: cheatsheetRoot.highlightedKeyLabel
                            pixelSize: Appearance.font.pixelSize.smaller
                            borderColor: Appearance.colors.colPrimary
                            keyColor: Appearance.colors.colPrimary
                            textColor: Appearance.colors.colOnPrimary
                        }

                        StyledText {
                            visible: cheatsheetRoot.highlightedKeyId.length > 0
                            text: Translation.tr("Highlighting shortcuts")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colPrimary
                        }

                        MaterialSymbol {
                            visible: cheatsheetRoot.highlightedKeyId.length > 0
                            text: "close"
                            iconSize: 16
                            color: Appearance.colors.colSubtext
                        }
                    }
                }

                RippleButton { // Close button
                    id: closeButton
                    focusPolicy: Qt.NoFocus
                    implicitWidth: 40
                    implicitHeight: 40
                    buttonRadius: Appearance.rounding.full
                    anchors {
                        top: parent.top
                        right: parent.right
                        topMargin: 20
                        rightMargin: 20
                    }

                    onClicked: {
                        cheatsheetRoot.hide();
                    }

                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: Appearance.font.pixelSize.title
                        text: "close"
                    }
                }

                ColumnLayout { // Real content
                    id: cheatsheetColumnLayout
                    anchors.centerIn: parent
                    spacing: 10

                    Toolbar {
                        Layout.alignment: Qt.AlignHCenter
                        enableShadow: false
                        ToolbarTabBar {
                            id: tabBar
                            tabButtonList: root.tabButtonList

                            Synchronizer on currentIndex {
                                property alias source: swipeView.currentIndex
                            }
                        }
                    }

                    SwipeView { // Content pages
                        id: swipeView
                        Layout.topMargin: 5
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 10
                        currentIndex: Persistent.states.cheatsheet.tabIndex
                        onCurrentIndexChanged: {
                            Persistent.states.cheatsheet.tabIndex = currentIndex;
                            if (currentIndex !== 0) {
                                cheatsheetRoot.highlightedKeyId = "";
                                cheatsheetRoot.highlightedKeyLabel = "";
                            }
                            Qt.callLater(() => cheatsheetBackground.forceActiveFocus());
                        }

                        implicitWidth: Math.max.apply(null, contentChildren.map(child => child.implicitWidth || 0))
                        implicitHeight: Math.max.apply(null, contentChildren.map(child => child.implicitHeight || 0))

                        clip: true

                        CheatsheetKeybinds {
                            highlightedKeyId: cheatsheetRoot.highlightedKeyId
                        }
                        Loader {
                            id: periodicTableLoader
                            property bool loadedOnce: false
                            active: loadedOnce || swipeView.currentIndex === 1
                            onActiveChanged: {
                                if (active)
                                    loadedOnce = true;
                            }
                            sourceComponent: CheatsheetPeriodicTable {}
                        }
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "cheatsheet"

        function toggle(): void {
            root.setOpen(!root.open);
        }

        function close(): void {
            root.setOpen(false);
        }

        function open(): void {
            root.setOpen(true);
        }
    }

    GlobalShortcut {
        name: "cheatsheetToggle"
        description: "Toggles cheatsheet on press"

        onPressed: {
            root.setOpen(!root.open);
        }
    }

    GlobalShortcut {
        name: "cheatsheetOpen"
        description: "Opens cheatsheet on press"

        onPressed: {
            root.setOpen(true);
        }
    }

    GlobalShortcut {
        name: "cheatsheetClose"
        description: "Closes cheatsheet on press"

        onPressed: {
            root.setOpen(false);
        }
    }
}
