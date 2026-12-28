pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.services.network
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell
import "../../../../services/network/network_parse.js" as NetworkParse
import "../../../common/functions/stable_entries.js" as StableEntries

/**
 * The right sidebar's network panel (i): the current connection's details, Wi-Fi networks and VPNs.
 * Keys: h/l tabs, j/k select, Enter connect/disconnect, / search, r rescan, w Wi-Fi on/off,
 * a auto-connect, x x forget, e VPN login, c check the connection, y copy the IP, Esc back.
 */
WindowDialog {
    id: root
    backgroundHeight: 640
    contentMargins: 0
    contentSpacing: 0
    focus: true

    property int tab: 0 // 0 Wi-Fi, 1 VPN
    property int wifiIndex: 0
    property int vpnIndex: 0
    property bool searching: false
    property string searchText: ""
    property string forgetArmed: "" // ssid that x again forgets
    property string loginOpen: "" // uuid of the VPN whose login form is shown
    property string notice: ""

    // Active first, then saved networks, then the others; each by signal
    readonly property list<var> wifiList: {
        const query = root.searchText.trim().toLowerCase();
        return [...Network.wifiNetworks]
            .filter(n => !query || (n.ssid ?? "").toLowerCase().includes(query))
            .sort((a, b) => {
                const rank = n => n.active ? 0 : Network.savedWifi(n.ssid) ? 1 : 2;
                return rank(a) - rank(b) || b.strength - a.strength;
            });
    }
    // The same objects while a VPN is unchanged, for the list's ScriptModel: see stable_entries.js
    readonly property var vpnList: StableEntries.reuse(root.vpnCache, Network.vpnConnections)
    readonly property var vpnCache: ({})
    readonly property var selectedWifi: root.wifiList[Math.min(root.wifiIndex, root.wifiList.length - 1)] ?? null
    readonly property var selectedVpn: root.vpnList[Math.min(root.vpnIndex, root.vpnList.length - 1)] ?? null

    onShowChanged: {
        Network.detailsWanted = root.show;
        if (root.show) {
            root.wifiIndex = 0;
            root.vpnIndex = 0;
            root.searching = false;
            root.searchText = "";
            root.forgetArmed = "";
            root.loginOpen = "";
            root.notice = "";
            Qt.callLater(() => root.forceActiveFocus());
        }
    }
    Component.onDestruction: Network.detailsWanted = false

    // An error that needs a login opens the form
    Connections {
        target: Network
        function onVpnErrorsChanged() {
            for (const uuid in Network.vpnErrors) {
                if (Network.vpnErrors[uuid].needsLogin)
                    root.loginOpen = uuid;
            }
        }
    }

    function say(text) {
        root.notice = text;
        noticeTimer.restart();
    }
    Timer {
        id: noticeTimer
        interval: 3000
        onTriggered: root.notice = ""
    }

    function move(delta) {
        root.forgetArmed = "";
        if (root.tab === 0)
            root.wifiIndex = Math.max(0, Math.min(root.wifiList.length - 1, root.wifiIndex + delta));
        else
            root.vpnIndex = Math.max(0, Math.min(root.vpnList.length - 1, root.vpnIndex + delta));
    }

    function activate() {
        if (root.tab === 0) {
            const network = root.selectedWifi;
            if (!network)
                return;
            if (network.active)
                Network.disconnectWifiNetwork();
            else
                Network.connectToWifiNetwork(network);
        } else if (root.selectedVpn) {
            const vpn = root.selectedVpn;
            const error = Network.vpnErrors[vpn.uuid];
            if (!vpn.active && (error?.needsLogin || root.loginOpen === vpn.uuid))
                root.loginOpen = vpn.uuid;
            else
                Network.toggleVpn(vpn.uuid);
        }
    }

    function forget() {
        const network = root.selectedWifi;
        if (root.tab !== 0 || !network || !Network.savedWifi(network.ssid))
            return;
        if (root.forgetArmed === network.ssid) {
            Network.forgetWifi(network.ssid);
            root.forgetArmed = "";
            root.say(Translation.tr("Forgot %1").arg(network.ssid));
        } else {
            root.forgetArmed = network.ssid;
        }
    }

    function toggleAutoconnect() {
        const saved = root.tab === 0 ? Network.savedWifi(root.selectedWifi?.ssid ?? "") : root.selectedVpn;
        if (!saved)
            return;
        Network.setAutoconnect(saved.uuid, !saved.autoconnect);
        root.say(saved.autoconnect ? Translation.tr("%1 no longer connects on its own").arg(saved.name)
            : Translation.tr("%1 connects on its own").arg(saved.name));
    }

    Keys.onPressed: event => root.handleKey(event)
    function handleKey(event) {
        event.accepted = true;
        const plain = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier));
        const key = event.key;
        if (key === Qt.Key_Escape) {
            if (root.forgetArmed)
                root.forgetArmed = "";
            else if (root.loginOpen)
                root.loginOpen = "";
            else if (root.searching || root.searchText) {
                root.searching = false;
                root.searchText = "";
            } else
                root.dismiss();
            return;
        }
        if (!plain) {
            event.accepted = false;
            return;
        }
        if (key !== Qt.Key_X)
            root.forgetArmed = "";
        switch (key) {
        case Qt.Key_H: case Qt.Key_Left: root.tab = 0; break;
        case Qt.Key_L: case Qt.Key_Right: root.tab = 1; break;
        case Qt.Key_J: case Qt.Key_Down: case Qt.Key_Tab: root.move(1); break;
        case Qt.Key_K: case Qt.Key_Up: case Qt.Key_Backtab: root.move(-1); break;
        case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space: root.activate(); break;
        case Qt.Key_Slash:
            root.tab = 0;
            root.searching = true;
            Qt.callLater(() => searchField.forceActiveFocus());
            break;
        case Qt.Key_R:
            Network.rescanWifi();
            Network.refreshConnections();
            break;
        case Qt.Key_W: Network.toggleWifi(); break;
        case Qt.Key_A: root.toggleAutoconnect(); break;
        case Qt.Key_X: root.forget(); break;
        case Qt.Key_E:
            if (root.tab === 1 && root.selectedVpn?.type === "vpn")
                root.loginOpen = root.loginOpen === root.selectedVpn.uuid ? "" : root.selectedVpn.uuid;
            break;
        case Qt.Key_C: Network.runCheck(); break;
        case Qt.Key_Y:
            if (Network.mainAddress) {
                Network.copyAddress();
                root.say(Translation.tr("Copied %1").arg(Network.mainAddress));
            }
            break;
        default:
            event.accepted = false;
        }
    }

    // Header
    Rectangle {
        Layout.fillWidth: true
        Layout.topMargin: 1
        Layout.leftMargin: 1
        Layout.rightMargin: 1
        implicitHeight: headerRow.implicitHeight + 16
        topLeftRadius: Math.max(0, root.dialogRadius - 1)
        topRightRadius: Math.max(0, root.dialogRadius - 1)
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
                text: Network.materialSymbol
                iconSize: 20
                color: Appearance.colors.colPrimary
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Network")
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnLayer0
                }
                StyledText {
                    Layout.fillWidth: true
                    text: {
                        const name = Network.details.connection || Translation.tr("Not connected");
                        const vpns = Network.activeVpns.map(v => v.name);
                        return vpns.length > 0 ? `${name} · VPN ${vpns.join(", ")}` : name;
                    }
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                }
            }
            RippleButton {
                implicitWidth: 30
                implicitHeight: 30
                buttonRadius: Appearance.rounding.small
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "open_in_new"
                    iconSize: 18
                    color: Appearance.colors.colPrimary
                }
                onClicked: {
                    Quickshell.execDetached(["bash", "-c", `${Network.ethernet ? Config.options.apps.networkEthernet : Config.options.apps.network}`]);
                    GlobalStates.sidebarRightOpen = false;
                }
                StyledToolTip {
                    text: Translation.tr("Open network settings")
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

    // The current connection
    ColumnLayout {
        id: status
        Layout.fillWidth: true
        Layout.margins: 12
        Layout.bottomMargin: 6
        spacing: 3

        readonly property var ap: Network.accessPoint
        readonly property var d: Network.details

        StatusLine {
            icon: status.d.type === "ethernet" ? "lan" : Network.materialSymbol
            text: {
                const ap = status.ap;
                if (ap)
                    return [ap.ssid, `${ap.signal}%`, NetworkParse.band(ap.frequency) + (ap.channel ? ` · ch ${ap.channel}` : ""),
                        ap.security || Translation.tr("open")].join(" · ");
                return status.d.connection || (Network.wifiEnabled ? Translation.tr("Not connected") : Translation.tr("Wi-Fi is off"));
            }
        }
        StatusLine {
            visible: !!Network.mainAddress
            icon: "lan"
            text: [`IP ${Network.mainAddress}`, ...(status.d.addresses6 ?? []).slice(0, 1).map(a => a.split("/")[0])].join(" · ")
        }
        StatusLine {
            visible: !!status.d.gateway || (status.d.dns ?? []).length > 0
            icon: "router"
            text: [status.d.gateway ? `${Translation.tr("Gateway")} ${status.d.gateway}` : "",
                (status.d.dns ?? []).length ? `DNS ${status.d.dns.join(", ")}` : ""].filter(t => t).join(" · ")
        }
        StatusLine {
            visible: !!status.d.device
            icon: "swap_vert"
            text: `↓ ${NetworkParse.rate(Network.rxRate)}   ↑ ${NetworkParse.rate(Network.txRate)}`
            badge: ({
                full: Translation.tr("Internet"),
                limited: Translation.tr("Limited"),
                portal: Translation.tr("Login page"),
                none: Translation.tr("No internet"),
            })[Network.connectivity] ?? ""
            badgeWarning: Network.connectivity !== "full"
            badgeAction: Network.connectivity === "portal" ? () => {
                Network.openPublicWifiPortal();
                GlobalStates.sidebarRightOpen = false;
            } : null
        }
        StatusLine {
            visible: Network.check.running || Network.check.gateway !== undefined
            icon: "speed"
            text: {
                const c = Network.check;
                if (c.running)
                    return Translation.tr("Checking…");
                const ms = value => value < 0 ? Translation.tr("no answer") : `${value} ms`;
                return `${Translation.tr("Gateway")} ${ms(c.gateway)} · ${Translation.tr("Internet")} ${ms(c.internet)}`;
            }
        }
    }

    SecondaryTabBar {
        id: tabBar
        Layout.fillWidth: true
        Layout.leftMargin: 6
        Layout.rightMargin: 6
        currentIndex: root.tab
        onCurrentIndexChanged: {
            if (root.tab !== tabBar.currentIndex)
                root.tab = tabBar.currentIndex;
            root.forceActiveFocus();
        }
        SecondaryTabButton {
            buttonIcon: "wifi"
            buttonText: Translation.tr("Wi-Fi")
        }
        SecondaryTabButton {
            buttonIcon: Network.vpnActive ? "vpn_lock" : "vpn_key"
            buttonText: Translation.tr("VPN")
        }
    }

    StackLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        currentIndex: root.tab

        ColumnLayout { // Wi-Fi
            spacing: 0
            MaterialTextField {
                id: searchField
                Layout.fillWidth: true
                Layout.margins: 8
                Layout.bottomMargin: 0
                visible: root.searching || root.searchText.length > 0
                placeholderText: Translation.tr("Search networks")
                text: root.searchText
                onTextChanged: {
                    root.searchText = text;
                    root.wifiIndex = 0;
                }
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        root.searching = false;
                        root.searchText = "";
                        root.forceActiveFocus();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                            || event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
                        root.searching = false; // Keep the filter, give the keys back to the list
                        root.forceActiveFocus();
                        if (event.key === Qt.Key_Down || event.key === Qt.Key_Up)
                            root.move(event.key === Qt.Key_Down ? 1 : -1);
                        event.accepted = true;
                    }
                }
            }
            StyledText {
                Layout.fillWidth: true
                Layout.margins: 16
                visible: !Network.wifiEnabled || root.wifiList.length === 0
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: !Network.wifiEnabled ? Translation.tr("Wi-Fi is off. w turns it on.")
                    : root.searchText ? Translation.tr("No network matches") : Translation.tr("No networks found")
                color: Appearance.colors.colSubtext
            }
            ListView {
                id: wifiView
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                topMargin: 6
                bottomMargin: 6
                clip: true
                spacing: 2
                currentIndex: root.wifiIndex
                highlightFollowsCurrentItem: false
                onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                model: ScriptModel {
                    values: root.wifiList
                    objectProp: "ssid"
                }
                delegate: WifiNetworkItem {
                    required property WifiAccessPoint modelData
                    required property int index
                    wifiNetwork: modelData
                    width: ListView.view.width
                    selected: root.tab === 0 && index === root.wifiIndex
                    forgetArmed: root.forgetArmed === modelData.ssid
                    onClicked: root.wifiIndex = index
                }
            }
        }

        ColumnLayout { // VPN
            spacing: 0
            StyledText {
                Layout.fillWidth: true
                Layout.margins: 16
                visible: root.vpnList.length === 0
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: Translation.tr("No VPN profiles. Import one with\nnmcli connection import type openvpn file <profile.ovpn>")
                color: Appearance.colors.colSubtext
            }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                topMargin: 6
                bottomMargin: 6
                clip: true
                spacing: 2
                model: ScriptModel {
                    values: root.vpnList
                    objectProp: "uuid"
                }
                delegate: VpnItem {
                    required property var modelData
                    required property int index
                    vpn: modelData
                    width: ListView.view.width
                    selected: root.tab === 1 && index === root.vpnIndex
                    loginOpen: root.loginOpen === modelData.uuid
                    onSelect: root.vpnIndex = index
                    onLoginDone: {
                        root.loginOpen = "";
                        root.forceActiveFocus();
                    }
                }
            }
        }
    }

    // Footer: what just happened, or the keys
    Rectangle {
        Layout.fillWidth: true
        Layout.bottomMargin: 1
        Layout.leftMargin: 1
        Layout.rightMargin: 1
        implicitHeight: footerText.implicitHeight + 14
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
            id: footerText
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                leftMargin: 12
                rightMargin: 12
            }
            text: root.notice || (root.forgetArmed ? Translation.tr("x again: forget %1 · Esc: keep it").arg(root.forgetArmed)
                : root.tab === 0 ? Translation.tr("h/l tab · j/k select · Enter connect · / search · r rescan · w Wi-Fi on/off · a auto-connect · x forget · c check · y copy IP")
                : Translation.tr("h/l tab · j/k select · Enter connect/disconnect · e login · a auto-connect · c check · y copy IP"))
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: root.forgetArmed ? Appearance.colors.colError : Appearance.colors.colSubtext
            wrapMode: Text.Wrap
        }
    }

    component StatusLine: RowLayout {
        id: line
        property string icon
        property string text
        property string badge: ""
        property bool badgeWarning: false
        property var badgeAction: null
        Layout.fillWidth: true
        spacing: 8
        MaterialSymbol {
            text: line.icon
            iconSize: Appearance.font.pixelSize.normal
            color: Appearance.colors.colSubtext
        }
        StyledText {
            Layout.fillWidth: true
            text: line.text
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colOnLayer1
        }
        Rectangle {
            visible: line.badge !== ""
            implicitWidth: badgeText.implicitWidth + 12
            implicitHeight: badgeText.implicitHeight + 4
            radius: height / 2
            color: line.badgeWarning ? Appearance.colors.colErrorContainer : Appearance.colors.colSecondaryContainer
            StyledText {
                id: badgeText
                anchors.centerIn: parent
                text: line.badge
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: line.badgeWarning ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnSecondaryContainer
            }
            MouseArea {
                anchors.fill: parent
                enabled: !!line.badgeAction
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: line.badgeAction()
            }
        }
    }
}
