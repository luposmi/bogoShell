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
    property bool exclusiveKeyboard: false
    property bool suppressWidthAnim: false
    property bool suppressSlideAnim: false
    property bool windowVisible: false
    property bool pendingOpenWeek: false
    property bool pendingCloseOnCalendarDismiss: false

    readonly property bool weekViewOpen: sidebarContentLoader.item?.weekViewOpen ?? false
    readonly property int weekViewColumns: sidebarContentLoader.item?.weekViewColumns ?? 5
    readonly property int maxSidebarWidth: {
        const screenW = panelWindow.screen?.width ?? 1920;
        const maxW = Math.max(root.sidebarWidth, screenW - Appearance.sizes.verticalBarWidth - 48);
        return Math.min(maxW, Math.max(root.sidebarWidth, 1280));
    }
    readonly property int effectiveSidebarWidth: {
        if (!weekViewOpen)
            return root.sidebarWidth;
        const desired = weekViewColumns >= 7 ? 1280 : 980;
        return Math.min(root.maxSidebarWidth, Math.max(root.sidebarWidth, desired));
    }
    readonly property real targetContentWidth: root.effectiveSidebarWidth - Appearance.sizes.hyprlandGapsOut - Appearance.sizes.elevationMargin

    function applyPendingWeekAndSlideIn() {
        const c = sidebarContentLoader.item;
        if (root.pendingOpenWeek && c) {
            root.pendingOpenWeek = false;
            c.openCalendarWeek(new Date(), root.pendingCloseOnCalendarDismiss);
        }
        const offscreen = root.targetContentWidth + Appearance.sizes.hyprlandGapsOut + 24;
        root.suppressSlideAnim = true;
        sidebarContentLoader.slideOffset = root.instantOpen ? 0 : offscreen;
        root.suppressSlideAnim = false;
        Qt.callLater(() => {
            root.suppressWidthAnim = false;
            if (GlobalStates.sidebarRightOpen) {
                sidebarContentLoader.slideOffset = 0;
                sidebarContentLoader.forceActiveFocus();
            }
        });
    }

    Connections {
        target: GlobalStates
        function onSidebarDialogRequested(dialog) {
            root.toggleDialog(dialog);
        }
        function onSidebarRightOpenChanged() {
            if (GlobalStates.sidebarRightOpen) {
                closeDelayTimer.stop();
                MenuFocus.push(panelWindow);
                GlobalFocusGrab.addDismissable(panelWindow);
                root.windowVisible = true;
                if (sidebarContentLoader.item) {
                    root.applyPendingWeekAndSlideIn();
                } else {
                    root.suppressSlideAnim = true;
                    sidebarContentLoader.slideOffset = root.instantOpen ? 0 : (root.targetContentWidth + Appearance.sizes.hyprlandGapsOut + 24);
                    root.suppressSlideAnim = false;
                }
            } else {
                root.pendingOpenWeek = false;
                MenuFocus.remove(panelWindow);
                GlobalFocusGrab.removeDismissable(panelWindow);
                if (root.instantOpen) {
                    root.windowVisible = false;
                } else {
                    sidebarContentLoader.slideOffset = sidebarContentLoader.width + Appearance.sizes.hyprlandGapsOut + 24;
                    closeDelayTimer.restart();
                }
            }
        }
    }

    Timer {
        id: closeDelayTimer
        interval: 170
        repeat: false
        onTriggered: {
            if (!GlobalStates.sidebarRightOpen)
                root.windowVisible = false;
        }
    }

    PanelWindow {
        id: panelWindow
        visible: root.windowVisible

        function hide() {
            GlobalStates.sidebarRightOpen = false;
        }

        exclusiveZone: 0
        // Keep the Wayland layer surface fixed at max width and right-pin the
        // animated content so expanding/collapsing Week view never moves the right edge.
        implicitWidth: root.maxSidebarWidth
        WlrLayershell.namespace: root.instantOpen ? "quickshell:sidebarRightInstant" : "quickshell:sidebarRight"
        WlrLayershell.layer: MenuFocus.layer(panelWindow)
        WlrLayershell.keyboardFocus: MenuFocus.keyboardFocus(panelWindow)
        color: "transparent"

        mask: Region {
            item: sidebarContentLoader
        }

        anchors {
            top: true
            right: true
            bottom: true
        }

        onVisibleChanged: {
            if (!visible) {
                GlobalFocusGrab.removeDismissable(panelWindow);
                root.instantOpen = false;
                root.exclusiveKeyboard = false;
                root.suppressWidthAnim = false;
                root.pendingOpenWeek = false;
                root.pendingCloseOnCalendarDismiss = false;
                if (sidebarContentLoader.item)
                    sidebarContentLoader.item.resetTransientState();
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
            active: root.windowVisible || GlobalStates.sidebarRightOpen || Config?.options.sidebar.keepRightSidebarLoaded
            property real slideOffset: 0

            onLoaded: {
                if (GlobalStates.sidebarRightOpen)
                    root.applyPendingWeekAndSlideIn();
            }

            anchors {
                top: parent.top
                bottom: parent.bottom
                right: parent.right
                topMargin: Appearance.sizes.hyprlandGapsOut
                bottomMargin: Appearance.sizes.hyprlandGapsOut
                rightMargin: Appearance.sizes.hyprlandGapsOut - slideOffset
            }
            width: root.targetContentWidth

            Behavior on width {
                enabled: panelWindow.visible && !root.suppressWidthAnim
                NumberAnimation {
                    duration: Appearance.animation.elementMoveFast.duration
                    easing.type: Easing.OutCubic
                }
            }

            Behavior on slideOffset {
                enabled: !root.instantOpen && !root.suppressSlideAnim
                NumberAnimation {
                    duration: GlobalStates.sidebarRightOpen ? 200 : 160
                    easing.type: GlobalStates.sidebarRightOpen ? Easing.OutCubic : Easing.InCubic
                }
            }

            focus: GlobalStates.sidebarRightOpen
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    // Esc backs out one level (sub view, focused section) first; Shift+Esc always closes
                    const closeNow = (event.modifiers & Qt.ShiftModifier) !== 0;
                    if (!closeNow && sidebarContentLoader.item && sidebarContentLoader.item.dismissActiveSubView()) {
                        event.accepted = true;
                        return;
                    }
                    panelWindow.hide();
                    event.accepted = true;
                    return;
                }
                if (sidebarContentLoader.item && sidebarContentLoader.item.handleShortcutKey(event)) {
                    event.accepted = true;
                }
            }

            sourceComponent: SidebarRightContent {}
        }
    }

    function toggleNormalSidebar() {
        const content = sidebarContentLoader.item;
        if (GlobalStates.sidebarRightOpen && MenuFocus.focusIfBackground(panelWindow))
            return;
        if (GlobalStates.sidebarRightOpen && content && content.dayViewOpen) {
            content.closeCalendarView();
            return;
        }
        GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
    }

    function toggleDialog(propName) {
        const content = sidebarContentLoader.item;
        if (GlobalStates.sidebarRightOpen && content && content[propName]) {
            if (MenuFocus.focusIfBackground(panelWindow))
                return;
            content[propName] = false;
            content.closeSidebarOnDialogDismiss = false;
            GlobalStates.sidebarRightOpen = false;
        } else {
            const shouldCloseBoth = !GlobalStates.sidebarRightOpen || !!(content && content.closeSidebarOnDialogDismiss);
            if (!GlobalStates.sidebarRightOpen) {
                root.instantOpen = true;
                root.exclusiveKeyboard = true;
            } else {
                MenuFocus.raise(panelWindow); // It may be open without the keyboard
            }
            GlobalStates.sidebarRightOpen = true;
            Qt.callLater(() => {
                const c = sidebarContentLoader.item;
                if (!c) return;
                c.closeCalendarView();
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

    function toggleCalendarWeek() {
        const content = sidebarContentLoader.item;
        if (GlobalStates.sidebarRightOpen && content && content.weekViewOpen) {
            if (MenuFocus.focusIfBackground(panelWindow))
                return;
            root.instantOpen = false;
            GlobalStates.sidebarRightOpen = false;
            return;
        }
        const wasClosed = !GlobalStates.sidebarRightOpen;
        const shouldCloseBoth = wasClosed || !!(content && content.closeSidebarOnCalendarDismiss);
        if (wasClosed) {
            root.instantOpen = false;
            root.exclusiveKeyboard = true;
            root.suppressWidthAnim = true;
            root.pendingOpenWeek = true;
            root.pendingCloseOnCalendarDismiss = shouldCloseBoth;
            GlobalStates.sidebarRightOpen = true;
        } else if (content) {
            MenuFocus.raise(panelWindow);
            content.openCalendarWeek(new Date(), shouldCloseBoth);
        }
    }

    IpcHandler {
        target: "sidebarRight"

        function toggle(): void {
            root.toggleNormalSidebar();
        }

        function close(): void {
            GlobalStates.sidebarRightOpen = false;
        }

        function open(): void {
            if (GlobalStates.sidebarRightOpen)
                MenuFocus.raise(panelWindow);
            GlobalStates.sidebarRightOpen = true;
        }

        function bluetoothToggle(): void {
            root.toggleDialog("showBluetoothDialog");
        }

        function audioOutputToggle(): void {
            root.toggleDialog("showAudioOutputDialog");
        }

        function calendarWeekToggle(): void {
            root.toggleCalendarWeek();
        }

        function openCalendarDay(dateKey: string): void {
            GlobalStates.sidebarRightOpen = true;
            Qt.callLater(() => {
                const c = sidebarContentLoader.item;
                if (!c) return;
                const d = (dateKey && dateKey.length > 0) ? Calendar.parseDateKey(dateKey) : new Date();
                c.openCalendarDay(isNaN(d.getTime()) ? new Date() : d);
            });
        }
    }

    GlobalShortcut {
        name: "sidebarRightToggle"
        description: "Toggles right sidebar on press"

        onPressed: {
            root.toggleNormalSidebar();
        }
    }
    GlobalShortcut {
        name: "calendarWeekToggle"
        description: "Toggles calendar week view on press"

        onPressed: {
            root.toggleCalendarWeek();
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
