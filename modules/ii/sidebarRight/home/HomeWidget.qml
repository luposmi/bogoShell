import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Home Assistant lights: on/off and brightness for the lights listed in the config
Item {
    id: root
    property bool sectionFocused: false
    property int selectedIndex: 0
    readonly property var lights: HomeAssistant.lightList
    readonly property bool needsSetup: HomeAssistant.url === "" || HomeAssistant.token === "" || HomeAssistant.status === "authFailed"

    Component.onCompleted: HomeAssistant.start()

    function selectedLight() {
        return root.lights[Math.max(0, Math.min(root.lights.length - 1, root.selectedIndex))] ?? null;
    }

    function handleKey(event) {
        // Ctrl+H/L: 1 % steps instead of 10 %
        const fine = (event.modifiers & Qt.ControlModifier) && !(event.modifiers & (Qt.AltModifier | Qt.MetaModifier | Qt.ShiftModifier));
        const isStepKey = [Qt.Key_H, Qt.Key_L, Qt.Key_Left, Qt.Key_Right].includes(event.key);
        if ((event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) && !(fine && isStepKey))
            return false;
        if (root.needsSetup || root.lights.length === 0)
            return false;
        const light = root.selectedLight();
        switch (event.key) {
        case Qt.Key_J:
        case Qt.Key_Down:
            root.selectedIndex = Math.min(root.lights.length - 1, root.selectedIndex + 1);
            return true;
        case Qt.Key_K:
        case Qt.Key_Up:
            root.selectedIndex = Math.max(0, root.selectedIndex - 1);
            return true;
        case Qt.Key_Space:
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (light?.available)
                HomeAssistant.toggle(light.id);
            return true;
        case Qt.Key_H:
        case Qt.Key_Left:
        case Qt.Key_L:
        case Qt.Key_Right:
            if (light?.available && light.dimmable) {
                const steps = fine ? 100 : 10;
                const direction = (event.key === Qt.Key_L || event.key === Qt.Key_Right) ? 1 : -1;
                const current = light.state === "on" ? light.brightness : 0;
                HomeAssistant.setBrightness(light.id, (Math.round(current * steps) + direction) / steps);
            }
            return true;
        }
        // 1-9 set 10-90 %, 0 sets 100 %
        if (event.key >= Qt.Key_0 && event.key <= Qt.Key_9) {
            if (light?.available && light.dimmable) {
                const digit = event.key - Qt.Key_0;
                HomeAssistant.setBrightness(light.id, digit === 0 ? 1 : digit / 10);
            }
            return true;
        }
        return false;
    }

    ColumnLayout {
        anchors {
            fill: parent
            margins: 4
            topMargin: 8
        }
        spacing: 6

        // Connection state
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 6
            spacing: 6
            MaterialSymbol {
                text: "home"
                iconSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnLayer1
            }
            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Lights")
                font.pixelSize: Appearance.font.pixelSize.normal
                color: Appearance.colors.colOnLayer1
            }
            StyledText {
                visible: !root.needsSetup && HomeAssistant.status !== "connected"
                text: HomeAssistant.status === "connecting" ? Translation.tr("Connecting…") : Translation.tr("Offline")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
        }

        // Setup: URL from the config, token into the keyring
        ColumnLayout {
            visible: root.needsSetup
            Layout.fillWidth: true
            Layout.margins: 6
            spacing: 8
            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnLayer1
                text: HomeAssistant.url === ""
                    ? Translation.tr("Set homeAssistant.url and homeAssistant.lights in the shell config.")
                    : HomeAssistant.status === "authFailed"
                        ? Translation.tr("Home Assistant rejected the token. Paste a new long-lived access token:")
                        : Translation.tr("Paste a long-lived access token for %1 (Profile → Security). It is stored in the keyring.").arg(HomeAssistant.url)
            }
            RowLayout {
                visible: HomeAssistant.url !== ""
                Layout.fillWidth: true
                MaterialTextField {
                    id: tokenField
                    Layout.fillWidth: true
                    placeholderText: Translation.tr("Access token")
                    echoMode: TextInput.Password
                    onAccepted: saveButton.clicked()
                }
                RippleButton {
                    id: saveButton
                    implicitHeight: 40
                    implicitWidth: saveLabel.implicitWidth + 24
                    buttonRadius: Appearance.rounding.full
                    enabled: tokenField.text.trim().length > 0
                    colBackground: Appearance.colors.colPrimary
                    colBackgroundHover: Appearance.colors.colPrimaryHover
                    onClicked: {
                        HomeAssistant.saveToken(tokenField.text);
                        tokenField.text = "";
                    }
                    contentItem: StyledText {
                        id: saveLabel
                        anchors.centerIn: parent
                        text: Translation.tr("Save")
                        color: Appearance.colors.colOnPrimary
                    }
                }
            }
        }

        // Keeps the setup form at the top
        Item {
            visible: root.needsSetup
            Layout.fillHeight: true
        }

        // Lights
        StyledFlickable {
            visible: !root.needsSetup
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: lightColumn.implicitHeight
            clip: true

            ColumnLayout {
                id: lightColumn
                width: parent.width
                spacing: 4

                Repeater {
                    model: root.lights
                    delegate: Rectangle {
                        id: lightRow
                        required property var modelData
                        required property int index
                        readonly property bool isOn: modelData.state === "on"
                        readonly property bool selected: root.sectionFocused && index === root.selectedIndex
                        Layout.fillWidth: true
                        implicitHeight: lightContent.implicitHeight + 16
                        radius: Appearance.rounding.normal
                        color: lightRow.selected ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2
                        border.width: lightRow.selected ? 1 : 0
                        border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.4)
                        opacity: modelData.available ? 1 : 0.5

                        ColumnLayout {
                            id: lightContent
                            anchors {
                                left: parent.left
                                right: parent.right
                                verticalCenter: parent.verticalCenter
                                leftMargin: 12
                                rightMargin: 10
                            }
                            spacing: 2

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                MaterialSymbol {
                                    text: "lightbulb"
                                    fill: lightRow.isOn ? 1 : 0
                                    iconSize: Appearance.font.pixelSize.huge
                                    color: lightRow.isOn ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    StyledText {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: lightRow.modelData.name
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: Appearance.colors.colOnLayer2
                                    }
                                    StyledText {
                                        text: !lightRow.modelData.available ? Translation.tr("Unavailable")
                                            : !lightRow.isOn ? Translation.tr("Off")
                                            : lightRow.modelData.dimmable ? `${Math.round(lightRow.modelData.brightness * 100)} %`
                                            : Translation.tr("On")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                                StyledSwitch {
                                    enabled: lightRow.modelData.available
                                    checked: lightRow.isOn
                                    onClicked: HomeAssistant.toggle(lightRow.modelData.id)
                                }
                            }

                            StyledSlider {
                                visible: lightRow.modelData.dimmable
                                enabled: lightRow.modelData.available
                                Layout.fillWidth: true
                                from: 0
                                to: 1
                                value: lightRow.isOn ? lightRow.modelData.brightness : 0
                                // The slider animates "value" (Behavior), so it lags behind the handle while dragging
                                // Groups get one command on release: their members react at different speeds
                                onMoved: HomeAssistant.setBrightness(lightRow.modelData.id, valueAt(position), !lightRow.modelData.isGroup)
                                onPressedChanged: {
                                    if (!pressed && lightRow.modelData.isGroup)
                                        HomeAssistant.setBrightness(lightRow.modelData.id, valueAt(position), true);
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            z: -1
                            onPressed: root.selectedIndex = lightRow.index
                        }
                    }
                }

                StyledText {
                    visible: root.lights.length === 0
                    Layout.margins: 6
                    text: Translation.tr("No lights configured (homeAssistant.lights)")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }
            }
        }
    }
}
