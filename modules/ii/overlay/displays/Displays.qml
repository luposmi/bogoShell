pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.overlay
import "display_layout.js" as DisplayLayout

/**
 * Monitor layout: resolution, refresh rate, scale, rotation, position (drag, or h/j/k/l to the next
 * spot beside another monitor), mirroring and turning monitors off. Changes are made to a draft;
 * Enter applies it and asks for confirmation, which reverts after 15 s. A kept layout is saved for
 * this set of monitors (DisplayConfig).
 */
StyledOverlayWidget {
    id: root
    minimumWidth: 480
    minimumHeight: 400

    property list<var> draft: []
    property bool edited: false // The draft has changes not applied yet
    property int selectedIndex: 0
    readonly property var selected: root.draft[root.selectedIndex] ?? null
    readonly property bool confirming: DisplayConfig.confirming
    closeBlocker: root.confirming ? Translation.tr("Keep or revert the new layout first")
        : root.edited ? Translation.tr("Apply or discard the layout changes first") : ""

    function resetDraft() {
        root.draft = DisplayLayout.clone(DisplayConfig.entries);
        root.edited = false;
        root.selectedIndex = Math.max(0, Math.min(root.selectedIndex, root.draft.length - 1));
    }
    function change(layout) {
        if (root.confirming || layout === root.draft)
            return;
        root.draft = layout;
        root.edited = !DisplayLayout.same(layout, DisplayConfig.entries);
    }
    function applyDraft() {
        if (!root.edited)
            return;
        DisplayConfig.applyWithConfirmation(root.draft);
        root.edited = false;
    }
    function selectNext(step) {
        if (root.draft.length > 0)
            root.selectedIndex = (root.selectedIndex + step + root.draft.length) % root.draft.length;
    }

    // The draft follows the monitors while it has no changes of its own
    Connections {
        target: DisplayConfig
        function onEntriesChanged() {
            if (!root.edited || DisplayLayout.profileKey(root.draft) !== DisplayConfig.key)
                root.resetDraft();
        }
    }
    Component.onCompleted: root.resetDraft()
    onVisibleChanged: if (visible) DisplayConfig.refresh()

    keyHints: root.confirming ? [
        { keys: ["↵"], label: Translation.tr("Keep") },
        { keys: ["Esc"], label: Translation.tr("Revert") },
    ] : [
        { keys: ["n", "N"], label: Translation.tr("Monitor") },
        { keys: ["h", "j", "k", "l"], label: Translation.tr("Move") },
        { keys: ["r", "f", "s"], label: Translation.tr("Resolution, Hz, scale") },
        { keys: ["t"], label: Translation.tr("Rotate") },
        { keys: ["m"], label: Translation.tr("Mirror") },
        { keys: ["d"], label: Translation.tr("On/off") },
        ...(root.draft.length > 1 ? [{ keys: ["E", "M", "O"], label: Translation.tr("Extend, mirror, only") }] : []),
        ...(root.edited ? [{ keys: ["↵"], label: Translation.tr("Apply") }, { keys: ["Esc"], label: Translation.tr("Discard") }] : []),
    ]

    onKeyPressed: event => {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier))
            return;
        const enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter;
        if (root.confirming) {
            if (enter)
                DisplayConfig.keep();
            else if (event.key === Qt.Key_Escape)
                DisplayConfig.revert();
            else
                return;
            event.accepted = true;
            return;
        }
        const shift = event.modifiers & Qt.ShiftModifier;
        const i = root.selectedIndex;
        const d = root.draft;
        if (enter && root.edited) {
            root.applyDraft();
        } else if ((event.key === Qt.Key_Escape || event.key === Qt.Key_U) && root.edited) {
            root.resetDraft();
        } else if (event.key === Qt.Key_N) {
            root.selectNext(shift ? -1 : 1);
        } else if (!root.selected) {
            return;
        } else if (event.key === Qt.Key_H || event.key === Qt.Key_Left) {
            root.change(DisplayLayout.move(d, i, "left"));
        } else if (event.key === Qt.Key_L || event.key === Qt.Key_Right) {
            root.change(DisplayLayout.move(d, i, "right"));
        } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
            root.change(DisplayLayout.move(d, i, "up"));
        } else if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
            root.change(DisplayLayout.move(d, i, "down"));
        } else if (event.key === Qt.Key_R) {
            root.change(DisplayLayout.cycleResolution(d, i, shift ? -1 : 1));
        } else if (event.key === Qt.Key_F) {
            root.change(DisplayLayout.cycleRefresh(d, i, shift ? -1 : 1));
        } else if (event.key === Qt.Key_S) {
            root.change(DisplayLayout.cycleScale(d, i, shift ? -1 : 1));
        } else if (event.key === Qt.Key_T) {
            root.change(DisplayLayout.rotate(d, i));
        } else if (event.key === Qt.Key_D) {
            root.change(DisplayLayout.toggleDisabled(d, i));
        } else if (event.key === Qt.Key_M && shift && d.length > 1) {
            root.change(DisplayLayout.mirrorAll(d, i));
        } else if (event.key === Qt.Key_M) {
            root.change(DisplayLayout.cycleMirror(d, i));
        } else if (event.key === Qt.Key_E && shift && d.length > 1) {
            root.change(DisplayLayout.extend(d));
        } else if (event.key === Qt.Key_O && shift && d.length > 1) {
            root.change(DisplayLayout.only(d, i));
        } else {
            return;
        }
        event.accepted = true;
    }

    function modeLabel(entry) {
        return `${entry.mode.width}×${entry.mode.height}`;
    }
    function refreshLabel(entry) {
        return `${Math.round(entry.mode.refresh * 100) / 100} Hz`;
    }
    function scaleLabel(entry) {
        return `${Math.round(entry.scale * 100)}%`;
    }

    contentItem: OverlayBackground {
        radius: root.contentRadius
        property real padding: 8
        ColumnLayout {
            anchors {
                fill: parent
                margins: parent.padding
            }
            spacing: 8

            Rectangle { // Layout map
                id: map
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 140
                radius: Appearance.rounding.verysmall
                color: Appearance.colors.colMenuChromeOverlay
                clip: true

                readonly property var shown: root.draft.map((entry, index) => ({ entry: entry, index: index })).filter(item => DisplayLayout.placed(item.entry))
                readonly property var bounds: {
                    const rects = map.shown.map(item => DisplayLayout.rect(item.entry));
                    if (rects.length === 0)
                        return { x: 0, y: 0, width: 1, height: 1 };
                    const minX = Math.min(...rects.map(r => r.x));
                    const minY = Math.min(...rects.map(r => r.y));
                    return {
                        x: minX,
                        y: minY,
                        width: Math.max(...rects.map(r => r.x + r.width)) - minX,
                        height: Math.max(...rects.map(r => r.y + r.height)) - minY,
                    };
                }
                readonly property real margin: 24
                readonly property real factor: Math.min((width - 2 * margin) / bounds.width, (height - 2 * margin) / bounds.height)
                readonly property real offsetX: (width - bounds.width * factor) / 2
                readonly property real offsetY: (height - bounds.height * factor) / 2

                Repeater {
                    model: map.shown
                    delegate: Rectangle {
                        id: tile
                        required property var modelData
                        readonly property var entry: modelData.entry
                        readonly property int index: modelData.index
                        readonly property var area: DisplayLayout.rect(entry)
                        readonly property bool isSelected: index === root.selectedIndex
                        readonly property var mirrors: root.draft.filter(other => other.mirror === tile.entry.name && !other.disabled)
                        property point dragOffset: Qt.point(0, 0)
                        x: map.offsetX + (area.x - map.bounds.x) * map.factor + dragOffset.x
                        y: map.offsetY + (area.y - map.bounds.y) * map.factor + dragOffset.y
                        width: area.width * map.factor - 2
                        height: area.height * map.factor - 2
                        z: dragArea.pressed ? 1 : 0
                        radius: Appearance.rounding.verysmall
                        color: Appearance.colors.colSecondaryContainer

                        SelectionHighlight {
                            z: 0 // The tile keeps its background
                            visible: tile.isSelected
                            focused: root.keyboardFocused
                        }

                        Column {
                            anchors.centerIn: parent
                            width: parent.width - 8
                            spacing: 0
                            StyledText {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: tile.entry.name
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                            StyledText {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: `${root.modeLabel(tile.entry)} · ${root.refreshLabel(tile.entry)}` + (tile.entry.scale !== 1 ? ` · ${root.scaleLabel(tile.entry)}` : "")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                            StyledText {
                                width: parent.width
                                visible: tile.mirrors.length > 0
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: Translation.tr("also on %1").arg(tile.mirrors.map(other => other.name).join(", "))
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnSecondaryContainer
                            }
                        }

                        MouseArea { // Drag to a new place: it snaps to the nearest spot beside the others
                            id: dragArea
                            anchors.fill: parent
                            enabled: !root.confirming
                            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                            property point start
                            onPressed: mouse => {
                                root.selectedIndex = tile.index;
                                start = mapToItem(map, mouse.x, mouse.y);
                            }
                            onPositionChanged: mouse => {
                                const now = mapToItem(map, mouse.x, mouse.y);
                                tile.dragOffset = Qt.point(now.x - start.x, now.y - start.y);
                            }
                            onReleased: {
                                const moved = tile.dragOffset;
                                tile.dragOffset = Qt.point(0, 0);
                                if (Math.abs(moved.x) + Math.abs(moved.y) < 4)
                                    return;
                                root.change(DisplayLayout.snap(root.draft, tile.index, {
                                    x: Math.round(tile.area.x + moved.x / map.factor),
                                    y: Math.round(tile.area.y + moved.y / map.factor),
                                }));
                            }
                        }
                    }
                }
            }

            Flow { // Monitors without a place in the layout: off, or mirroring another one
                Layout.fillWidth: true
                visible: root.draft.some(entry => !DisplayLayout.placed(entry))
                spacing: 6
                Repeater {
                    model: root.draft.map((entry, index) => ({ entry: entry, index: index })).filter(item => !DisplayLayout.placed(item.entry))
                    delegate: RippleButton {
                        id: chip
                        required property var modelData
                        implicitHeight: 28
                        implicitWidth: chipText.implicitWidth + 20
                        buttonRadius: Appearance.rounding.verysmall
                        readonly property bool isSelected: modelData.index === root.selectedIndex
                        colBackground: chip.isSelected ? "transparent" : Appearance.colors.colMenuChromeOverlay
                        onClicked: root.selectedIndex = modelData.index
                        SelectionHighlight {
                            visible: chip.isSelected
                            focused: root.keyboardFocused
                        }
                        contentItem: StyledText {
                            id: chipText
                            anchors.centerIn: parent
                            text: chip.modelData.entry.disabled ? Translation.tr("%1 · off").arg(chip.modelData.entry.name)
                                : Translation.tr("%1 · mirrors %2").arg(chip.modelData.entry.name).arg(chip.modelData.entry.mirror)
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer1
                        }
                    }
                }
            }

            StyledText { // The selected monitor
                Layout.fillWidth: true
                visible: root.selected !== null
                elide: Text.ElideRight
                text: !root.selected ? "" : root.selected.description && root.selected.description !== root.selected.name
                    ? `${root.selected.name} · ${root.selected.description}` : root.selected.name
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            GridLayout { // Its settings: a click goes to the next value
                Layout.fillWidth: true
                visible: root.selected !== null
                enabled: !root.confirming
                columns: 3
                columnSpacing: 4
                rowSpacing: 4
                SettingButton {
                    label: Translation.tr("Resolution")
                    value: root.selected ? root.modeLabel(root.selected) : ""
                    keyName: "r"
                    onClicked: root.change(DisplayLayout.cycleResolution(root.draft, root.selectedIndex, 1))
                }
                SettingButton {
                    label: Translation.tr("Refresh rate")
                    value: root.selected ? root.refreshLabel(root.selected) : ""
                    keyName: "f"
                    onClicked: root.change(DisplayLayout.cycleRefresh(root.draft, root.selectedIndex, 1))
                }
                SettingButton {
                    label: Translation.tr("Scale")
                    value: root.selected ? root.scaleLabel(root.selected) : ""
                    keyName: "s"
                    onClicked: root.change(DisplayLayout.cycleScale(root.draft, root.selectedIndex, 1))
                }
                SettingButton {
                    label: Translation.tr("Rotation")
                    value: root.selected ? DisplayLayout.transformName(root.selected.transform) : ""
                    keyName: "t"
                    onClicked: root.change(DisplayLayout.rotate(root.draft, root.selectedIndex))
                }
                SettingButton {
                    label: Translation.tr("Mirrors")
                    value: root.selected?.mirror || Translation.tr("nothing")
                    keyName: "m"
                    onClicked: root.change(DisplayLayout.cycleMirror(root.draft, root.selectedIndex))
                }
                SettingButton {
                    label: Translation.tr("Picture")
                    value: root.selected?.disabled ? Translation.tr("off") : Translation.tr("on")
                    keyName: "d"
                    onClicked: root.change(DisplayLayout.toggleDisabled(root.draft, root.selectedIndex))
                }
            }

            RowLayout { // Presets
                Layout.fillWidth: true
                visible: root.draft.length > 1
                enabled: !root.confirming
                spacing: 4
                PresetButton {
                    symbol: "view_column"
                    label: Translation.tr("Extend")
                    onClicked: root.change(DisplayLayout.extend(root.draft))
                }
                PresetButton {
                    symbol: "content_copy"
                    label: Translation.tr("Mirror %1").arg(root.selected?.name ?? "")
                    onClicked: root.change(DisplayLayout.mirrorAll(root.draft, root.selectedIndex))
                }
                PresetButton {
                    symbol: "desktop_windows"
                    label: Translation.tr("Only %1").arg(root.selected?.name ?? "")
                    onClicked: root.change(DisplayLayout.only(root.draft, root.selectedIndex))
                }
            }

            RowLayout { // Apply, confirm, status
                Layout.fillWidth: true
                spacing: 6
                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: DisplayConfig.error ? DisplayConfig.error
                        : root.confirming ? Translation.tr("Keep this layout? Reverting in %1 s").arg(DisplayConfig.secondsLeft)
                        : root.edited ? Translation.tr("Not applied yet")
                        : DisplayConfig.hasProfile ? Translation.tr("Saved for these monitors")
                        : Translation.tr("From the Hyprland config")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: DisplayConfig.error ? Appearance.colors.colError
                        : root.confirming ? Appearance.colors.colOnLayer1 : Appearance.colors.colSubtext
                }
                DialogButton {
                    visible: !root.confirming && !root.edited && DisplayConfig.hasProfile
                    buttonText: Translation.tr("Use config")
                    onClicked: DisplayConfig.forgetProfile()
                }
                DialogButton {
                    visible: root.confirming || root.edited
                    buttonText: root.confirming ? Translation.tr("Revert") : Translation.tr("Discard")
                    onClicked: root.confirming ? DisplayConfig.revert() : root.resetDraft()
                }
                DialogButton {
                    visible: root.confirming || root.edited
                    buttonText: root.confirming ? Translation.tr("Keep") : Translation.tr("Apply")
                    onClicked: root.confirming ? DisplayConfig.keep() : root.applyDraft()
                }
            }
        }
    }

    component SettingButton: RippleButton {
        id: setting
        required property string label
        required property string value
        required property string keyName
        Layout.fillWidth: true
        implicitHeight: 44
        buttonRadius: Appearance.rounding.verysmall
        colBackground: Appearance.colors.colMenuChromeOverlay
        contentItem: RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: 6
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                StyledText {
                    text: setting.label
                    font.pixelSize: Appearance.font.pixelSize.smallest
                    color: Appearance.colors.colSubtext
                }
                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: setting.value
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnLayer1
                }
            }
            KeyboardKey {
                key: setting.keyName
                pixelSize: Appearance.font.pixelSize.smallest
            }
        }
    }

    component PresetButton: RippleButton {
        id: preset
        required property string symbol
        required property string label
        Layout.fillWidth: true
        implicitHeight: 32
        buttonRadius: Appearance.rounding.verysmall
        colBackground: Appearance.colors.colMenuChromeOverlay
        contentItem: Row {
            anchors.centerIn: parent
            spacing: 4
            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: preset.symbol
                iconSize: 18
                color: Appearance.colors.colOnLayer1
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: preset.label
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colOnLayer1
            }
        }
    }
}
