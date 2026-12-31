pragma Singleton
pragma ComponentBehavior: Bound

// Took many bits from https://github.com/caelestia-dots/shell (GPLv3)

import Quickshell
import Quickshell.Io
import QtQuick
import qs.services.network
import "network/network_parse.js" as NetworkParse

/**
 * Network service with nmcli.
 */
Singleton {
    id: root

    property bool wifi: true
    property bool ethernet: false

    property bool wifiEnabled: false
    property bool wifiScanning: false
    property bool wifiConnecting: connectProc.running
    property WifiAccessPoint wifiConnectTarget
    readonly property list<WifiAccessPoint> wifiNetworks: []
    readonly property WifiAccessPoint active: wifiNetworks.find(n => n.active) ?? null
    readonly property list<var> friendlyWifiNetworks: [...wifiNetworks].sort((a, b) => {
        if (a.active && !b.active)
            return -1;
        if (!a.active && b.active)
            return 1;
        return b.strength - a.strength;
    })
    property string wifiStatus: "disconnected"

    property string networkName: ""
    property int networkStrength
    property string materialSymbol: root.ethernet
        ? "lan"
        : (root.wifiEnabled && root.wifiStatus === "connected")
            ? (
                (root.active?.strength ?? 0) > 83 ? "signal_wifi_4_bar" :
                (root.active?.strength ?? 0) > 67 ? "network_wifi" :
                (root.active?.strength ?? 0) > 50 ? "network_wifi_3_bar" :
                (root.active?.strength ?? 0) > 33 ? "network_wifi_2_bar" :
                (root.active?.strength ?? 0) > 17 ? "network_wifi_1_bar" :
                "signal_wifi_0_bar"
            )
            : (root.wifiStatus === "connecting")
                ? "signal_wifi_statusbar_not_connected"
                : (root.wifiStatus === "disconnected")
                    ? "wifi_find"
                    : (root.wifiStatus === "disabled")
                        ? "signal_wifi_off"
                        : "signal_wifi_bad"

    // shownInPanel: the open network panel already says so
    signal actionFailed(string title, string message, bool shownInPanel)

    // ---- Saved connections and VPNs (kept current through nmcli monitor; the bar shows a VPN badge)

    // { name, uuid, type, autoconnect, active, device, state }; type is "802-11-wireless", "vpn", "wireguard", ...
    property list<var> connections: []
    readonly property list<var> vpnConnections: root.connections.filter(c => c.type === "vpn" || c.type === "wireguard")
    readonly property list<var> activeVpns: root.vpnConnections.filter(c => c.active)
    readonly property bool vpnActive: root.activeVpns.length > 0
    // uuid -> "connecting" / "disconnecting" while nmcli runs
    property var vpnBusy: ({})
    // uuid -> { message, needsLogin } after a failed attempt
    property var vpnErrors: ({})

    function savedWifi(ssid: string): var {
        return root.connections.find(c => c.type === "802-11-wireless" && c.name === ssid) ?? null;
    }

    function refreshConnections(): void {
        connectionsProc.running = false;
        connectionsProc.running = true;
    }

    function setVpnState(uuid, busy, error) {
        const busyMap = Object.assign({}, root.vpnBusy);
        if (busy) busyMap[uuid] = busy; else delete busyMap[uuid];
        root.vpnBusy = busyMap;
        const errors = Object.assign({}, root.vpnErrors);
        if (error) errors[uuid] = error; else delete errors[uuid];
        root.vpnErrors = errors;
        if (error) {
            const vpn = root.vpnConnections.find(c => c.uuid === uuid);
            root.actionFailed(Translation.tr("VPN “%1” failed").arg(vpn?.name ?? ""), error.message, true);
        }
    }

    function toggleVpn(uuid: string): void {
        const vpn = root.vpnConnections.find(c => c.uuid === uuid);
        if (!vpn || root.vpnBusy[uuid])
            return;
        const up = !vpn.active;
        root.setVpnState(uuid, up ? "connecting" : "disconnecting", null);
        vpnProc.createObject(root, { uuid: uuid, command: ["nmcli", "--wait", "40", "connection", up ? "up" : "down", "uuid", uuid] });
    }

    // Saves the login in NetworkManager (root-only store, like Wi-Fi passwords) and connects. The password
    // goes through nmcli's editor on stdin, not the command line, so other processes cannot read it.
    function saveVpnLogin(uuid: string, username: string, password: string): void {
        root.setVpnState(uuid, "connecting", null);
        // nmcli reads these as "key = value, ..." lists: a backslash escapes commas and backslashes
        const escaped = value => String(value).replace(/\\/g, "\\\\").replace(/,/g, "\\,");
        vpnLoginProc.createObject(root, { uuid: uuid, username: escaped(username), password: escaped(password) });
    }

    function vpnUsername(uuid: string): string {
        return root.vpnUsernames[uuid] ?? "";
    }
    property var vpnUsernames: ({})

    function forgetWifi(ssid: string): void {
        const saved = root.savedWifi(ssid);
        if (saved)
            actionProc.run(Translation.tr("Could not forget “%1”").arg(ssid), ["nmcli", "connection", "delete", "uuid", saved.uuid]);
    }

    function setAutoconnect(uuid: string, enabled: bool): void {
        actionProc.run(Translation.tr("Could not change automatic connecting"), ["nmcli", "connection", "modify", "uuid", uuid, "connection.autoconnect", enabled ? "yes" : "no"]);
    }

    // Reports a command that fails; the panel does not show these
    component ActionProcess: Process {
        id: action
        property string failureTitle: ""
        property string errorText: ""
        function run(title: string, command: var): void {
            action.failureTitle = title;
            action.exec(command);
        }
        environment: ({ LANG: "C", LC_ALL: "C" })
        stderr: StdioCollector {
            onStreamFinished: action.errorText = text
        }
        onExited: exitCode => {
            if (exitCode !== 0)
                root.actionFailed(action.failureTitle, NetworkParse.vpnError(action.errorText).message, false);
        }
    }

    ActionProcess {
        id: actionProc
        onExited: root.refreshConnections()
    }

    Process {
        id: connectionsProc
        running: true
        command: ["nmcli", "-t", "-f", "NAME,UUID,TYPE,AUTOCONNECT,ACTIVE,DEVICE,STATE", "connection", "show"]
        environment: ({ LANG: "C", LC_ALL: "C" })
        stdout: StdioCollector {
            onStreamFinished: {
                root.connections = NetworkParse.connections(text);
                const vpns = root.vpnConnections.filter(c => c.type === "vpn").map(c => c.uuid);
                if (vpns.length > 0) {
                    vpnDataProc.command = ["sh", "-c", 'for u in "$@"; do printf "%s\t%s\n" "$u" "$(nmcli -g vpn.data connection show uuid "$u")"; done', "sh", ...vpns];
                    vpnDataProc.running = true;
                }
            }
        }
    }

    Process { // The VPNs' saved usernames (not secret: NetworkManager shows them to the user)
        id: vpnDataProc
        environment: ({ LANG: "C", LC_ALL: "C" })
        stdout: StdioCollector {
            onStreamFinished: root.vpnUsernames = NetworkParse.vpnUsernames(text)
        }
    }

    Component {
        id: vpnProc
        Process {
            id: proc
            required property string uuid
            property string errorText: ""
            running: true
            environment: ({ LANG: "C", LC_ALL: "C" })
            stderr: StdioCollector {
                onStreamFinished: proc.errorText = text
            }
            onExited: exitCode => {
                root.setVpnState(proc.uuid, null, exitCode === 0 ? null : NetworkParse.vpnError(proc.errorText));
                root.refreshConnections();
                proc.destroy();
            }
        }
    }

    Component {
        id: vpnLoginProc
        Process {
            id: loginProc
            required property string uuid
            required property string username
            required property string password
            property string errorText: ""
            running: true
            environment: ({ LANG: "C", LC_ALL: "C", NM_UUID: loginProc.uuid, NM_USER: loginProc.username, NM_PASSWORD: loginProc.password })
            // Username and password-flags=0 (NetworkManager stores the password) via modify; the password via the editor
            // on stdin; then connect
            command: ["sh", "-c", 'nmcli connection modify uuid "$NM_UUID" +vpn.data "username=$NM_USER" +vpn.data "password-flags=0" '
                + '&& printf "set vpn.secrets password = %s\nsave persistent\nquit\n" "$NM_PASSWORD" | nmcli connection edit uuid "$NM_UUID" >/dev/null '
                + '&& nmcli --wait 40 connection up uuid "$NM_UUID"']
            stderr: StdioCollector {
                onStreamFinished: loginProc.errorText = text
            }
            onExited: exitCode => {
                root.setVpnState(loginProc.uuid, null, exitCode === 0 ? null : NetworkParse.vpnError(loginProc.errorText));
                root.refreshConnections();
                loginProc.destroy();
            }
        }
    }

    // ---- Details for the network panel: only polled while it is open (detailsWanted)

    property bool detailsWanted: false
    onDetailsWantedChanged: {
        if (root.detailsWanted) {
            root.refreshDetails();
            root.refreshConnections();
        }
        root.rxRate = 0;
        root.txRate = 0;
        root.lastBytes = null;
    }
    // { device, type, connection, addresses: [], gateway, dns: [], addresses6: [] } of the main device
    property var details: ({})
    // { ssid, channel, frequency, signal, security } of the access point in use
    property var accessPoint: null
    property string connectivity: "unknown" // none, portal, limited, full, unknown
    property real rxRate: 0 // bytes per second
    property real txRate: 0
    property var lastBytes: null
    // { running, gateway, internet }: round trip in ms, or -1 when it failed
    property var check: ({ running: false, gateway: undefined, internet: undefined })

    readonly property string mainAddress: (root.details.addresses ?? [])[0]?.split("/")[0] ?? ""

    function refreshDetails(): void {
        detailsProc.running = false;
        detailsProc.running = true;
    }

    function runCheck(): void {
        if (root.check.running)
            return;
        root.check = { running: true, gateway: undefined, internet: undefined };
        checkProc.command = ["sh", "-c", 'ping -c 1 -W 2 -q "$1" 2>/dev/null | tail -1; echo ---; ping -c 1 -W 3 -q 1.1.1.1 2>/dev/null | tail -1',
            "sh", root.details.gateway || "0.0.0.0"];
        checkProc.running = true;
    }

    function copyAddress(): void {
        if (root.mainAddress)
            Quickshell.execDetached(["wl-copy", root.mainAddress]);
    }

    Timer { // Details every 3 s, rates every second
        running: root.detailsWanted
        interval: 1000
        repeat: true
        property int ticks: 0
        onTriggered: {
            if (++ticks % 3 === 0)
                root.refreshDetails();
            if (root.details.device) {
                ratesProc.command = ["cat", `/sys/class/net/${root.details.device}/statistics/rx_bytes`, `/sys/class/net/${root.details.device}/statistics/tx_bytes`];
                ratesProc.running = true;
            }
        }
    }

    Process {
        id: detailsProc
        environment: ({ LANG: "C", LC_ALL: "C" })
        // The device of the first active connection that is not a VPN or loopback, then its details and access point
        command: ["sh", "-c", 'dev=$(nmcli -t -f DEVICE,TYPE,STATE device | awk -F: \'$3=="connected" && $2!="loopback" && $2!="tun" && $2!="wireguard" {print $1; exit}\'); '
            + 'nmcli -t -f CONNECTIVITY general; echo "--- device"; '
            + '[ -n "$dev" ] && nmcli -t -f GENERAL.DEVICE,GENERAL.TYPE,GENERAL.CONNECTION,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,IP6.ADDRESS device show "$dev"; '
            + 'echo "--- wifi"; nmcli -t -f IN-USE,SSID,CHAN,FREQ,SIGNAL,SECURITY device wifi list --rescan no 2>/dev/null | grep "^\\*"']
        stdout: StdioCollector {
            onStreamFinished: {
                const parsed = NetworkParse.details(text);
                root.connectivity = parsed.connectivity;
                root.details = parsed.details;
                root.accessPoint = parsed.accessPoint;
            }
        }
    }

    Process {
        id: ratesProc
        stdout: StdioCollector {
            onStreamFinished: {
                const [rx, tx] = text.trim().split("\n").map(Number);
                const now = Date.now();
                if (root.lastBytes && Number.isFinite(rx) && Number.isFinite(tx)) {
                    const seconds = Math.max(0.2, (now - root.lastBytes.time) / 1000);
                    root.rxRate = Math.max(0, (rx - root.lastBytes.rx) / seconds);
                    root.txRate = Math.max(0, (tx - root.lastBytes.tx) / seconds);
                }
                root.lastBytes = { rx: rx, tx: tx, time: now };
            }
        }
    }

    Process {
        id: checkProc
        environment: ({ LANG: "C", LC_ALL: "C" })
        stdout: StdioCollector {
            onStreamFinished: {
                const [gateway, internet] = text.split("---").map(part => NetworkParse.pingTime(part));
                root.check = { running: false, gateway: gateway, internet: internet };
            }
        }
    }

    // Control
    function enableWifi(enabled = true): void {
        const cmd = enabled ? "on" : "off";
        enableWifiProc.run(enabled ? Translation.tr("Could not turn on Wi-Fi") : Translation.tr("Could not turn off Wi-Fi"), ["nmcli", "radio", "wifi", cmd]);
    }

    function toggleWifi(): void {
        enableWifi(!wifiEnabled);
    }

    function rescanWifi(): void {
        wifiScanning = true;
        rescanProcess.running = true;
    }

    function connectToWifiNetwork(accessPoint: WifiAccessPoint): void {
        accessPoint.askingPassword = false;
        root.wifiConnectTarget = accessPoint;
        // We use this instead of `nmcli connection up SSID` because this also creates a connection profile
        connectProc.exec(["nmcli", "dev", "wifi", "connect", accessPoint.ssid])

    }

    function disconnectWifiNetwork(): void {
        if (active) disconnectProc.run(Translation.tr("Could not disconnect from “%1”").arg(active.ssid), ["nmcli", "connection", "down", active.ssid]);
    }

    function openPublicWifiPortal() {
        Quickshell.execDetached(["xdg-open", "https://nmcheck.gnome.org/"]) // From some StackExchange thread, seems to work
    }

    function changePassword(network: WifiAccessPoint, password: string, username = ""): void {
        // TODO: enterprise wifi with username
        network.askingPassword = false;
        root.wifiConnectTarget = network; // Connecting again follows, and may fail again
        changePasswordProc.exec({
            "environment": {
                "PASSWORD": password,
                "SSID": network.ssid
            },
            "command": ["bash", "-c", 'nmcli connection modify "$SSID" wifi-sec.psk "$PASSWORD"']
        })
    }

    ActionProcess {
        id: enableWifiProc
    }

    Process {
        id: connectProc
        property string errorText: ""
        onStarted: errorText = ""
        environment: ({
            LANG: "C",
            LC_ALL: "C"
        })
        stdout: SplitParser {
            onRead: line => {
                // print(line)
                getNetworks.running = true
            }
        }
        stderr: SplitParser {
            onRead: line => {
                // print("err:", line)
                connectProc.errorText += line + "\n";
                if (root.wifiConnectTarget && line.includes("Secrets were required")) {
                    root.wifiConnectTarget.askingPassword = true
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0)
                root.actionFailed(Translation.tr("Could not connect to “%1”").arg(root.wifiConnectTarget?.ssid ?? ""),
                    NetworkParse.vpnError(connectProc.errorText).message, true);
            if (root.wifiConnectTarget)
                root.wifiConnectTarget.askingPassword = (exitCode !== 0);
            root.wifiConnectTarget = null
        }
    }

    ActionProcess {
        id: disconnectProc
        stdout: SplitParser {
            onRead: getNetworks.running = true
        }
    }

    Process {
        id: changePasswordProc
        onExited: { // Re-attempt connection after changing password
            connectProc.running = false
            connectProc.running = true
        }
    }

    Process {
        id: rescanProcess
        command: ["nmcli", "dev", "wifi", "list", "--rescan", "yes"]
        stdout: SplitParser {
            onRead: {
                wifiScanning = false;
                getNetworks.running = true;
            }
        }
    }

    // Status update
    function update() {
        root.refreshConnections();
        if (root.detailsWanted)
            root.refreshDetails();
        updateConnectionType.startCheck();
        wifiStatusProcess.running = true
        updateNetworkName.running = true;
        updateNetworkStrength.running = true;
    }

    Process {
        id: subscriber
        running: true
        command: ["nmcli", "monitor"]
        stdout: SplitParser {
            onRead: root.update()
        }
    }

    Process {
        id: updateConnectionType
        property string buffer
        command: ["sh", "-c", "nmcli -t -f TYPE,STATE d status && nmcli -t -f CONNECTIVITY g"]
        running: true
        function startCheck() {
            buffer = "";
            updateConnectionType.running = true;
        }
        stdout: SplitParser {
            onRead: data => {
                updateConnectionType.buffer += data + "\n";
            }
        }
        onExited: (exitCode, exitStatus) => {
            const lines = updateConnectionType.buffer.trim().split('\n');
            const connectivity = lines.pop() // none, limited, full
            let hasEthernet = false;
            let hasWifi = false;
            let wifiStatus = "disconnected";
            lines.forEach(line => {
                if (line.includes("ethernet") && line.includes("connected"))
                    hasEthernet = true;
                else if (line.includes("wifi:")) {
                    if (line.includes("disconnected")) {
                        wifiStatus = "disconnected"
                    }
                    else if (line.includes("connected")) {
                        hasWifi = true;
                        wifiStatus = "connected"

                        if (connectivity === "limited") {
                            hasWifi = false;
                            wifiStatus = "limited"
                        }
                    }
                    else if (line.includes("connecting")) {
                        wifiStatus = "connecting"
                    }
                    else if (line.includes("unavailable")) {
                        wifiStatus = "disabled"
                    }
                }
            });
            root.wifiStatus = wifiStatus;
            root.ethernet = hasEthernet;
            root.wifi = hasWifi;
        }
    }

    Process {
        id: updateNetworkName
        command: ["sh", "-c", "nmcli -t -f NAME c show --active | head -1"]
        running: true
        stdout: SplitParser {
            onRead: data => {
                root.networkName = data;
            }
        }
    }

    Process {
        id: updateNetworkStrength
        running: true
        command: ["sh", "-c", "nmcli -f IN-USE,SIGNAL,SSID device wifi | awk '/^\\*/{if (NR!=1) {print $2}}'"]
        stdout: SplitParser {
            onRead: data => {
                root.networkStrength = parseInt(data);
            }
        }
    }

    Process {
        id: wifiStatusProcess
        command: ["nmcli", "radio", "wifi"]
        Component.onCompleted: running = true
        environment: ({
            LANG: "C",
            LC_ALL: "C"
        })
        stdout: StdioCollector {
            onStreamFinished: {
                root.wifiEnabled = text.trim() === "enabled";
            }
        }
    }

    Process {
        id: getNetworks
        running: true
        command: ["nmcli", "-g", "ACTIVE,SIGNAL,FREQ,SSID,BSSID,SECURITY", "d", "w"]
        environment: ({
            LANG: "C",
            LC_ALL: "C"
        })
        stdout: StdioCollector {
            onStreamFinished: {
                const PLACEHOLDER = "STRINGWHICHHOPEFULLYWONTBEUSED";
                const rep = new RegExp("\\\\:", "g");
                const rep2 = new RegExp(PLACEHOLDER, "g");

                const allNetworks = text.trim().split("\n").map(n => {
                    const net = n.replace(rep, PLACEHOLDER).split(":");
                    return {
                        active: net[0] === "yes",
                        strength: parseInt(net[1]),
                        frequency: parseInt(net[2]),
                        ssid: net[3],
                        bssid: net[4]?.replace(rep2, ":") ?? "",
                        security: net[5] || ""
                    };
                }).filter(n => n.ssid && n.ssid.length > 0);

                // Group networks by SSID and prioritize connected ones
                const networkMap = new Map();
                for (const network of allNetworks) {
                    const existing = networkMap.get(network.ssid);
                    if (!existing) {
                        networkMap.set(network.ssid, network);
                    } else {
                        // Prioritize active/connected networks
                        if (network.active && !existing.active) {
                            networkMap.set(network.ssid, network);
                        } else if (!network.active && !existing.active) {
                            // If both are inactive, keep the one with better signal
                            if (network.strength > existing.strength) {
                                networkMap.set(network.ssid, network);
                            }
                        }
                        // If existing is active and new is not, keep existing
                    }
                }

                const wifiNetworks = Array.from(networkMap.values());

                const rNetworks = root.wifiNetworks;

                const destroyed = rNetworks.filter(rn => !wifiNetworks.find(n => n.frequency === rn.frequency && n.ssid === rn.ssid && n.bssid === rn.bssid));
                for (const network of destroyed)
                    rNetworks.splice(rNetworks.indexOf(network), 1).forEach(n => n.destroy());

                for (const network of wifiNetworks) {
                    const match = rNetworks.find(n => n.frequency === network.frequency && n.ssid === network.ssid && n.bssid === network.bssid);
                    if (match) {
                        match.lastIpcObject = network;
                    } else {
                        rNetworks.push(apComp.createObject(root, {
                            lastIpcObject: network
                        }));
                    }
                }
            }
        }
    }

    Component {
        id: apComp

        WifiAccessPoint {}
    }
}
