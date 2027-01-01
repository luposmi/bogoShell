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
 * Typing filters the list, as in the Bluetooth and audio panels. Keys: ←/→ tabs, ↑/↓ select, Enter connect/disconnect,
 * and with Shift: h/l tabs, j/k select, r rescan, w Wi-Fi on/off, a auto-connect, x x forget, e VPN login,
 * c check the connection, y copy the IP. Esc clears the filter, then goes back.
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
    property string searchQuery: "" // Lower case, without spaces
    property string forgetArmed: "" // ssid that x again forgets
    property string loginOpen: "" // uuid of the VPN whose login form is shown
    property string notice: ""

    // Active first, then saved networks, then the others; each by signal
    readonly property list<var> wifiList: {
        return [...Network.wifiNetworks]
            .filter(n => root.matches(n.ssid, root.searchQuery))
            .sort((a, b) => {
                const rank = n => n.active ? 0 : Network.savedWifi(n.ssid) ? 1 : 2;
                return rank(a) - rank(b) || b.strength - a.strength;
            });
    }
    // The same objects while a VPN is unchanged, for the list's ScriptModel: see stable_entries.js
    readonly property var allVpns: StableEntries.reuse(root.vpnCache, Network.vpnConnections)
    readonly property var vpnList: root.allVpns.filter(v => root.matches(v.name, root.searchQuery))
    readonly property var vpnCache: ({})
    readonly property var selectedWifi: root.wifiList[Math.min(root.wifiIndex, root.wifiList.length - 1)] ?? null
    readonly property var selectedVpn: root.vpnList[Math.min(root.vpnIndex, root.vpnList.length - 1)] ?? null

    onShowChanged: {
        Network.detailsWanted = root.show;
        if (root.show) {
            root.wifiIndex = 0;
            root.vpnIndex = 0;
            root.searchQuery = "";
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

    function normalized(text) {
        return (text ?? "").replace(/\s+/g, "").toLowerCase();
    }
    function matches(name, query) {
        return !query || root.normalized(name).includes(query);
    }
    // A letter that would leave nothing in the list is ignored
    function search(query) {
        const names = root.tab === 0 ? Network.wifiNetworks.map(n => n.ssid) : root.allVpns.map(v => v.name);
        if (query && !names.some(name => root.matches(name, query)))
            return;
        root.searchQuery = query;
        root.wifiIndex = 0;
        root.vpnIndex = 0;
    }
    function showTab(tab) {
        if (root.tab === tab)
            return;
        root.search("");
        root.tab = tab;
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
        const key = event.key;
        const ctrl = Boolean(event.modifiers & Qt.ControlModifier);
        const shift = Boolean(event.modifiers & Qt.ShiftModifier);
        event.accepted = true;
        if ([Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta, Qt.Key_CapsLock].includes(key)
                || event.modifiers & (Qt.AltModifier | Qt.MetaModifier)) {
            event.accepted = false;
            return;
        }
        if (key === Qt.Key_Escape) {
            if (root.forgetArmed)
                root.forgetArmed = "";
            else if (root.loginOpen)
                root.loginOpen = "";
            else if (root.searchQuery)
                root.search("");
            else
                root.dismiss();
            return;
        }
        if (!(shift && key === Qt.Key_X))
            root.forgetArmed = "";
        switch (key) {
        case Qt.Key_Left: root.showTab(0); return;
        case Qt.Key_Right: root.showTab(1); return;
        case Qt.Key_Down: case Qt.Key_Tab: root.move(1); return;
        case Qt.Key_Up: case Qt.Key_Backtab: root.move(-1); return;
        case Qt.Key_Return: case Qt.Key_Enter: root.activate(); return;
        case Qt.Key_Space: // Not part of a filter
            if (!root.searchQuery)
                root.activate();
            return;
        case Qt.Key_Backspace: root.search(ctrl ? "" : root.searchQuery.slice(0, -1)); return;
        }
        if (ctrl) {
            if (key === Qt.Key_U)
                root.search("");
            else if (key === Qt.Key_N || key === Qt.Key_P)
                root.move(key === Qt.Key_N ? 1 : -1);
            else
                event.accepted = false;
        } else if (shift && key >= Qt.Key_A && key <= Qt.Key_Z) {
            event.accepted = root.quickAction(key);
        } else {
            const typed = root.normalized(event.text).replace(/[\x00-\x1f\x7f]/g, "");
            if (typed)
                root.search(root.searchQuery + typed);
            else
                event.accepted = false;
        }
    }

    // Shift + letter
    function quickAction(key) {
        switch (key) {
        case Qt.Key_H: root.showTab(0); break;
        case Qt.Key_L: root.showTab(1); break;
        case Qt.Key_J: root.move(1); break;
        case Qt.Key_K: root.move(-1); break;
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
        default: return false;
        }
        return true;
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
                buttonRadius: Appearance.rounding.verysmall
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
            text: [`IP ${Network.mainAddress}`, ...(status.d.addresses6 ?? []).slice(0, 1).map(a => a.split("/")[0])].join("\n")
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
            root.showTab(tabBar.currentIndex);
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

    StackLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        currentIndex: root.tab

        ColumnLayout { // Wi-Fi
            spacing: 0
            ColumnLayout {
                Layout.fillWidth: true
                Layout.margins: 16
                visible: !Network.wifiEnabled || root.wifiList.length === 0
                spacing: 6
                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: !Network.wifiEnabled ? Translation.tr("Wi-Fi is off")
                        : root.searchQuery ? Translation.tr("No network matches") : Translation.tr("No networks found")
                    color: Appearance.colors.colSubtext
                }
                KeyHint {
                    visible: !Network.wifiEnabled
                    Layout.alignment: Qt.AlignHCenter
                    key: "⇧w"
                    label: Translation.tr("turn on")
                    pixelSize: Appearance.font.pixelSize.smaller
                }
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
                    searchQuery: root.searchQuery
                    onClicked: root.wifiIndex = index
                }
            }
        }

        ColumnLayout { // VPN
            spacing: 0
            StyledText {
                Layout.fillWidth: true
                Layout.margins: 16
                visible: root.allVpns.length === 0
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: Translation.tr("No VPN profiles")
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
                    searchQuery: root.searchQuery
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
        id: footerBar
        readonly property var footerHints: root.forgetArmed ? [
            { key: "⇧x", label: Translation.tr("again: forget %1").arg(root.forgetArmed), error: true },
            { key: "Esc", label: Translation.tr("keep it"), error: false },
        ] : root.tab === 0 ? [
            { key: "Enter", label: Translation.tr("connect") },
            { key: "← →", label: Translation.tr("tab") },
            { key: "⇧r", label: Translation.tr("rescan") },
            { key: "⇧w", label: Translation.tr("on/off") },
            { key: "⇧a", label: Translation.tr("auto-connect") },
            { key: "⇧x", label: Translation.tr("forget") },
            { key: "⇧c", label: Translation.tr("check") },
            { key: "⇧y", label: Translation.tr("copy IP") },
            { key: Translation.tr("Type"), label: Translation.tr("to filter") },
        ] : [
            { key: "Enter", label: Translation.tr("connect/disconnect") },
            { key: "← →", label: Translation.tr("tab") },
            { key: "⇧e", label: Translation.tr("login") },
            { key: "⇧a", label: Translation.tr("auto-connect") },
            { key: "⇧c", label: Translation.tr("check") },
            { key: "⇧y", label: Translation.tr("copy IP") },
            { key: Translation.tr("Type"), label: Translation.tr("to filter") },
        ]
        Layout.fillWidth: true
        Layout.bottomMargin: 1
        Layout.leftMargin: 1
        Layout.rightMargin: 1
        implicitHeight: (root.notice ? footerNotice.implicitHeight : footerFlow.implicitHeight) + 14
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
            id: footerNotice
            visible: Boolean(root.notice)
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                leftMargin: 12
                rightMargin: 12
            }
            text: root.notice
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
            wrapMode: Text.Wrap
        }
        Flow {
            id: footerFlow
            visible: !root.notice
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                leftMargin: 12
                rightMargin: 12
            }
            spacing: 5
            Repeater {
                model: footerBar.footerHints
                delegate: KeyHint {
                    required property var modelData
                    rightPadding: 6
                    key: modelData.key
                    label: modelData.label
                    pixelSize: Appearance.font.pixelSize.smaller
                    keyColor: modelData.error ? Appearance.colors.colError : Appearance.colors.colOnLayer0
                    labelColor: modelData.error ? Appearance.colors.colError : Appearance.colors.colSubtext
                }
            }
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
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: 1
            text: line.icon
            iconSize: Appearance.font.pixelSize.normal
            color: Appearance.colors.colSubtext
        }
        StyledText {
            Layout.fillWidth: true
            text: line.text
            textFormat: Text.PlainText
            wrapMode: Text.Wrap // An IPv6 address breaks anywhere, the rest between words
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colOnLayer1
        }
        Rectangle {
            visible: line.badge !== ""
            Layout.alignment: Qt.AlignTop
            implicitWidth: badgeText.implicitWidth + 12
            implicitHeight: badgeText.implicitHeight + 4
            radius: Appearance.rounding.unsharpenmore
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
