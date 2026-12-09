import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland

import qs.modules.ii.sidebarRight.quickToggles
import qs.modules.ii.sidebarRight.quickToggles.classicStyle

import qs.modules.ii.sidebarRight.bluetoothDevices
import qs.modules.ii.sidebarRight.nightLight
import qs.modules.ii.sidebarRight.volumeMixer
import qs.modules.ii.sidebarRight.wifiNetworks

Item {
    id: root
    property int sidebarWidth: Appearance.sizes.sidebarWidth
    property int sidebarPadding: 10
    property string settingsQmlPath: Quickshell.shellPath("settings.qml")
    property bool showAudioOutputDialog: false
    property bool showAudioInputDialog: false
    property bool showBluetoothDialog: false
    property bool showNightLightDialog: false
    property bool showWifiDialog: false
    property bool closeSidebarOnDialogDismiss: false
    property bool closeSidebarOnCalendarDismiss: false
    property bool editMode: false
    readonly property bool dayViewOpen: bottomWidgetGroup.dayViewOpen
    readonly property bool weekViewOpen: bottomWidgetGroup.dayViewOpen && bottomWidgetGroup.weekViewOpen
    readonly property int weekViewColumns: bottomWidgetGroup.weekViewColumns
    readonly property real normalInnerWidth: root.sidebarWidth - Appearance.sizes.hyprlandGapsOut - Appearance.sizes.elevationMargin - root.sidebarPadding * 2

    function openCalendarDay(date) {
        root.closeSidebarOnCalendarDismiss = false;
        bottomWidgetGroup.openDayView(date || new Date());
    }

    function openCalendarWeek(date, closeOnDismiss) {
        root.showWifiDialog = false;
        root.showBluetoothDialog = false;
        root.showAudioOutputDialog = false;
        root.showAudioInputDialog = false;
        root.showNightLightDialog = false;
        root.closeSidebarOnCalendarDismiss = Boolean(closeOnDismiss);
        bottomWidgetGroup.openWeekView(date || new Date());
    }

    function closeCalendarView() {
        root.closeSidebarOnCalendarDismiss = false;
        bottomWidgetGroup.closeDayView();
    }

    function resetTransientState() {
        root.closeSidebarOnDialogDismiss = false;
        root.closeSidebarOnCalendarDismiss = false;
        root.showWifiDialog = false;
        root.showBluetoothDialog = false;
        root.showAudioOutputDialog = false;
        root.showAudioInputDialog = false;
        root.showNightLightDialog = false;
        bottomWidgetGroup.closeDayView();
    }

    function dismissActiveSubView() {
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

    Connections {
        target: GlobalStates
        function onSidebarRightOpenChanged() {
            if (!GlobalStates.sidebarRightOpen) {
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
        color: Appearance.colors.colMenuBackground
        border.width: 1
        border.color: Appearance.colors.colMenuBorder
        radius: Appearance.rounding.screenRounding - Appearance.sizes.hyprlandGapsOut + 1

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: sidebarPadding
            spacing: sidebarPadding

            SystemButtonRow {
                Layout.fillHeight: false
                Layout.fillWidth: true
                Layout.topMargin: 5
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

            LoaderedQuickPanelImplementation {
                styleName: "classic"
                sourceComponent: ClassicQuickPanel {}
            }

            LoaderedQuickPanelImplementation {
                styleName: "android"
                sourceComponent: AndroidQuickPanel {
                    editMode: root.editMode
                }
            }

            CenterWidgetGroup {
                visible: !bottomWidgetGroup.dayViewOpen
                Layout.alignment: Qt.AlignHCenter
                Layout.fillHeight: !bottomWidgetGroup.dayViewOpen
                Layout.fillWidth: true
            }

            BottomWidgetGroup {
                id: bottomWidgetGroup
                Layout.alignment: Qt.AlignHCenter
                Layout.fillHeight: bottomWidgetGroup.dayViewOpen
                Layout.fillWidth: true
                Layout.preferredHeight: bottomWidgetGroup.dayViewOpen ? -1 : implicitHeight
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
        dialog: WifiDialog {}
        onShownChanged: {
            if (!shown) return;
            Network.enableWifi();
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
                }
            }
            function onVisibleChanged() {
                if (toggleDialogLoader.item && !toggleDialogLoader.item.visible && !root[toggleDialogLoader.shownPropertyString]) {
                    toggleDialogLoader.active = false;
                }
            }
        }
    }

    component LoaderedQuickPanelImplementation: Loader {
        id: quickPanelImplLoader
        required property string styleName
        Layout.alignment: root.weekViewOpen ? Qt.AlignLeft : (item?.Layout.alignment ?? Qt.AlignHCenter)
        Layout.fillWidth: root.weekViewOpen ? false : (item?.Layout.fillWidth ?? false)
        Layout.preferredWidth: root.weekViewOpen ? root.normalInnerWidth : -1
        visible: active
        active: Config.options.sidebar.quickToggles.style === styleName
        Connections {
            target: quickPanelImplLoader.item
            function onOpenAudioOutputDialog() {
                root.closeSidebarOnDialogDismiss = false;
                root.showAudioOutputDialog = true;
            }
            function onOpenAudioInputDialog() {
                root.closeSidebarOnDialogDismiss = false;
                root.showAudioInputDialog = true;
            }
            function onOpenBluetoothDialog() {
                root.closeSidebarOnDialogDismiss = false;
                root.showBluetoothDialog = true;
            }
            function onOpenNightLightDialog() {
                root.closeSidebarOnDialogDismiss = false;
                root.showNightLightDialog = true;
            }
            function onOpenWifiDialog() {
                root.closeSidebarOnDialogDismiss = false;
                root.showWifiDialog = true;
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
            radius: height / 2
            implicitWidth: uptimeRow.implicitWidth + 24
            implicitHeight: uptimeRow.implicitHeight + 8
            
            Row {
                id: uptimeRow
                anchors.centerIn: parent
                spacing: 8
                CustomIcon {
                    id: distroIcon
                    anchors.verticalCenter: parent.verticalCenter
                    width: 25
                    height: 25
                    source: SystemInfo.distroIcon
                    colorize: true
                    color: Appearance.colors.colOnLayer0
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: Appearance.font.pixelSize.normal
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
            padding: 4

            QuickToggleButton {
                toggled: root.editMode
                visible: Config.options.sidebar.quickToggles.style === "android"
                buttonIcon: "edit"
                onClicked: root.editMode = !root.editMode
                StyledToolTip {
                    text: Translation.tr("Edit quick toggles") + (root.editMode ? Translation.tr("\nLMB to enable/disable\nRMB to toggle size\nScroll to swap position") : "")
                }
            }
            QuickToggleButton {
                toggled: false
                buttonIcon: "restart_alt"
                onClicked: {
                    Quickshell.execDetached(["hyprctl", "reload"])
                    Quickshell.reload(true);
                }
                StyledToolTip {
                    text: Translation.tr("Reload Hyprland & Quickshell")
                }
            }
            QuickToggleButton {
                toggled: false
                buttonIcon: "settings"
                onClicked: {
                    GlobalStates.sidebarRightOpen = false;
                    Quickshell.execDetached(["qs", "-p", root.settingsQmlPath]);
                }
                StyledToolTip {
                    text: Translation.tr("Settings")
                }
            }
            QuickToggleButton {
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
