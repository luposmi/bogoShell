import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth

import qs.modules.ii.sidebarRight.quickToggles.androidStyle
import "../../../common/functions/stable_entries.js" as StableEntries

Rectangle {
    id: root
    radius: Appearance.rounding.small
    color: Appearance.colors.colMenuSection

    signal openAudioOutputDialog()
    signal openAudioInputDialog()
    signal openBluetoothDialog()
    signal openNightLightDialog()
    signal openWifiDialog()

    property bool editMode: false
    property bool extended: false
    property bool showShortcutHints: false
    Layout.fillWidth: true
    clip: true

    SectionTint {
        radius: root.radius
        fromLeft: true
    }

    // Sizes
    property real spacing: 4
    property real padding: 5
    implicitHeight: (editMode ? contentItem.implicitHeight : Math.max(usedRows.implicitHeight, root.extended ? extendedRows.implicitHeight : 0)) + root.padding * 2
    Behavior on implicitHeight {
        animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
    }
    readonly property real baseCellWidth: {
        if (root.extended) {
            const totalCols = root.columns * 2;
            const availableWidth = root.width - (root.padding * 2) - (root.spacing * (totalCols - 1));
            return Math.max(1, availableWidth / totalCols);
        }
        const availableWidth = root.width - (root.padding * 2) - (root.spacing * (root.columns - 1));
        return Math.max(1, availableWidth / root.columns);
    }
    readonly property real baseCellHeight: 40

    function rowSmallWidth(rowItems) {
        if (!rowItems || rowItems.length === 0)
            return root.baseCellWidth;
        const hasExpanded = rowItems.some(item => item && item.size > 1);
        return hasExpanded ? root.baseCellHeight : root.baseCellWidth;
    }

    function rowBaseCellWidth(rowItems) {
        if (!rowItems || rowItems.length === 0)
            return root.baseCellWidth;
        let smallCount = 0;
        let expandedSlots = 0;
        let expandedExtraSpacings = 0;
        for (let i = 0; i < rowItems.length; i++) {
            const sz = rowItems[i]?.size ?? 1;
            if (sz > 1) {
                expandedSlots += sz;
                expandedExtraSpacings += (sz - 1);
            } else {
                smallCount++;
            }
        }
        if (expandedSlots === 0)
            return root.baseCellWidth;
        const avail = root.extended
            ? (root.width - (root.padding * 2) - root.spacing) / 2
            : (root.width - (root.padding * 2));
        const rem = avail - root.spacing * (rowItems.length - 1)
            - smallCount * root.baseCellHeight
            - expandedExtraSpacings * root.spacing;
        return Math.max(1, rem / expandedSlots);
    }

    // Toggles
    readonly property list<string> availableToggleTypes: ["network", "bluetooth", "idleInhibitor", "nightLight", "darkMode", "cloudflareWarp", "gameMode", "screenSnip", "colorPicker", "onScreenKeyboard", "mic", "audio", "notifications", "powerProfile"]
    readonly property int columns: Config.options.sidebar.quickToggles.android.columns
    readonly property list<var> toggles: Config.ready ? Config.options.sidebar.quickToggles.android.toggles : []
    // Rows are plain arrays of reused entries, for the toggles' ScriptModel: see stable_entries.js
    readonly property var toggleRows: toggleRowsForList(toggles, toggleCache)
    readonly property list<var> extendedToggles: [
        { type: "notifications", size: 2 },
        { type: "powerProfile", size: 2 },
        { type: "colorPicker", size: 1 },
        { type: "darkMode", size: 2 },
        { type: "gameMode", size: 2 },
        { type: "onScreenKeyboard", size: 1 }
    ]
    readonly property var extendedToggleRows: toggleRowsForList(extendedToggles, extendedToggleCache)
    readonly property list<var> unusedToggles: {
        const types = availableToggleTypes.filter(type => !toggles.some(toggle => (toggle && toggle.type === type)))
        return types.map(type => { return { type: type, size: 1 } })
    }
    readonly property var unusedToggleRows: toggleRowsForList(unusedToggles, unusedToggleCache)
    readonly property var toggleCache: ({})
    readonly property var extendedToggleCache: ({})
    readonly property var unusedToggleCache: ({})

    function toggleRowsForList(allToggles, cache) {
        const togglesList = StableEntries.reuse(cache, Array.from(allToggles).filter(toggle => !!toggle));
        var rows = [];
        var row = [];
        var totalSize = 0; // Total cols taken in current row
        for (var i = 0; i < togglesList.length; i++) {
            if (!togglesList[i]) continue;
            if (totalSize + togglesList[i].size > columns) {
                rows.push(row);
                row = [];
                totalSize = 0;
            }
            row.push(togglesList[i]);
            totalSize += togglesList[i].size;
        }
        if (row.length > 0) {
            rows.push(row);
        }
        return rows;
    }

    function triggerShortcutInColumn(col, letter, shifted) {
        if (!col)
            return false;
        for (let i = 0; i < col.children.length; i++) {
            const group = col.children[i];
            if (!group || !group.children || group.children.length === 0)
                continue;
            const rowLayout = group.children[0];
            if (!rowLayout || !rowLayout.children)
                continue;
            for (let j = 0; j < rowLayout.children.length; j++) {
                const btn = rowLayout.children[j];
                if (!btn || !btn.visible || !btn.shortcutKey)
                    continue;
                if (String(btn.shortcutKey).toLowerCase() === letter) {
                    // The letter opens the toggle's panel if it has one (whatever its size), Shift toggles
                    if (shifted) {
                        if (btn.mainAction)
                            btn.mainAction();
                    } else if (btn.altAction) {
                        btn.altAction();
                    } else if (btn.mainAction) {
                        btn.mainAction();
                    }
                    return true;
                }
            }
        }
        return false;
    }

    function triggerShortcut(letter, shifted) {
        if (!letter || root.editMode)
            return false;
        const normalized = String(letter).toLowerCase();
        if (triggerShortcutInColumn(usedRows, normalized, shifted))
            return true;
        if (root.extended && triggerShortcutInColumn(extendedRows, normalized, shifted))
            return true;
        return false;
    }

    Column {
        id: contentItem
        anchors {
            fill: parent
            margins: root.padding
        }
        spacing: 12
        
        Row {
            id: mainRowsRow
            spacing: root.spacing

            Column {
                id: usedRows
                spacing: root.spacing

                Repeater {
                    id: usedRowsRepeater
                    model: ScriptModel {
                        values: Array(root.toggleRows.length)
                    }
                    delegate: ButtonGroup {
                        id: toggleRow
                        required property int index
                        property var modelData: root.toggleRows[index]
                        property int startingIndex: {
                            const rows = root.toggleRows;
                            let sum = 0;
                            for (let i = 0; i < index; i++) {
                                sum += rows[i].length;
                            }
                            return sum;
                        }
                        spacing: root.spacing

                        Repeater {
                            model: ScriptModel {
                                values: toggleRow?.modelData ?? []
                                objectProp: "type"
                            }
                            delegate: AndroidToggleDelegateChooser {
                                startingIndex: toggleRow.startingIndex
                                editMode: root.editMode
                                showShortcutHints: root.showShortcutHints
                                baseCellWidth: root.rowBaseCellWidth(toggleRow.modelData)
                                smallCellWidth: root.rowSmallWidth(toggleRow.modelData)
                                baseCellHeight: root.baseCellHeight
                                spacing: root.spacing
                                onOpenAudioOutputDialog: root.openAudioOutputDialog()
                                onOpenAudioInputDialog: root.openAudioInputDialog()
                                onOpenBluetoothDialog: root.openBluetoothDialog()
                                onOpenNightLightDialog: root.openNightLightDialog()
                                onOpenWifiDialog: root.openWifiDialog()
                            }
                        }
                    }
                }
            }

            Column {
                id: extendedRows
                visible: root.extended
                spacing: root.spacing

                Repeater {
                    model: ScriptModel {
                        values: root.extended ? Array(root.extendedToggleRows.length) : []
                    }
                    delegate: ButtonGroup {
                        id: extendedToggleRow
                        required property int index
                        property var modelData: root.extendedToggleRows[index]
                        spacing: root.spacing

                        Repeater {
                            model: ScriptModel {
                                values: extendedToggleRow?.modelData ?? []
                                objectProp: "type"
                            }
                            delegate: AndroidToggleDelegateChooser {
                                startingIndex: -1
                                editMode: false
                                showShortcutHints: root.showShortcutHints
                                baseCellWidth: root.rowBaseCellWidth(extendedToggleRow.modelData)
                                smallCellWidth: root.rowSmallWidth(extendedToggleRow.modelData)
                                baseCellHeight: root.baseCellHeight
                                spacing: root.spacing
                                onOpenAudioOutputDialog: root.openAudioOutputDialog()
                                onOpenAudioInputDialog: root.openAudioInputDialog()
                                onOpenBluetoothDialog: root.openBluetoothDialog()
                                onOpenNightLightDialog: root.openNightLightDialog()
                                onOpenWifiDialog: root.openWifiDialog()
                            }
                        }
                    }
                }
            }
        }

        FadeLoader {
            shown: root.editMode
            anchors {
                left: parent.left
                right: parent.right
                leftMargin: root.baseCellHeight / 2
                rightMargin: root.baseCellHeight / 2
            }
            sourceComponent: Rectangle {
                implicitHeight: 1
                color: Appearance.colors.colOutlineVariant
            }
        }

        FadeLoader {
            shown: root.editMode
            sourceComponent: Column {
                id: unusedRows
                spacing: root.spacing

                Repeater {
                    model: ScriptModel {
                        values: Array(root.unusedToggleRows.length)
                    }
                    delegate: ButtonGroup {
                        id: unusedToggleRow
                        required property int index
                        property var modelData: root.unusedToggleRows[index]
                        spacing: root.spacing

                        Repeater {
                            model: ScriptModel {
                                values: unusedToggleRow?.modelData ?? []
                                objectProp: "type"
                            }
                            delegate: AndroidToggleDelegateChooser {
                                startingIndex: -1
                                editMode: root.editMode
                                baseCellWidth: root.baseCellWidth
                                smallCellWidth: root.baseCellWidth
                                baseCellHeight: root.baseCellHeight
                                spacing: root.spacing
                            }
                        }
                    }
                }
            }
        }
    }
}
