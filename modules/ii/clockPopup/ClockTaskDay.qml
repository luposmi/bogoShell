pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

/**
 * The tasks of the day under the calendar's cursor, if it has none or several. They share the height, with as
 * many details as fit for all of them. If even the shortest form is too much, only whole tasks are shown.
 */
Rectangle {
    id: root
    required property var controller
    readonly property var tasks: root.controller.dayTasks
    readonly property var day: root.controller.calendarDay
    readonly property int highlighted: root.tasks.findIndex(task => task.uuid === root.controller.dayTask?.uuid)

    // 2: every field on its own line, 1: the main ones in one line, 0: only the main ones
    readonly property int level: root.totalHeight(2) <= area.height ? 2 : root.totalHeight(1) <= area.height ? 1 : 0
    readonly property bool paged: root.totalHeight(0) > area.height
    readonly property real room: area.height - (root.paged ? moreRow.implicitHeight + 6 : 0)
    readonly property real share: root.paged ? 0 : Math.max(0, Math.floor((area.height - root.totalHeight(root.level)) / Math.max(1, root.tasks.length)))
    property int first: 0
    readonly property int last: root.paged ? root.lastFrom(root.first) : root.tasks.length - 1
    property int built: 0 // Counts new blocks: itemAt() does not tell about them

    radius: Appearance.rounding.small
    color: Appearance.colors.colMenuSection
    clip: true

    function blockHeight(index, level) {
        return root.built >= 0 ? blocks.itemAt(index)?.heights[level] ?? 0 : 0;
    }
    function totalHeight(level) {
        let sum = 0;
        for (let i = 0; i < root.tasks.length; i++)
            sum += root.blockHeight(i, level) + (i > 0 ? column.spacing : 0);
        return sum;
    }
    // The last task that is still shown whole below the given one
    function lastFrom(first) {
        let sum = root.blockHeight(first, 0);
        let last = first;
        while (last + 1 < root.tasks.length && sum + column.spacing + root.blockHeight(last + 1, 0) <= root.room)
            sum += column.spacing + root.blockHeight(++last, 0);
        return last;
    }
    function showFrom(index) {
        let first = Math.max(0, Math.min(index, root.tasks.length - 1));
        while (first > 0 && root.lastFrom(first - 1) === root.tasks.length - 1) // No empty space at the end
            first--;
        root.first = root.paged ? first : 0;
    }
    function reveal() {
        let first = Math.min(root.first, Math.max(0, root.highlighted));
        while (root.paged && first < root.highlighted && root.lastFrom(first) < root.highlighted)
            first++;
        root.showFrom(first);
    }
    function scrollBy(distance) {
        root.showFrom(root.first + (distance > 0 ? 1 : -1));
    }
    onHighlightedChanged: Qt.callLater(root.reveal)
    onBuiltChanged: Qt.callLater(root.reveal)
    onRoomChanged: Qt.callLater(root.reveal)

    StyledText {
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
        visible: root.tasks.length === 0
        text: (root.controller.searchQuery ? Translation.tr("No matching tasks on %1") : Translation.tr("No tasks on %1"))
            .arg(TaskText.dateText(root.day))
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        font.pixelSize: Appearance.font.pixelSize.smallie
        color: Appearance.colors.colSubtext
    }

    MouseArea {
        anchors.fill: parent
        onWheel: event => root.scrollBy(-event.angleDelta.y)
    }

    ColumnLayout {
        anchors { fill: parent; margins: 6; topMargin: 10 }
        visible: root.tasks.length > 0
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 9
            Layout.rightMargin: 9
            spacing: 8
            StyledText {
                text: TaskText.dateText(root.day)
                font.pixelSize: Appearance.font.pixelSize.smallie
                font.weight: Font.Bold
                color: Appearance.colors.colPrimary
            }
            StyledText {
                Layout.fillWidth: true
                text: TaskText.relativeText(root.day)
                font.pixelSize: Appearance.font.pixelSize.smallie
                color: Appearance.colors.colSubtext
            }
            StyledText {
                text: Translation.tr("%1 tasks").arg(root.tasks.length)
                font.pixelSize: Appearance.font.pixelSize.smallie
                color: Appearance.colors.colSubtext
            }
        }

        Item {
            id: area
            Layout.fillWidth: true
            Layout.fillHeight: true

            Column {
                id: column
                width: area.width
                spacing: 3

                Repeater {
                    id: blocks
                    model: root.tasks
                    onItemAdded: root.built++
                    delegate: Item {
                        id: block
                        required property var modelData
                        required property int index
                        readonly property var fields: TaskText.fields(block.modelData, root.controller.finishedMode, true)
                        readonly property bool isHighlighted: block.index === root.highlighted
                        // The height each level needs, whichever is shown
                        readonly property var heights: {
                            const base = 14 + Math.max(icon.height, nameText.implicitHeight);
                            const main = mainText.text ? mainText.implicitHeight + 2 : 0;
                            let all = 0;
                            let others = 0;
                            for (let i = 0; i < fieldRows.count; i++) {
                                const height = (fieldRows.itemAt(i)?.implicitHeight ?? 0) + 5;
                                all += height;
                                if (!block.fields[i]?.main)
                                    others += height;
                            }
                            return [base + main, base + main + others, base + all];
                        }
                        width: column.width
                        height: block.heights[root.level] + root.share
                        visible: block.index >= root.first && block.index <= root.last

                        Rectangle { // Without the block's share of the empty space
                            width: parent.width
                            height: block.heights[root.level]
                            radius: Appearance.rounding.verysmall
                            color: !block.isHighlighted && blockMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
                            SelectionHighlight { visible: block.isHighlighted }
                        }
                        MouseArea {
                            id: blockMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.controller.highlightTask(block.index)
                        }

                        ProjectIcon {
                            id: icon
                            x: 9
                            y: 7
                            project: block.modelData.project || ""
                        }
                        Column {
                            anchors { left: icon.right; leftMargin: 9; right: parent.right; rightMargin: 9; top: parent.top; topMargin: 7 }

                            StyledText {
                                id: nameText
                                width: parent.width
                                topPadding: Math.max(0, (icon.height - nameMetrics.height) / 2)
                                text: block.modelData.description
                                textFormat: Text.PlainText
                                wrapMode: Text.Wrap
                                maximumLineCount: 5
                                elide: Text.ElideRight
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnLayer0
                                FontMetrics { id: nameMetrics; font: nameText.font }
                            }
                            StyledText {
                                id: mainText
                                width: parent.width
                                visible: root.level < 2 && Boolean(text)
                                topPadding: 2
                                text: TaskText.mainText(block.modelData, root.controller.finishedMode)
                                textFormat: Text.StyledText
                                wrapMode: Text.Wrap
                                font.pixelSize: Appearance.font.pixelSize.smallie
                                color: Appearance.colors.colSubtext
                            }
                            Repeater {
                                id: fieldRows
                                model: block.fields
                                delegate: Item {
                                    id: fieldItem
                                    required property var modelData
                                    width: parent?.width ?? 0
                                    implicitHeight: fieldRow.implicitHeight
                                    height: fieldItem.implicitHeight + 5
                                    visible: root.level === 2 || (root.level === 1 && !fieldItem.modelData.main)
                                    TaskField {
                                        id: fieldRow
                                        y: 5
                                        width: parent.width
                                        entry: fieldItem.modelData
                                    }
                                }
                            }
                        }
                    }
                }
            }

            RowLayout {
                id: moreRow
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 9; rightMargin: 9; bottomMargin: 2 }
                visible: root.paged
                StyledText {
                    Layout.fillWidth: true
                    text: root.last < root.tasks.length - 1 ? Translation.tr("+%1 more").arg(root.tasks.length - 1 - root.last) : ""
                    font.pixelSize: Appearance.font.pixelSize.smallie
                    color: Appearance.colors.colSubtext
                }
                StyledText {
                    text: root.first > 0 ? Translation.tr("%1 above").arg(root.first) : ""
                    font.pixelSize: Appearance.font.pixelSize.smallie
                    color: Appearance.colors.colSubtext
                }
            }
        }
    }
}
