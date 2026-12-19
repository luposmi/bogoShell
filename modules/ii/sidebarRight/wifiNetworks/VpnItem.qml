import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

/**
 * A VPN profile in the network panel: connect/disconnect, its state or last error, and a login form
 * that saves username and password in NetworkManager.
 */
DialogListItem {
    id: root
    required property var vpn // Network.vpnConnections entry
    property bool selected: false
    property bool loginOpen: false
    signal select()
    signal loginDone()

    readonly property string busy: Network.vpnBusy[root.vpn.uuid] ?? ""
    readonly property var error: Network.vpnErrors[root.vpn.uuid] ?? null

    active: root.loginOpen
    buttonRadius: Appearance.rounding.small
    horizontalPadding: 10
    verticalPadding: 8
    colBackground: root.vpn.active ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.84)
        : root.selected ? Appearance.colors.colLayer1Hover : "transparent"
    colBackgroundHover: root.vpn.active ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.78) : Appearance.colors.colLayer1Hover
    colRipple: Appearance.colors.colLayer1Active
    onClicked: {
        root.select();
        if (!root.loginOpen)
            Network.toggleVpn(root.vpn.uuid);
    }

    onLoginOpenChanged: {
        if (root.loginOpen) {
            usernameField.text = Network.vpnUsername(root.vpn.uuid);
            passwordField.text = "";
            Qt.callLater(() => (usernameField.text ? passwordField : usernameField).forceActiveFocus());
        } else {
            passwordField.text = "";
        }
    }

    function submit() {
        if (!passwordField.text)
            return;
        Network.saveVpnLogin(root.vpn.uuid, usernameField.text, passwordField.text);
        passwordField.text = "";
        root.loginDone();
    }

    Rectangle { // Keyboard selection
        anchors.fill: parent
        visible: root.selected
        radius: root.buttonRadius
        color: "transparent"
        border.width: 2
        border.color: Appearance.colors.colPrimary
    }

    contentItem: ColumnLayout {
        anchors {
            fill: parent
            topMargin: root.verticalPadding
            bottomMargin: root.verticalPadding
            leftMargin: root.horizontalPadding
            rightMargin: root.horizontalPadding
        }
        spacing: 2

        RowLayout {
            spacing: 10
            MaterialSymbol {
                text: root.vpn.active ? "vpn_lock" : "vpn_key"
                fill: root.vpn.active ? 1 : 0
                iconSize: Appearance.font.pixelSize.larger
                color: root.vpn.active ? Appearance.colors.colPrimary : Appearance.colors.colOnSurfaceVariant
            }
            StyledText {
                Layout.fillWidth: true
                text: root.vpn.name
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Appearance.colors.colOnSurfaceVariant
            }
            StyledText {
                color: Appearance.colors.colSubtext
                font.pixelSize: Appearance.font.pixelSize.smaller
                text: root.busy === "connecting" ? Translation.tr("connecting…")
                    : root.busy === "disconnecting" ? Translation.tr("disconnecting…")
                    : root.vpn.active ? Translation.tr("connected")
                    : root.vpn.autoconnect ? Translation.tr("auto") : ""
            }
            MaterialLoadingIndicator {
                visible: root.busy !== ""
                implicitSize: Appearance.font.pixelSize.larger
                loading: visible
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Appearance.font.pixelSize.larger + 10
            visible: !!root.error
            text: root.error ? (root.error.needsLogin ? Translation.tr("Login needed: %1").arg(root.error.message) : root.error.message) : ""
            wrapMode: Text.Wrap
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colError
        }

        ColumnLayout { // Login
            Layout.topMargin: 6
            visible: root.loginOpen
            spacing: 4
            MaterialTextField {
                id: usernameField
                Layout.fillWidth: true
                placeholderText: Translation.tr("Username")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                onAccepted: passwordField.forceActiveFocus()
                Keys.onEscapePressed: root.loginDone()
                KeyNavigation.tab: passwordField
            }
            MaterialTextField {
                id: passwordField
                Layout.fillWidth: true
                placeholderText: Translation.tr("Password (saved in NetworkManager)")
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhSensitiveData
                onAccepted: root.submit()
                Keys.onEscapePressed: root.loginDone()
                KeyNavigation.backtab: usernameField
            }
            RowLayout {
                Item {
                    Layout.fillWidth: true
                }
                DialogButton {
                    buttonText: Translation.tr("Cancel")
                    onClicked: root.loginDone()
                }
                DialogButton {
                    buttonText: Translation.tr("Save and connect")
                    enabled: passwordField.text.length > 0
                    onClicked: root.submit()
                }
            }
        }
    }
}
