import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects

// Home Assistant lights: on/off and brightness for the lights listed in the config
Item {
    id: root
    property bool sectionFocused: false
    property int selectedIndex: 0
    property bool sliderPressed: false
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
            topMargin: 6
        }
        spacing: 4

        // Connection state
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            spacing: 6
            MaterialSymbol {
                text: "home"
                iconSize: Appearance.font.pixelSize.larger
                color: Appearance.colors.colOnLayer1
            }
            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Lights")
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Medium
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
                    implicitHeight: 34
                    implicitWidth: saveLabel.implicitWidth + 20
                    buttonRadius: Appearance.rounding.verysmall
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
            interactive: !root.sliderPressed
            clip: true

            ColumnLayout {
                id: lightColumn
                width: parent.width
                spacing: 8

                Repeater {
                    model: HomeAssistant.lightIds
                    delegate: Rectangle {
                        id: lightRow
                        required property string modelData
                        required property int index
                        readonly property string entityId: modelData
                        readonly property var lightData: HomeAssistant.lights[entityId] ?? ({
                            name: entityId,
                            state: "unknown",
                            brightness: 0,
                            dimmable: false,
                            available: false,
                            isGroup: false
                        })
                        readonly property bool isOn: lightData.state === "on"
                        readonly property bool visualOn: brightnessSlider.dragging ? brightnessSlider.visualPosition > 0 : lightRow.isOn
                        readonly property bool selected: root.sectionFocused && index === root.selectedIndex
                        Layout.fillWidth: true
                        implicitHeight: lightContent.implicitHeight + 8
                        radius: Appearance.rounding.verysmall
                        color: lightRow.selected
                            ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.84)
                            : Appearance.colors.colMenuChromeOverlay
                        border.width: 0
                        opacity: lightRow.lightData.available ? 1 : 0.5

                        Item {
                            visible: lightRow.selected
                            anchors.fill: parent
                            layer.enabled: visible
                            layer.effect: OpacityMask {
                                invert: true
                                maskSource: Rectangle {
                                    width: lightRow.width
                                    height: lightRow.height
                                    color: "transparent"
                                    Rectangle {
                                        x: 3
                                        y: 0
                                        width: Math.max(0, parent.width - 3)
                                        height: parent.height
                                        radius: lightRow.radius
                                        color: "black"
                                    }
                                }
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: lightRow.radius
                                color: Appearance.colors.colPrimary
                            }
                        }

                        ColumnLayout {
                            id: lightContent
                            anchors {
                                left: parent.left
                                right: parent.right
                                verticalCenter: parent.verticalCenter
                                leftMargin: 10
                                rightMargin: 8
                            }
                            spacing: 1

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                MaterialSymbol {
                                    text: "lightbulb"
                                    fill: lightRow.visualOn ? 1 : 0
                                    iconSize: Appearance.font.pixelSize.huge
                                    color: lightRow.visualOn ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: lightRow.lightData.name
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colOnLayer2
                                }
                                StyledText {
                                    visible: !lightRow.lightData.available
                                    text: Translation.tr("Unavailable")
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colSubtext
                                }
                            }

                            StyledSlider {
                                id: brightnessSlider
                                property bool dragging: false
                                property real pendingDragValue: 0
                                visible: lightRow.lightData.dimmable
                                enabled: lightRow.lightData.available
                                Layout.fillWidth: true
                                handleColor: lightRow.visualOn ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                dotColor: lightRow.visualOn ? Appearance.m3colors.m3onSecondaryContainer : Appearance.colors.colSubtext
                                tooltipContent: `${Math.round(visualPosition * 100)}%`
                                from: 0
                                to: 1

                                Binding {
                                    target: brightnessSlider
                                    property: "value"
                                    value: lightRow.isOn ? lightRow.lightData.brightness : 0
                                    when: !brightnessSlider.dragging
                                }

                                onPositionChanged: {
                                    if (pressed)
                                        pendingDragValue = valueAt(position);
                                }
                                onPressedChanged: {
                                    if (pressed) {
                                        dragging = true;
                                        pendingDragValue = valueAt(position);
                                        root.selectedIndex = lightRow.index;
                                        root.sliderPressed = true;
                                    } else if (dragging) {
                                        const targetValue = pendingDragValue;
                                        HomeAssistant.setBrightness(lightRow.entityId, targetValue, true);
                                        dragging = false;
                                        root.sliderPressed = false;
                                    }
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            z: -1
                            cursorShape: lightRow.lightData.available ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onPressed: root.selectedIndex = lightRow.index
                            onClicked: {
                                if (lightRow.lightData.available)
                                    HomeAssistant.toggle(lightRow.entityId);
                            }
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
