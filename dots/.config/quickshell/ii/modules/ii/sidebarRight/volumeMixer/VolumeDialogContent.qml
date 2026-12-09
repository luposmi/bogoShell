pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pipewire

ColumnLayout {
    id: root
    required property bool isSink
    readonly property list<var> appPwNodes: isSink ? Audio.outputAppNodes : Audio.inputAppNodes
    readonly property list<var> devices: isSink ? Audio.outputDevices : Audio.inputDevices
    readonly property bool hasApps: appPwNodes.length > 0
    readonly property int activeDefaultId: isSink ? (Pipewire.defaultAudioSink?.id ?? -1) : (Pipewire.defaultAudioSource?.id ?? -1)

    property int selectedNodeId: -1
    property string searchQuery: ""

    signal requestDismiss()

    spacing: 8

    function normalizeForSearch(str) {
        return (str || "").replace(/\s+/g, "").toLowerCase();
    }

    function matchPosition(node, query) {
        if (!query || query.length === 0)
            return 0;
        const normName = root.normalizeForSearch(Audio.friendlyDeviceName(node));
        return normName.indexOf(query);
    }

    function matchingIndicesFor(query) {
        const list = root.devices;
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
        const list = root.devices;
        if (!list || idx < 0 || idx >= list.length)
            return;
        deviceList.currentIndex = idx;
        root.selectedNodeId = list[idx]?.id ?? -1;
        deviceList.positionViewAtIndex(idx, ListView.Contain);
    }

    function syncSelectionToNodeId() {
        const list = root.devices;
        if (!list || list.length === 0) {
            deviceList.currentIndex = -1;
            return;
        }
        if (root.selectedNodeId !== -1) {
            const idx = list.findIndex(d => d && d.id === root.selectedNodeId);
            if (idx !== -1) {
                deviceList.currentIndex = idx;
                deviceList.positionViewAtIndex(idx, ListView.Contain);
                return;
            }
        }
        const defIdx = list.findIndex(d => d && d.id === root.activeDefaultId);
        if (defIdx !== -1) {
            root.selectIndex(defIdx);
            return;
        }
        const clamped = Math.max(0, Math.min(deviceList.currentIndex < 0 ? 0 : deviceList.currentIndex, list.length - 1));
        root.selectIndex(clamped);
    }

    function resetOnShow() {
        root.searchQuery = "";
        const list = root.devices;
        if (!list || list.length === 0) {
            deviceList.currentIndex = -1;
            root.selectedNodeId = -1;
            return;
        }
        const defIdx = list.findIndex(d => d && d.id === root.activeDefaultId);
        root.selectIndex(defIdx !== -1 ? defIdx : 0);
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
        const list = root.devices;
        const curIdx = deviceList.currentIndex;
        const curPos = (curIdx >= 0 && curIdx < list.length) ? root.matchPosition(list[curIdx], candidate) : -1;
        const bestPos = root.matchPosition(list[matches[0]], candidate);
        if (curPos !== -1 && (curPos === 0 || bestPos > 0)) {
            root.selectIndex(curIdx);
        } else {
            root.selectIndex(matches[0]);
        }
        return true;
    }

    function moveSelection(delta) {
        const list = root.devices;
        if (!list || list.length === 0)
            return;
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
            root.searchQuery = "";
        }
        let next = (deviceList.currentIndex + delta) % list.length;
        if (next < 0)
            next += list.length;
        root.selectIndex(next);
    }

    function activateDevice(node) {
        if (!node)
            return;
        root.selectedNodeId = node.id ?? -1;
        root.searchQuery = "";
        if (root.isSink) {
            Audio.setDefaultSink(node);
        } else {
            Audio.setDefaultSource(node);
        }
    }

    function activateSelectedDevice() {
        const list = root.devices;
        if (!list || list.length === 0)
            return;
        const idx = Math.max(0, Math.min(deviceList.currentIndex, list.length - 1));
        root.activateDevice(list[idx]);
    }

    function handleKeyPressed(event) {
        if (event.key === Qt.Key_Escape) {
            if (root.searchQuery.length > 0) {
                root.searchQuery = "";
            } else {
                root.requestDismiss();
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
            root.activateSelectedDevice();
            event.accepted = true;
        } else if (event.key === Qt.Key_Space) {
            event.accepted = true;
        } else if (!(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) && event.text && event.text.length > 0) {
            const clean = root.normalizeForSearch(event.text);
            if (clean.length > 0) {
                root.applySearchQuery(root.searchQuery + clean);
                event.accepted = true;
            }
        }
    }

    onDevicesChanged: {
        Qt.callLater(() => root.syncSelectionToNodeId());
    }

    StyledText {
        Layout.fillWidth: true
        Layout.leftMargin: 4
        Layout.rightMargin: 4
        visible: root.searchQuery.length > 0
        text: Translation.tr("Filter:") + " " + root.searchQuery
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colPrimary
    }

    StyledText {
        Layout.fillWidth: true
        Layout.leftMargin: 4
        text: Translation.tr("Applications")
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colSubtext
    }

    // Top half: Per-app audio sliders
    StyledListView {
        id: appList
        Layout.fillWidth: true
        Layout.fillHeight: root.hasApps
        Layout.preferredHeight: root.hasApps ? 185 : 44
        Layout.minimumHeight: root.hasApps ? 96 : 40
        Layout.leftMargin: 2
        Layout.rightMargin: 2
        topMargin: 2
        bottomMargin: 2

        clip: true
        spacing: 6
        animateAppearance: false

        model: ScriptModel {
            values: root.appPwNodes
        }
        delegate: VolumeMixerEntry {
            anchors {
                left: parent?.left
                right: parent?.right
            }
            required property var modelData
            node: modelData
        }

        Row {
            anchors.centerIn: parent
            visible: !root.hasApps
            spacing: 6
            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: root.isSink ? "volume_off" : "mic_none"
                iconSize: 16
                color: Appearance.colors.colSubtext
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: Translation.tr("No active applications")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
        }
    }

    WindowDialogSeparator {}

    StyledText {
        Layout.fillWidth: true
        Layout.leftMargin: 4
        text: root.isSink ? Translation.tr("Output devices") : Translation.tr("Input devices")
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colSubtext
    }

    // Bottom half: Keyboard-searchable device selector
    StyledListView {
        id: deviceList
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 220

        clip: true
        spacing: 2
        animateAppearance: false
        currentIndex: 0

        onCountChanged: {
            Qt.callLater(() => root.syncSelectionToNodeId());
        }

        model: ScriptModel {
            values: root.devices
        }
        delegate: VolumeDeviceItem {
            required property var modelData
            required property int index
            node: modelData
            isSink: root.isSink
            isCurrentDefault: (modelData?.id ?? -2) === root.activeDefaultId
            selected: deviceList.currentIndex === index
            searchQuery: root.searchQuery
            onClicked: {
                deviceList.currentIndex = index;
                root.activateDevice(modelData);
            }
            anchors {
                left: parent?.left
                right: parent?.right
            }
        }
    }
}
