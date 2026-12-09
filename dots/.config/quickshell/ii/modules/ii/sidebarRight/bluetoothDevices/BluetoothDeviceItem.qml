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

    buttonRadius: Appearance.rounding.small
    horizontalPadding: 10
    verticalPadding: 8

    colBackground: root.selected ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.84) : "transparent"
    colBackgroundHover: root.selected ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.78) : Appearance.colors.colLayer1Hover
    colRipple: Appearance.colors.colLayer1Active

    readonly property color fgColor: root.selected ? Appearance.colors.colOnLayer0 : Appearance.colors.colOnSurfaceVariant
    readonly property color subFgColor: root.isTransitioning ? Appearance.colors.colPrimary : Appearance.colors.colSubtext

    function highlightedName(name, query) {
        const safeName = name || Translation.tr("Unknown device");
        if (!query || query.length === 0)
            return StringUtils.escapeHtml(safeName);

        let norm = "";
        let origIdx = [];
        for (let i = 0; i < safeName.length; i++) {
            const ch = safeName[i];
            if (!/\s/.test(ch)) {
                norm += ch.toLowerCase();
                origIdx.push(i);
            }
        }

        const pos = norm.indexOf(query);
        if (pos === -1)
            return StringUtils.escapeHtml(safeName);

        const start = origIdx[pos];
        const end = origIdx[pos + query.length - 1] + 1;
        const before = StringUtils.escapeHtml(safeName.slice(0, start));
        const matched = StringUtils.escapeHtml(safeName.slice(start, end));
        const after = StringUtils.escapeHtml(safeName.slice(end));
        return `${before}<font color="${Appearance.colors.colPrimaryContainer}"><b><u>${matched}</u></b></font>${after}`;
    }

    onClicked: expanded = !expanded
    altAction: () => expanded = !expanded

    component ActionButton: DialogButton {
        colBackground: Appearance.colors.colPrimary
        colBackgroundHover: Appearance.colors.colPrimaryHover
        colRipple: Appearance.colors.colPrimaryActive
        colText: Appearance.colors.colOnPrimary
    }

    // Left accent strip on selected item
    Rectangle {
        visible: root.selected
        anchors {
            left: parent.left
            top: parent.top
            bottom: parent.bottom
            topMargin: 4
            bottomMargin: 4
        }
        width: 3
        radius: 2
        color: Appearance.colors.colPrimaryContainer
        z: 2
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
                color: root.selected ? Appearance.colors.colPrimary : root.fgColor
            }

            ColumnLayout {
                spacing: 2
                Layout.fillWidth: true
                StyledText {
                    Layout.fillWidth: true
                    color: root.fgColor
                    font.weight: root.selected ? Font.Bold : Font.Normal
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
