import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.ii.sidebarRight.wifiNetworks

// Driven by test_network_ui.py: the network panel's status and keys. Only keys that change nothing
// are pressed (tabs, selection, search, a first x, Esc): Enter and Shift+W, A, R and X X would act on the real network.
ShellRoot {
    id: root
    property int phase: 0
    property bool dismissed: false

    PanelWindow {
        id: window
        screen: Quickshell.screens[0]
        anchors {
            top: true
            right: true
        }
        implicitWidth: 440
        implicitHeight: 700
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "quickshell:network-test"
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        mask: Region {}
        NetworkDialog {
            id: dialog
            anchors.fill: parent
            backgroundHeight: 660
            show: false
            onDismiss: root.dismissed = true
        }
    }

    function check(value, message) {
        if (!value) {
            console.error("FAIL: " + message);
            Qt.quit();
            throw new Error(message);
        }
    }
    function key(code, modifiers = Qt.NoModifier, text = "") {
        const event = { key: code, modifiers: modifiers, text: text, accepted: false, isAutoRepeat: false };
        dialog.handleKey(event);
        return event.accepted;
    }
    function type(text) {
        for (const letter of text)
            root.key(letter.toUpperCase().charCodeAt(0), Qt.NoModifier, letter);
    }
    function shot(name) {
        dialog.grabToImage(r => r.saveToFile(Quickshell.env("TEST_OUT_DIR") + `/network-${name}.png`));
    }

    Timer {
        running: true
        interval: 1000
        repeat: true
        onTriggered: {
            if (root.phase === 0) {
                if (!Config.ready)
                    return;
                dialog.show = true;
                root.phase = 1;
            } else if (root.phase === 1) {
                root.check(Network.detailsWanted, "opening the panel starts the details");
                if (Network.wifiNetworks.length === 0 || !Network.details.device || Network.connections.length === 0)
                    return; // Wait for nmcli
                root.phase = 2;
            } else if (root.phase === 2) {
                root.check(["full", "limited", "portal", "none", "unknown"].includes(Network.connectivity), "connectivity: " + Network.connectivity);
                root.check(Network.mainAddress.length > 0, "the address of the device in use is known");
                root.check(dialog.wifiList.length > 0 && dialog.wifiIndex === 0, "networks are listed, the first one selected");
                if (Network.active)
                    root.check(dialog.wifiList[0].active, "the connected network comes first");
                root.check(dialog.tab === 0, "the Wi-Fi tab is shown first");
                root.key(Qt.Key_K, Qt.ShiftModifier);
                root.check(dialog.wifiIndex === 0, "Shift+K stops at the top");
                if (dialog.wifiList.length > 1)
                    root.check(root.key(Qt.Key_J, Qt.ShiftModifier) && dialog.wifiIndex === 1, "Shift+J selects the next network");
                root.key(Qt.Key_Up);
                root.check(dialog.wifiIndex === 0, "Up goes back");
                root.check(Network.rxRate >= 0 && Network.txRate >= 0, "rates are counted");
                root.phase = 3;
            } else if (root.phase === 3) {
                root.shot("wifi");
                root.phase = 4;
            } else if (root.phase === 4) {
                // A first x only arms forgetting; Esc disarms
                const saved = dialog.wifiList.findIndex(n => Network.savedWifi(n.ssid));
                if (saved >= 0) {
                    dialog.wifiIndex = saved;
                    root.key(Qt.Key_Shift, Qt.ShiftModifier);
                    root.key(Qt.Key_X, Qt.ShiftModifier);
                    root.check(dialog.forgetArmed === dialog.wifiList[saved].ssid, "Shift+X arms forgetting the saved network");
                    root.key(Qt.Key_Escape);
                    root.check(dialog.forgetArmed === "" && !root.dismissed, "Esc disarms without closing");
                    root.check(Network.savedWifi(dialog.wifiList[saved].ssid) !== null, "the network is still saved");
                    root.key(Qt.Key_X, Qt.ShiftModifier);
                    root.key(Qt.Key_Shift, Qt.ShiftModifier);
                    root.check(dialog.forgetArmed !== "", "pressing Shift for the second Shift+X keeps it armed");
                    root.key(Qt.Key_Down);
                    root.check(dialog.forgetArmed === "", "moving disarms too");
                }
                // Typing filters the list; Esc clears the filter
                const all = dialog.wifiList.length;
                const first = dialog.normalized(dialog.wifiList[0].ssid).slice(0, 3);
                root.type(first);
                root.check(dialog.searchQuery === first && dialog.wifiList.length > 0, "typing filters");
                root.check(dialog.wifiList.every(n => dialog.normalized(n.ssid).includes(first)), "only matches are left");
                root.type("\u00a7\u00a7");
                root.check(dialog.searchQuery === first, "a letter that matches nothing is ignored");
                root.key(Qt.Key_Backspace);
                root.check(dialog.searchQuery === first.slice(0, -1), "Backspace deletes a letter");
                root.key(Qt.Key_Escape);
                root.check(dialog.searchQuery === "" && !root.dismissed && dialog.wifiList.length === all, "Esc clears the filter");
                root.phase = 5;
            } else if (root.phase === 5) {
                root.check(root.key(Qt.Key_L, Qt.ShiftModifier) && dialog.tab === 1, "Shift+L shows the VPN tab");
                root.check(dialog.vpnList.every(v => v.type === "vpn" || v.type === "wireguard"), "only VPNs are listed");
                root.key(Qt.Key_Down);
                root.check(dialog.vpnIndex === Math.min(1, Math.max(0, dialog.vpnList.length - 1)), "Down moves in the VPN list");
                root.phase = 6;
            } else if (root.phase === 6) {
                root.shot("vpn");
                root.phase = 7;
            } else if (root.phase === 7) {
                root.check(root.key(Qt.Key_Left) && dialog.tab === 0, "Left goes back to Wi-Fi");
                root.check(!root.key(Qt.Key_Q, Qt.ShiftModifier), "other Shift letters are left alone");
                root.check(!root.key(Qt.Key_J, Qt.ControlModifier), "keys with Ctrl are left alone");
                root.key(Qt.Key_Escape);
                root.check(root.dismissed, "Esc closes the panel");
                dialog.show = false;
                root.check(!Network.detailsWanted, "closing stops the details");
                console.log(`PASS: network panel (${dialog.wifiList.length} networks, ${dialog.vpnList.length} VPNs, connectivity ${Network.connectivity}; select, forget guard, search, tabs, Esc)`);
                Qt.quit();
            }
        }
    }

    Timer {
        running: true
        interval: 40000
        onTriggered: root.check(false, "timed out in phase " + root.phase)
    }
}
