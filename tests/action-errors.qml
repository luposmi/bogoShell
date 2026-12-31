import QtQuick
import Quickshell
import qs
import qs.services

// Driven by test_action_errors_ui.py with stand-ins for task, nmcli and notify-send, which all fail or only write down
ShellRoot {
    id: root
    property int step: 0
    Component.onCompleted: ActionErrors.load()
    Timer {
        interval: 700
        running: true
        repeat: true
        onTriggered: {
            if (root.step === 0) {
                Taskwarrior.addTask("Buy <b>milk</b>", { due: "someday" });
                Network.toggleWifi();
                Network.saveVpnLogin("vpn-uuid", "name", "password");
            } else if (root.step === 2) {
                // Now the open menus show these themselves; Wi-Fi switching is shown by neither
                GlobalStates.clockPopupOpen = true;
                Network.detailsWanted = true;
                Taskwarrior.addTask("Hidden", { due: "someday" });
                Network.saveVpnLogin("vpn-uuid", "name", "password");
                Network.disconnectWifiNetwork();
                Network.toggleWifi();
            } else if (root.step === 4) {
                console.log("PASS");
                Qt.quit();
            }
            root.step++;
        }
    }
}
