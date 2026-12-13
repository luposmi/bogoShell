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
    // As wide as the packed columns, at most 90% of the screen (wider content scrolls sideways)
    implicitWidth: Math.min(masonry.width + flickable.anchors.margins * 2, (QsWindow?.window?.screen.width ?? 0) * 0.9)
    implicitHeight: QsWindow?.window?.screen.height * 0.7 ?? 0

    StyledFlickable {
        id: flickable
        clip: true
        anchors.fill: parent
        anchors.margins: Appearance.rounding.small
        contentHeight: height
        contentWidth: masonry.width

        // Masonry: each category goes into the first column that still has room for it,
        // so short categories fill the space below long ones instead of starting a new column.
        Item {
            id: masonry
            readonly property real spacing: 10
            readonly property real columnGap: 24
            height: flickable.height

            function relayout() {
                const items = [];
                for (let i = 0; i < categoryRepeater.count; i++) {
                    const item = categoryRepeater.itemAt(i);
                    if (item && item.visible)
                        items.push(item);
                }
                const columns = []; // { used, width, items }
                for (const item of items) {
                    const h = item.implicitHeight;
                    let column = columns.find(c => c.used + masonry.spacing + h <= masonry.height);
                    if (!column) {
                        column = { used: -masonry.spacing, width: 0, items: [] };
                        columns.push(column);
                    }
                    item.y = column.used + masonry.spacing;
                    column.used += masonry.spacing + h;
                    column.width = Math.max(column.width, item.implicitWidth);
                    column.items.push(item);
                }
                let x = 0;
                for (const column of columns) {
                    for (const item of column.items)
                        item.x = x;
                    x += column.width + masonry.columnGap;
                }
                masonry.width = Math.max(0, x - masonry.columnGap);
            }
            onHeightChanged: relayoutTimer.restart()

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
