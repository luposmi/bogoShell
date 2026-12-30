pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell

Item {
    id: root
    property real padding: 4
    property string highlightedKeyId: ""
    // As large as the packed columns, at most 90% of the screen's width (wider content scrolls sideways)
    readonly property real screenHeight: QsWindow?.window?.screen.height ?? 0
    readonly property real maximumWidth: (QsWindow?.window?.screen.width ?? 0) * 0.9
    implicitWidth: Math.min(masonry.width + flickable.anchors.margins * 2, maximumWidth)
    implicitHeight: Math.min(masonry.height + flickable.anchors.margins * 2, screenHeight * 0.85)

    StyledFlickable {
        id: flickable
        objectName: "cheatsheetFlickable"
        clip: true
        anchors.fill: parent
        anchors.margins: Appearance.rounding.small
        contentHeight: masonry.height
        contentWidth: masonry.width

        // Masonry: each category goes into the first column that still has room for it,
        // so short categories fill the space below long ones instead of starting a new column.
        // The columns get higher until they fit next to each other.
        Item {
            id: masonry
            readonly property real spacing: 10
            readonly property real columnGap: 24

            function pack(items, maximumHeight) {
                const columns = []; // { used, width, items }
                for (const item of items) {
                    const h = item.implicitHeight;
                    let column = columns.find(c => c.used + masonry.spacing + h <= maximumHeight);
                    if (!column) {
                        column = { used: -masonry.spacing, width: 0, items: [] };
                        columns.push(column);
                    }
                    column.used += masonry.spacing + h;
                    column.width = Math.max(column.width, item.implicitWidth);
                    column.items.push(item);
                }
                return {
                    columns: columns,
                    width: columns.reduce((sum, c) => sum + c.width + masonry.columnGap, -masonry.columnGap),
                    height: Math.max(0, ...columns.map(c => c.used)),
                };
            }
            function relayout() {
                const items = [];
                for (let i = 0; i < categoryRepeater.count; i++) {
                    const item = categoryRepeater.itemAt(i);
                    if (item && item.visible)
                        items.push(item);
                }
                let packed;
                for (const share of [0.6, 0.7, 0.8]) {
                    packed = masonry.pack(items, root.screenHeight * share);
                    if (packed.width + flickable.anchors.margins * 2 <= root.maximumWidth)
                        break;
                }
                let x = 0;
                for (const column of packed.columns) {
                    let y = 0;
                    for (const item of column.items) {
                        item.x = x;
                        item.y = y;
                        y += item.implicitHeight + masonry.spacing;
                    }
                    x += column.width + masonry.columnGap;
                }
                masonry.width = Math.max(0, packed.width);
                masonry.height = packed.height;
            }

            Connections {
                target: root
                function onScreenHeightChanged() {
                    relayoutTimer.restart();
                }
                function onMaximumWidthChanged() {
                    relayoutTimer.restart();
                }
            }

            Timer {
                id: relayoutTimer
                interval: 0
                onTriggered: masonry.relayout()
            }

            Repeater {
                id: categoryRepeater
                model: [...HyprlandKeybinds.keybindCategories, ""]
                onCountChanged: relayoutTimer.restart()
                delegate: CheatsheetKeybindsCategory {
                    required property var modelData
                    categoryName: modelData
                    highlightedKeyId: root.highlightedKeyId
                    onImplicitHeightChanged: relayoutTimer.restart()
                    onImplicitWidthChanged: relayoutTimer.restart()
                    onVisibleChanged: relayoutTimer.restart()
                }
            }
        }
    }

    ScrollEdgeFade {
        target: flickable
        vertical: false
        color: Appearance.colors.colLayer0Base
    }
}
