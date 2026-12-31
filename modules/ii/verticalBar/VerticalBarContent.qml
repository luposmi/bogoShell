import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Services.UPower
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.bar as Bar

Item { // Bar content region
    id: root

    property color background: Appearance.colors.colBarCovered
    property Gradient backgroundGradient: null // Instead of background
    property var screen: root.QsWindow.window?.screen
    property var brightnessMonitor: Brightness.getMonitorForScreen(screen)

    function refreshUpdates() {
        updateReminder.refresh();
    }

    component HorizontalBarSeparator: Rectangle {
        Layout.leftMargin: 8
        Layout.rightMargin: 8
        Layout.fillWidth: true
        implicitHeight: 1
        color: Appearance.colors.colOutlineVariant
    }

    // Background shadow
    Loader {
        active: Config.options.bar.showBackground && Config.options.bar.cornerStyle === 1
        anchors.fill: barBackground
        sourceComponent: StyledRectangularShadow {
            anchors.fill: undefined // The loader's anchors act on this, and this should not have any anchor
            target: barBackground
        }
    }
    // Background
    Rectangle {
        id: barBackground
        anchors {
            fill: parent
            margins: Config.options.bar.cornerStyle === 1 ? (Appearance.sizes.hyprlandGapsOut) : 0
        }
        color: Config.options.bar.showBackground ? root.background : "transparent"
        gradient: Config.options.bar.showBackground ? root.backgroundGradient : null
        radius: Config.options.bar.cornerStyle === 1 ? Appearance.rounding.windowRounding : 0
        border.width: Config.options.bar.cornerStyle === 1 ? 1 : 0
        border.color: Appearance.colors.colLayer0Border

        Rectangle {
            visible: Config.options.bar.showBackground && Config.options.bar.cornerStyle === 0
            anchors {
                top: parent.top
                bottom: parent.bottom
                topMargin: Appearance.rounding.screenRounding
                bottomMargin: Appearance.rounding.screenRounding
                right: !Config.options.bar.bottom ? parent.right : undefined
                left: Config.options.bar.bottom ? parent.left : undefined
            }
            width: 1
            color: Appearance.colors.colOutlineVariant
        }
    }

    MouseArea { // Top section | clock + battery, notifications + wlan
        id: barTopSectionMouseArea
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
        }
        implicitHeight: topSectionColumnLayout.implicitHeight
        implicitWidth: Appearance.sizes.baseVerticalBarWidth
        height: Math.max(topSectionColumnLayout.implicitHeight, (root.height - middleSection.height) / 2)
        hoverEnabled: true

        onPressed: event => {
            if (event.button === Qt.LeftButton)
                GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
        }

        ColumnLayout {
            id: topSectionColumnLayout
            anchors.fill: parent
            spacing: 8

            Bar.BarGroup {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 0
                padding: 4
                spacing: 8

                VerticalClockWidget {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                }

                HorizontalBarSeparator {
                    visible: Battery.available
                }

                BatteryIndicator {
                    visible: Battery.available
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                }
            }

            Bar.BarGroup { // The next train of the first starred route
                visible: transitIndicator.visible
                Layout.alignment: Qt.AlignHCenter
                padding: 4
                VerticalTransit {
                    id: transitIndicator
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                }
            }

            VerticalUpdateReminder {
                id: updateReminder
                Layout.alignment: Qt.AlignHCenter
                Layout.fillHeight: false
            }

            RippleButton { // Notifications, WLAN, Bluetooth & status indicators
                id: rightSidebarButton

                Layout.alignment: Qt.AlignTop | Qt.AlignHCenter
                Layout.fillHeight: false

                // Like the current workspace's box, with the corners of the sidebar's icon boxes
                implicitHeight: indicatorsColumnLayout.implicitHeight + 4 * 2
                implicitWidth: indicatorsColumnLayout.implicitWidth + 2 * 2

                buttonRadius: Appearance.rounding.unsharpenmore
                colBackground: barTopSectionMouseArea.containsMouse ? Appearance.colors.colLayer1Hover : ColorUtils.transparentize(Appearance.colors.colLayer1Hover, 1)
                colBackgroundHover: Appearance.colors.colLayer1Hover
                colRipple: Appearance.colors.colLayer1Active
                // Like the sidebar's selected tab
                colBackgroundToggled: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.84)
                colBackgroundToggledHover: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.76)
                colRippleToggled: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.68)
                toggled: GlobalStates.sidebarRightOpen
                property color colText: toggled ? Appearance.colors.colPrimary : Appearance.colors.colOnSurfaceVariant

                Behavior on colText {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }

                onPressed: {
                    GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
                }

                ColumnLayout {
                    id: indicatorsColumnLayout
                    anchors.centerIn: parent
                    property real realSpacing: 6
                    spacing: 0

                    Revealer {
                        vertical: true
                        reveal: Audio.muted
                        Layout.fillWidth: true
                        Layout.bottomMargin: reveal ? indicatorsColumnLayout.realSpacing : 0
                        Behavior on Layout.bottomMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        BarStatusIcon {
                            icon: "volume_off"
                            colText: rightSidebarButton.colText
                        }
                    }
                    Revealer {
                        vertical: true
                        reveal: Audio.source?.audio?.muted ?? false
                        Layout.fillWidth: true
                        Layout.bottomMargin: reveal ? indicatorsColumnLayout.realSpacing : 0
                        Behavior on Layout.topMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        BarStatusIcon {
                            icon: "mic_off"
                            colText: rightSidebarButton.colText
                        }
                    }
                    Bar.HyprlandXkbIndicator {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.bottomMargin: indicatorsColumnLayout.realSpacing
                        color: rightSidebarButton.colText
                    }
                    Revealer {
                        vertical: true
                        reveal: Notifications.silent || Notifications.unread > 0
                        Layout.fillWidth: true
                        Layout.bottomMargin: reveal ? indicatorsColumnLayout.realSpacing : 0
                        implicitHeight: reveal ? notificationUnreadCount.implicitHeight : 0
                        implicitWidth: reveal ? notificationUnreadCount.implicitWidth : 0
                        Behavior on Layout.bottomMargin {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        Bar.NotificationUnreadCount {
                            id: notificationUnreadCount
                            colText: rightSidebarButton.colText
                        }
                    }
                    BarStatusIcon {
                        icon: Network.materialSymbol
                        filled: true // Shows the signal strength
                        dimmed: !Network.ethernet && !(Network.wifiEnabled && Network.wifiStatus === "connected")
                        colText: rightSidebarButton.colText
                        MaterialSymbol { // A VPN is connected
                            visible: Network.vpnActive
                            anchors {
                                right: parent.right
                                bottom: parent.bottom
                                rightMargin: 2
                                bottomMargin: -2
                            }
                            text: "lock"
                            fill: 1
                            iconSize: Appearance.font.pixelSize.smallest
                            color: rightSidebarButton.colText
                        }
                    }
                    BarStatusIcon {
                        Layout.topMargin: indicatorsColumnLayout.realSpacing
                        visible: BluetoothStatus.available
                        icon: BluetoothStatus.connected ? "bluetooth_connected" : BluetoothStatus.enabled ? "bluetooth" : "bluetooth_disabled"
                        highlighted: BluetoothStatus.connected
                        dimmed: !BluetoothStatus.connected
                        colText: rightSidebarButton.colText
                    }
                }
            }

            Item {
                Layout.fillHeight: true
            }
        }
    }

    Column { // Middle section: desktops only
        id: middleSection
        anchors.centerIn: parent
        spacing: 4

        Bar.Workspaces {
            id: workspacesWidget
            width: Appearance.sizes.verticalBarWidth
            MouseArea {
                // Right-click to toggle overview
                anchors.fill: parent
                acceptedButtons: Qt.RightButton

                onPressed: event => {
                    if (event.button === Qt.RightButton) {
                        GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
                    }
                }
            }
        }
    }

    Item { // Bottom section | brightness, media/volume, conditional system usage
        id: barBottomSectionMouseArea

        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
        }
        implicitWidth: Appearance.sizes.baseVerticalBarWidth
        implicitHeight: bottomSectionColumnLayout.implicitHeight
        height: Math.max(bottomSectionColumnLayout.implicitHeight, (root.height - middleSection.height) / 2)

        ColumnLayout {
            id: bottomSectionColumnLayout
            anchors.fill: parent
            spacing: 8

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
            }

            VerticalBrightness {
                visible: root.brightnessMonitor?.ready ?? false
                brightnessMonitor: root.brightnessMonitor
                Layout.alignment: Qt.AlignHCenter
                Layout.fillWidth: true
                Layout.fillHeight: false
            }

            Bar.BarGroup {
                Layout.alignment: Qt.AlignHCenter
                Layout.bottomMargin: resourcesGroup.visible ? 0 : 8
                padding: 0
                spacing: 8

                VerticalMedia {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                }

                VerticalVolume {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                }
            }

            Bar.BarGroup {
                id: resourcesGroup
                visible: ResourceUsage.memoryUsedPercentage > 0.75 || ResourceUsage.swapUsedPercentage > 0.75 || ResourceUsage.cpuUsage > 0.75
                Layout.alignment: Qt.AlignHCenter
                Layout.bottomMargin: 8
                padding: 0

                Resources {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                }
            }
        }
    }
}
