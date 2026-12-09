import qs
import qs.services
import qs.services.network
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell

WindowDialog {
    id: root
    backgroundHeight: 600
    contentMargins: 0
    contentSpacing: 0

    // Dark chrome header matching ClockPopup
    Rectangle {
        Layout.fillWidth: true
        Layout.topMargin: 1
        Layout.leftMargin: 1
        Layout.rightMargin: 1
        implicitHeight: headerRow.implicitHeight + 16
        topLeftRadius: Math.max(0, root.dialogRadius - 1)
        topRightRadius: Math.max(0, root.dialogRadius - 1)
        bottomLeftRadius: 0
        bottomRightRadius: 0
        color: Appearance.colors.colMenuChromeOverlay

        RowLayout {
            id: headerRow
            anchors {
                fill: parent
                leftMargin: 12
                rightMargin: 8
                topMargin: 8
                bottomMargin: 8
            }
            spacing: 8

            MaterialSymbol {
                text: "wifi"
                iconSize: 20
                color: Appearance.colors.colPrimary
                Layout.alignment: Qt.AlignVCenter
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 1
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Wi-Fi networks")
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnLayer0
                    elide: Text.ElideRight
                }
                StyledText {
                    Layout.fillWidth: true
                    text: Network.wifiScanning
                        ? Translation.tr("Scanning…")
                        : ((Network.friendlyWifiNetworks || []).length + " " + Translation.tr("networks"))
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                }
            }

            Rectangle {
                implicitWidth: 30
                implicitHeight: 30
                radius: Appearance.rounding.small
                color: detailsMouse.pressed ? Appearance.colors.colLayer1Active
                    : detailsMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "open_in_new"
                    iconSize: 18
                    color: Appearance.colors.colPrimary
                }
                StyledToolTip {
                    text: Translation.tr("Open network settings")
                }
                MouseArea {
                    id: detailsMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        Quickshell.execDetached(["bash", "-c", `${Network.ethernet ? Config.options.apps.networkEthernet : Config.options.apps.network}`]);
                        GlobalStates.sidebarRightOpen = false;
                    }
                }
            }
        }

        Rectangle {
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
            }
            height: 1
            color: Appearance.colors.colOutlineVariant
            visible: !Network.wifiScanning
        }

        StyledIndeterminateProgressBar {
            visible: Network.wifiScanning
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
            }
        }
    }

    ListView {
        Layout.fillHeight: true
        Layout.fillWidth: true
        Layout.leftMargin: 8
        Layout.rightMargin: 8
        topMargin: 8
        bottomMargin: 8

        clip: true
        spacing: 2

        model: ScriptModel {
            values: Network.friendlyWifiNetworks
        }
        delegate: WifiNetworkItem {
            required property WifiAccessPoint modelData
            wifiNetwork: modelData
            width: ListView.view.width
        }
    }

    // Dark chrome footer matching ClockPopup
    Rectangle {
        Layout.fillWidth: true
        Layout.bottomMargin: 1
        Layout.leftMargin: 1
        Layout.rightMargin: 1
        implicitHeight: footerHint.implicitHeight + 14
        topLeftRadius: 0
        topRightRadius: 0
        bottomLeftRadius: Math.max(0, root.dialogRadius - 1)
        bottomRightRadius: Math.max(0, root.dialogRadius - 1)
        color: Appearance.colors.colMenuChromeOverlay

        Rectangle {
            anchors {
                top: parent.top
                left: parent.left
                right: parent.right
            }
            height: 1
            color: Appearance.colors.colOutlineVariant
        }

        StyledText {
            id: footerHint
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                leftMargin: 12
                rightMargin: 12
            }
            text: Translation.tr("Click a network to connect")
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
            wrapMode: Text.Wrap
        }
    }
}