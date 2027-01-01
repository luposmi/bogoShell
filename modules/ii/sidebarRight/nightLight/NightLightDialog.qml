import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Io
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

WindowDialog {
    id: root
    property var screen: root.QsWindow.window?.screen
    property var brightnessMonitor: Brightness.getMonitorForScreen(screen)
    backgroundHeight: 640
    contentMargins: 0
    contentSpacing: 0
    focus: true

    // Keyboard: j/k (arrows) select a row, Space/Enter flips a switch, h/l (arrows) move a slider or a time, Shift for big steps, digits type a time
    readonly property list<var> rows: [enableSwitch, automaticSwitch, ...(Config.options.light.night.automatic ? [startRow, endRow] : []), intensitySlider, antiFlashbangSwitch, brightnessSlider, gammaSlider]
    property int selectedRow: 0
    readonly property var selectedItem: root.rows[root.selectedRow] ?? null
    readonly property alias flickable: settingsFlickable
    readonly property alias marker: selectionMarker

    onShowChanged: {
        if (show) {
            root.selectedRow = 0;
            Qt.callLater(() => root.forceActiveFocus());
        } else { // Half a time is not a time
            startRow.cancel();
            endRow.cancel();
        }
    }

    function moveSelection(delta) {
        root.selectedRow = Math.max(0, Math.min(root.rows.length - 1, root.selectedRow + delta));
        const item = root.selectedItem;
        if (item) { // Keep the selected row in view
            const top = item.y + item.parent.y + settingsColumn.y;
            if (top < settingsFlickable.contentY)
                settingsFlickable.contentY = Math.max(0, top - 8);
            else if (top + item.height > settingsFlickable.contentY + settingsFlickable.height)
                settingsFlickable.contentY = Math.min(settingsFlickable.contentHeight - settingsFlickable.height, top + item.height - settingsFlickable.height + 8);
        }
    }

    function isSwitch(item) {
        return item?.checked !== undefined;
    }

    function activate() {
        const item = root.selectedItem;
        item?.commit?.();
        if (item && root.isSwitch(item))
            item.checked = !item.checked;
    }

    // dir: +1 moves the handle right, -1 left (the intensity slider runs from 6500K down to 1200K)
    function adjust(dir, big) {
        const item = root.selectedItem;
        if (item?.isTime) {
            item.step(dir, big);
            return;
        }
        if (!item || root.isSwitch(item)) {
            if (item && (dir > 0) !== item.checked)
                item.checked = dir > 0;
            return;
        }
        const step = (item.to - item.from) * (big ? 0.2 : 0.05);
        const low = Math.min(item.from, item.to), high = Math.max(item.from, item.to);
        item.apply(Math.max(low, Math.min(high, item.settled + dir * step)));
    }

    Keys.onEscapePressed: event => root.handleKey(event) // Before WindowDialog's own Esc, which always closes
    Keys.onPressed: event => root.handleKey(event)
    function handleKey(event) {
        event.accepted = false;
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return;
        const big = Boolean(event.modifiers & Qt.ShiftModifier);
        const time = root.selectedItem?.isTime ? root.selectedItem : null;
        if (time && event.key >= Qt.Key_0 && event.key <= Qt.Key_9) {
            time.type(event.key - Qt.Key_0);
            event.accepted = true;
            return;
        }
        if (time?.typed && (event.key === Qt.Key_Escape || event.key === Qt.Key_Backspace)) {
            event.key === Qt.Key_Escape ? time.cancel() : time.erase();
            event.accepted = true;
            return;
        }
        switch (event.key) {
        case Qt.Key_J: case Qt.Key_Down: case Qt.Key_Tab:
            root.moveSelection(1); break;
        case Qt.Key_K: case Qt.Key_Up: case Qt.Key_Backtab:
            root.moveSelection(-1); break;
        case Qt.Key_L: case Qt.Key_Right:
            root.adjust(1, big); break;
        case Qt.Key_H: case Qt.Key_Left:
            root.adjust(-1, big); break;
        case Qt.Key_Space: case Qt.Key_Return: case Qt.Key_Enter:
            root.activate(); break;
        case Qt.Key_Escape:
            root.dismiss(); break;
        default:
            return;
        }
        event.accepted = true;
    }

    // Dark chrome header matching ClockPopup
    Rectangle {
        Layout.fillWidth: true
        Layout.topMargin: 1
        Layout.leftMargin: 1
        Layout.rightMargin: 1
        implicitHeight: headerRow.implicitHeight + 16
        topLeftRadius: Math.max(0, root.dialogRadius - 1)
        topRightRadius: Math.max(0, root.dialogRadius - 1)
        bottomLeftRadius: 0
        bottomRightRadius: 0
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
                text: "brightness_6"
                iconSize: 20
                color: Appearance.colors.colPrimary
                Layout.alignment: Qt.AlignVCenter
            }

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Display & Night Light")
                font.pixelSize: Appearance.font.pixelSize.large
                font.weight: Font.Bold
                color: Appearance.colors.colOnLayer0
                elide: Text.ElideRight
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
        }
    }

    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true

        Flickable {
            id: settingsFlickable
            anchors.fill: parent
            clip: true
            contentWidth: width
            contentHeight: settingsColumn.implicitHeight + 20
            boundsBehavior: Flickable.StopAtBounds

            ScrollBar.vertical: StyledScrollBar {}

            Item { // The row the keyboard works on
                id: selectionMarker
                readonly property var row: root.selectedItem
                visible: !!row
                x: 6
                width: parent.width - 12
                y: row ? row.y + row.parent.y + settingsColumn.y - 2 : 0
                height: row ? row.height + 4 : 0
                SelectionHighlight {}
                Behavior on y {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }

            ColumnLayout {
                id: settingsColumn
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: 10
                    leftMargin: 12
                    rightMargin: 12
                }
                spacing: 8

                WindowDialogSectionHeader {
                    text: Translation.tr("Night Light")
                }

                WindowDialogSeparator {}

                Column {
                    id: nightLightColumn
                    Layout.fillWidth: true

                    ConfigSwitch {
                        id: enableSwitch
                        anchors {
                            left: parent.left
                            right: parent.right
                        }
                        iconSize: Appearance.font.pixelSize.larger
                        buttonIcon: "check"
                        text: Translation.tr("Enable now")
                        checked: Hyprsunset.temperatureActive
                        onCheckedChanged: {
                            if (checked !== Hyprsunset.temperatureActive)
                                Hyprsunset.toggleTemperature(checked);
                        }
                        Connections { // Flipping the switch breaks the binding above
                            target: Hyprsunset
                            function onTemperatureActiveChanged() { enableSwitch.checked = Hyprsunset.temperatureActive; }
                        }
                    }

                    ConfigSwitch {
                        id: automaticSwitch
                        anchors {
                            left: parent.left
                            right: parent.right
                        }
                        iconSize: Appearance.font.pixelSize.larger
                        buttonIcon: "night_sight_auto"
                        text: Translation.tr("Automatic")
                        checked: Config.options.light.night.automatic
                        onCheckedChanged: {
                            Config.options.light.night.automatic = checked;
                        }
                        onClicked: root.selectedRow = 1 // The rows below it come and go
                    }

                    NightLightTimeRow {
                        id: startRow
                        selected: root.selectedItem === startRow
                        visible: Config.options.light.night.automatic
                        width: parent.width
                        label: Translation.tr("Starts")
                        time: Config.options.light.night.from
                        otherTime: Config.options.light.night.to
                        onEdited: time => Config.options.light.night.from = time
                        onPicked: root.selectedRow = 2
                    }

                    NightLightTimeRow {
                        id: endRow
                        selected: root.selectedItem === endRow
                        visible: Config.options.light.night.automatic
                        width: parent.width
                        label: Translation.tr("Ends")
                        note: minutes(time) < minutes(otherTime) ? Translation.tr("next day") : ""
                        time: Config.options.light.night.to
                        otherTime: Config.options.light.night.from
                        onEdited: time => Config.options.light.night.to = time
                        onPicked: root.selectedRow = 3
                    }

                    Item { // Keeps the times apart from the slider
                        visible: endRow.visible
                        width: parent.width
                        height: 4
                    }

                    WindowDialogSlider {
                        id: intensitySlider
                        anchors {
                            left: parent.left
                            right: parent.right
                            leftMargin: 4
                            rightMargin: 4
                        }
                        text: Translation.tr("Temperature")
                        valueText: `${Math.round(pressed ? value : settled)} K`
                        from: 6500
                        to: 1200
                        stopIndicatorValues: [5000, to]
                        // The slider animates its value: keys work from the setting itself
                        readonly property real settled: Config.options.light.night.colorTemperature
                        function apply(v) { Config.options.light.night.colorTemperature = Math.round(v); }
                        value: settled
                        onMoved: apply(value)
                        tooltipContent: `${Math.round(value)} K`
                    }
                }

                WindowDialogSectionHeader {
                    text: Translation.tr("Anti-flashbang (experimental)")
                }

                WindowDialogSeparator {}

                Column {
                    id: antiFlashbangColumn
                    Layout.fillWidth: true

                    ConfigSwitch {
                        id: antiFlashbangSwitch
                        anchors {
                            left: parent.left
                            right: parent.right
                        }
                        iconSize: Appearance.font.pixelSize.larger
                        buttonIcon: "light_mode"
                        text: Translation.tr("Brightness adjustment")
                        checked: Config.options.light.antiFlashbang.enable
                        onCheckedChanged: {
                            Config.options.light.antiFlashbang.enable = checked;
                        }
                        StyledToolTip {
                            text: Translation.tr("Adapts the <b>display (physical screen) brightness</b><br><br>Pros: Less expensive, retains colors<br>Cons: Not immediately responsive<br><br><i>Adjusts display brightness after each Hyprland IPC event</i>")
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    WindowDialogSectionHeader {
                        Layout.fillWidth: true
                        text: Translation.tr("Brightness")
                    }
                    StyledText {
                        text: `${Math.round(brightnessSlider.value * 100)}%`
                        font.family: Appearance.font.family.numbers
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.Medium
                        color: Appearance.colors.colSubtext
                    }
                }

                WindowDialogSeparator {}

                Column {
                    id: brightnessColumn
                    Layout.fillWidth: true

                    WindowDialogSlider {
                        id: brightnessSlider
                        anchors {
                            left: parent.left
                            right: parent.right
                            leftMargin: 4
                            rightMargin: 4
                        }
                        readonly property real settled: root.brightnessMonitor?.brightness ?? 0
                        function apply(v) { root.brightnessMonitor?.setBrightness(v); }
                        value: settled
                        onMoved: apply(value)
                        tooltipContent: `${Math.round(value * 100)}%`
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    WindowDialogSectionHeader {
                        Layout.fillWidth: true
                        text: Translation.tr("Gamma")
                    }
                    StyledText {
                        text: `${Math.round(gammaSlider.value * 100)}%`
                        font.family: Appearance.font.family.numbers
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.Medium
                        color: Appearance.colors.colSubtext
                    }
                }

                WindowDialogSeparator {}

                Column {
                    id: gammaColumn
                    Layout.fillWidth: true

                    WindowDialogSlider {
                        id: gammaSlider
                        anchors {
                            left: parent.left
                            right: parent.right
                            leftMargin: 4
                            rightMargin: 4
                        }
                        from: Hyprsunset.gammaLowerLimit / 100
                        readonly property real settled: Hyprsunset.gamma / 100
                        function apply(v) { Hyprsunset.setGamma(v * 100); }
                        value: settled
                        onMoved: apply(value)
                        tooltipContent: `${Math.round(value * 100)}%`
                    }
                }
            }
        }

        // Scroll hint fade when content extends below the viewport
        Rectangle {
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
            }
            height: 24
            visible: settingsFlickable.contentHeight > settingsFlickable.height + 2
                && settingsFlickable.contentY + settingsFlickable.height < settingsFlickable.contentHeight - 2
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 1.0; color: ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerLow, 0.25) }
            }
        }
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.bottomMargin: 1
        Layout.leftMargin: 1
        Layout.rightMargin: 1
        implicitHeight: footerFlow.implicitHeight + 14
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

        Flow {
            id: footerFlow
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                leftMargin: 12
                rightMargin: 12
            }
            spacing: 5
            KeyHint {
                rightPadding: 6
                key: "j k"
                label: Translation.tr("select")
                pixelSize: Appearance.font.pixelSize.smaller
            }
            KeyHint {
                rightPadding: 6
                key: root.selectedItem?.isTime ? "0-9" : "Space"
                label: root.selectedItem?.isTime ? Translation.tr("type") : Translation.tr("switch")
                pixelSize: Appearance.font.pixelSize.smaller
            }
            KeyHint {
                rightPadding: 6
                key: "h l"
                label: Translation.tr("adjust")
                pixelSize: Appearance.font.pixelSize.smaller
            }
            KeyHint {
                rightPadding: 6
                key: "⇧h l"
                label: Translation.tr("more")
                pixelSize: Appearance.font.pixelSize.smaller
            }
            KeyHint {
                key: "Esc"
                label: Translation.tr("back")
                pixelSize: Appearance.font.pixelSize.smaller
            }
        }
    }
}
