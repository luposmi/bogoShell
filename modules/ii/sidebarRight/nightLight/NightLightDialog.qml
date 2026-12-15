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

    // Keyboard: j/k (arrows) select a row, Space/Enter flips a switch, h/l (arrows) move a slider, Shift for big steps
    readonly property list<var> rows: [enableSwitch, automaticSwitch, intensitySlider, antiFlashbangSwitch, brightnessSlider, gammaSlider]
    property int selectedRow: 0
    readonly property var selectedItem: root.rows[root.selectedRow] ?? null
    readonly property alias flickable: settingsFlickable

    onShowChanged: {
        if (show) {
            root.selectedRow = 0;
            Qt.callLater(() => root.forceActiveFocus());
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
        return item?.to === undefined;
    }

    function activate() {
        const item = root.selectedItem;
        if (item && root.isSwitch(item))
            item.checked = !item.checked;
    }

    // dir: +1 moves the handle right, -1 left (the intensity slider runs from 6500K down to 1200K)
    function adjust(dir, big) {
        const item = root.selectedItem;
        if (!item || root.isSwitch(item)) {
            if (item && (dir > 0) !== item.checked)
                item.checked = dir > 0;
            return;
        }
        const step = (item.to - item.from) * (big ? 0.2 : 0.05);
        const low = Math.min(item.from, item.to), high = Math.max(item.from, item.to);
        item.apply(Math.max(low, Math.min(high, item.settled + dir * step)));
    }

    Keys.onPressed: event => root.handleKey(event)
    function handleKey(event) {
        event.accepted = false;
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return;
        const big = Boolean(event.modifiers & Qt.ShiftModifier);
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
                text: "nightlight"
                iconSize: 20
                color: Appearance.colors.colPrimary
                Layout.alignment: Qt.AlignVCenter
            }

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Eye protection")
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

    Flickable {
        id: settingsFlickable
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        contentWidth: width
        contentHeight: settingsColumn.implicitHeight + 24

        Rectangle { // The row the keyboard works on
            readonly property var row: root.selectedItem
            visible: !!row
            x: 6
            width: parent.width - 12
            y: row ? row.y + row.parent.y + settingsColumn.y - 2 : 0
            height: row ? row.height + 4 : 0
            radius: Appearance.rounding.small
            color: Appearance.colors.colLayer2Hover
            border.width: 1
            border.color: Appearance.colors.colOutlineVariant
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
                margins: 12
            }
            spacing: 10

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
                        Hyprsunset.toggleTemperature(checked)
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
                }

                WindowDialogSlider {
                    id: intensitySlider
                    anchors {
                        left: parent.left
                        right: parent.right
                        leftMargin: 4
                        rightMargin: 4
                    }
                    text: Translation.tr("Intensity")
                    from: 6500
                    to: 1200
                    stopIndicatorValues: [5000, to]
                    // The slider animates its value: keys work from the setting itself
                    readonly property real settled: Config.options.light.night.colorTemperature
                    function apply(v) { Config.options.light.night.colorTemperature = Math.round(v); }
                    value: settled
                    onMoved: apply(value)
                    tooltipContent: `${Math.round(value)}K`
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

            WindowDialogSectionHeader {
                text: Translation.tr("Brightness")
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
                }
            }

            WindowDialogSectionHeader {
                text: Translation.tr("Gamma")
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

    StyledText { // Key hints
        Layout.fillWidth: true
        Layout.margins: 10
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        text: Translation.tr("j/k select · Space switch · h/l adjust (Shift: more) · Esc back")
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colSubtext
    }
}
