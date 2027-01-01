pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

WindowDialog {
    id: root
    backgroundHeight: 600
    contentMargins: 0
    contentSpacing: 0
    focus: true

    readonly property int connectedCount: {
        const list = BluetoothStatus.friendlyDeviceList || [];
        let count = 0;
        for (let i = 0; i < list.length; i++) {
            if (list[i]?.connected)
                count++;
        }
        return count;
    }
    readonly property string headerSubtitle: {
        const total = (BluetoothStatus.friendlyDeviceList || []).length;
        const parts = [];
        if (root.connectedCount > 0)
            parts.push(root.connectedCount + " " + Translation.tr("connected"));
        parts.push(total + " " + (total === 1 ? Translation.tr("device") : Translation.tr("devices")));
        if (Bluetooth.defaultAdapter?.discovering ?? false)
            parts.push(Translation.tr("Scanning…"));
        return parts.join(" · ");
    }

    property string selectedAddress: ""
    // Space-stripped lowercase type-to-search query (no separate input field)
    property string searchQuery: ""
    // Map of device.address -> "connecting" | "disconnecting" for instant feedback
    property var pendingStates: ({})

    function normalizeForSearch(str) {
        return (str || "").replace(/\s+/g, "").toLowerCase();
    }

    // Returns match position in space-stripped name (-1 if no match, 0 = prefix match)
    function matchPosition(dev, query) {
        if (!query || query.length === 0)
            return 0;
        const normName = root.normalizeForSearch(dev?.name || "");
        return normName.indexOf(query);
    }

    function matchingIndicesFor(query) {
        const list = BluetoothStatus.friendlyDeviceList;
        if (!list || list.length === 0)
            return [];
        const prefixMatches = [];
        const substringMatches = [];
        for (let i = 0; i < list.length; i++) {
            const pos = root.matchPosition(list[i], query);
            if (pos === 0)
                prefixMatches.push(i);
            else if (pos > 0)
                substringMatches.push(i);
        }
        return prefixMatches.concat(substringMatches);
    }

    function selectIndex(idx) {
        const list = BluetoothStatus.friendlyDeviceList;
        if (!list || idx < 0 || idx >= list.length)
            return;
        deviceList.currentIndex = idx;
        root.selectedAddress = list[idx]?.address ?? "";
        deviceList.positionViewAtIndex(idx, ListView.Contain);
    }

    function applySearchQuery(candidate) {
        if (!candidate || candidate.length === 0) {
            root.searchQuery = "";
            return true;
        }
        const matches = root.matchingIndicesFor(candidate);
        if (matches.length === 0) {
            // Never select nothing: ignore keystroke if no device matches
            return false;
        }
        root.searchQuery = candidate;
        const list = BluetoothStatus.friendlyDeviceList;
        const curIdx = deviceList.currentIndex;
        const curPos = (curIdx >= 0 && curIdx < list.length) ? root.matchPosition(list[curIdx], candidate) : -1;
        const bestPos = root.matchPosition(list[matches[0]], candidate);
        // Keep current selection if it still matches with equal/better priority, otherwise jump to best match
        if (curPos !== -1 && (curPos === 0 || bestPos > 0)) {
            root.selectIndex(curIdx);
        } else {
            root.selectIndex(matches[0]);
        }
        return true;
    }

    function setPending(address, state) {
        if (!address)
            return;
        let next = Object.assign({}, root.pendingStates);
        if (state) {
            next[address] = state;
        } else {
            delete next[address];
        }
        root.pendingStates = next;
    }

    function clearPendingForDevice(dev) {
        if (!dev || !dev.address)
            return;
        const p = root.pendingStates[dev.address];
        if ((p === "connecting" && dev.connected) || (p === "disconnecting" && !dev.connected)) {
            root.setPending(dev.address, "");
        }
    }

    function syncSelectionToAddress() {
        const list = BluetoothStatus.friendlyDeviceList;
        if (!list || list.length === 0) {
            deviceList.currentIndex = -1;
            return;
        }
        if (root.selectedAddress) {
            const idx = list.findIndex(d => d && d.address === root.selectedAddress);
            if (idx !== -1) {
                deviceList.currentIndex = idx;
                deviceList.positionViewAtIndex(idx, ListView.Contain);
                return;
            }
        }
        const clamped = Math.max(0, Math.min(deviceList.currentIndex < 0 ? 0 : deviceList.currentIndex, list.length - 1));
        root.selectIndex(clamped);
    }

    function moveSelection(delta) {
        const list = BluetoothStatus.friendlyDeviceList;
        if (!list || list.length === 0)
            return;
        // When a search query matches multiple items, step through matching items
        if (root.searchQuery.length > 0) {
            const matches = [];
            for (let i = 0; i < list.length; i++) {
                if (root.matchPosition(list[i], root.searchQuery) !== -1)
                    matches.push(i);
            }
            if (matches.length > 1) {
                const pos = matches.indexOf(deviceList.currentIndex);
                let nextPos = pos === -1 ? (delta > 0 ? 0 : matches.length - 1) : (pos + delta) % matches.length;
                if (nextPos < 0)
                    nextPos += matches.length;
                root.selectIndex(matches[nextPos]);
                return;
            }
            // Only 1 match and user explicitly pressed arrows -> clear filter and step normally
            root.searchQuery = "";
        }
        let next = (deviceList.currentIndex + delta) % list.length;
        if (next < 0)
            next += list.length;
        root.selectIndex(next);
    }

    function toggleDeviceConnection(dev) {
        if (!dev)
            return;
        root.selectedAddress = dev.address ?? "";
        root.searchQuery = "";
        if (dev.connected) {
            root.setPending(dev.address, "disconnecting");
            dev.disconnect();
        } else {
            root.setPending(dev.address, "connecting");
            dev.connect();
        }
        pendingResetTimer.restart();
    }

    function toggleSelectedConnection() {
        const list = BluetoothStatus.friendlyDeviceList;
        if (!list || list.length === 0)
            return;
        const idx = Math.max(0, Math.min(deviceList.currentIndex, list.length - 1));
        root.toggleDeviceConnection(list[idx]);
    }

    // Safety net to clear stale pending labels if a connection attempt fails/times out
    Timer {
        id: pendingResetTimer
        interval: 12000
        repeat: false
        onTriggered: {
            root.pendingStates = ({});
        }
    }

    Connections {
        target: BluetoothStatus
        function onFriendlyDeviceListChanged() {
            const list = BluetoothStatus.friendlyDeviceList;
            if (list) {
                for (let i = 0; i < list.length; i++) {
                    root.clearPendingForDevice(list[i]);
                }
            }
            Qt.callLater(() => root.syncSelectionToAddress());
        }
    }

    onShowChanged: {
        if (show) {
            root.pendingStates = ({});
            root.searchQuery = "";
            const list = BluetoothStatus.friendlyDeviceList;
            if (list && list.length > 0) {
                root.selectIndex(0);
            } else {
                deviceList.currentIndex = -1;
                root.selectedAddress = "";
            }
            Qt.callLater(() => root.forceActiveFocus());
        }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            if (root.searchQuery.length > 0) {
                root.searchQuery = "";
            } else {
                root.dismiss();
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_U && (event.modifiers & Qt.ControlModifier)) {
            root.searchQuery = "";
            event.accepted = true;
        } else if (event.key === Qt.Key_Backspace) {
            if (root.searchQuery.length > 0) {
                if (event.modifiers & Qt.ControlModifier) {
                    root.searchQuery = "";
                } else {
                    root.applySearchQuery(root.searchQuery.slice(0, -1));
                }
            }
            event.accepted = true;
        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab || (event.key === Qt.Key_N && (event.modifiers & Qt.ControlModifier)) || (event.key === Qt.Key_J && (event.modifiers & Qt.ShiftModifier))) {
            root.moveSelection(1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (event.key === Qt.Key_P && (event.modifiers & Qt.ControlModifier)) || (event.key === Qt.Key_K && (event.modifiers & Qt.ShiftModifier))) {
            root.moveSelection(-1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || (event.key === Qt.Key_L && (event.modifiers & Qt.ShiftModifier))) {
            root.toggleSelectedConnection();
            event.accepted = true;
        } else if (event.key === Qt.Key_Space) {
            if (root.searchQuery.length === 0 && deviceList.currentItem) {
                deviceList.currentItem.expanded = !deviceList.currentItem.expanded;
            }
            // Ignore spaces while typing a query (so "jbl go" matches same as "jblgo")
            event.accepted = true;
        } else if (!(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) && event.text && event.text.length > 0) {
            const clean = root.normalizeForSearch(event.text);
            if (clean.length > 0) {
                root.applySearchQuery(root.searchQuery + clean);
                event.accepted = true;
            }
        }
    }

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
                text: "bluetooth"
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
                    text: Translation.tr("Bluetooth devices")
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnLayer0
                    elide: Text.ElideRight
                }
                StyledText {
                    Layout.fillWidth: true
                    text: root.headerSubtitle
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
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
            visible: !(Bluetooth.defaultAdapter?.discovering ?? false)
        }

        StyledIndeterminateProgressBar {
            visible: Bluetooth.defaultAdapter?.discovering ?? false
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
            }
        }
    }

    StyledText {
        Layout.fillWidth: true
        Layout.leftMargin: 12
        Layout.rightMargin: 12
        Layout.topMargin: 6
        visible: root.searchQuery.length > 0
        text: Translation.tr("Filter:") + " " + root.searchQuery
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colPrimary
    }

    StyledListView {
        id: deviceList
        Layout.fillHeight: true
        Layout.fillWidth: true
        Layout.leftMargin: 8
        Layout.rightMargin: 8
        topMargin: 8
        bottomMargin: 8

        clip: true
        spacing: 2
        animateAppearance: false
        currentIndex: 0

        onCountChanged: {
            Qt.callLater(() => root.syncSelectionToAddress());
        }

        model: ScriptModel {
            values: BluetoothStatus.friendlyDeviceList
        }
        delegate: BluetoothDeviceItem {
            required property BluetoothDevice modelData
            required property int index
            device: modelData
            selected: deviceList.currentIndex === index
            searchQuery: root.searchQuery
            pendingState: root.pendingStates[modelData?.address ?? ""] ?? ""
            onRequestToggleConnection: dev => root.toggleDeviceConnection(dev)
            onClicked: {
                deviceList.currentIndex = index;
                root.selectedAddress = modelData?.address ?? "";
                root.forceActiveFocus();
            }
            anchors {
                left: parent?.left
                right: parent?.right
            }
        }
    }

    // Dark chrome footer matching ClockPopup
    Rectangle {
        Layout.fillWidth: true
        Layout.bottomMargin: 1
        Layout.leftMargin: 1
        Layout.rightMargin: 1
        implicitHeight: footerFlow.implicitHeight + 14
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

        Flow {
            id: footerFlow
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                leftMargin: 12
                rightMargin: 12
            }
            spacing: 5
            KeyHint {
                rightPadding: 7
                key: "Enter"
                label: Translation.tr("Connect")
                pixelSize: Appearance.font.pixelSize.smaller
            }
            KeyHint {
                rightPadding: 7
                key: "Space"
                label: Translation.tr("Actions")
                pixelSize: Appearance.font.pixelSize.smaller
            }
            KeyHint {
                key: Translation.tr("Type")
                label: Translation.tr("to filter")
                pixelSize: Appearance.font.pixelSize.smaller
            }
        }
    }
}
