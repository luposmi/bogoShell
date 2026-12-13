pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

/**
 * Announces audio devices (outputs and inputs, not app streams) that appear or disappear.
 * Changes within a short window are merged: plugging headphones into a jack can replace
 * one output node by another, which should read as one "connected" event.
 */
Singleton {
    id: root

    // The merged change: { kind: "connected" | "disconnected", devices: [{ name, isSink, icon }] }
    property var lastChange: null
    signal changed()

    property var known: ({}) // node id -> { name, isSink, icon }
    property bool initialized: false
    property var pendingAdded: []
    property var pendingRemoved: []

    readonly property var deviceNodes: Pipewire.nodes.values.filter(node => node.audio && !node.isStream)

    function describe(node) {
        const name = node.nickname || node.description || node.name || "";
        const id = `${node.name ?? ""} ${name}`.toLowerCase();
        let icon = node.isSink ? "speaker" : "mic";
        if (id.includes("bluez") || id.includes("bluetooth"))
            icon = "bluetooth";
        else if (id.includes("headphone") || id.includes("headset"))
            icon = node.isSink ? "headphones" : "headset_mic";
        return { name: name, isSink: node.isSink, icon: icon };
    }

    function sync() {
        const current = {};
        for (const node of root.deviceNodes)
            current[node.id] = root.describe(node);
        if (root.initialized) {
            for (const id in current) {
                if (!(id in root.known))
                    root.pendingAdded.push(current[id]);
            }
            for (const id in root.known) {
                if (!(id in current))
                    root.pendingRemoved.push(root.known[id]);
            }
            if (root.pendingAdded.length > 0 || root.pendingRemoved.length > 0)
                mergeTimer.restart();
        }
        root.known = current;
    }

    onDeviceNodesChanged: root.sync()

    // The device list at shell start is not news
    Timer {
        running: true
        interval: 3000
        onTriggered: {
            root.sync();
            root.initialized = true;
        }
    }

    Timer {
        id: mergeTimer
        interval: 700
        onTriggered: {
            // A node replaced by one with the same name (e.g. a restarted profile) is no change
            const addedNames = root.pendingAdded.map(d => d.name);
            const removedNames = root.pendingRemoved.map(d => d.name);
            const added = root.pendingAdded.filter(d => !removedNames.includes(d.name));
            const removed = root.pendingRemoved.filter(d => !addedNames.includes(d.name));
            root.pendingAdded = [];
            root.pendingRemoved = [];
            if (added.length > 0)
                root.lastChange = { kind: "connected", devices: added };
            else if (removed.length > 0)
                root.lastChange = { kind: "disconnected", devices: removed };
            else
                return;
            root.changed();
        }
    }
}
