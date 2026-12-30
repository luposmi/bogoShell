import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell.Bluetooth

DialogListItem {
    id: root
    required property var device
    property bool expanded: false
    property bool selected: false
    property string searchQuery: ""
    property string pendingState: ""
    signal requestToggleConnection(var dev)
    pointingHandCursor: !expanded

    readonly property bool isConnecting: pendingState === "connecting" || root.device?.state === BluetoothDeviceState.Connecting
    readonly property bool isDisconnecting: pendingState === "disconnecting" || root.device?.state === BluetoothDeviceState.Disconnecting
    readonly property bool isTransitioning: isConnecting || isDisconnecting

    buttonRadius: Appearance.rounding.verysmall
    horizontalPadding: 10
    verticalPadding: 6

    colBackground: "transparent"
    colBackgroundHover: Appearance.colors.colLayer1Hover
    colRipple: Appearance.colors.colLayer1Active

    readonly property color fgColor: root.selected ? Appearance.colors.colOnLayer0 : Appearance.colors.colOnSurfaceVariant
    readonly property color subFgColor: root.isTransitioning || (root.device?.connected ?? false) ? Appearance.colors.colPrimary : Appearance.colors.colSubtext

    function highlightedName(name, query) {
        return StringUtils.highlightMatch(name || Translation.tr("Unknown device"), query, Appearance.colors.colPrimaryContainer);
    }

    onClicked: expanded = !expanded
    altAction: () => expanded = !expanded

    component ActionButton: DialogButton {
        colBackground: Appearance.colors.colPrimary
        colBackgroundHover: Appearance.colors.colPrimaryHover
        colRipple: Appearance.colors.colPrimaryActive
        colText: Appearance.colors.colOnPrimary
    }

    SelectionHighlight {
        visible: root.selected
    }

    contentItem: ColumnLayout {
        anchors {
            fill: parent
            topMargin: root.verticalPadding
            leftMargin: root.horizontalPadding
            rightMargin: root.horizontalPadding
        }
        spacing: 0

        RowLayout {
            // Name
            spacing: 10

            MaterialSymbol {
                iconSize: Appearance.font.pixelSize.larger
                text: Icons.getBluetoothDeviceMaterialSymbol(root.device?.icon || "")
                color: (root.device?.connected ?? false) ? Appearance.colors.colPrimary : root.fgColor
            }

            ColumnLayout {
                spacing: 2
                Layout.fillWidth: true
                StyledText {
                    Layout.fillWidth: true
                    color: root.fgColor
                    elide: Text.ElideRight
                    text: root.highlightedName(root.device?.name, root.searchQuery)
                    textFormat: Text.StyledText
                }
                StyledText {
                    visible: root.isTransitioning || ((root.device?.connected || root.device?.paired) ?? false)
                    Layout.fillWidth: true
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: root.subFgColor
                    elide: Text.ElideRight
                    text: {
                        if (root.isConnecting) return Translation.tr("Connecting...");
                        if (root.isDisconnecting) return Translation.tr("Disconnecting...");
                        if (!root.device?.paired) return "";
                        let statusText = root.device?.connected ? Translation.tr("Connected") : Translation.tr("Paired");
                        if (!root.device?.batteryAvailable) return statusText;
                        statusText += ` • ${Math.round(root.device?.battery * 100)}%`;
                        return statusText;
                    }
                }
            }

            MaterialSymbol {
                text: "keyboard_arrow_down"
                iconSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnLayer3
                rotation: root.expanded ? 180 : 0
                Behavior on rotation {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }
        }

        RowLayout {
            visible: root.expanded
            Layout.topMargin: 8
            Item {
                Layout.fillWidth: true
            }
            ActionButton {
                readonly property bool p: root.device?.paired ?? false
                colBackground: p ? Appearance.colors.colError : ColorUtils.transparentize(Appearance.colors.colLayer3, 1)
                colBackgroundHover: p ? Appearance.colors.colErrorHover : ColorUtils.transparentize(Appearance.colors.colLayer3, 1)
                colRipple: p ? Appearance.colors.colErrorActive : Appearance.colors.colLayer3Hover
                colText: p ? Appearance.colors.colOnError : Appearance.colors.colPrimary

                buttonText: p ? Translation.tr("Forget") : Translation.tr("Always connect")
                onClicked: {
                    if (root.device?.paired) {
                        root.device?.forget();
                    } else {
                        root.device?.pair();
                    }
                }
            }
            ActionButton {
                buttonText: root.isConnecting
                    ? Translation.tr("Connecting...")
                    : root.isDisconnecting
                        ? Translation.tr("Disconnecting...")
                        : (root.device?.connected ? Translation.tr("Disconnect") : Translation.tr("Connect"))

                onClicked: {
                    root.requestToggleConnection(root.device);
                }
            }
        }
        Item {
            Layout.fillHeight: true
        }
    }
}
