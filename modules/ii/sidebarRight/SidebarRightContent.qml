import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland

import qs.modules.ii.sidebarRight.quickToggles

import qs.modules.ii.sidebarRight.bluetoothDevices
import qs.modules.ii.sidebarRight.nightLight
import qs.modules.ii.sidebarRight.volumeMixer
import qs.modules.ii.sidebarRight.wifiNetworks

Item {
    id: root
    property int sidebarWidth: Appearance.sizes.sidebarWidth
    property int sidebarPadding: 10
    property bool showAudioOutputDialog: false
    property bool showAudioInputDialog: false
    property bool showBluetoothDialog: false
    property bool showNightLightDialog: false
    property bool showWifiDialog: false
    property bool closeSidebarOnDialogDismiss: false
    property bool closeSidebarOnCalendarDismiss: false
    property bool showShortcutHints: false
    property string focusSection: "notifications" // "notifications" | "bottom"
    readonly property bool outerShortcutHintsVisible: root.showShortcutHints && root.focusSection === "notifications"
    readonly property bool dayViewOpen: bottomWidgetGroup.dayViewOpen
    readonly property bool weekViewOpen: bottomWidgetGroup.dayViewOpen && bottomWidgetGroup.weekViewOpen
    readonly property int weekViewColumns: bottomWidgetGroup.weekViewColumns
    readonly property bool anyDialogOpen: root.showAudioOutputDialog
        || root.showAudioInputDialog
        || root.showBluetoothDialog
        || root.showNightLightDialog
        || root.showWifiDialog
    property real dialogBlur: anyDialogOpen ? 1 : 0
    Behavior on dialogBlur {
        enabled: !root.closeSidebarOnDialogDismiss
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }
    readonly property real normalInnerWidth: root.sidebarWidth - Appearance.sizes.hyprlandGapsOut - Appearance.sizes.elevationMargin - root.sidebarPadding * 2
    readonly property real fiveDayInnerWidth: Math.max(root.normalInnerWidth, 980 - Appearance.sizes.hyprlandGapsOut - Appearance.sizes.elevationMargin - root.sidebarPadding * 2)

    function openCalendarDay(date) {
        root.closeSidebarOnCalendarDismiss = false;
        bottomWidgetGroup.exitFocusMode();
        root.focusSection = "notifications";
        bottomWidgetGroup.openDayView(date || new Date());
    }

    function openCalendarWeek(date, closeOnDismiss) {
        root.closeSidebarOnCalendarDismiss = Boolean(closeOnDismiss);
        bottomWidgetGroup.exitFocusMode();
        root.focusSection = "notifications";
        bottomWidgetGroup.openWeekView(date || new Date());
    }

    function closeCalendarView() {
        root.closeSidebarOnCalendarDismiss = false;
        bottomWidgetGroup.closeDayView();
        root.focusSection = "notifications";
    }

    function resetTransientState() {
        root.closeSidebarOnDialogDismiss = false;
        root.closeSidebarOnCalendarDismiss = false;
        root.showWifiDialog = false;
        root.showBluetoothDialog = false;
        root.showAudioOutputDialog = false;
        root.showAudioInputDialog = false;
        root.showNightLightDialog = false;
        bottomWidgetGroup.exitFocusMode();
        bottomWidgetGroup.closeDayView();
        root.focusSection = "notifications";
        centerWidgetGroup.resetSelection();
    }

    function dismissActiveSubView() {
        if (bottomWidgetGroup.exitCalendarInspect())
            return true;
        if (bottomWidgetGroup.dismissActiveTabSubView())
            return true;
        if (root.focusSection === "bottom" && !bottomWidgetGroup.dayViewOpen) {
            bottomWidgetGroup.exitFocusMode();
            root.focusSection = "notifications";
            return true;
        }
        if (bottomWidgetGroup.dayViewOpen) {
            if (root.closeSidebarOnCalendarDismiss) {
                root.closeSidebarOnCalendarDismiss = false;
                return false;
            }
            bottomWidgetGroup.closeDayView();
            return true;
        }
        return false;
    }

    function handleShortcutKey(event) {
        if (root.anyDialogOpen)
            return false;
        const focused = root.QsWindow?.window?.activeFocusItem;
        if (focused && focused.cursorPosition !== undefined && focused.text !== undefined)
            return false;

        if (root.dayViewOpen) {
            if ((event.key === Qt.Key_Question || event.text === "?")
                && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
                root.showShortcutHints = !root.showShortcutHints;
                return true;
            }
            return bottomWidgetGroup.handleExpandedCalendarKey(event);
        }

        if (root.focusSection === "bottom") {
            bottomWidgetGroup.handleKey(event);
            return true;
        }

        if (!(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
                centerWidgetGroup.moveSelection(1);
                return true;
            }
            if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
                centerWidgetGroup.moveSelection(-1);
                return true;
            }
            if (centerWidgetGroup.handleMusicKey(event.key))
                return true;
            if (event.key === Qt.Key_Space) {
                centerWidgetGroup.toggleSelectedExpanded();
                return true;
            }
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_X) {
                centerWidgetGroup.deleteSelected();
                return true;
            }
        }

        const ctrlOnly = (event.modifiers & Qt.ControlModifier)
            && !(event.modifiers & (Qt.AltModifier | Qt.MetaModifier | Qt.ShiftModifier));
        if (ctrlOnly && event.key === Qt.Key_C) {
            root.openCalendarDay(new Date());
            return true;
        }

        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return false;

        if (event.key === Qt.Key_Question || event.text === "?") {
            root.showShortcutHints = !root.showShortcutHints;
            return true;
        }

        if (event.key < Qt.Key_A || event.key > Qt.Key_Z)
            return false;
        const letter = String.fromCharCode(97 + (event.key - Qt.Key_A));
        const shifted = Boolean(event.modifiers & Qt.ShiftModifier);

        if (letter === "c") {
            if (shifted) {
                root.openCalendarWeek(new Date(), root.closeSidebarOnCalendarDismiss);
                return true;
            }
            root.closeSidebarOnCalendarDismiss = false;
            if (bottomWidgetGroup.selectTabByType("calendar"))
                root.focusSection = "bottom";
            return true;
        }
        if (letter === "h") {
            root.closeSidebarOnCalendarDismiss = false;
            if (bottomWidgetGroup.selectTabByType("home"))
                root.focusSection = "bottom";
            return true;
        }
        if (letter === "t") {
            root.closeSidebarOnCalendarDismiss = false;
            if (bottomWidgetGroup.selectTabByType("timer"))
                root.focusSection = "bottom";
            return true;
        }
        if (letter === "n") {
            Notifications.silent = !Notifications.silent;
            return true;
        }
        if (letter === "d") {
            Notifications.discardAllNotifications();
            return true;
        }
        return androidQuickPanel.triggerShortcut(letter, shifted);
    }

    Connections {
        target: GlobalStates
        function onSidebarRightOpenChanged() {
            if (GlobalStates.sidebarRightOpen) {
                root.focusSection = "notifications";
                centerWidgetGroup.resetSelection();
            } else {
                root.closeSidebarOnDialogDismiss = false;
                root.showWifiDialog = false;
                root.showBluetoothDialog = false;
                root.showAudioOutputDialog = false;
                root.showAudioInputDialog = false;
                root.showNightLightDialog = false;
            }
        }
    }

    implicitHeight: sidebarRightBackground.implicitHeight
    implicitWidth: sidebarRightBackground.implicitWidth

    Rectangle {
        id: sidebarRightBackground

        anchors.fill: parent
        implicitHeight: parent.height - Appearance.sizes.hyprlandGapsOut * 2
        implicitWidth: sidebarWidth - Appearance.sizes.hyprlandGapsOut * 2
        color: Appearance.colors.colMenuWindow
        border.width: 1
        border.color: Appearance.colors.colMenuBorder
        radius: Appearance.rounding.screenRounding - Appearance.sizes.hyprlandGapsOut + 1

        ColumnLayout {
            id: mainSidebarColumn
            anchors.fill: parent
            anchors.margins: sidebarPadding
            spacing: sidebarPadding
            opacity: 1 - 0.58 * root.dialogBlur
            layer.smooth: true
            layer.enabled: root.dialogBlur > 0.01
            layer.effect: MultiEffect {
                brightness: -0.08 * root.dialogBlur
                blurEnabled: true
                blur: root.dialogBlur * 0.65
                blurMax: 24
            }

            SystemButtonRow {
                Layout.fillHeight: false
                Layout.fillWidth: true
                Layout.topMargin: 0
                Layout.bottomMargin: 0
            }

            Loader {
                id: slidersLoader
                Layout.alignment: root.weekViewOpen ? Qt.AlignLeft : Qt.AlignHCenter
                Layout.fillWidth: !root.weekViewOpen
                Layout.preferredWidth: root.weekViewOpen ? root.normalInnerWidth : -1
                visible: active
                active: {
                    const configQuickSliders = Config.options.sidebar.quickSliders
                    if (!configQuickSliders.enable) return false
                    if (!configQuickSliders.showMic && !configQuickSliders.showVolume && !configQuickSliders.showBrightness) return false;
                    return true;
                }
                sourceComponent: QuickSliders {}
            }

            AndroidQuickPanel {
                id: androidQuickPanel
                readonly property bool capWidth: root.weekViewOpen && root.weekViewColumns >= 7
                Layout.alignment: capWidth ? (Qt.AlignTop | Qt.AlignLeft) : Qt.AlignHCenter
                Layout.fillWidth: !capWidth
                Layout.preferredWidth: capWidth ? root.fiveDayInnerWidth : -1

                extended: root.weekViewOpen
                showShortcutHints: root.outerShortcutHintsVisible

                onOpenAudioOutputDialog: {
                    root.closeSidebarOnDialogDismiss = false;
                    root.showAudioOutputDialog = true;
                }

                onOpenAudioInputDialog: {
                    root.closeSidebarOnDialogDismiss = false;
                    root.showAudioInputDialog = true;
                }

                onOpenBluetoothDialog: {
                    root.closeSidebarOnDialogDismiss = false;
                    root.showBluetoothDialog = true;
                }

                onOpenNightLightDialog: {
                    root.closeSidebarOnDialogDismiss = false;
                    root.showNightLightDialog = true;
                }

                onOpenWifiDialog: {
                    root.closeSidebarOnDialogDismiss = false;
                    root.showWifiDialog = true;
                }
            }

            CenterWidgetGroup {
                id: centerWidgetGroup
                showShortcutHints: root.outerShortcutHintsVisible
                focused: root.focusSection === "notifications" && !bottomWidgetGroup.dayViewOpen
                timerTabVisible: bottomWidgetGroup.timerTabVisible
                visible: !bottomWidgetGroup.dayViewOpen
                Layout.alignment: Qt.AlignHCenter
                Layout.fillHeight: !bottomWidgetGroup.dayViewOpen
                Layout.fillWidth: true
                onFocusRequested: {
                    bottomWidgetGroup.exitFocusMode();
                    root.focusSection = "notifications";
                }
                onOpenMusicRequested: {
                    GlobalStates.musicPlayerScreen = root.QsWindow.window?.screen ?? null;
                    GlobalStates.sidebarRightOpen = false;
                    Qt.callLater(() => GlobalStates.musicPlayerOpen = true);
                }
                onOpenTrainRequested: {
                    GlobalStates.sidebarRightOpen = false;
                    Qt.callLater(Transit.openPinnedDeparture);
                }
                onOpenTimerRequested: {
                    root.closeSidebarOnCalendarDismiss = false;
                    if (bottomWidgetGroup.selectTabByType("timer"))
                        root.focusSection = "bottom";
                }
            }

            BottomWidgetGroup {
                id: bottomWidgetGroup
                spareHeight: Math.max(0, mainSidebarColumn.height - centerWidgetGroup.y - mainSidebarColumn.spacing
                    - bottomWidgetGroup.baseHeight - centerWidgetGroup.neededHeight)
                showShortcutHints: root.outerShortcutHintsVisible
                showCalendarShortcutHints: root.showShortcutHints && bottomWidgetGroup.dayViewOpen
                focused: root.focusSection === "bottom" && !bottomWidgetGroup.dayViewOpen
                Layout.alignment: Qt.AlignHCenter
                Layout.fillHeight: bottomWidgetGroup.dayViewOpen
                Layout.fillWidth: true
                Layout.preferredHeight: bottomWidgetGroup.dayViewOpen ? -1 : implicitHeight
                onFocusRequested: {
                    root.focusSection = "bottom";
                }
                onDayViewBackRequested: {
                    if (root.closeSidebarOnCalendarDismiss) {
                        root.closeSidebarOnCalendarDismiss = false;
                        GlobalStates.sidebarRightOpen = false;
                    } else {
                        bottomWidgetGroup.closeDayView();
                    }
                }
            }
        }
    }

    MenuShade {
        radius: sidebarRightBackground.radius
    }

    ToggleDialog {
        shownPropertyString: "showAudioOutputDialog"
        dialog: VolumeDialog {
            isSink: true
        }
    }

    ToggleDialog {
        shownPropertyString: "showAudioInputDialog"
        dialog: VolumeDialog {
            isSink: false
        }
    }

    ToggleDialog {
        shownPropertyString: "showBluetoothDialog"
        dialog: BluetoothDialog {}
        onShownChanged: {
            if (!shown) {
                Bluetooth.defaultAdapter.discovering = false;
            } else {
                Bluetooth.defaultAdapter.enabled = true;
                Bluetooth.defaultAdapter.discovering = true;
            }
        }
    }

    ToggleDialog {
        shownPropertyString: "showNightLightDialog"
        dialog: NightLightDialog {}
    }

    ToggleDialog {
        shownPropertyString: "showWifiDialog"
        dialog: NetworkDialog {}
        onShownChanged: {
            if (shown && Network.wifiEnabled)
                Network.rescanWifi();
        }
    }

    component ToggleDialog: Loader {
        id: toggleDialogLoader
        required property string shownPropertyString
        property alias dialog: toggleDialogLoader.sourceComponent
        readonly property bool shown: root[shownPropertyString]
        anchors.fill: parent

        active: false

        onShownChanged: {
            if (shown) {
                if (!toggleDialogLoader.active) {
                    toggleDialogLoader.active = true;
                } else if (item) {
                    item.animate = !root.closeSidebarOnDialogDismiss;
                    item.show = true;
                    item.forceActiveFocus();
                }
            } else if (item) {
                item.animate = !root.closeSidebarOnDialogDismiss;
                item.show = false;
                if (item && !item.visible) {
                    toggleDialogLoader.active = false;
                }
            }
        }
        onLoaded: {
            if (shown && item) {
                item.animate = !root.closeSidebarOnDialogDismiss;
                item.show = true;
                item.forceActiveFocus();
            }
        }
        Connections {
            target: toggleDialogLoader.item
            function onDismiss() {
                const closeSidebar = root.closeSidebarOnDialogDismiss;
                root[toggleDialogLoader.shownPropertyString] = false;
                if (closeSidebar) {
                    root.closeSidebarOnDialogDismiss = false;
                    GlobalStates.sidebarRightOpen = false;
                } else {
                    Qt.callLater(() => root.forceActiveFocus());
                }
            }
            function onVisibleChanged() {
                if (toggleDialogLoader.item && !toggleDialogLoader.item.visible && !root[toggleDialogLoader.shownPropertyString]) {
                    toggleDialogLoader.active = false;
                }
            }
        }
    }

    component SystemButtonRow: Item {
        implicitHeight: Math.max(uptimeContainer.implicitHeight, systemButtonsRow.implicitHeight)

        Rectangle {
            id: uptimeContainer
            anchors {
                top: parent.top
                bottom: parent.bottom
                left: parent.left
            }
            color: Appearance.colors.colMenuChromeOverlay
            radius: Appearance.rounding.verysmall
            implicitWidth: uptimeRow.implicitWidth + 16
            implicitHeight: uptimeRow.implicitHeight + 6
            
            Row {
                id: uptimeRow
                anchors.centerIn: parent
                spacing: 6
                CustomIcon {
                    id: distroIcon
                    anchors.verticalCenter: parent.verticalCenter
                    width: 22
                    height: 22
                    source: SystemInfo.distroIcon
                    colorize: true
                    color: Appearance.colors.colOnLayer0
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnLayer0
                    text: Translation.tr("Up %1").arg(DateTime.uptime)
                    textFormat: Text.MarkdownText
                }
            }
        }

        ButtonGroup {
            id: systemButtonsRow
            anchors {
                top: parent.top
                bottom: parent.bottom
                right: parent.right
            }
            color: Appearance.colors.colMenuChromeOverlay
            padding: 2

            SidebarActionButton {
                toggled: root.showShortcutHints
                buttonIcon: "question_mark"
                onClicked: root.showShortcutHints = !root.showShortcutHints
                StyledToolTip {
                    text: Translation.tr("Toggle keyboard shortcut hints (?)")
                }
            }
            SidebarActionButton {
                toggled: false
                buttonIcon: "power_settings_new"
                onClicked: {
                    GlobalStates.sessionOpen = true;
                }
                StyledToolTip {
                    text: Translation.tr("Session")
                }
            }
        }
    }
}
